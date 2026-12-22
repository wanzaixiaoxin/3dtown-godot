#!/usr/bin/env python3
"""Reproduce the web version's Canvas texture algorithms as PNG files.

Sources:
  - scenery.js: makeLeafTexture / makeBlossomTexture / makeGrassCardTexture /
    makeFlowerCardTexture / makeWillowTexture
  - materials.js: grassTexture / stoneTexture / woodTexture

Only Python's standard library is used. Randomness is seeded so the exported
assets are reproducible; the web version uses Math.random() for the same shapes.
"""
from pathlib import Path
import colorsys
import math
import random
import struct
import zlib

OUT = Path(__file__).resolve().parents[1] / "assets" / "textures"
OUT.mkdir(parents=True, exist_ok=True)


def write_png(path, width, height, pixels):
    def chunk(kind, data):
        return (struct.pack(">I", len(data)) + kind + data +
                struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF))
    raw = b"".join(b"\x00" + bytes(pixels[y * width * 4:(y + 1) * width * 4])
                   for y in range(height))
    data = b"\x89PNG\r\n\x1a\n"
    data += chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0))
    data += chunk(b"IDAT", zlib.compress(raw, 9))
    data += chunk(b"IEND", b"")
    path.write_bytes(data)


class Canvas:
    def __init__(self, size, scale=2, seed=1):
        self.size = size
        self.scale = scale
        self.w = size * scale
        self.h = size * scale
        self.px = bytearray(self.w * self.h * 4)
        self.rng = random.Random(seed)

    def blend(self, x, y, color, alpha=1.0):
        if not (0 <= x < self.w and 0 <= y < self.h):
            return
        i = (y * self.w + x) * 4
        a = max(0.0, min(1.0, alpha))
        if a <= 0:
            return
        da = self.px[i + 3] / 255.0
        oa = a + da * (1.0 - a)
        if oa <= 0:
            return
        for c in range(3):
            src = color[c] / 255.0
            dst = self.px[i + c] / 255.0
            self.px[i + c] = max(0, min(255, int(255.0 * (src * a + dst * da * (1.0 - a)) / oa)))
        self.px[i + 3] = int(255.0 * oa)

    def fill(self, color):
        for y in range(self.h):
            for x in range(self.w):
                self.blend(x, y, color, 1.0)

    def ellipse(self, cx, cy, rx, ry, rotation, color, alpha=1.0, gradient=None):
        ca, sa = math.cos(rotation), math.sin(rotation)
        bound = int((abs(rx) + abs(ry)) * self.scale + 2)
        ccx, ccy = cx * self.scale, cy * self.scale
        rrx, rry = rx * self.scale, ry * self.scale
        x0, x1 = max(0, int(ccx - bound)), min(self.w - 1, int(ccx + bound))
        y0, y1 = max(0, int(ccy - bound)), min(self.h - 1, int(ccy + bound))
        for y in range(y0, y1 + 1):
            for x in range(x0, x1 + 1):
                dx, dy = (x + 0.5 - ccx), (y + 0.5 - ccy)
                lx = dx * ca + dy * sa
                ly = -dx * sa + dy * ca
                d = (lx * lx) / (rrx * rrx) + (ly * ly) / (rry * rry)
                if d <= 1.0:
                    c = gradient(lx / max(rrx, 1e-6)) if gradient else color
                    self.blend(x, y, c, alpha)

    def line(self, x0, y0, x1, y1, color, width=1.0, alpha=1.0):
        x0, y0, x1, y1 = x0 * self.scale, y0 * self.scale, x1 * self.scale, y1 * self.scale
        dx, dy = x1 - x0, y1 - y0
        length = math.hypot(dx, dy)
        steps = max(1, int(length / max(0.5, self.scale * 0.5)))
        r = max(0.5, width * self.scale * 0.5)
        for i in range(steps + 1):
            t = i / steps
            self.ellipse(x0 + dx * t, y0 + dy * t, r, r, 0, color, alpha)

    def quadratic(self, x0, y0, cx, cy, x1, y1, color, width=1.0, alpha=1.0):
        last = (x0, y0)
        for i in range(1, 25):
            t = i / 24.0
            u = 1.0 - t
            p = (u * u * x0 + 2 * u * t * cx + t * t * x1,
                 u * u * y0 + 2 * u * t * cy + t * t * y1)
            self.line(last[0], last[1], p[0], p[1], color, width, alpha)
            last = p

    def save(self, name):
        # Downsample supersampled canvas for smooth alpha edges.
        if self.scale == 1:
            write_png(OUT / name, self.w, self.h, self.px)
            return
        out = bytearray(self.size * self.size * 4)
        s = self.scale
        for y in range(self.size):
            for x in range(self.size):
                sr = sg = sb = sa = 0
                for yy in range(s):
                    for xx in range(s):
                        i = (((y * s + yy) * self.w) + (x * s + xx)) * 4
                        a = self.px[i + 3]
                        sr += self.px[i] * a
                        sg += self.px[i + 1] * a
                        sb += self.px[i + 2] * a
                        sa += a
                if sa:
                    o = (y * self.size + x) * 4
                    out[o], out[o + 1], out[o + 2] = sr // sa, sg // sa, sb // sa
                    out[o + 3] = sa // (s * s)
        write_png(OUT / name, self.size, self.size, out)


