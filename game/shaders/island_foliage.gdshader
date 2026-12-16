shader_type spatial;
render_mode cull_disabled;
uniform vec4 leaf_color : source_color = vec4(.17,.28,.09,1.0);
void vertex() {
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float phase = world.x * .71 + world.z * .49;
	float bend = smoothstep(.02, 1.8, VERTEX.y);
	VERTEX.x += sin(TIME * 1.7 + phase) * .024 * bend;
	VERTEX.z += cos(TIME * 1.3 + phase * .8) * .014 * bend;
}
void fragment() {
	ALBEDO = leaf_color.rgb;
	ROUGHNESS = .94;
	SPECULAR = .12;
	BACKLIGHT = leaf_color.rgb * .10;
}
