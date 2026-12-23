shader_type sky;

uniform vec3 zenith_color : source_color = vec3(0.2, 0.45, 0.8);

uniform vec3 horizon_color : source_color = vec3(0.6, 0.75, 0.9);

uniform vec3 ground_color : source_color = vec3(0.5, 0.55, 0.6);

uniform vec3 cloud_light : source_color = vec3(1.0, 1.0, 1.0);

uniform vec3 cloud_dark : source_color = vec3(0.7, 0.75, 0.82);

uniform vec3 glow_color : source_color = vec3(1.0, 0.7, 0.45);

uniform float cloud_amount = 0.55;

uniform float glow_amount = 0.2;

uniform float star_amount = 0.0;

uniform vec3 sun_dir = vec3(0.4, 0.3, -0.8);

uniform vec2 cloud_offset = vec2(0.0);

uniform sampler2D day_panorama : source_color, filter_linear_mipmap, repeat_enable;

uniform float photo_amount = 0.0;

uniform vec3 photo_tint : source_color = vec3(1.0);

float hash21(vec2 p) {

  vec3 q = fract(vec3(p.xyx) * 0.1031);

  q += dot(q, q.yzx + 33.33);

  return fract((q.x + q.y) * q.z);

}

float noise21(vec2 p) {

  vec2 i = floor(p); vec2 f = fract(p);

  f = f * f * (3.0 - 2.0 * f);

  return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),

             mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x), f.y);

}

float fbm(vec2 p) {

  float v = 0.0; float a = 0.52;

  mat2 turn = mat2(vec2(0.80, -0.60), vec2(0.60, 0.80));

  for (int i = 0; i < 5; i++) {

    v += a * noise21(p);

    p = turn * p * 2.03 + vec2(1.7, 9.2);

    a *= 0.49;

  }

  return v;

}

void sky() {

  vec3 dir = normalize(EYEDIR);

  float h = dir.y;

  vec3 col = mix(horizon_color, zenith_color, smoothstep(0.0, 0.72, h));

  if (h < 0.0) col = mix(ground_color, horizon_color, smoothstep(-0.28, 0.0, h));

  // 地平线霞光：朝太阳方向聚拢，正午极弱

  vec2 sd = normalize(dir.xz + vec2(0.0001));

  vec2 ss = normalize(sun_dir.xz + vec2(0.0001));

  float sa = max(dot(sd, ss), 0.0);

  float band = pow(max(1.0 - abs(h) * 2.2, 0.0), 3.0);

  col += glow_color * glow_amount * band * (0.35 + 0.65 * sa);

  // 白天使用真实 4K 全景云图，只让水平方位极慢漂移。

  if (h > 0.0 && photo_amount > 0.001) {

    vec2 puv = vec2(fract(SKY_COORDS.x + cloud_offset.x * 0.015), SKY_COORDS.y);

    vec3 photo = texture(day_panorama, puv).rgb * photo_tint;

    photo += glow_color * glow_amount * band * (0.20 + 0.40 * sa);

    col = mix(col, photo, photo_amount * smoothstep(0.0, 0.06, h));

  }

  // 夜间与雨天保留程序化云层；位置由 GDScript 低频更新而非 TIME。

  if (h > 0.0 && cloud_amount > 0.001 && photo_amount < 0.001) {

    vec2 cuv = dir.xz / max(h + 0.18, 0.08);

    vec2 p = cuv * 1.45 + cloud_offset;

    float wx = noise21(p * 0.62 + vec2(4.2, 1.3));

    float wy = noise21(p * 0.62 + vec2(8.7, 5.9));

    vec2 q = p + vec2(wx, wy) * 1.15;

    float macro = fbm(q * 0.82);

    float body = fbm(q * 2.25 + macro * 0.9);

    float detail = noise21(q * 7.5);

    float n = body * 0.72 + macro * 0.20 + detail * 0.08;

    float airy = 1.0 - smoothstep(0.78, 0.96, cloud_amount);

    float edge = 0.78 - cloud_amount * 0.40 + airy * 0.025;

    float density = n + (detail - 0.5) * 0.065;

    float core = smoothstep(edge + 0.005, edge + 0.055, density);

    float feather = smoothstep(edge - 0.075, edge + 0.005, density) * 0.38;

    float cover = max(core, feather) * smoothstep(0.015, 0.12, h);

    float nx = fbm(q * 2.25 + macro * 0.9 + vec2(0.045, 0.0));

    float ny = fbm(q * 2.25 + macro * 0.9 + vec2(0.0, 0.045));

    float lit = clamp(0.56 + (body - nx) * 9.0 + (body - ny) * 5.0 + (detail - 0.5) * 0.35, 0.0, 1.0);

    vec3 base = mix(cloud_dark, cloud_light, airy * 0.22);

    vec3 cc = mix(base, cloud_light, lit);

    cc *= 0.84 + 0.16 * smoothstep(0.30, 0.70, body);

    float rim = pow(1.0 - cover, 2.0) * cover * 0.14;

    cc += cloud_light * rim;

    float alpha = cover * min(cloud_amount * 1.35, 1.0) * mix(1.0, 0.68, airy);

    col = mix(col, cc, alpha);

    float fiber_noise = noise21(vec2(q.x * 2.2, q.y * 11.5) + macro * 1.4);

    float fiber = smoothstep(0.55, 0.78, fiber_noise) * 0.16 * airy;

    fiber *= (1.0 - cover * 0.65) * smoothstep(0.30, 0.68, macro);

    col = mix(col, cloud_light, fiber * smoothstep(0.03, 0.18, h));

  }

  // 星点：夜空细星（另有 Stars MultiMesh 亮星）

  if (star_amount > 0.001 && h > 0.02) {

    float yaw = atan(dir.z, dir.x);

    vec2 suv = vec2(yaw * 42.0, asin(clamp(h, -1.0, 1.0)) * 68.0);

    vec2 gid = floor(suv);

    vec2 gf = fract(suv) - 0.5;

    float dot_shape = smoothstep(0.20, 0.01, length(gf));

    float st = step(0.992, hash21(gid)) * (0.35 + 0.45 * hash21(gid + 13.7)) * dot_shape;

    col += vec3(0.85, 0.90, 1.0) * st * star_amount;

  }

  COLOR = col;

}

