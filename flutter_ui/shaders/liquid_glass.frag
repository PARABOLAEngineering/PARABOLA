#version 460 core
// PARABOLA "liquid glass" backdrop filter.
//
// Contract for `ui.ImageFilter.shader`:
//   * the first uniform must be a vec2 (engine sets it to the texture size),
//   * the first sampler2D is set by the engine to the filter input.
// Everything after that is ours.
//
// The effect: a rounded-rect glass slab that *refracts* the backdrop near its
// rim (inward displacement, strongest in a band ~14-20 px wide), disperses
// colour by a fraction of a pixel at the very edge, tints the whole surface,
// and adds a specular rim light from the upper-left. The result reads as a
// lens rather than as frosted plastic.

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
  float k = 1.0 - smoothstep(0.0, max(u_band, 1.0), inside);  // 1 at rim
  float lens = k * k;
  vec2 n = roundRectNormal(c, halfSize, r);

  // Pull the backdrop inward along the normal: the rim magnifies, the centre
  // stays untouched.
  vec2 offset = -n * (u_refract * lens) / u_size;
  vec2 tuv = clamp(uv + offset, vec2(0.0), vec2(1.0));

  // Chromatic dispersion, rim only: a fraction of a pixel is enough.
  float dispersion = (u_refract * 0.055) * lens / u_size.x;
  vec3 col;
  col.r = texture(u_backdrop, clamp(tuv + n * dispersion, vec2(0.0), vec2(1.0))).r;
  col.g = texture(u_backdrop, tuv).g;
  col.b = texture(u_backdrop, clamp(tuv - n * dispersion, vec2(0.0), vec2(1.0))).b;

  // Glass tint + rim luminance: the slab gathers light where it bends.
  col = mix(col, u_tint, u_tint_amount);
  col += vec3(u_edge_light) * pow(k, 2.4);

  // Specular sweep, light from the upper-left.
  float spec = pow(max(dot(n, normalize(vec2(-0.55, -0.83))), 0.0), 2.0);
  col += vec3(u_specular) * spec * pow(k, 1.6);

  // Soft sheen across the top, and the volume shadow underneath.
  float sheen = smoothstep(0.42, 0.0, p.y / u_size.y) * u_sheen;
  col += vec3(sheen);

  float bottom = smoothstep(0.86, 1.0, p.y / u_size.y) * 0.10;
  col *= 1.0 - bottom;

  frag_color = vec4(clamp(col, vec3(0.0), vec3(1.0)), 1.0);
}