def hsl_deg(h, s, l):
    return tuple(int(v * 255) for v in colorsys.hls_to_rgb((h % 360) / 360.0, l / 100.0, s / 100.0))


def mix(a, b, t):
    return tuple(int(a[i] * (1.0 - t) + b[i] * t) for i in range(3))


def leaf_texture(name, hue, sat, light, count, seed):
    c = Canvas(512, scale=2, seed=seed)
    S = 512
    for _ in range(count):
        a = c.rng.random() * math.pi * 2
        r = (c.rng.random() ** 0.55) * S * 0.46
        x = S / 2 + math.cos(a) * r
        y = S / 2 + math.sin(a) * r * 0.94
        w = 5 + c.rng.random() * 11
        h = 2.6 + c.rng.random() * 6
        rot = a + c.rng.random() * 1.4
        l = light + (c.rng.random() - 0.5) * 24
        s = sat + (c.rng.random() - 0.5) * 16
        c0 = hsl_deg(hue - 4, s, l - 9)
        c1 = hsl_deg(hue + 10, s, l + 9)
        c.ellipse(x, y, w, h, rot, c0, 0.96,
                  gradient=lambda t, c0=c0, c1=c1: mix(c0, c1, (t + 1.0) * 0.5))
        vein = hsl_deg(hue, s, l - 18)
        ux, uy = math.cos(rot), math.sin(rot)
        c.line(x - ux * w * 0.9, y - uy * w * 0.9,
               x + ux * w * 0.9, y + uy * w * 0.9, vein, 0.7, 0.45)
    c.save(name)


def blossom_texture(name, seed):
    c = Canvas(512, scale=2, seed=seed)
    S = 512
    for _ in range(190):
        a = c.rng.random() * math.pi * 2
        r = (c.rng.random() ** 0.55) * S * 0.44
        x = S / 2 + math.cos(a) * r
        y = S / 2 + math.sin(a) * r
        rad = 4 + c.rng.random() * 6
        hue = 335 + c.rng.random() * 16
        for p in range(5):
            pa = (p / 5) * math.pi * 2 + c.rng.random() * 0.3
            col = hsl_deg(hue, 55 + c.rng.random() * 20, 80 + c.rng.random() * 10)
            c.ellipse(x + math.cos(pa) * rad * 0.7,
                      y + math.sin(pa) * rad * 0.7,
                      rad * 0.62, rad * 0.42, pa, col, 0.95)
        c.ellipse(x, y, rad * 0.25, rad * 0.25, 0, (255, 235, 170), 0.95)
    for _ in range(40):
        a = c.rng.random() * math.pi * 2
        r = c.rng.random() * S * 0.44
        c.ellipse(S / 2 + math.cos(a) * r, S / 2 + math.sin(a) * r,
                  8, 3.5, a, hsl_deg(100, 40, 35), 0.85)
    c.save(name)


def grass_card_texture(name, seed):
    c = Canvas(256, scale=2, seed=seed)
    S = 256
    for _ in range(110):
        x = S * 0.5 + (c.rng.random() - 0.5) * S * 0.9
        h = S * (0.4 + c.rng.random() * 0.55)
        w = 0.8 + c.rng.random() * 2.4
        bend = (c.rng.random() - 0.5) * S * 0.22
        col = hsl_deg(92 + c.rng.random() * 34, 45 + c.rng.random() * 20,
                      24 + c.rng.random() * 24)
        c.quadratic(x, S, x + bend * 0.35, S - h * 0.55,
                    x + bend, S - h, col, w, 0.95)
    c.save(name)


def flower_card_texture(name, seed):
    c = Canvas(256, scale=2, seed=seed)
    S = 256
    palette = [(335, 70, 72), (0, 0, 96), (45, 90, 62), (350, 65, 72), (280, 40, 80)]
    for _ in range(12):
        bx = S * (0.2 + c.rng.random() * 0.6)
        bh = S * (0.45 + c.rng.random() * 0.45)
        stem = hsl_deg(105, 45, 32)
        c.quadratic(bx, S, bx + (c.rng.random() - 0.5) * 14,
                    S - bh * 0.6, bx, S - bh, stem, 1.6, 0.95)
        hue, sat, light = palette[c.rng.randrange(len(palette))]
        col = hsl_deg(hue, sat, light)
        for p in range(5):
            pa = (p / 5) * math.pi * 2
            c.ellipse(bx + math.cos(pa) * 5, S - bh + math.sin(pa) * 5,
                      4.5, 2.8, pa, col, 0.96)
        c.ellipse(bx, S - bh, 2, 2, 0, hsl_deg(48, 90, 70), 0.95)
    c.save(name)


