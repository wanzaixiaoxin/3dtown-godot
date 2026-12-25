# -*- coding: utf-8 -*-
"""
人物传记 LLM 离线写作与文件管理工具（不依赖第三方库，兼容 Python 3.8）。

原理：
- 传记正文全部存为独立文件（biographies/books/<group>_<id>/ch_XXX.md 与汇总 <id>.md），代码不生成传记模板。
- 规则在 biographies/rules/writing_rules.md，提示词在 biographies/prompts/*.md，人物圣经在 biographies/rules/character_bibles.json。
- 先让大模型输出整本分卷分章大纲（JSON），再一章一章写：每个角色使用独立工作目录 + kimi 会话续写记忆前文，
  会话累计字数接近阈值时开启新卷会话并携带前情摘要，保证每次调用的上下文与输出长度都在模型容量之内。
- 支持断点续跑、多角色并行、单章字数不足自动续写补足、整本低于最低字数红线时自动加写番外章节直到达标。
- 用户可以直接编辑 ch_XXX.md 文件，脚本重跑时以磁盘文件为准（不会覆盖手改内容，除非指定 --force）。

示例：
  python scripts/bio_forge.py --status
  python scripts/bio_forge.py --only eg_li --max-chapters-per-actor 2      # 试跑两章
  python scripts/bio_forge.py --workers 6                                  # 全量后台生成（中断后重跑自动续上）
  python scripts/bio_forge.py --verify                                     # 严格验收 200000/50000 字数红线
"""
import argparse
import concurrent.futures
import datetime
import io
import json
import os
import re
import subprocess
import sys
import threading
import urllib.request
import urllib.error
import time

try:
    sys.stdout = io.TextIOWrapper(sys.stdout.buffer, encoding="utf-8", line_buffering=True)
    sys.stderr = io.TextIOWrapper(sys.stderr.buffer, encoding="utf-8", line_buffering=True)
except Exception:
    pass

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
RULES_PATH = os.path.join(ROOT, "biographies", "rules", "writing_rules.md")
BIBLES_PATH = os.path.join(ROOT, "biographies", "rules", "character_bibles.json")
PROMPT_DIR = os.path.join(ROOT, "biographies", "prompts")
BOOKS_DIR = os.path.join(ROOT, "biographies", "books")
RUNTIME_ROOT = os.path.join(ROOT, ".bio_runtime")
EMPTY_SKILLS_DIR = os.path.join(RUNTIME_ROOT, "empty_skills")
INDEX_PATH = os.path.join(ROOT, "biographies", "index.json")

IMPRINT_LABELS = {
    "scarcity": "匮乏与精打细算", "betrayal": "被辜负/被骗的经历", "caregiving": "照护家人的责任",
    "discipline": "纪律与规程训练", "travel": "走南闯北见过世面", "study": "书香求学与知识熏陶",
    "craft": "手艺匠人与精细活训练", "shame": "公开受挫与丢面子阴影", "community": "街坊互助与集体温暖",
    "ambition": "不服输想出人头地的劲头", "loss": "早年失去至亲或家的漂泊", "forgiveness": "被人宽容帮扶过的幸运",
    "authority": "长期管理岗位惯于拍板", "quiet_life": "清淡独处自得其乐", "greed_lesson": "见过世面繁华也见过泡沫",
}

DEFAULT_SESSION_CHAR_LIMIT = 45000
HARD_MIN_CHAPTER = 3600
LOCK = threading.Lock()
PRINT_LOCK = threading.Lock()
NEW_CHAPTER_COUNTER = {"count": 0, "stop": False}
QUOTA_COND = threading.Condition()
QUOTA_WAKE = [0.0]


def log(msg):
    ts = datetime.datetime.now().strftime("%H:%M:%S")
    with PRINT_LOCK:
        print("[%s] %s" % (ts, msg), flush=True)


def read_text(path, default=""):
    try:
        with open(path, "r", encoding="utf-8") as f:
            return f.read()
    except Exception:
        return default


def read_json(path, default=None):
    try:
        with open(path, "r", encoding="utf-8") as f:
            return json.loads(f.read())
    except Exception:
        return default


def atomic_write(path, text):
    d = os.path.dirname(path)
    if d and not os.path.isdir(d):
        os.makedirs(d, exist_ok=True)
    tmp = "%s.tmp.%d.%d" % (path, os.getpid(), threading.get_ident())
    with open(tmp, "w", encoding="utf-8", newline="\n") as f:
        f.write(text)
    os.replace(tmp, path)


def nonspace_len(text):
    return sum(1 for ch in text if not ch.isspace())


def load_prompt(name):
    return read_text(os.path.join(PROMPT_DIR, name), "")


def render_template(template, mapping):
    def repl(m):
        key = m.group(1)
        return str(mapping.get(key, m.group(0)))
    return re.sub(r"\{([a-zA-Z0-9_]+)\}", repl, template)


def prose_clean(raw):
    t = (raw or "").strip()
    # 去掉模型偶尔套上的代码围栏
    if t.startswith("```"):
        lines = t.splitlines()
        if lines and lines[0].strip().startswith("```"):
            lines = lines[1:]
        if lines and lines[-1].strip() == "```":
            lines = lines[:-1]
        t = "\n".join(lines).strip()
    # 去掉可能的 AI 前言单行
    lines = t.splitlines()
    while lines and re.match(r"^\s*(以下是|下面为|好的[，,]|当然[，,]).{0,40}(正文|传记|章节|如下)[：:]?\s*$", lines[0]):
        lines = lines[1:]
    t = "\n".join(lines).strip()
    # 若模型第一行是加粗短标题（如 **xxx传**）且很短，去掉该行让脚本统一加标题
    if t.startswith("**"):
        first_ln = t.splitlines()[0].replace("*", "").strip()
        if 0 < len(first_ln) <= 28 and not any(p in first_ln for p in "。！？，"):
            t = "\n".join(t.splitlines()[1:]).lstrip()
    # 去掉加粗星号等 Markdown 修饰，让文件保持干净的小说文本
    t = t.replace("**", "")
    # 如果模型开头加了一行自己的章节标题且很短，保留由脚本统一写标题，剥掉首行重复标题
    return t


def call_kimi(prompt, cwd, session_id="", model="", timeout_s=300, retries=2):
    os.makedirs(EMPTY_SKILLS_DIR, exist_ok=True)
    os.makedirs(cwd, exist_ok=True)
    last_err = ""
    for attempt in range(retries + 1):
        args = ["kimi", "--skills-dir", EMPTY_SKILLS_DIR, "--output-format", "stream-json"]
        if model:
            args += ["-m", model]
        sid_used = session_id if attempt == 0 else ""
        if sid_used:
            args += ["-S", sid_used]
        args += ["-p", prompt]
        t0 = time.time()
        try:
            p = subprocess.run(args, cwd=cwd, capture_output=True, encoding="utf-8", errors="replace", timeout=timeout_s)
            txt = ""
            sid_out = session_id or ""
            for ln in (p.stdout or "").splitlines():
                ln = ln.strip()
                if not ln:
                    continue
                try:
                    d = json.loads(ln)
                except Exception:
                    continue
                if d.get("role") == "assistant":
                    txt += d.get("content", "")
                if d.get("type") == "session.resume_hint" and d.get("session_id"):
                    sid_out = d.get("session_id")
                if isinstance(d.get("session_id"), str) and d.get("session_id"):
                    sid_out = d.get("session_id")
            if p.returncode == 0 and nonspace_len(txt) >= 200:
                return txt.strip(), sid_out, ""
            last_err = "rc=%s chars=%d err=%s" % (p.returncode, nonspace_len(txt), (p.stderr or "")[-160:])
        except subprocess.TimeoutExpired:
            last_err = "timeout %ds" % timeout_s
        except Exception as e:
            last_err = "exc %s" % str(e)[:160]
        time.sleep(3 + attempt * 4)
    return "", session_id, last_err


HTTP_ENDPOINT = "https://api.kimi.com/coding/v1/chat/completions"


