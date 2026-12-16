shader_type spatial;

// The box is centered on its original half-height. Keep the bottom fixed so
// both the top face and the shadow follow the cut without alpha/dither noise.
uniform float full_height = 1.0;
uniform float visible_height = 1.0;
uniform vec4 wall_color : source_color = vec4(1.0);

void vertex() {
	float bottom = -0.5 * full_height;
	VERTEX.y = mix(bottom, VERTEX.y, visible_height / full_height);
}

void fragment() {
	ALBEDO = wall_color.rgb;
}
