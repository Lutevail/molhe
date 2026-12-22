shader_type canvas_item;
// The sea around the building site, seen from above: wave crests coming in from the top,
// taller and whiter with the day's wave height, fading behind the finished core. Decoration:
// the shelter here is a drawn cone, not a wave calculation.
uniform vec2 origin;      // screen px of world (0, 0)
uniform float zoom;       // px per m
uniform vec2 rect_size;
uniform float hs;         // m
uniform float wave_len;   // m
uniform float phase;
uniform float head;       // m: how far out the core reaches
uniform float axis;       // m: the breakwater's centre line
uniform vec4 deep : source_color;
uniform vec4 sea : source_color;
uniform vec4 foam : source_color;

void fragment() {
	vec2 w = (UV * rect_size - origin) / zoom;
	float k = TAU / wave_len;
	float bend = 3.0 * sin(w.x * 0.021 + 1.3) + 1.6 * sin(w.x * 0.053 - 0.7);
	float lee = w.y - axis;
	float amp = 1.0;
	if (lee > 0.0) {
		float spread = 6.0 + 0.45 * lee;
		amp = mix(0.12, 1.0, smoothstep(-spread, spread, w.x - head));
	}
	float a = clamp(hs / 4.0, 0.0, 1.0) * amp;
	float s = sin(k * (w.y + bend) - phase);
	float s2 = sin(k * 1.7 * (w.y + 0.25 * w.x + bend) - phase * 1.3 + 2.0);
	float h = 0.7 * s + 0.3 * s2;
	vec3 col = mix(deep.rgb, sea.rgb, 0.45 + 0.35 * h * (0.25 + a));
	float crest = smoothstep(0.75 - 0.35 * a, 1.0, h) * smoothstep(0.05, 0.75, a);
	COLOR = vec4(mix(col, foam.rgb, 0.55 * crest), 1.0);
}