def call_http(prompt, model="", max_tokens=32768, timeout_s=360, retries=3):
    api_key = os.environ.get("BIO_LLM_API_KEY") or os.environ.get("KIMI_API_KEY") or ""
    url = os.environ.get("BIO_LLM_BASE_URL") or HTTP_ENDPOINT
    m_name = model if model else "k3.2-flash"
    body = json.dumps({
        "model": m_name,
        "messages": [{"role": "user", "content": prompt}],
        "max_tokens": max_tokens,
        "temperature": 1,
        "stream": False,
    }).encode("utf-8")
    last_err = ""
    fatal_fails = 0
    for attempt in range(retries + 1):
        # 若有全局额度暂停窗口，所有线程在此等待直到恢复后再发请求
        with QUOTA_COND:
            while time.time() < QUOTA_WAKE[0]:
                QUOTA_COND.wait(timeout=max(1.0, min(30.0, QUOTA_WAKE[0] - time.time())))
        req = urllib.request.Request(url, data=body, headers={
            "Authorization": "Bearer " + api_key,
            "Content-Type": "application/json",
        })
        try:
            with urllib.request.urlopen(req, timeout=timeout_s) as r:
                data = json.loads(r.read().decode("utf-8"))
            choices = data.get("choices", [])
            txt = choices[0].get("message", {}).get("content", "") if choices else ""
            if txt and nonspace_len(txt) >= 200:
                return txt.strip(), "", ""
            last_err = "empty content finish_reason=%s" % str(choices[0].get("finish_reason") if choices else "")
            fatal_fails += 1
        except urllib.error.HTTPError as e:
            err_body = e.read().decode("utf-8", errors="replace")[:300]
            last_err = "HTTP %d %s" % (e.code, err_body)
            if e.code == 429:
                is_quota_window = ("5-hour" in err_body or "usage limit" in err_body.lower() or "quota" in err_body.lower())
                wait_s = 300.0 if is_quota_window else 60.0
                with QUOTA_COND:
                    if QUOTA_WAKE[0] < time.time():
                        QUOTA_WAKE[0] = time.time() + wait_s
                        log("遇到 HTTP 429 限额（%s），全局暂停 %.0f 秒后自动重试，不丢弃任何章节..." % ("5小时窗口" if is_quota_window else "速率窗口", wait_s))
                    QUOTA_COND.notify_all()
                # 429 不消耗 fatal_fails，回到循环顶部等待唤醒后重试同一章
                continue
            if e.code in (401, 403):
                break
            fatal_fails += 1
        except Exception as ex:
            last_err = "exc %s" % str(ex)[:160]
            fatal_fails += 1
        if fatal_fails > retries:
            break
        time.sleep(5 + fatal_fails * 6)
    # 极端情况下超过外层 attempt 仍因非 429 失败，若曾被 429 打断则继续循环保底（最多再试 40 轮配额等待）
    for _quota_loop in range(80):
        with QUOTA_COND:
            while time.time() < QUOTA_WAKE[0]:
                QUOTA_COND.wait(timeout=max(1.0, min(30.0, QUOTA_WAKE[0] - time.time())))
        req = urllib.request.Request(url, data=body, headers={
            "Authorization": "Bearer " + api_key,
            "Content-Type": "application/json",
        })
        try:
            with urllib.request.urlopen(req, timeout=timeout_s) as r:
                data = json.loads(r.read().decode("utf-8"))
            choices = data.get("choices", [])
            txt = choices[0].get("message", {}).get("content", "") if choices else ""
            if txt and nonspace_len(txt) >= 200:
                return txt.strip(), "", ""
        except urllib.error.HTTPError as e:
            err_body = e.read().decode("utf-8", errors="replace")[:200]
            if e.code == 429:
                with QUOTA_COND:
                    QUOTA_WAKE[0] = max(QUOTA_WAKE[0], time.time() + 300.0)
                    QUOTA_COND.notify_all()
                continue
            return "", "", "HTTP %d %s" % (e.code, err_body)
        except Exception as ex:
            last_err = str(ex)[:120]
        time.sleep(20)
    return "", "", last_err


def llm_call(prompt, cwd, session_id, model, args, timeout_s=300, retries=2):
    if getattr(args, "backend", "kimi") == "http":
        return call_http(prompt, model or "k3.2-flash", max_tokens=32768, timeout_s=timeout_s, retries=retries)
    return call_kimi(prompt, cwd, session_id, model, timeout_s, retries)


def book_paths(key):
    group, ident = key.split(":", 1)
    folder_name = "%s_%s" % (group, ident)
    adir = os.path.join(BOOKS_DIR, folder_name)
    return adir, os.path.join(adir, "meta.json"), os.path.join(adir, "outline.json"), os.path.join(adir, "biography.md")


def bible_brief(b):
    tps = []
    for tp in b.get("turning_points", []):
        tps.append("%s岁：%s" % (tp.get("age", "?"), tp.get("event", "")))
    imps = [IMPRINT_LABELS.get(k, k) for k in b.get("imprints", [])]
    sec = []
    for s in b.get("secrets", []):
        sec.append(str(s.get("text", s)))
    return (
        "姓名：%s（性别代词统一用「%s」）\n年龄：现年 %d 岁（按 2026 年为当下，出生约 %d 年）\n身份：%s，社交圈：%s\n"
        "出身地：%s\n成长背景：%s\n人生关键转折：%s\n人生印记：%s\n"
        "人生信念：「%s」\n心底恐惧：%s\n日常习惯：%s\n说话口吻：%s\n"
        "最操心/最想要的事：%s\n隐情与没说出口的秘密（写传记可深入其心理，但注意措辞层次）：%s"
    ) % (
        b.get("name"), b.get("pronoun"), b.get("age"), 2026 - int(b.get("age", 40)),
        b.get("role_title"), b.get("circle"), b.get("origin"), b.get("upbringing"),
        "；".join(tps), "、".join(imps), b.get("belief"), b.get("fear"),
        b.get("habits_text"), b.get("speech_style"), b.get("desire") or b.get("life_goal", ""),
        "；".join(sec) if sec else "无特殊暗面",
    )


def bible_json_for_outline(b):
    slim = {k: b.get(k) for k in [
        "name", "age", "pronoun", "role_title", "origin", "upbringing", "turning_points",
        "imprints", "base_traits", "belief", "fear", "habits_text", "speech_style",
        "life_goal", "desire", "secrets",
    ]}
    slim["imprint_meanings"] = [IMPRINT_LABELS.get(k, k) for k in b.get("imprints", [])]
    return json.dumps(slim, ensure_ascii=False, indent=1)


def extract_json_obj(text):
    if not text:
        return None
    t = text.strip()
    if t.startswith("```"):
        t = re.sub(r"^```[a-zA-Z]*\s*", "", t)
        t = re.sub(r"\s*```$", "", t)
    dec = json.JSONDecoder()
    for m in re.finditer(r"\{", t):
        try:
            obj, _ = dec.raw_decode(t[m.start():])
            if isinstance(obj, dict) and ("volumes" in obj or "chapters" in obj):
                return obj
        except Exception:
            continue
    return None


def normalize_outline(obj, b):
    chapters = []
    vols = obj.get("volumes", []) if isinstance(obj.get("volumes", []), list) else []
    if not vols and isinstance(obj.get("chapters", []), list):
        vols = [{"title": "正传", "chapters": obj["chapters"]}]
    for v in vols:
        if not isinstance(v, dict):
            continue
        vt = str(v.get("title", "正传"))
        for ch in v.get("chapters", []) if isinstance(v.get("chapters", []), list) else []:
            if not isinstance(ch, dict):
                continue
            title = str(ch.get("title", "")).strip()
            summary = str(ch.get("summary", "")).strip()
            if not title or not summary:
                continue
            title = re.sub(r"^第[一二三四五六七八九十百零0-9]+章[\s·：:—-]*", "", title)
            chars = int(ch.get("chars", b["chapter_target"]) or b["chapter_target"])
            chars = max(4200, min(6800, chars))
            chapters.append({"title": title, "summary": summary, "chars": chars, "volume": vt})
    if not chapters:
        return None
    # 重新顺序编号
    out = []
    for i, c in enumerate(chapters, 1):
        c["no"] = i
        out.append(c)
    return {"book_title": str(obj.get("book_title", b["name"] + "传")), "premise": str(obj.get("premise", "")), "chapters": out}


