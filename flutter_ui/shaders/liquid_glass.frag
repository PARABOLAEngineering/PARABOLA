#version 460 core
// PARABOLA "liquid glass" backdrop filter.
//
// Contract for `ui.ImageFilter.shader`:
//   * the first uniform must be a vec2 (engine sets it to the texture size),
//   * the first sampler2D is set by the engine to the filter input.
// Everything after that is ours.
//
// The effect: a clear, lightly blurred slab that behaves like a convex lens at
// its rim. A smooth bevel height profile gives a slope; samples are displaced
// along the surface normal by that slope, so the edge magnifies and bends the
// backdrop while the centre is untouched. The backdrop is slightly more
// saturated and brighter than outside (vibrancy), the rim carries a thin
// specular highlight from the upper-left plus a fainter reflected one on the
// opposite rim, and the slab adapts its contrast to the backdrop luminance.

#include <flutter/runtime_effect.glsl>

uniform vec2 u_size;
uniform sampler2D u_backdrop;

uniform float u_radius;       // corner radius, px
uniform float u_refract;      // rim displacement, px
uniform float u_band;         // refraction band width, px
uniform float u_specular;     // specular rim strength
uniform vec3 u_tint;          // glass tint
uniform float u_tint_amount;  // 0 = clear, 1 = opaque tint
uniform float u_edge_light;   // rim luminance lift
uniform float u_sheen;        // top sheen
uniform float u_vibrancy;     // backdrop saturation boost (appended)

out vec4 frag_color;

float sdRoundRect(vec2 c, vec2 halfSize, float r) {
  vec2 q = abs(c) - halfSize + vec2(r);
  return min(max(q.x, q.y), 0.0) + length(max(q, vec2(0.0))) - r;
}

vec2 roundRectNormal(vec2 c, vec2 halfSize, float r) {
  vec2 q = abs(c) - halfSize + vec2(r);
  vec2 outside = max(q, vec2(0.0));
  if (outside.x > 0.0 || outside.y > 0.0) {
    vec2 s = vec2(c.x < 0.0 ? -1.0 : 1.0, c.y < 0.0 ? -1.0 : 1.0);
    return normalize(s * outside);
  }
  if (q.x > q.y) {
    return vec2(c.x < 0.0 ? -1.0 : 1.0, 0.0);
  }
  return vec2(0.0, c.y < 0.0 ? -1.0 : 1.0);
}

float luma(vec3 c) {
  return dot(c, vec3(0.2126, 0.7152, 0.0722));
}

void main() {
  vec2 uv = FlutterFragCoord().xy / u_size;
#ifdef IMPELLER_TARGET_OPENGLES
  uv.y = 1.0 - uv.y;
#endif

  // Pixel space with a top-left origin (after the GLES flip).
  vec2 p = uv * u_size;
  vec2 halfSize = u_size * 0.5;
  float r = min(u_radius, min(halfSize.x, halfSize.y));
  vec2 c = p - halfSize;

  float sd = sdRoundRect(c, halfSize, r);
  float inside = -sd;                                   // > 0 inside the slab
  float band = max(u_band, 1.0);
  float t = clamp(inside / band, 0.0, 1.0);             // 0 at rim, 1 at centre
  float k = 1.0 - smoothstep(0.0, 1.0, t);              // 1 at rim, 0 inside
  vec2 n = roundRectNormal(c, halfSize, r);

  // Circular bevel h(t) = sqrt(1 - (1 - t)^2): steepest at the rim, flat at
  // the centre, so the edge bends the backdrop most, as a real lens does.
  float u = 1.0 - t;
  float lens = clamp(u / max(sqrt(1.0 - u * u), 0.2), 0.0, 5.0) / 5.0;

  // Displace samples along the normal by the profile slope: the rim
  // magnifies, the centre stays untouched.
  vec2 offset = -n * (u_refract * lens) / u_size;
  vec2 tuv = clamp(uv + offset, vec2(0.0), vec2(1.0));

  // Chromatic dispersion, rim only: a fraction of a pixel is enough.
  float dispersion = (u_refract * 0.05) * lens / u_size.x;
  vec3 col;
  col.r = texture(u_backdrop, clamp(tuv + n * dispersion, vec2(0.0), vec2(1.0))).r;
  col.g = texture(u_backdrop, tuv).g;
  col.b = texture(u_backdrop, clamp(tuv - n * dispersion, vec2(0.0), vec2(1.0))).b;

  // Vibrancy: the backdrop seen through the glass is a touch more saturated
  // and brighter than outside, so it stays alive instead of going milky.
  float l = luma(col);
  col = mix(vec3(l), col, u_vibrancy);
  col *= 1.0 + 0.04 * u_vibrancy;

  // Adaptive contrast: darken slightly over a bright backdrop, lighten
  // slightly over a dark one, so text on the glass keeps contrast.
  float adapt = smoothstep(0.35, 0.85, l) * 0.06 - smoothstep(0.35, 0.05, l) * 0.05;
  col *= 1.0 - adapt;

  // Clear glass: almost no tint.
  col = mix(col, u_tint, u_tint_amount);

  // Rim luminance lift where the lens gathers light.
  col += vec3(u_edge_light) * pow(k, 2.4);

  // Thin specular highlight hugging the rim where it faces the light
  // (upper-left), plus a fainter reflected highlight on the opposite rim.
  vec3 lightDir = normalize(vec3(-0.55, -0.83, 0.0));
  float facing = max(dot(vec3(n, 0.0), lightDir), 0.0);
  float spec = pow(facing, 8.0) * pow(k, 3.0);
  float bounce = pow(max(dot(vec3(n, 0.0), -lightDir), 0.0), 8.0) * pow(k, 3.0);
  col += vec3(u_specular) * spec;
  col += vec3(u_specular * 0.35) * bounce;

  // Soft sheen across the top.
  float sheen = smoothstep(0.42, 0.0, p.y / u_size.y) * u_sheen;
  col += vec3(sheen);

  frag_color = vec4(clamp(col, vec3(0.0), vec3(1.0)), 1.0);
}
