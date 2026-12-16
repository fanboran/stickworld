shader_type spatial;
render_mode world_vertex_coords;

// 同一剖面裁掉楼板、围护与对应阴影。楼梯井始终敞开。
uniform float cut_z = 1.0;
uniform vec4 tint : source_color;
varying float depth_z;

void vertex() {
	depth_z = VERTEX.z;
}

void fragment() {
	if (depth_z > cut_z) {
		discard;
	}
	ALBEDO = tint.rgb;
}