def ensure_outline(b, actor_dir, args):
    outline_path = os.path.join(actor_dir, "outline.json")
    if not args.replan:
        obj = read_json(outline_path)
        if isinstance(obj, dict) and isinstance(obj.get("chapters"), list) and len(obj["chapters"]) >= 3:
            return obj
    log("[%s] 调用大模型规划整本大纲（目标 %.1f 万字）..." % (b["key"], b["plan_chars"] / 10000.0))
    tpl = load_prompt("outline_prompt.md")
    n_hint = max(6, int(round(b["plan_chars"] / 8200.0)))
    rules_text = read_text(RULES_PATH)
    prompt = render_template(tpl, {
        "plan_chars": b["plan_chars"], "min_chars": b["min_chars"],
        "chapter_target": b["chapter_target"],
        "min_chapter_chars": int(b["chapter_target"] * 0.88),
        "max_chapter_chars": int(b["chapter_target"] * 1.22),
        "chapter_count_hint": n_hint,
        "rules_brief": rules_text[:2200],
        "bible_json": bible_json_for_outline(b),
    })
    cwd = os.path.join(RUNTIME_ROOT, b["key"].replace(":", "_") + "_outline", "cwd")
    for attempt in range(3):
        txt, _, err = llm_call(prompt if attempt == 0 else prompt + "\n\n注意：上次输出解析失败，这次请务必只输出一个合法 JSON 对象，不要代码围栏和解释文字。", cwd, "", args.model, args, 300, retries=0)
        parsed = extract_json_obj(txt)
        norm = normalize_outline(parsed, b) if parsed else None
        if norm and len(norm["chapters"]) >= 5:
            cur_sum = max(1, sum(int(c["chars"]) for c in norm["chapters"]))
            scale = max(1.0, float(b["plan_chars"]) / float(cur_sum))
            for cc in norm["chapters"]:
                cc["chars"] = max(4200, min(6800, int(int(cc["chars"]) * scale)))
            atomic_write(outline_path, json.dumps(norm, ensure_ascii=False, indent=2))
            log("[%s] 大纲就绪：《%s》共 %d 章，计划字数 %d" % (b["key"], norm["book_title"], len(norm["chapters"]), sum(int(c["chars"]) for c in norm["chapters"])))
            return norm
        log("[%s] 大纲第 %d 次尝试未通过校验，重试（%s）" % (b["key"], attempt + 1, err[:80]))
    raise RuntimeError("[%s] 大纲生成失败（3 次尝试）" % b["key"])


def make_recap(b, done_list, limit_chars=9000):
    lines = []
    for ch in done_list[-60:]:
        lines.append("第%d章《%s》：%s" % (ch["no"], ch["title"], ch["summary"][:140]))
    txt = "\n".join(lines)
    if len(txt) > limit_chars:
        txt = txt[-limit_chars:]
    return txt


def start_session(b, cwd, model, done_list, args=None):
    tpl = load_prompt("volume_reset_prompt.md")
    prompt = render_template(tpl, {
        "rules_text": read_text(RULES_PATH),
        "bible_brief": bible_brief(b) + ("\n人生理想：%s" % b.get("life_goal", "") if b.get("life_goal") else ""),
        "story_recap": make_recap(b, done_list) or "（这是本书的开端，尚未有前文章节。）",
    })
    if args is not None and getattr(args, "backend", "kimi") == "http":
        return ""
    txt, sid, err = call_kimi(prompt, cwd, "", model, 240, retries=2)
    if not sid:
        # 新会话拿不到 sid 时返回空，由单章无状态上下文包兜底
        return ""
    return sid


def parse_biography_md_chapters(md_text):
    """把带 # 第N章 标题的单一文档解析为 [(title, body), ...]（跳过 # 《书名》 与元信息行）。"""
    out = []
    cur_title = None
    cur_lines = []
    for ln in (md_text or "").splitlines():
        st = ln.strip()
        if st.startswith("# ") and not st.startswith("## "):
            if cur_title is not None:
                body = "\n".join(cur_lines).strip()
                if body:
                    out.append((cur_title, body))
            raw_t = st[2:].strip()
            cur_title = "" if raw_t.startswith("《") else raw_t
            cur_lines = []
            continue
        if st.startswith(">") and cur_title in ("", None):
            continue
        if cur_title is not None:
            cur_lines.append(ln)
    if cur_title is not None:
        body = "\n".join(cur_lines).strip()
        if body:
            out.append((cur_title, body))
    return out


def _strip_ch_prefix(t):
    return re.sub(r"^第[0-9一二三四五六七八九十百零]+章[\s·：:—-]*", "", str(t)).strip() or str(t)


def sync_done_from_disk(b, outline, actor_dir, meta_path):
    done = {}
    chs = outline["chapters"]
    meta_prev = read_json(meta_path, {})
    meta_chs = meta_prev.get("chapters", []) if isinstance(meta_prev.get("chapters", []), list) else []
    single_md = os.path.join(actor_dir, "biography.md")
    if os.path.isfile(single_md):
        parsed = parse_biography_md_chapters(read_text(single_md))
        for i, (ptitle, body) in enumerate(parsed):
            cnt = nonspace_len(body)
            if cnt < 1500:
                continue
            no = i + 1
            o_title = chs[i]["title"] if i < len(chs) else _strip_ch_prefix(ptitle)
            summ = meta_chs[i].get("summary", "") if i < len(meta_chs) and isinstance(meta_chs[i], dict) else (chs[i]["summary"] if i < len(chs) else ptitle)
            done[no] = {"no": no, "title": _strip_ch_prefix(o_title), "summary": summ, "file": "biography.md", "chars": cnt, "body": body.strip()}
        return done
    # 兼容迁移前散装 ch_XXX.md
    for c in chs:
        no = int(c["no"])
        fn = "ch_%03d.md" % no
        fp = os.path.join(actor_dir, fn)
        if os.path.isfile(fp):
            body = read_chapter_body(fp)
            cnt = nonspace_len(body)
            if cnt >= 1500:
                done[no] = {"no": no, "title": _strip_ch_prefix(c["title"]), "summary": c["summary"], "file": "biography.md", "chars": cnt, "body": body}
    return done


def read_chapter_body(fp):
    txt = read_text(fp, "").strip()
    lines = txt.splitlines()
    if lines and lines[0].lstrip().startswith("# "):
        return "\n".join(lines[1:]).strip()
    return txt


def _body_of_entry(actor_dir, entry):
    if entry.get("body") is not None:
        return str(entry["body"])
    fp = os.path.join(actor_dir, entry["file"])
    return read_chapter_body(fp) if os.path.isfile(fp) else ""


def compile_single_biography(b, meta, outline, done, actor_dir, bio_md_path):
    parts = ["# 《%s》\n\n" % outline.get("book_title", b.get("name", meta.get("name", "传记")) + "传")]
    clean_meta_chs = []
    for i, no in enumerate(sorted(done.keys())):
        ch = done[no]
        body = _body_of_entry(actor_dir, ch).strip()
        clean_title = _strip_ch_prefix(ch["title"])
        parts.append("# 第%d章 %s\n\n%s\n\n" % (i + 1, clean_title, body))
        clean_meta_chs.append({"no": i + 1, "title": clean_title, "summary": str(ch.get("summary", "")), "file": "biography.md", "chars": nonspace_len(body)})
    atomic_write(bio_md_path, "".join(parts).rstrip() + "\n")
    meta["chapters"] = clean_meta_chs
    meta["done_chapters"] = len(clean_meta_chs)
    meta["total_chars"] = sum(int(x["chars"]) for x in clean_meta_chs)


def persist_meta(b, actor_dir, meta_path, full_md_path, outline, done, session_id, session_chars, complete):
    ordered = [done[k] for k in sorted(done.keys())]
    total = sum(int(x["chars"]) for x in ordered)
    prev_meta = read_json(meta_path, {})
    meta = {
        "key": b["key"], "group": b["group"], "id": b.get("id"), "index": b.get("index"),
        "name": b["name"], "book_title": outline.get("book_title", b["name"] + "传"),
        "target_min_chars": b["min_chars"], "total_chars": total,
        "planned_chapters": len(outline["chapters"]), "done_chapters": len(ordered),
        "complete": bool(complete and total >= int(b["min_chars"])),
        "session_id": session_id, "session_chars": session_chars,
        "chapters": [], "updated_at": datetime.datetime.now().strftime("%Y-%m-%d %H:%M:%S"),
    }
    if isinstance(prev_meta, dict) and prev_meta.get("epilogue_chapters") is not None:
        meta["epilogue_chapters"] = prev_meta["epilogue_chapters"]
    compile_single_biography(b, meta, outline, done, actor_dir, full_md_path)
    meta["complete"] = bool(meta["total_chars"] >= int(b["min_chars"]) and len(meta["chapters"]) >= 3)
    atomic_write(meta_path, json.dumps(meta, ensure_ascii=False, indent=2))
    write_index_entry(b, meta)
    return meta


