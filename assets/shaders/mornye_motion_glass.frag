#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
uniform vec4 uTint;
uniform float uSaturation;
uniform float uBodyShade;
uniform sampler2D uBackdrop;

out vec4 fragColor;

// The glass body's color, one sample per pixel; the blur follows it.
void main() {
  vec4 backdrop = texture(uBackdrop, FlutterFragCoord().xy / uSize);
  float alpha = uTint.a + backdrop.a * (1.0 - uTint.a);
  vec3 body = (uTint.rgb * uTint.a + backdrop.rgb * (1.0 - uTint.a))
      / max(alpha, 0.0001);
  const vec3 lumaWeights = vec3(0.2126, 0.7152, 0.0722);
  float luma = dot(body, lumaWeights);
  body = clamp(mix(vec3(luma), body, uSaturation), 0.0, 1.0);
  luma = dot(body, lumaWeights);
  body *= 1.0 - uBodyShade * luma * luma;
  fragColor = vec4(body * alpha, alpha);
}
