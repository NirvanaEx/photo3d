shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_add;

uniform float phase = 0.0;

void vertex() {
	// Camera-facing, with a fixed foot and a wind-driven tip.
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	float h = 1.0 - UV.y;
	VERTEX.x += sin(TIME * 7.0 + h * 8.0 + phase) * h * h * 0.10;
}

void fragment() {
	float h = 1.0 - UV.y;
	float width = pow(max(1.0 - h, 0.0), 0.8) * (0.30 + 0.07 * sin(TIME * 11.0 + h * 13.0 + phase));
	float edge = 1.0 - smoothstep(width * 0.6, width, abs(UV.x - 0.5));
	float base = smoothstep(0.0, 0.13, h);
	float tip = 1.0 - smoothstep(0.75, 1.0, h);
	ALBEDO = mix(vec3(1.0, 0.65, 0.09), vec3(0.9, 0.08, 0.005), h);
	EMISSION = ALBEDO * 1.25;
	ALPHA = edge * base * tip * 0.82;
}