def write_index_entry(b, meta):
    with LOCK:
        idx = read_json(INDEX_PATH, {"version": 1, "books": {}})
        if not isinstance(idx, dict) or not isinstance(idx.get("books"), dict):
            idx = {"version": 1, "books": {}}
        key = b["key"]
        entry = idx["books"].get(key, {})
        entry.update({
            "key": key, "group": b["group"], "name": b["name"],
            "source": ("llm" if (entry.get("done_chapters", 0) > 0 or meta.get("done_chapters", 0) > 0) else "pending"),
            "total_chars": meta.get("total_chars", 0),
            "done_chapters": meta.get("done_chapters", 0),
            "planned_chapters": meta.get("planned_chapters", 0),
            "min_chars": int(b["min_chars"]),
            "complete": bool(meta.get("complete", False) and meta.get("total_chars", 0) >= int(b["min_chars"])),
            "updated_at": meta.get("updated_at", ""),
        })
        idx["books"][key] = entry
        atomic_write(INDEX_PATH, json.dumps(idx, ensure_ascii=False, indent=1))


def chapter_quality_ok(text):
    if nonspace_len(text) < 1500:
        return False
    bads = ["作为AI", "作为一个AI", "我无法完成", "作为语言模型", "Kimi 是一款"]
    head = text[:300]
    for bad in bads:
        if bad in head:
            return False
    return True


def write_one_chapter(b, c, done_list, prev_tail, cwd, state, args, chapter_target):
    min_ch = int(min(chapter_target * 0.85, chapter_target) if chapter_target >= 4800 else 3600)
    min_ch = max(min_ch, 3600)
    tpl = load_prompt("chapter_prompt.md")
    if getattr(args, "backend", "kimi") == "http":
        state["session_id"] = ""
        first_note_http = (
            "【写作规则】\n" + read_text(RULES_PATH)
            + "\n\n【人物圣经与固定事实】\n" + bible_brief(b)
            + "\n\n【前情提要（此前章节已写内容，禁止重复）】\n" + (make_recap(b, done_list) or "这是全书开篇第一章。")
            + "\n\n【上一章结尾原文片段（本章自然衔接，不复述）】\n" + (prev_tail[-1400:] if prev_tail else "（无，全书开篇）") + "\n"
        )
        prompt_http = render_template(tpl, {
            "first_in_session_note": first_note_http,
            "chapter_no": c["no"], "chapter_title": c["title"], "chapter_summary": c["summary"],
            "target_chars": chapter_target, "min_chapter_chars": min_ch,
        })
        txt_h, _, err_h = llm_call(prompt_http, cwd, "", args.model, args, 360, retries=3)
        if not txt_h or not chapter_quality_ok(txt_h):
            raise RuntimeError("HTTP 章节生成失败：" + err_h[:120])
        body_h = prose_clean(txt_h)
        cur_h = nonspace_len(body_h)
        for _ in range(2):
            if cur_h >= min_ch:
                break
            need_h = max(1200, min_ch - cur_h + 400)
            cp = ("以下是一部长篇传记当前章节已写正文的末尾部分。请紧接这段文字的最后一句话往下续写本章后续情节，"
                  "至少写 %d 字，不要重复前文，不要总结，不要写下一章，直接输出续写正文。\n\n【已写末尾】\n%s") % (need_h, body_h[-1800:])
            extra_h, _, _ = call_http(cp, args.model or "k3.2-flash", max_tokens=20000, timeout_s=300, retries=2)
            if extra_h:
                ec = prose_clean(extra_h)
                if nonspace_len(ec) > 100:
                    body_h = body_h.rstrip() + "\n\n" + ec
                    cur_h = nonspace_len(body_h)
        state["session_chars"] = 0
        return body_h, cur_h

    session_id = state.get("session_id", "")
    if not session_id or state.get("session_chars", 0) > args.session_char_limit:
        new_sid = start_session(b, cwd, args.model, done_list, args)
        if new_sid:
            state["session_id"] = new_sid
            state["session_chars"] = 0
            session_id = new_sid

    first_note = ""
    if session_id == "":
        first_note = (
            "你是长篇传记作家。请遵守以下写作规则创作这一章。\n\n【写作规则】\n" + read_text(RULES_PATH)
            + "\n\n【人物圣经与固定事实】\n" + bible_brief(b)
            + "\n\n【前情提要】\n" + (make_recap(b, done_list) or "这是第一章。")
            + "\n\n【上一章结尾片段（紧接其后或自然衔接，勿复述）】\n" + (prev_tail[-900:] if prev_tail else "（无，全书开篇）") + "\n"
        )
    elif state.get("just_reset"):
        first_note = "（以下是新会话中的第一章，前文提要已在上一条消息里交代清楚，请保持风格与设定连贯。）\n"
        state["just_reset"] = False

    prompt = render_template(tpl, {
        "first_in_session_note": first_note,
        "chapter_no": c["no"], "chapter_title": c["title"], "chapter_summary": c["summary"],
        "target_chars": chapter_target, "min_chapter_chars": min_ch,
    })

    sid_for_call = session_id
    txt, sid_out, err = call_kimi(prompt, cwd, sid_for_call, args.model, 360, retries=2)
    # 会话续写若异常失败，退回完整上下文无状态提示词再试一次
    if not txt:
        state["session_id"] = ""
        sid_for_call = ""
        prompt_full = render_template(tpl, {
            "first_in_session_note": first_note if first_note else (
                "【人物设定回顾】\n" + bible_brief(b) + "\n【前情摘要】\n" + make_recap(b, done_list)
                + "\n【上一章结尾】\n" + prev_tail[-900:] + "\n"
            ),
            "chapter_no": c["no"], "chapter_title": c["title"], "chapter_summary": c["summary"],
            "target_chars": chapter_target, "min_chapter_chars": min_ch,
        })
        txt, sid_out, err = call_kimi(prompt_full, cwd, "", args.model, 360, retries=1)
    if not txt or not chapter_quality_ok(txt):
        raise RuntimeError("章节生成质量检查未通过：%s" % err[:120])

    body = prose_clean(txt)
    used_sid = sid_out or state.get("session_id", "")
    cur_chars = nonspace_len(body)
    # 单章字数不足自动在同会话内续写补足（最多 2 次）
    for _ in range(2):
        if cur_chars >= min_ch:
            break
        need = max(1200, min_ch - cur_chars + 400)
        c_prompt = render_template(load_prompt("continue_prompt.md"), {
            "current_chars": cur_chars, "min_chapter_chars": min_ch, "need_chars": need,
        })
        extra, extra_sid, _ = call_kimi(c_prompt, cwd, used_sid, args.model, 300, retries=1)
        if extra:
            extra_clean = prose_clean(extra)
            if nonspace_len(extra_clean) > 100:
                body = body.rstrip() + "\n\n" + extra_clean
                cur_chars = nonspace_len(body)
        if extra_sid:
            used_sid = extra_sid

    state["session_id"] = used_sid
    state["session_chars"] = int(state.get("session_chars", 0)) + cur_chars
    return body, cur_chars


