shader_type canvas_item;

// 主人公スプライト専用の色調調整。
// tone: 0=元の色(無加工), 1=暖かい朱金と白, 2=蒼い氷
uniform int tone : hint_range(0, 2) = 0;

vec3 tone_ramp(float t, vec3 dark_col, vec3 mid_col, vec3 light_col) {
	float u = clamp(t, 0.0, 1.0);
	if (u < 0.5) {
		return mix(dark_col, mid_col, u * 2.0);
	}
	return mix(mid_col, light_col, (u - 0.5) * 2.0);
}

void fragment() {
	vec4 base = COLOR;
	if (tone == 0 || base.a <= 0.001) {
		COLOR = base;
	} else {
		vec3 rgb = base.rgb;
		float c_max = max(rgb.r, max(rgb.g, rgb.b));
		float c_min = min(rgb.r, min(rgb.g, rgb.b));
		float delta = c_max - c_min;
		float sat = delta / max(c_max, 0.0001);
		float luma = dot(rgb, vec3(0.299, 0.587, 0.114));

		// 元画像の明暗と色差から、輪郭・白部位・シアン系・暖色系を分離する。
		float ink_w = 1.0 - smoothstep(0.11, 0.22, luma);
		float white_w = smoothstep(0.62, 0.80, luma) * (1.0 - smoothstep(0.16, 0.34, sat));
		float cyan_raw = min(rgb.g, rgb.b) - rgb.r;
		float cyan_w = smoothstep(0.05, 0.20, cyan_raw) * smoothstep(0.20, 0.42, sat);
		float warm_raw = rgb.r - rgb.b;
		float warm_w = smoothstep(0.08, 0.24, warm_raw) * smoothstep(0.22, 0.45, sat);

		float armor_t = clamp((luma - 0.16) / 0.62, 0.0, 1.0);
		float accent_t = clamp((luma - 0.20) / 0.66, 0.0, 1.0);
		vec3 out_rgb = rgb;

		if (tone == 1) {
			// 朱金と白: 暖色の暗部と輪郭、温白色の鎧、朱のスカーフと真鍮金。
			vec3 armor_col = tone_ramp(
				armor_t,
				vec3(0.24, 0.13, 0.16),
				vec3(0.50, 0.29, 0.27),
				vec3(0.84, 0.67, 0.56)
			);
			vec3 scarf_col = tone_ramp(
				accent_t,
				vec3(0.48, 0.10, 0.12),
				vec3(0.89, 0.25, 0.17),
				vec3(1.00, 0.64, 0.28)
			);
			vec3 gold_col = tone_ramp(
				accent_t,
				vec3(0.56, 0.28, 0.08),
				vec3(0.93, 0.60, 0.17),
				vec3(1.00, 0.90, 0.54)
			);
			vec3 white_col = mix(vec3(0.95, 0.87, 0.77), vec3(1.00, 0.98, 0.94), smoothstep(0.68, 0.94, luma));
			vec3 ink_col = mix(vec3(0.08, 0.03, 0.05), vec3(0.19, 0.09, 0.11), smoothstep(0.02, 0.18, luma));

			out_rgb = armor_col;
			out_rgb = mix(out_rgb, gold_col, warm_w);
			out_rgb = mix(out_rgb, scarf_col, cyan_w);
			out_rgb = mix(out_rgb, white_col, white_w);
			out_rgb = mix(out_rgb, ink_col, ink_w);
		} else if (tone == 2) {
			// 蒼い氷: 深い氷藍の輪郭、霜白の鎧、サファイアと氷シアンの差し色。
			vec3 armor_col = tone_ramp(
				armor_t,
				vec3(0.09, 0.18, 0.34),
				vec3(0.24, 0.44, 0.69),
				vec3(0.58, 0.78, 0.95)
			);
			vec3 ice_col = tone_ramp(
				accent_t,
				vec3(0.09, 0.29, 0.62),
				vec3(0.22, 0.63, 0.95),
				vec3(0.68, 0.94, 1.00)
			);
			vec3 silver_col = tone_ramp(
				accent_t,
				vec3(0.24, 0.37, 0.56),
				vec3(0.56, 0.75, 0.92),
				vec3(0.89, 0.96, 1.00)
			);
			vec3 white_col = mix(vec3(0.84, 0.93, 1.00), vec3(0.96, 0.99, 1.00), smoothstep(0.68, 0.94, luma));
			vec3 ink_col = mix(vec3(0.03, 0.06, 0.13), vec3(0.08, 0.16, 0.30), smoothstep(0.02, 0.18, luma));

			out_rgb = armor_col;
			out_rgb = mix(out_rgb, silver_col, warm_w);
			out_rgb = mix(out_rgb, ice_col, cyan_w);
			out_rgb = mix(out_rgb, white_col, white_w);
			out_rgb = mix(out_rgb, ink_col, ink_w);
		}

		COLOR = vec4(clamp(out_rgb, vec3(0.0), vec3(1.0)), base.a);
	}
}
