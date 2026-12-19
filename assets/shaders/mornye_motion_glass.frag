#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
uniform float uRadius;
uniform vec4 uTint;
uniform float uSaturation;
uniform float uBodyShade;
uniform sampler2D uBackdrop;

out vec4 fragColor;

vec4 sampleBackdrop(vec2 uv) {
  return texture(uBackdrop, clamp(uv, vec2(0.0), vec2(1.0)));
}

void main() {
  vec2 uv = FlutterFragCoord().xy / uSize;
  vec2 d = vec2(uRadius) / uSize;
  // Stagger the taps across both axes to soften text and artwork edges.
  vec2 across = d * vec2(0.92388, 0.38268);
  vec2 down = d * vec2(-0.38268, 0.92388);
  vec4 blurred = 0.20 * sampleBackdrop(uv)
      + 0.12 * (sampleBackdrop(uv + across) + sampleBackdrop(uv - across)
          + sampleBackdrop(uv + down) + sampleBackdrop(uv - down))
      + 0.08 * (sampleBackdrop(uv + across + down)
          + sampleBackdrop(uv - across - down)
          + sampleBackdrop(uv + across - down)
          + sampleBackdrop(uv - across + down));

  float alpha = uTint.a + blurred.a * (1.0 - uTint.a);
  vec3 body = (uTint.rgb * uTint.a + blurred.rgb * (1.0 - uTint.a))
      / max(alpha, 0.0001);
  const vec3 lumaWeights = vec3(0.2126, 0.7152, 0.0722);
  float luma = dot(body, lumaWeights);
  body = clamp(mix(vec3(luma), body, uSaturation), 0.0, 1.0);
  luma = dot(body, lumaWeights);
  body *= 1.0 - uBodyShade * luma * luma;
  fragColor = vec4(body * alpha, alpha);
}