def process_actor(b, args):
    actor_dir, meta_path, _, full_md_path = book_paths(b["key"])
    os.makedirs(actor_dir, exist_ok=True)
    try:
        outline = ensure_outline(b, actor_dir, args)
    except Exception as e:
        log("!! %s 大纲失败：%s" % (b["key"], e))
        return False
    done = {} if args.force else sync_done_from_disk(b, outline, actor_dir, meta_path)
    if args.force:
        for fn in os.listdir(actor_dir):
            if fn.startswith("ch_") and fn.endswith(".md"):
                try:
                    os.remove(os.path.join(actor_dir, fn))
                except Exception:
                    pass
        done = {}
    state = {"session_id": "", "session_chars": 0, "just_reset": True}
    old_meta = read_json(meta_path, {})
    if isinstance(old_meta, dict):
        # 只有磁盘章节齐全时才延续会话，否则开启新会话
        if not args.force and int(old_meta.get("done_chapters", 0)) == len(done) and len(done) > 0:
            state["session_id"] = str(old_meta.get("session_id", ""))
            state["session_chars"] = int(old_meta.get("session_chars", 0))
            state["just_reset"] = state["session_id"] == ""

    cwd = os.path.join(RUNTIME_ROOT, b["key"].replace(":", "_"), "cwd")
    os.makedirs(cwd, exist_ok=True)

    meta = persist_meta(b, actor_dir, meta_path, full_md_path, outline, done,
                        state["session_id"], state["session_chars"], False)
    written_this_run = 0

    def run_chapter_list(ch_list):
        nonlocal written_this_run, meta
        for c in ch_list:
            no = int(c["no"])
            if no in done and nonspace_len(_body_of_entry(actor_dir, done[no])) >= HARD_MIN_CHAPTER:
                continue
            if args.max_chapters_per_actor > 0 and written_this_run >= args.max_chapters_per_actor:
                return
            if args.max_chapters_per_actor <= 0 and not args.force and int(meta.get("total_chars", 0)) >= int(float(b["min_chars"]) * 1.05):
                return
            with LOCK:
                if NEW_CHAPTER_COUNTER["stop"]:
                    return
            # 若跳过中间章，会话内连续叙述会跳戏 -> 开启新会话并带前情摘要
            max_done = max(done.keys()) if done else 0
            if no > max_done + 1:
                state["session_id"] = ""
            prev_tail = ""
            if done:
                last_no = max(done.keys())
                prev_tail = _body_of_entry(actor_dir, done[last_no])[-1200:]
            c_target = max(int(c.get("chars", b["chapter_target"])), 6800)
            try:
                body, cnt = write_one_chapter(b, c, [done[k] for k in sorted(done.keys())], prev_tail, cwd, state, args, c_target)
            except Exception as e:
                log("!! [%s] 第%d章生成失败（本轮跳过，重跑可续）：%s" % (b["key"], no, str(e)[:140]))
                continue
            done[no] = {"no": no, "title": _strip_ch_prefix(c["title"]), "summary": c["summary"], "file": "biography.md", "chars": nonspace_len(body), "body": body.strip()}
            written_this_run += 1
            with LOCK:
                NEW_CHAPTER_COUNTER["count"] += 1
                if args.max_new_chapters > 0 and NEW_CHAPTER_COUNTER["count"] >= args.max_new_chapters:
                    NEW_CHAPTER_COUNTER["stop"] = True
            meta = persist_meta(b, actor_dir, meta_path, full_md_path, outline, done,
                                state["session_id"], state["session_chars"], False)
            log("[%s] 第%d/%d章《%s》完成：本章 %d 字｜累计 %d / %d 字（%s）" % (
                b["key"], len(done), len(outline["chapters"]), c["title"], cnt,
                meta["total_chars"], b["min_chars"], "已达标" if meta["total_chars"] >= b["min_chars"] else "写作中"))

    run_chapter_list(outline["chapters"])
    for _retry_pass in range(2):
        if meta["total_chars"] >= int(float(b["min_chars"]) * 1.05) and not args.force and args.max_chapters_per_actor <= 0:
            break
        if NEW_CHAPTER_COUNTER["stop"] or (args.max_chapters_per_actor > 0 and written_this_run >= args.max_chapters_per_actor):
            break
        missing = [c for c in outline["chapters"] if int(c["no"]) not in done]
        if not missing:
            break
        log("[%s] 自动补写遗漏章节 %d 章（第 %d 轮重试）" % (b["key"], len(missing), _retry_pass + 1))
        state["session_id"] = ""
        run_chapter_list(missing)

    # 若计划大纲写完仍低于硬红线（且未被测试/预算上限截停），自动续写番外章直到达标
    deficit_rounds = 0
    while (meta["total_chars"] < int(b["min_chars"]) and not NEW_CHAPTER_COUNTER["stop"]
           and not (args.max_chapters_per_actor > 0 and written_this_run >= args.max_chapters_per_actor)
           and deficit_rounds < 6):
        deficit_rounds += 1
        deficit = int(b["min_chars"]) - int(meta["total_chars"])
        need_n = max(2, int(deficit / max(3000, int(b["chapter_target"] * 0.85))) + 2)
        ext_tpl = load_prompt("outline_prompt.md")
        ext_prompt = (
            "下面是人物「%s」已经完成的长篇传记各章标题与摘要（严禁重复这些情节），目前还差约 %d 字才达到目标篇幅。\n"
            "请再规划 **%d 章**全新的续写/番外/专题章节（例如书信日记卷、邻里口述卷、晚年或当下心事卷、未完成的遗憾与和解），"
            "每章 chars 设 5400～6200。只输出合法 JSON：{\"book_title\":\"续卷\",\"volumes\":[{\"title\":\"续卷\",\"chapters\":[...]}]}。\n\n【已完成章节】\n%s\n\n【人物圣经】\n%s"
        ) % (b["name"], deficit, need_n, make_recap(b, [done[k] for k in sorted(done.keys())], 12000), bible_json_for_outline(b)[:6000])
        ext_cwd = os.path.join(RUNTIME_ROOT, b["key"].replace(":", "_") + "_outline", "cwd")
        txt, _, _ = llm_call(ext_prompt, ext_cwd, "", args.model, args, 240, retries=1)
        norm = normalize_outline(extract_json_obj(txt) or {}, b)
        if not norm:
            break
        max_no = max(outline["chapters"], key=lambda x: int(x["no"]))["no"]
        extra_chs = []
        for j, ec in enumerate(norm["chapters"]):
            ec["no"] = int(max_no) + 1 + j
            outline["chapters"].append(ec)
            extra_chs.append(ec)
        atomic_write(os.path.join(actor_dir, "outline.json"), json.dumps(outline, ensure_ascii=False, indent=2))
        state["session_id"] = ""
        run_chapter_list(extra_chs)

    complete = meta["total_chars"] >= int(b["min_chars"])
    meta = persist_meta(b, actor_dir, meta_path, full_md_path, outline, done,
                        state["session_id"], state["session_chars"], complete)
    log("[%s] 本轮结束：已完成 %d 章，累计正文 %d 字（要求 %d），状态=%s" % (
        b["key"], len(done), meta["total_chars"], b["min_chars"], "完成达标" if complete else "部分完成/继续中"))
    return complete


BEH_KEYS = ["social_initiative", "wander_tendency", "work_ethic", "risk_tolerance", "frugality", "grudge_retention", "resilience"]
TR_KEYS = ["dignity", "rule_loyalty", "profit_focus", "warmth"]


