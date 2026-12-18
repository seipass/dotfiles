#version 300 es

precision highp float;
in vec2 v_texcoord;
uniform sampler2D tex;

layout(location = 0) out vec4 fragColor;
void main() {
    vec4 pix = texture(tex, v_texcoord);
    pix.rgb *= vec3(1.0, 0.87, 0.70);
    fragColor = pix;
}
