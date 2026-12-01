shader_type canvas_item;
// White impact flash: mixes the sprite toward pure white by `flash`.
// (modulate can only darken/tint, so hits need a shader to blow out white.)
//
// Idle breathing (build 1.32): `breath` (0 rest .. 1 full breath) lifts the chest
// and head and widens the ribcage while the hips and feet stay planted. The sprite
// is sampled from a shifted row, weighted by height between the soles (`bot_v`) and
// the top of the head (`top_v`), both as fractions of the texture. The painted
// heads sit right under the top edge of their pictures, so the quad is extended
// upward by `pad_v` (a fraction of the picture's height, `quad_h` pixels tall as
// drawn) and the head has somewhere to rise into.

uniform float flash : hint_range(0.0, 1.0) = 0.0;
uniform float breath : hint_range(0.0, 1.0) = 0.0;
uniform float rise_uv = 0.0;
uniform float widen = 0.0;
uniform float top_v = 0.0;
uniform float bot_v = 1.0;
uniform float pad_v = 0.0;
uniform float quad_h = 0.0;

varying vec2 v_uv;

void vertex() {
	v_uv = UV;
	if (UV.y < 0.5) {
		VERTEX.y -= pad_v * quad_h;
		v_uv.y = -pad_v;
	}
}

void fragment() {
	vec2 uv = v_uv;
	if (breath > 0.0) {
		float body = max(bot_v - top_v, 0.001);
		float u = clamp((bot_v - uv.y) / body, 0.0, 1.0);   // 0 at the feet, 1 at the head
		float lift = smoothstep(0.22, 0.95, u);              // waist still, chest and head rise
		float chest = exp(-pow((u - 0.62) / 0.20, 2.0));     // the ribcage widens
		uv.y += rise_uv * breath * lift;
		uv.x = 0.5 + (uv.x - 0.5) / (1.0 + widen * breath * chest);
	}
	vec4 tex = texture(TEXTURE, clamp(uv, vec2(0.0), vec2(1.0)));
	// Outside the picture (the extension above the head) there is nothing to draw.
	if (uv.y < 0.0 || uv.y > 1.0 || uv.x < 0.0 || uv.x > 1.0) {
		tex.a = 0.0;
	}
	COLOR = vec4(mix(tex.rgb, vec3(1.0), flash), tex.a) * COLOR;
}
