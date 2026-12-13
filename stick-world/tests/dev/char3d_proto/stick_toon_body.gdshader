shader_type spatial;
render_mode diffuse_toon, specular_disabled;

// 极简酷黑/炭灰 2 阶卡通着色器（方案 A 原型本体材质）
// 配合 stick_limb_outline.gdshader 作为 next_pass 实现每根肢体独立清晰描边。
uniform vec3 base_color : source_color = vec3(0.11, 0.13, 0.16);
uniform vec3 shadow_color : source_color = vec3(0.06, 0.07, 0.09);
uniform vec3 rim_color : source_color = vec3(0.45, 0.52, 0.64);
uniform float shade_strength : hint_range(0.0, 1.0) = 0.6;
uniform float rim_strength : hint_range(0.0, 1.0) = 0.25;

void fragment() {
	ALBEDO = base_color;
	ROUGHNESS = 1.0;
	METALLIC = 0.0;
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	float band = smoothstep(0.05, 0.15, ndl);
	vec3 lit_col = mix(shadow_color, base_color * 1.45, band);
	vec3 final_col = mix(base_color, lit_col, shade_strength);

	// 极克制侧边缘光，让暗部肢体仍保留 3D 体积层次
	float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	vec3 rim = rim_color * fresnel * rim_strength * shade_strength;

	DIFFUSE_LIGHT += (final_col + rim) * ATTENUATION * LIGHT_COLOR / PI;
}
