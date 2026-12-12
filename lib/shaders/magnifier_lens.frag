#version 460 core
#include <flutter/runtime_effect.glsl>

// 放大镜镜片的边缘折射 + 色散。
//
// ## 坐标：只用一套 `p`
//
// `p = FlutterFragCoord() / uSize`，铺满输入纹理。形状与取样都在 p 里算，不做
// 任何二次翻转，避免两端各翻一次互相抵消、形状却留在另一个空间。
//
// 镜片矩形由 Dart 侧按**设备像素**传入（`uOriginPx` / `uSpanPx`），在 shader 里
// 再除以 `uSize` 归一 —— 这样无论 `uSize` 是逻辑像素还是设备像素、纹理是否
// 缩放过，比例都自洽。
//
// ## 调试
//
// 把 `kDebugOutline` 改成 true，shader 会用洋红画出它"以为"的镜片边框。
// 与真实白边一对比，偏移量一眼可见。
precision highp float;

const bool kDebugOutline = false;

uniform vec2 uSize;        // 引擎写入：输入纹理尺寸
uniform sampler2D uTexture;

uniform vec2 uOriginPx;    // 镜片左上角，设备像素（屏幕坐标，y 向下）
uniform vec2 uSpanPx;      // 镜片宽高，设备像素
uniform float uBevel;      // 倒角宽度，单位＝镜片高度
uniform float uRefraction; // 折射深度，单位＝镜片高度
uniform float uDispersion; // 色散半宽，单位＝镜片高度
uniform float uBrightness;

out vec4 fragColor;

float roundedBoxDistance(vec2 p, vec2 halfSize, float radius) {
  vec2 q = abs(p) - halfSize + radius;
  return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius;
}

vec2 roundedBoxNormal(vec2 p, vec2 halfSize, float radius) {
  vec2 q = abs(p) - halfSize + radius;
  vec2 n = (q.x > 0.0 && q.y > 0.0)
      ? normalize(q)
      : (q.x > q.y ? vec2(1.0, 0.0) : vec2(0.0, 1.0));
  return n * vec2(p.x < 0.0 ? -1.0 : 1.0, p.y < 0.0 ? -1.0 : 1.0);
}

void main() {
  vec2 p = FlutterFragCoord().xy / uSize;

  // 归一化后的镜片矩形（与 p 同一单位体系）。
  vec2 origin = uOriginPx / uSize;
  vec2 span = max(uSpanPx / uSize, vec2(1e-5));

  // 镜片局部 uv（0..1 覆盖镜片）。
  vec2 local = (p - origin) / span;
  float aspect = span.x * uSize.x / max(span.y * uSize.y, 1e-4);

  // 各向同性坐标：y ∈ [-0.5, 0.5]，x ∈ [-aspect/2, aspect/2]。
  vec2 point = (local - 0.5) * vec2(aspect, 1.0);
  vec2 halfSize = vec2(aspect * 0.5, 0.5);
  float radius = 0.5; // 胶囊：圆角恒为半高

  float inset = max(-roundedBoxDistance(point, halfSize, radius), 0.0);
  vec2 normal = roundedBoxNormal(point, halfSize, radius);

  // ---- 折射（prism 的 shift）：只在倒角内生效 ----
  float bevel = max(uBevel, 1e-4);
  float rise = 1.0 - clamp(inset / bevel, 0.0, 1.0);
  float depth = uRefraction * (1.0 - sqrt(1.0 - rise * rise));
  vec2 shift = (-normal * depth) / vec2(aspect, 1.0) * span;

  vec4 base = texture(uTexture, clamp(p + shift, vec2(0.0), vec2(1.0)));

  // ---- 色散（prism 的 part）：同样只在倒角内 ----
  // 收敛范围收在倒角以内（0.95 倍倒角）：彩边不会往镜片内部多探出一截。
  // 整圈宽度由 `uBevel` 决定（Dart 侧的 `_bevel`），这里只在其内再收一点。
  float partReach = bevel * 0.95;
  if (uDispersion > 0.0 && inset < partReach) {
    vec2 part = normal.yx * 0.5 * uDispersion
        * (0.6 + 0.4 * abs(normal.y))
        * (1.0 - smoothstep(0.0, partReach, inset));
    vec2 partP = part / vec2(aspect, 1.0) * span;
    vec4 red = texture(uTexture, clamp(p + shift + partP, vec2(0.0), vec2(1.0)));
    vec4 blue = texture(uTexture, clamp(p + shift - partP, vec2(0.0), vec2(1.0)));
    base = vec4(red.r, base.g, blue.b, base.a);
  }

  // 调试：在 shader 认为的镜片边界画一圈洋红，用来和真实白边对照。
  if (kDebugOutline && inset < 2.0 / max(uSpanPx.y, 1.0)) {
    base = vec4(1.0, 0.0, 1.0, 1.0);
  }

  fragColor = vec4(base.rgb * uBrightness, base.a);
}
