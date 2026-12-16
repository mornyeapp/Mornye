#include <flutter/runtime_effect.glsl>

precision highp float;

uniform float uWidth;
// Where the loop is, in [0, 1).
uniform float uPhase;
// The way the field flows (1 or -1) and two offsets in [0, 1].
uniform vec3 uSeed;
uniform vec3 uStart;
uniform vec3 uEnd;
uniform vec3 uGlow;
uniform vec3 uDepth;
uniform float uHeight;

out vec4 fragColor;

const float kTurn = 6.28318530718;

void main() {
  vec2 p = FlutterFragCoord().xy / uWidth;
  float a = uSeed.y;
  float b = uSeed.z;
  float t = uSeed.x * uPhase;
  // The plane bends twice, so a fold curls instead of running straight.
  vec2 q = p + vec2(0.17 * sin(kTurn * (p.y * 0.55 + t + a)),
                    0.15 * cos(kTurn * (p.x * 0.60 - t + b)));
  vec2 r = q + vec2(0.10 * sin(kTurn * (q.y * 1.05 - 2.0 * t + b)),
                    0.09 * cos(kTurn * (q.x * 0.95 + t + a)));
  float angle = (0.62 + 0.5 * a) * uSeed.x;
  // A fold: an edge, then a long fade up to the next one. The edge is
  // crisp in places and melts in others.
  float s = fract(dot(r, vec2(cos(angle), sin(angle))) * 1.35 + a + t);
  float soft = 0.5 + 0.5 * sin(kTurn * (r.x * 0.7 - r.y * 0.5 + b + t));
  float rise = smoothstep(0.0, 0.05 + 0.22 * soft * soft, s);
  float fold = rise * pow(1.0 - s, 2.3);
  // The light a fold catches on its way up to the edge.
  float lit = max(smoothstep(0.55, 1.0, s), 1.0 - rise);
  // A wider, softer sheet crosses under the folds.
  float across = angle + 1.9;
  float s2 = fract(dot(r, vec2(cos(across), sin(across))) * 0.75 + b - t);
  float sheet = smoothstep(0.0, 0.4, s2) * pow(1.0 - s2, 1.3);
  vec3 color = mix(mix(uStart, uGlow, 0.5), uStart, 0.15 + 0.75 * sheet);
  color = mix(color, uGlow, lit * 0.4);
  color = mix(color, uEnd, min(fold * 1.25, 1.0));
  color = mix(color, uDepth, fold * fold * 0.4);
  // The caption's gradient darkens the bottom 32% of the field.
  float caption = clamp((FlutterFragCoord().y / uHeight - 0.68) / 0.32, 0.0, 1.0);
  fragColor = vec4(color * (1.0 - 0.26 * caption), 1.0);
}
