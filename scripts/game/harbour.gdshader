shader_type canvas_item;
// The solved wave field: colour = wave height in m, light = the water's surface now, made
// from each part's amplitude and phase (so what moves is the calculation itself).
uniform sampler2D field_a : filter_linear, repeat_disable;   // re0, im0, re1, im1
uniform sampler2D field_b : filter_linear, repeat_disable;   // re2, im2, kd, 1
uniform vec3 share;       // sqrt of each part's energy share
uniform vec3 period;      // s
uniform float t;          // s
uniform float hs;         // m outside
uniform float limit;      // m: drawn as a line
uniform float ready;      // 0 = no answer yet
uniform vec4 c0 : source_color;
uniform vec4 c1 : source_color;
uniform vec4 c2 : source_color;
uniform vec4 c3 : source_color;
uniform vec4 c4 : source_color;
uniform vec4 foam : source_color;

vec3 ramp(float h) {
	if (h < 0.5) return mix(c0.rgb, c1.rgb, h / 0.5);
	if (h < 1.0) return mix(c1.rgb, c2.rgb, (h - 0.5) / 0.5);
	if (h < 2.0) return mix(c2.rgb, c3.rgb, h - 1.0);
	return mix(c3.rgb, c4.rgb, clamp((h - 2.0) / 2.0, 0.0, 1.0));
}

void fragment() {
	vec4 a = texture(field_a, UV);
	vec4 b = texture(field_b, UV);
	vec3 w = 6.2831853 * t / period;
	float eta = share.x * (a.x * cos(w.x) + a.y * sin(w.x))
		+ share.y * (a.z * cos(w.y) + a.w * sin(w.y))
		+ share.z * (b.x * cos(w.z) + b.y * sin(w.z));
	float h = b.z * hs;
	vec3 col = ramp(h);
	float s = eta * (0.12 + 0.05 * hs);
	col = s > 0.0 ? mix(col, foam.rgb, min(s, 0.5)) : col * (1.0 + max(s, -0.4));
	float line = 1.0 - smoothstep(0.7, 1.7, abs(h - limit) / max(fwidth(h), 1e-5));
	col = mix(col, foam.rgb, 0.8 * line);
	COLOR = vec4(mix(c0.rgb, col, ready), 1.0);
}