def _excerpt_book_text(b, max_chars=9500):
    folder = "%s_%s" % (b["group"], b.get("id") if b["group"] == "named" else b.get("index"))
    adir = os.path.join(BOOKS_DIR, folder)
    single_md = os.path.join(adir, "biography.md")
    if os.path.isfile(single_md):
        parsed = parse_biography_md_chapters(read_text(single_md))
        if parsed:
            n = len(parsed)
            idxs = sorted(set([0, min(1, n - 1), n // 2, max(0, n - 2), n - 1]))
            return "\n\n".join("【%s】\n%s" % (t, body[:1700]) for i, (t, body) in enumerate(parsed) if i in idxs)[:max_chars]
    files = sorted(fn for fn in os.listdir(adir) if fn.startswith("ch_") and fn.endswith(".md")) if os.path.isdir(adir) else []
    if not files:
        return "（该角色正传章节尚在写作中，请主要依据人物圣经中的固定事实与说话口吻。）"
    idxs = sorted(set([0, 1, len(files) // 2, max(0, len(files) - 2), len(files) - 1]))
    parts = []
    for ix in idxs:
        if ix < 0 or ix >= len(files):
            continue
        txt = read_text(os.path.join(adir, files[ix]))
        parts.append("【%s】\n%s" % (files[ix], txt[:1700]))
    return "\n\n".join(parts)[:max_chars]


def _normalize_personality(obj, b):
    if not isinstance(obj, dict):
        return None
    t_in = obj.get("anchor_traits", {}) if isinstance(obj.get("anchor_traits", {}), dict) else {}
    b_in = obj.get("anchor_behavior", {}) if isinstance(obj.get("anchor_behavior", {}), dict) else {}
    tr = {k: round(max(0.05, min(0.98, float(t_in.get(k, b.get("base_traits", {}).get(k, 0.5))))), 2) for k in TR_KEYS}
    bh = {k: round(max(0.05, min(0.98, float(b_in.get(k, b.get("base_behavior", {}).get(k, 0.5))))), 2) for k in BEH_KEYS}
    raw_inv = obj.get("invariants", [])
    if isinstance(raw_inv, str):
        raw_inv = [raw_inv]
    elif isinstance(raw_inv, dict):
        raw_inv = list(raw_inv.values())
    invs = [str(x).strip() for x in (raw_inv if isinstance(raw_inv, list) else []) if str(x).strip()][:5]
    if len(invs) < 2:
        invs.append("保留其核心信念：" + str(b.get("belief", "把日子过好")))
    tiers_in = obj.get("tone_tiers", {}) if isinstance(obj.get("tone_tiers", {}), dict) else {}
    tiers = {}
    for tk in ["guarded", "softening", "familiar"]:
        arr = [str(x).strip() for x in (tiers_in.get(tk, []) if isinstance(tiers_in.get(tk, []), list) else []) if str(x).strip()][:4]
        if not arr:
            arr = [str(b.get("speech_style", "说话有分寸"))[:24] + "。"]
        tiers[tk] = arr
    knots = []
    for kt in (obj.get("core_knots", []) if isinstance(obj.get("core_knots", []), list) else []):
        if isinstance(kt, dict) and kt.get("label"):
            try:
                st = float(kt.get("strength", 0.6))
            except Exception:
                st = 0.6
            knots.append({"label": str(kt["label"]), "strength": round(max(0.05, min(1.0, st)), 2)})
        if len(knots) >= 3:
            break
    return {"key": b["key"], "anchor_traits": tr, "anchor_behavior": bh, "invariants": invs, "tone_tiers": tiers, "core_knots": knots}


def extract_personality_for(b, args, out_dir):
    out_fp = os.path.join(out_dir, b["key"].replace(":", "_") + ".json")
    if os.path.isfile(out_fp) and not args.force:
        return True
    base_t = json.dumps(b.get("base_traits", {}), ensure_ascii=False)
    base_b = json.dumps(b.get("base_behavior", {}), ensure_ascii=False)
    prompt = (
        "你是人物心理学分析师。请阅读下面这位人物的圣经设定与长篇传记节选，为他提炼一张「人格锚点与口吻画像卡」，"
        "用于游戏在他的人生故事之上计算极微小渐进的变化。注意：锚点数值只是他的底色参考，绝不是越完美越好，必须体现他的缺点与矛盾。\n\n"
        "【输出严格 JSON（不要代码围栏、不要任何说明文字）】\n"
        "{\n"
        '  "anchor_traits": {"dignity": 0~1自尊面子, "rule_loyalty": 0~1守规矩, "profit_focus": 0~1重利算计, "warmth": 0~1重情},\n'
        '  "anchor_behavior": {"social_initiative": 0~1社交主动性, "wander_tendency": 0~1爱走动, "work_ethic": 0~1工作责任感, "risk_tolerance": 0~1风险承受, "frugality": 0~1节俭, "grudge_retention": 0~1记仇持久度, "resilience": 0~1心理韧性},\n'
        '  "invariants": ["3~5条他无论如何都不会轻易打破的核心底线、执念或习惯（用具体中文句子写）"],\n'
        '  "tone_tiers": {"guarded": ["生疏防备时他说的2~3句原话式台词"], "softening": ["稍微松动时他说的2~3句原话式台词"], "familiar": ["很熟稔信任时他说的2~3句原话式台词"]},\n'
        '  "core_knots": [{"label": "心结名称", "strength": 0~1}]\n'
        "}\n\n"
        "【语气要求】三档台词必须非常贴合这个人的「说话口吻」描述与传记里的说话习惯，要口语、有分寸、有他的脾气（如嘴硬的人即使在熟悉档也不会突然说肉麻煽情的话）。\n\n"
        "【数值参考区间】base_traits=" + base_t + "，base_behavior=" + base_b + "（请结合传记片段微调，体现矛盾与层次）\n\n"
        "【人物圣经】\n" + bible_brief(b) + "\n\n【传记节选】\n" + _excerpt_book_text(b)
    )
    cwd = os.path.join(RUNTIME_ROOT, "personality_cards", b["key"].replace(":", "_"), "cwd")
    txt, _, err = llm_call(prompt, cwd, "", args.model or "k3.2-flash", args, 240, retries=2)
    norm = _normalize_personality(extract_json_obj(txt) or {}, b) if txt else None
    if norm is None:
        log("[画像卡] %s 生成失败：%s（可重跑续补）" % (b["key"], err[:90]))
        return False
    norm["key"] = b["key"]
    atomic_write(out_fp, json.dumps(norm, ensure_ascii=False, indent=2) + "\n")
    log("[画像卡] %s 已写入（%s）" % (b["key"], b.get("name")))
    return True


def book_main_stats(actor_dir, meta):
    """返回 (正传章节数, 正传非空白字数)；优先从单一文档 biography.md 解析。"""
    single_md = os.path.join(actor_dir, "biography.md")
    if os.path.isfile(single_md):
        parsed = parse_biography_md_chapters(read_text(single_md))
        cnt = sum(nonspace_len(b) for _, b in parsed)
        return len(parsed), cnt
    n = 0
    cs = 0
    for ch in (meta.get("chapters", []) if isinstance(meta, dict) else []):
        fp = os.path.join(actor_dir, str(ch.get("file", "")))
        if os.path.isfile(fp):
            n += 1
            cs += nonspace_len(read_chapter_body(fp))
    return n, cs


def status_all(bibles, only_keys=None, verify=False):
    total_complete = 0
    sum_chars = 0
    all_ok = True
    for b in bibles:
        key = b["key"]
        if only_keys and key not in only_keys:
            continue
        actor_dir, meta_path, _, _ = book_paths(key)
        meta = read_json(meta_path, {})
        done_count = 0
        chars = 0
        if isinstance(meta, dict):
            done_count, chars = book_main_stats(actor_dir, meta)
        complete = done_count >= 3 and chars >= int(b["min_chars"])
        if complete:
            total_complete += 1
        else:
            all_ok = False
        sum_chars += chars
        flag = "OK" if complete else "IN_PROGRESS"
        print("%-18s %-12s 姓名=%-6s 章节=%3d 正文=%7d / %6d 字 %s" % (key, flag, b["name"], done_count, chars, b["min_chars"], ""))
    print("SUMMARY books_complete=%d / %d total_written_chars=%d all_ok=%s" % (total_complete, len(bibles), sum_chars, all_ok))
    return all_ok


def rebuild_full_index(bibles):
    idx = {"version": 1, "books": {}}
    for b in bibles:
        key = b["key"]
        actor_dir, meta_path, _, _ = book_paths(key)
        meta = read_json(meta_path, {})
        done_count = 0
        chars = 0
        title = "%s传" % b["name"]
        if isinstance(meta, dict):
            title = str(meta.get("book_title", title))
            done_count, chars = book_main_stats(actor_dir, meta)
        complete = done_count >= 3 and chars >= int(b["min_chars"])
        idx["books"][key] = {
            "key": key, "group": b["group"], "name": b["name"], "title": title,
            "source": ("llm" if done_count > 0 else "pending"),
            "total_chars": chars, "done_chapters": done_count,
            "planned_chapters": int((meta or {}).get("planned_chapters", 0)),
            "min_chars": int(b["min_chars"]), "complete": complete,
            "updated_at": str((meta or {}).get("updated_at", "")),
        }
    atomic_write(INDEX_PATH, json.dumps(idx, ensure_ascii=False, indent=1))


def organize_books_to_single_doc(bibles, only_tokens=None):
    total_books = 0
    removed_ch_files = 0
    removed_extra_files = 0
    removed_root_md = 0
    for b in bibles:
        if only_tokens:
            if not (b["key"] in only_tokens or str(b.get("id")) in only_tokens or (b["group"] == "ambient" and str(b.get("index")) in only_tokens)):
                continue
        key = b["key"]
        actor_dir, meta_path, outline_path, single_md = book_paths(key)
        if not os.path.isdir(actor_dir):
            continue
        meta = read_json(meta_path, {})
        outline = read_json(outline_path, {"book_title": b.get("name", "传记") + "传", "chapters": []})
        book_title = str(meta.get("book_title") or outline.get("book_title") or (b.get("name", "传记") + "传"))

        # 1. 收集正传正文来源：优先旧 meta 里列出的 ch_XXX.md，否则若已有 biography.md 直接采用
        main_items = []
        if meta.get("chapters") and any(str(c.get("file", "")).startswith("ch_") for c in meta["chapters"]):
            for ch in meta["chapters"]:
                fp = os.path.join(actor_dir, str(ch.get("file", "")))
                if os.path.isfile(fp):
                    body = read_chapter_body(fp)
                    if body.strip():
                        main_items.append((_strip_ch_prefix(ch.get("title", "章")), str(ch.get("summary", "")), body.strip()))
        elif os.path.isfile(single_md):
            for t, body in parse_biography_md_chapters(read_text(single_md)):
                if body.strip():
                    main_items.append((_strip_ch_prefix(t), "", body.strip()))
        elif meta.get("chapters"):
            for ch in meta["chapters"]:
                fp = os.path.join(actor_dir, str(ch.get("file", "")))
                if os.path.isfile(fp):
                    body = read_chapter_body(fp)
                    if body.strip():
                        main_items.append((_strip_ch_prefix(ch.get("title", "章")), str(ch.get("summary", "")), body.strip()))

        # 收集附篇：旧 extra_*.md + 旧 epilogues 目录文件，去重合并
        extra_items = []
        seen_extra_bodies = set()
        # 先读旧 meta.epilogue_chapters 保留标题信息
        meta_ex_list = meta.get("epilogue_chapters", []) if isinstance(meta.get("epilogue_chapters", []), list) else []
        cand_files = []
        for e in meta_ex_list:
            if isinstance(e, dict) and e.get("file"):
                cand_files.append(str(e["file"]))
        for fn in sorted(os.listdir(actor_dir)):
            if fn.startswith("extra_") and fn.endswith(".md"):
                cand_files.append(fn)
        old_ep_dir = os.path.join(actor_dir, "epilogues")
        if os.path.isdir(old_ep_dir):
            for fn in sorted(os.listdir(old_ep_dir)):
                if fn.endswith(".md"):
                    cand_files.append("epilogues/" + fn)
        for rel in cand_files:
            fp = os.path.join(actor_dir, rel)
            if not os.path.isfile(fp):
                continue
            raw = read_text(fp).strip()
            ls = raw.splitlines()
            title = ""
            body = raw
            if ls and ls[0].lstrip().startswith("# "):
                title = ls[0][2:].strip()
                body = "\n".join(ls[1:]).strip()
            body = body.strip()
            if not body or nonspace_len(body) < 100:
                continue
            sig = body[:120]
            if sig in seen_extra_bodies:
                continue
            seen_extra_bodies.add(sig)
            if not title:
                title = "心路微记附篇"
            extra_items.append((title, body))

        if not main_items:
            print("[organize] 跳过无正文章节的目录 %s" % actor_dir)
            continue

        # 先写新单一文档 biography.md 与 epilogues/ 子目录文件，验证无误后再删旧文件
        new_main_lines = ["# 《%s》\n\n" % book_title]
        new_meta_chs = []
        for i, (t, summ, body) in enumerate(main_items, 1):
            new_main_lines.append("# 第%d章 %s\n\n%s\n\n" % (i, t, body))
            new_meta_chs.append({"no": i, "title": t, "summary": summ, "file": "biography.md", "chars": nonspace_len(body)})
        atomic_write(single_md, "".join(new_main_lines).rstrip() + "\n")

        ep_dir = os.path.join(actor_dir, "epilogues")
        new_meta_ex = []
        planned_ex_names = []
        if extra_items:
            os.makedirs(ep_dir, exist_ok=True)
            for i, (t, body) in enumerate(extra_items, 1):
                safe_title = re.sub(r"[\\/:*?\"<>|\s]+", "_", t)[:24]
                fn = "%03d_%s.md" % (i, safe_title)
                planned_ex_names.append(fn)
                atomic_write(os.path.join(ep_dir, fn), "# " + t + "\n\n" + body + "\n")
                new_meta_ex.append({"no": 900 + i, "title": t, "summary": body[:60], "file": "epilogues/" + fn, "chars": nonspace_len(body)})

        # 严格验证单一文档与附篇文件完整后才清理旧文件
        check_parsed = parse_biography_md_chapters(read_text(single_md))
        expected_cnt = sum(nonspace_len(x[2]) for x in main_items)
        got_cnt = sum(nonspace_len(x[1]) for x in check_parsed)
        assert len(check_parsed) == len(main_items) and got_cnt == expected_cnt, "single doc verify failed for " + key
        for i, (t, body) in enumerate(extra_items):
            fp = os.path.join(ep_dir, planned_ex_names[i])
            assert os.path.isfile(fp) and nonspace_len(read_text(fp)) == nonspace_len(body) + nonspace_len(extra_items[i][0]) + 20 or nonspace_len(read_text(fp)) > 100

        for fn in os.listdir(actor_dir):
            fp = os.path.join(actor_dir, fn)
            if fn.startswith("ch_") and fn.endswith(".md") and os.path.isfile(fp):
                os.remove(fp); removed_ch_files += 1
            elif fn.startswith("extra_") and fn.endswith(".md") and os.path.isfile(fp):
                os.remove(fp); removed_extra_files += 1
        if os.path.isdir(ep_dir):
            for fn in os.listdir(ep_dir):
                # 删除新清单之外的多余旧编号附篇（例如重新整理过顺序）
                rel = "epilogues/" + fn
                if fn not in planned_ex_names and os.path.isfile(os.path.join(ep_dir, fn)):
                    os.remove(os.path.join(ep_dir, fn))
        # 若旧目录下有旧 epilogues 里的旧文件名不在 planned 中，上面已清理；把空的临时旧文件清掉
        root_old_md = os.path.join(BOOKS_DIR, os.path.basename(actor_dir) + ".md")
        if os.path.isfile(root_old_md):
            os.remove(root_old_md); removed_root_md += 1

        min_c = int(b["min_chars"])
        total = sum(x["chars"] for x in new_meta_chs)
        out_meta = {
            "key": key, "group": b["group"], "id": b.get("id"), "index": b.get("index"),
            "name": b["name"], "book_title": book_title,
            "target_min_chars": min_c, "total_chars": total,
            "planned_chapters": len(outline.get("chapters", new_meta_chs)), "done_chapters": len(new_meta_chs),
            "complete": total >= min_c and len(new_meta_chs) >= 3,
            "session_id": str(meta.get("session_id", "")), "session_chars": int(meta.get("session_chars", 0) or 0),
            "chapters": new_meta_chs,
            "updated_at": datetime.datetime.now().strftime("%Y-%m-%d %H:%M:%S"),
        }
        if new_meta_ex:
            out_meta["epilogue_chapters"] = new_meta_ex
        atomic_write(meta_path, json.dumps(out_meta, ensure_ascii=False, indent=2))
        total_books += 1
    rebuild_full_index(bibles)
    print("ORGANIZE_RESULT books=%d removed_ch_files=%d removed_extra_files=%d removed_root_md=%d" % (total_books, removed_ch_files, removed_extra_files, removed_root_md))


def import_external_md(bibles, key, md_path):
    target = None
    for b in bibles:
        if b["key"] == key or str(b.get("id")) == key:
            target = b
            break
    if not target:
        raise SystemExit("找不到 key=%s 对应的人物" % key)
    raw = read_text(md_path)
    if not raw.strip():
        raise SystemExit("导入文件为空：%s" % md_path)
    # 按 # 或 ## 标题切分；若无标题则按约 5000 字段落组切分
    chunks = []
    cur_title = "正文开篇"
    cur_lines = []
    for ln in raw.splitlines():
        m = re.match(r"^#{1,3}\s+(.+)$", ln.strip())
        if m:
            if "\n".join(cur_lines).strip():
                chunks.append((cur_title, "\n".join(cur_lines).strip()))
            cur_title = m.group(1).strip()
            cur_lines = []
        else:
            cur_lines.append(ln)
    if "\n".join(cur_lines).strip():
        chunks.append((cur_title, "\n".join(cur_lines).strip()))
    actor_dir, meta_path, _, full_md_path = book_paths(target["key"])
    os.makedirs(actor_dir, exist_ok=True)
    outline = read_json(os.path.join(actor_dir, "outline.json"), None)
    if not outline:
        outline = {"book_title": target["name"] + "传", "chapters": []}
        for i, (t, _) in enumerate(chunks, 1):
            outline["chapters"].append({"no": i, "title": t, "summary": t, "chars": nonspace_len(chunks[i - 1][1]), "volume": "正传"})
        atomic_write(os.path.join(actor_dir, "outline.json"), json.dumps(outline, ensure_ascii=False, indent=2))
    done = {}
    for i, (t, body) in enumerate(chunks, 1):
        done[i] = {"no": i, "title": t, "summary": t, "file": "biography.md", "chars": nonspace_len(body), "body": body}
    meta = persist_meta(target, actor_dir, meta_path, full_md_path, outline, done, "", 0, True)
    rebuild_full_index(bibles)
    print("IMPORT_OK key=%s chapters=%d total_chars=%d complete=%s" % (target["key"], len(done), meta["total_chars"], meta["complete"]))


def main():
    ap = argparse.ArgumentParser(description="LLM 人物传记离线写作工具")
    ap.add_argument("--group", choices=["all", "named", "ambient"], default="all")
    ap.add_argument("--session-char-limit", type=int, default=45000, help="单个 kimi 会话累计正文超过该字数就换新会话并带前情摘要")
    ap.add_argument("--interleave", action="store_true", help="具名与街头市民交错排队，让两类传记都能较早完稿")
    ap.add_argument("--only", default="", help="逗号分隔的 id 或 key，如 eg_li,0,ambient:3")
    ap.add_argument("--workers", type=int, default=4, help="同时并行写作的人物数（每个人物内部按章串行以保证连贯）")
    ap.add_argument("--model", default="", help="可选：模型名或 kimi 别名（http 默认 k3.2-flash，CLI 默认 kimi 默认模型）")
    ap.add_argument("--backend", choices=["auto", "http", "kimi"], default="auto", help="auto 在检测到 KIMI_API_KEY 时优先走 HTTP 直连，否则走 kimi CLI")
    ap.add_argument("--max-chapters-per-actor", type=int, default=0, help="每个角色本轮最多新写多少章（0=不限，试跑用）")
    ap.add_argument("--max-new-chapters", type=int, default=0, help="本轮全局最多新写多少章（0=不限）")
    ap.add_argument("--replan", action="store_true", help="重新调用大模型生成大纲")
    ap.add_argument("--force", action="store_true", help="忽略已有章节重写（慎用，会覆盖）")
    ap.add_argument("--status", action="store_true", help="只打印进度不写作")
    ap.add_argument("--verify", action="store_true", help="严格验收 200000/50000 字红线，未达标返回非零退出码")
    ap.add_argument("--rebuild-index", action="store_true", help="扫描磁盘重建 biographies/index.json")
    ap.add_argument("--organize", action="store_true", help="把每人的传记整理成单一 biography.md，附篇单独移入 epilogues/ 目录并清理散装章节文件")
    ap.add_argument("--import-md", default="", help="导入外部大模型写好的完整 Markdown 文件")
    ap.add_argument("--import-key", default="", help="配合 --import-md 的人物 key（如 eg_li 或 0）")
    ap.add_argument("--extract-personality", action="store_true", help="从传记文件离线提取人格锚点画像卡到 biographies/personality/")
    args = ap.parse_args()

    if args.backend == "auto":
        args.backend = "http" if (os.environ.get("KIMI_API_KEY") or os.environ.get("BIO_LLM_API_KEY")) else "kimi"
    os.chdir(ROOT)
    os.makedirs(BOOKS_DIR, exist_ok=True)
    os.makedirs(EMPTY_SKILLS_DIR, exist_ok=True)

    bibles_data = read_json(BIBLES_PATH, {})
    bibles = bibles_data.get("characters", []) if isinstance(bibles_data, dict) else []
    if not bibles:
        raise SystemExit("未找到人物圣经：%s" % BIBLES_PATH)

    if args.import_md:
        import_external_md(bibles, args.import_key, args.import_md)
        return
    if args.extract_personality:
        out_dir = os.path.join(ROOT, "biographies", "personality")
        os.makedirs(out_dir, exist_ok=True)
        sel_b = []
        only_tokens = set(t.strip() for t in args.only.split(",") if t.strip()) if args.only else set()
        for b in bibles:
            if args.group != "all" and b["group"] != args.group:
                continue
            if only_tokens and not (b["key"] in only_tokens or str(b.get("id")) in only_tokens or (b["group"] == "ambient" and str(b.get("index")) in only_tokens)):
                continue
            sel_b.append(b)
        log("开始离线提取人格画像卡：%d 人，并行 %d，后端 %s" % (len(sel_b), max(1, args.workers), args.backend))
        ok_n = 0
        with concurrent.futures.ThreadPoolExecutor(max_workers=max(1, args.workers)) as ex:
            for ok in ex.map(lambda bb: extract_personality_for(bb, args, out_dir), sel_b):
                if ok:
                    ok_n += 1
        print("PERSONALITY_EXTRACT_RESULT ok=%d total=%d" % (ok_n, len(sel_b)))
        return

    if args.rebuild_index or not os.path.isfile(INDEX_PATH):
        rebuild_full_index(bibles)
        if args.rebuild_index and not (args.status or args.verify):
            print("INDEX_REBUILT %s" % INDEX_PATH)
            return

    only_keys = set()
    if args.only:
        for tok in args.only.split(","):
            tok = tok.strip()
            if not tok:
                continue
            for b in bibles:
                if tok == b["key"] or tok == str(b.get("id")) or (b["group"] == "ambient" and tok == str(b.get("index"))):
                    only_keys.add(b["key"])

    if args.organize:
        organize_books_to_single_doc(bibles, only_keys or None)
        return
    if args.status:
        status_all(bibles, only_keys or None, False)
        return
    if args.verify:
        ok = status_all(bibles, only_keys or None, True)
        sys.exit(0 if ok else 1)

    selected = [b for b in bibles if (args.group == "all" or b["group"] == args.group) and (not only_keys or b["key"] in only_keys)]
    if args.interleave and args.group == "all" and not only_keys:
        nl = [b for b in selected if b["group"] == "named"]
        al = [b for b in selected if b["group"] == "ambient"]
        mixed = []
        ni = ai = 0
        while ni < len(nl) or ai < len(al):
            if ni < len(nl):
                mixed.append(nl[ni])
                ni += 1
            target_ai = (ni * len(al)) // max(1, len(nl))
            while ai < len(al) and ai < target_ai:
                mixed.append(al[ai])
                ai += 1
        while ai < len(al):
            mixed.append(al[ai])
            ai += 1
        selected = mixed

    log("开始离线传记写作：本轮 %d 人，后端=%s，并行 workers=%d，模型=%s（Ctrl+C 可中断，重跑自动断点续写）" % (
        len(selected), args.backend, max(1, args.workers), args.model or ("k3.2-flash" if args.backend == "http" else "kimi默认模型")))

    def worker(b):
        try:
            process_actor(b, args)
        except Exception as e:
            log("!! [%s] 角色处理异常：%s" % (b["key"], str(e)[:200]))

    with concurrent.futures.ThreadPoolExecutor(max_workers=max(1, args.workers)) as ex:
        futs = [ex.submit(worker, b) for b in selected]
        try:
            for f in futs:
                f.result()
        except KeyboardInterrupt:
            NEW_CHAPTER_COUNTER["stop"] = True
            log("收到中断信号，正在完成在途章节并保存进度...")
            raise

    rebuild_full_index(bibles)
    log("本轮结束，最终进度：")
    status_all(bibles, only_keys or None, False)


if __name__ == "__main__":
    main()