def willow_texture(name, seed):
    c = Canvas(512, scale=2, seed=seed)
    S = 512
    for _ in range(22):
        x = c.rng.random() * S
        length = S * (0.55 + c.rng.random() * 0.42)
        sway = (c.rng.random() - 0.5) * 26
        stem = hsl_deg(95, 35, 38)
        c.quadratic(x, 0, x + sway, length * 0.55,
                    x + sway * 0.6, length, stem, 1.4, 0.75)
        for k in range(26):
            t = k / 26.0
            lx = x + sway * (t * t) * 0.9
            ly = length * t
            rot = (c.rng.random() - 0.5) * 1.2
            col = hsl_deg(92 + c.rng.random() * 26,
                          38 + c.rng.random() * 18,
                          34 + c.rng.random() * 16)
            c.ellipse(lx, ly, 5.5, 1.8, rot, col, 0.95)
    c.save(name)


def ground_grass_texture(name, seed):
    c = Canvas(512, scale=1, seed=seed)
    S = 512
    c.fill((95, 138, 68))
    for _ in range(9000):
        x, y = c.rng.random() * S, c.rng.random() * S
        g = 90 + c.rng.random() * 90
        r = 40 + c.rng.random() * 40
        b = 30 + c.rng.random() * 40
        c.line(x, y, x + (c.rng.random() - 0.5) * 5,
               y - 3 - c.rng.random() * 5, (int(r), int(g), int(b)), 1.0, 1.0)
    for _ in range(60):
        x, y = c.rng.random() * S, c.rng.random() * S
        radius = 20 + c.rng.random() * 50
        col = (int(60 + c.rng.random() * 40),
               int(110 + c.rng.random() * 40), 50)
        c.ellipse(x, y, radius, radius, 0, col, 0.12)
    c.save(name)


def stone_texture(name, seed):
    c = Canvas(512, scale=1, seed=seed)
    S, row_h = 512, 64
    c.fill((140, 133, 121))
    for ry in range(0, S, row_h):
        offset = ((ry // row_h) % 2) * 64
        for rx in range(-64 + offset, S, 128):
            v = 120 + c.rng.random() * 40
            col = (int(v), int(v - 6), int(v - 14))
            c.blend_rect(rx + 3, ry + 3, 122, row_h - 6, col)
            for _ in range(40):
                sx = rx + 3 + c.rng.random() * 120
                sy = ry + 3 + c.rng.random() * (row_h - 6)
                c.blend_rect(int(sx), int(sy), 2, 2, (60, 58, 52),
                             0.05 + c.rng.random() * 0.12)
    for ry in range(0, S + 1, row_h):
        c.line(0, ry, S, ry, (50, 48, 42), 3.0, 0.5)
    c.save(name)


def wood_texture(name, base, seed):
    c = Canvas(256, scale=1, seed=seed)
    S = 256
    c.fill(base)
    r, g, b = base
    for i in range(60):
        y = c.rng.random() * S
        col = (int(r * 0.6), int(g * 0.6), int(b * 0.6))
        alpha = 0.06 + c.rng.random() * 0.15
        width = 0.5 + c.rng.random() * 1.5
        last = (0.0, y)
        for x in range(0, S + 1, 16):
            p = (x, y + math.sin(x * 0.05 + i) * 2)
            c.line(last[0], last[1], p[0], p[1], col, width, alpha)
            last = p
    c.save(name)


def _blend_rect(self, x, y, w, h, color, alpha=1.0):
    x, y = int(x), int(y)
    for yy in range(max(0, y), min(self.h, y + int(h))):
        for xx in range(max(0, x), min(self.w, x + int(w))):
            self.blend(xx, yy, color, alpha)


Canvas.blend_rect = _blend_rect


def main():
    leaf_texture("leaf_green.png", 108, 46, 36, 340, 1080340)
    leaf_texture("leaf_dark.png", 132, 40, 27, 300, 1320300)
    leaf_texture("leaf_autumn.png", 38, 55, 42, 340, 380340)
    blossom_texture("blossom.png", 5120190)
    grass_card_texture("grass_card.png", 2560110)
    flower_card_texture("flower_card.png", 2560012)
    willow_texture("willow.png", 5120022)
    ground_grass_texture("ground_grass.png", 5129000)
    stone_texture("stone_paving_procedural.png", 5120064)
    wood_texture("trunk_wood.png", (66, 40, 26), 2560060)
    print("Generated web Canvas textures in", OUT)


if __name__ == "__main__":
    main()
