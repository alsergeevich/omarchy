#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float magnification;
    float refraction;
};
layout(binding = 1) uniform sampler2D source;

void main() {
  vec2 d = qt_TexCoord0 - vec2(0.5);
  float r2 = dot(d, d);
  vec2 bent = vec2(0.5) + d * (1.0 / magnification - refraction * (0.25 - r2));
  fragColor = texture(source, bent) * qt_Opacity;
}
