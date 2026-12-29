package score

import "../layer"
import "../theory"
import "core:fmt"

@(private = "file")
measure_text_safe :: proc(
	text_atlas: ^layer.Glyph_Atlas,
	str: string,
	em_size: f32,
) -> f32 {
	if text_atlas != nil && len(text_atlas.glyphs) > 0 {
		return layer.measure_text(text_atlas, str, em_size)
	}
	return f32(len(str)) * em_size * 0.52
}

@(private = "file")
text_ascent_descent_safe :: proc(text_atlas: ^layer.Glyph_Atlas) -> (ascent, descent: f32) {
	if text_atlas != nil && text_atlas.ascent > 0.0 {
		return text_atlas.ascent, text_atlas.descent
	}
	return 0.78, -0.22
}

@(private = "file")
text_baseline_in_band_safe :: proc(
	text_atlas: ^layer.Glyph_Atlas,
	y, h, em_size: f32,
) -> f32 {
	asc, desc := text_ascent_descent_safe(text_atlas)
	return y + h * 0.5 + (asc + desc) * 0.5 * em_size
}

@(private = "file")
make_text_element_geometry :: proc(
	base_x, base_y: f32,
	off: [2]f32,
	space, text_w, top_rel, bot_rel: f32,
	handle_below: bool,
	bound_x0, bound_x1, bound_y0, bound_y1: f32,
) -> Text_Element_Geometry {
	draw_x := base_x + off.x * space
	draw_y := base_y + off.y * space
	w := max(space * 1.2, text_w)
	h := max(space * 0.8, top_rel + bot_rel)
	box := layer.Rect {
		x = draw_x,
		y = draw_y - top_rel,
		w = w,
		h = h,
	}
	handle_x := box.x + box.w * 0.5
	handle_y := handle_below ? (box.y + box.h + space * 0.65) : (box.y - space * 0.65)
	min_dx := bound_x0 - base_x
	max_dx := max(min_dx, (bound_x1 - w) - base_x)
	min_dy := (bound_y0 + top_rel) - base_y
	max_dy := max(min_dy, (bound_y1 - bot_rel) - base_y)
	return Text_Element_Geometry {
		visible  = true,
		base_x   = base_x,
		base_y   = base_y,
		draw_x   = draw_x,
		draw_y   = draw_y,
		box      = box,
		handle_x = handle_x,
		handle_y = handle_y,
		min_dx   = min_dx,
		max_dx   = max_dx,
		min_dy   = min_dy,
		max_dy   = max_dy,
	}
}

@(private = "file")
header_page_bounds :: proc(s: ^Score, layout: ^Score_Layout) -> (span_w, max_x, max_y: f32) {
	page := s.page
	span_w = layout.sheet_w > 0.0 ? min(page.width_pt, layout.sheet_w) : page.width_pt
	max_x = max(span_w, layout.view_mode == .Scroll ? layout.sheet_w : page.width_pt) - 6.0
	max_y = max(page.height_pt, layout.view_mode == .Scroll ? layout.sheet_h : page.height_pt) - 6.0
	return span_w, max_x, max_y
}

@(private = "file")
resolve_score_text_atlas :: proc(
	fonts: ^layer.Fonts,
	fallback_atlas: ^layer.Glyph_Atlas,
	style: theory.Text_Style,
) -> ^layer.Glyph_Atlas {
	if fonts != nil {
		return layer.resolve_style_atlas(fonts, style)
	}
	return fallback_atlas
}

@(private = "file")
aligned_header_base_x :: proc "contextless" (
	align: theory.Text_Align,
	text_w, span_w, margin_left, margin_right: f32,
) -> f32 {
	switch align {
	case .Left:
		return margin_left
	case .Center:
		return max(margin_left, (span_w - text_w) * 0.5)
	case .Right:
		return max(margin_left, span_w - margin_right - text_w)
	}
	return margin_left
}

compute_title_geometry :: proc(
	s: ^Score,
	layout: ^Score_Layout,
	text_atlas: ^layer.Glyph_Atlas,
	fonts: ^layer.Fonts = nil,
) -> Text_Element_Geometry {
	if len(s.title) == 0 {
		return {}
	}
	eff := theory.resolve_text_style(s.title_style, DEFAULT_TITLE_STYLE)
	chosen_atlas := resolve_score_text_atlas(fonts, text_atlas, eff)
	em := eff.size
	tw := measure_text_safe(chosen_atlas, s.title, em)
	span_w, max_x, max_y := header_page_bounds(s, layout)
	base_x := aligned_header_base_x(
		eff.align,
		tw,
		span_w,
		s.page.margin_left,
		s.page.margin_right,
	)
	base_y := s.page.margin_top * 0.65
	asc, desc := text_ascent_descent_safe(chosen_atlas)
	return make_text_element_geometry(
		base_x,
		base_y,
		s.title_offset,
		layout.space,
		tw,
		asc * em,
		-desc * em,
		false,
		6.0,
		max_x,
		6.0,
		max_y,
	)
}

compute_subtitle_geometry :: proc(
	s: ^Score,
	layout: ^Score_Layout,
	text_atlas: ^layer.Glyph_Atlas,
	fonts: ^layer.Fonts = nil,
) -> Text_Element_Geometry {
	if len(s.subtitle) == 0 {
		return {}
	}
	eff := theory.resolve_text_style(s.subtitle_style, DEFAULT_SUBTITLE_STYLE)
	chosen_atlas := resolve_score_text_atlas(fonts, text_atlas, eff)
	em := eff.size
	sw := measure_text_safe(chosen_atlas, s.subtitle, em)
	span_w, max_x, max_y := header_page_bounds(s, layout)
	base_x := aligned_header_base_x(
		eff.align,
		sw,
		span_w,
		s.page.margin_left,
		s.page.margin_right,
	)
	base_y := s.page.margin_top * 0.65 + 16.0
	asc, desc := text_ascent_descent_safe(chosen_atlas)
	return make_text_element_geometry(
		base_x,
		base_y,
		s.subtitle_offset,
		layout.space,
		sw,
		asc * em,
		-desc * em,
		true,
		6.0,
		max_x,
		6.0,
		max_y,
	)
}

compute_composer_geometry :: proc(
	s: ^Score,
	layout: ^Score_Layout,
	text_atlas: ^layer.Glyph_Atlas,
	fonts: ^layer.Fonts = nil,
) -> Text_Element_Geometry {
	if len(s.composer) == 0 {
		return {}
	}
	eff := theory.resolve_text_style(s.composer_style, DEFAULT_COMPOSER_STYLE)
	chosen_atlas := resolve_score_text_atlas(fonts, text_atlas, eff)
	em := eff.size
	cw := measure_text_safe(chosen_atlas, s.composer, em)
	span_w, max_x, max_y := header_page_bounds(s, layout)
	base_x := aligned_header_base_x(
		eff.align,
		cw,
		span_w,
		s.page.margin_left,
		s.page.margin_right,
	)
	base_y := layout.first_staff_y - layout.space * 2.2
	asc, desc := text_ascent_descent_safe(chosen_atlas)
	return make_text_element_geometry(
		base_x,
		base_y,
		s.composer_offset,
		layout.space,
		cw,
		asc * em,
		-desc * em,
		false,
		6.0,
		max_x,
		6.0,
		max_y,
	)
}

compute_part_header_geometry :: proc(
	s: ^Score,
	layout: ^Score_Layout,
	text_atlas: ^layer.Glyph_Atlas,
	fonts: ^layer.Fonts = nil,
) -> Text_Element_Geometry {
	iso_idx, is_iso := isolated_part_index(s)
	if !is_iso || len(s.parts[iso_idx].name) == 0 {
		return {}
	}
	eff := theory.resolve_text_style(s.parts[iso_idx].header_style, DEFAULT_PART_HEADER_STYLE)
	chosen_atlas := resolve_score_text_atlas(fonts, text_atlas, eff)
	em := eff.size
	pw := measure_text_safe(chosen_atlas, s.parts[iso_idx].name, em)
	span_w, max_x, max_y := header_page_bounds(s, layout)
	base_x := aligned_header_base_x(
		eff.align,
		pw,
		span_w,
		s.page.margin_left,
		s.page.margin_right,
	)
	base_y := layout.first_staff_y - layout.space * 2.2
	asc, desc := text_ascent_descent_safe(chosen_atlas)
	return make_text_element_geometry(
		base_x,
		base_y,
		s.parts[iso_idx].header_offset,
		layout.space,
		pw,
		asc * em,
		-desc * em,
		false,
		6.0,
		max_x,
		6.0,
		max_y,
	)
}

compute_part_label_geometry :: proc(
	s: ^Score,
	layout: ^Score_Layout,
	text_atlas: ^layer.Glyph_Atlas,
	sys_idx, part_idx: int,
	fonts: ^layer.Fonts = nil,
) -> Text_Element_Geometry {
	_, is_iso := isolated_part_index(s)
	if is_iso ||
	   sys_idx < 0 ||
	   sys_idx >= layout.system_count ||
	   part_idx < 0 ||
	   part_idx >= len(s.parts) {
		return {}
	}
	part := &s.parts[part_idx]
	part_staff_count := len(part.staves)
	if part_staff_count <= 0 || len(part.name) == 0 {
		return {}
	}
	sys := layout.systems[sys_idx]
	space := layout.space
	first_flat := 0
	for p_i in 0 ..< part_idx {
		first_flat += len(s.parts[p_i].staves)
	}
	part_top_y := staff_y_in_system(layout, sys_idx, first_flat)
	part_bot_y :=
		staff_y_in_system(layout, sys_idx, first_flat + part_staff_count - 1) + layout.staff_h

	eff := theory.resolve_text_style(part.label_style, DEFAULT_PART_LABEL_STYLE)
	chosen_atlas := resolve_score_text_atlas(fonts, text_atlas, eff)
	abbr_buf: [32]u8
	label := sys_idx == 0 ? part.name : theory.abbreviate_part_name(part.name, abbr_buf[:])
	name_em: f32 = sys_idx == 0 ? eff.size : max(6.0, eff.size * (8.0 / 8.5))
	nw := measure_text_safe(chosen_atlas, label, name_em)
	right_edge := sys.x - (part_staff_count > 1 ? space * 1.2 : space * 0.8)
	min_label_x := sys.page_x + 6.0
	base_x: f32
	switch eff.align {
	case .Left:
		base_x = min_label_x
	case .Center:
		base_x = max(min_label_x, (min_label_x + right_edge - nw) * 0.5)
	case .Right:
		base_x = max(min_label_x, right_edge - nw)
	}
	base_y := text_baseline_in_band_safe(
		chosen_atlas,
		part_top_y,
		part_bot_y - part_top_y,
		name_em,
	)
	off := part_label_offset_at(part, sys_idx)
	disp_w := has_vec2_offset(off) ? nw : min(nw, max(space, right_edge - min_label_x))
	asc, desc := text_ascent_descent_safe(chosen_atlas)
	return make_text_element_geometry(
		base_x,
		base_y,
		off,
		space,
		disp_w,
		asc * name_em,
		-desc * name_em,
		false,
		sys.page_x + 4.0,
		sys.x + sys.staff_w - 4.0,
		max(4.0, sys.y - space * 12.0),
		sys.y + system_height_at(layout, sys_idx) + space * 12.0,
	)
}

text_box_remove_badge_rect :: proc "contextless" (box: layer.Rect, space: f32) -> layer.Rect {
	pad := space * 0.30
	sz := max(8.0, space * 1.60)
	fx1 := box.x + box.w + pad
	fy0 := box.y - pad
	return layer.Rect {
		x = fx1 - sz * 0.38,
		y = fy0 - sz * 0.62,
		w = sz,
		h = sz,
	}
}

compute_staff_text_geometry :: proc(
	s: ^Score,
	layout: ^Score_Layout,
	music_atlas: ^layer.Glyph_Atlas,
	text_atlas: ^layer.Glyph_Atlas,
	part_idx, staff_idx, sys_idx, text_idx: int,
	fonts: ^layer.Fonts = nil,
) -> Text_Element_Geometry {
	if sys_idx < 0 || sys_idx >= layout.system_count {
		return {}
	}
	st_ptr, st_ok := lookup_staff_text(s, part_idx, staff_idx, text_idx)
	if !st_ok {
		return {}
	}
	sys := layout.systems[sys_idx]
	if st_ptr.measure < sys.start_measure || st_ptr.measure >= sys.end_measure {
		return {}
	}
	flat_s, flat_ok := staff_flat_index(s, part_idx, staff_idx)
	if !flat_ok {
		return {}
	}
	eff := theory.resolve_text_style(st_ptr.style, theory.default_custom_text_style())
	chosen_atlas := resolve_score_text_atlas(fonts, text_atlas, eff)
	em := eff.size
	tw := measure_text_safe(chosen_atlas, st_ptr.text, em)
	anchor_x := staff_beat_to_world_x(
		s,
		layout,
		music_atlas,
		part_idx,
		staff_idx,
		sys_idx,
		st_ptr.measure,
		st_ptr.beat,
		false,
	)
	base_x := anchor_x
	if eff.align == .Center {
		base_x = anchor_x - tw * 0.5
	}
	else if eff.align == .Right {
		base_x = anchor_x - tw
	}
	staff_y := staff_y_in_system(layout, sys_idx, flat_s)
	base_y := staff_y - layout.space * 1.6
	asc, desc := text_ascent_descent_safe(chosen_atlas)
	px := f32(sys.page_idx) * layout.page_step_x
	py := f32(sys.page_idx) * layout.page_step_y
	pw := layout.view_mode == .Scroll ? layout.sheet_w : s.page.width_pt
	ph := layout.view_mode == .Scroll ? layout.sheet_h : s.page.height_pt
	return make_text_element_geometry(
		base_x,
		base_y,
		st_ptr.offset,
		layout.space,
		tw,
		asc * em,
		-desc * em,
		false,
		px + 4.0,
		px + pw - 4.0,
		py + 4.0,
		py + ph - 4.0,
	)
}

compute_page_text_geometry :: proc(
	s: ^Score,
	layout: ^Score_Layout,
	text_atlas: ^layer.Glyph_Atlas,
	text_idx: int,
	fonts: ^layer.Fonts = nil,
) -> Text_Element_Geometry {
	pt_ptr, pt_ok := lookup_page_text(s, text_idx)
	if !pt_ok {
		return {}
	}
	page_cnt := max(1, layout.page_count)
	if layout.view_mode == .Scroll {
		if pt_ptr.page_idx != 0 {
			return {}
		}
	}
	else if pt_ptr.page_idx < 0 || pt_ptr.page_idx >= page_cnt {
		return {}
	}
	eff := theory.resolve_text_style(pt_ptr.style, theory.default_custom_text_style())
	chosen_atlas := resolve_score_text_atlas(fonts, text_atlas, eff)
	em := eff.size
	tw := measure_text_safe(chosen_atlas, pt_ptr.text, em)
	px := f32(pt_ptr.page_idx) * layout.page_step_x
	py := f32(pt_ptr.page_idx) * layout.page_step_y
	pw := layout.view_mode == .Scroll ? layout.sheet_w : s.page.width_pt
	ph := layout.view_mode == .Scroll ? layout.sheet_h : s.page.height_pt
	anchor_x := px + pt_ptr.pos.x
	base_x := anchor_x
	if eff.align == .Center {
		base_x = anchor_x - tw * 0.5
	}
	else if eff.align == .Right {
		base_x = anchor_x - tw
	}
	base_y := py + pt_ptr.pos.y
	asc, desc := text_ascent_descent_safe(chosen_atlas)
	return make_text_element_geometry(
		base_x,
		base_y,
		pt_ptr.offset,
		layout.space,
		tw,
		asc * em,
		-desc * em,
		false,
		px + 4.0,
		px + pw - 4.0,
		py + 4.0,
		py + ph - 4.0,
	)
}

compute_tempo_mark_geometry :: proc(
	s: ^Score,
	layout: ^Score_Layout,
	music_atlas: ^layer.Glyph_Atlas,
	text_atlas: ^layer.Glyph_Atlas,
	sys_idx, m_idx: int,
) -> Text_Element_Geometry {
	if sys_idx < 0 || sys_idx >= layout.system_count {
		return {}
	}
	sys := layout.systems[sys_idx]
	if m_idx < sys.start_measure ||
	   m_idx >= min(sys.end_measure, layout.total_measures) ||
	   !measure_has_visible_tempo_mark(s, m_idx) {
		return {}
	}
	space := layout.space
	meta := measure_meta_at(s, m_idx)
	bx, _ := measure_x_and_w(layout, m_idx)
	base_x := m_idx == sys.start_measure ? max(sys.x, sys.music_x0) : (bx + space * 0.45)
	base_y := sys.y - space * 2.25
	text_em := max(8.5, space * 1.65)
	note_em := space * 2.75
	bpm_int := int(theory.clamp_tempo_bpm(meta.tempo_bpm) + 0.5)
	lbl_buf: [24]u8
	lbl := fmt.bprintf(lbl_buf[:], " = %d", bpm_int)

	note_w := space * 0.58 * 1.45
	if music_atlas != nil {
		if _, has_met := music_atlas.glyphs[theory.SMUFL_METRONOME_QUARTER_UP]; has_met {
			note_w = layer.glyph_advance(
				music_atlas,
				theory.SMUFL_METRONOME_QUARTER_UP,
				note_em,
			)
		}
	}
	total_w := note_w + measure_text_safe(text_atlas, lbl, text_em)
	asc, desc := text_ascent_descent_safe(text_atlas)
	top_rel := max(space * 2.05, asc * text_em)
	bot_rel := max(space * 0.35, -desc * text_em)
	off := active_tempo_offset_at(s, m_idx)
	return make_text_element_geometry(
		base_x,
		base_y,
		off,
		space,
		total_w,
		top_rel,
		bot_rel,
		false,
		sys.page_x + 6.0,
		sys.x + sys.staff_w + space * 2.0,
		max(4.0, sys.y - space * 14.0),
		sys.y + system_height_at(layout, sys_idx) + space * 6.0,
	)
}

compute_text_layout_geometry :: proc(
	s: ^Score,
	layout: ^Score_Layout,
	music_atlas: ^layer.Glyph_Atlas,
	text_atlas: ^layer.Glyph_Atlas,
	target: Layout_Target,
	fonts: ^layer.Fonts = nil,
) -> Text_Element_Geometry {
	#partial switch target.kind {
	case .Title_Text:
		return compute_title_geometry(s, layout, text_atlas, fonts)
	case .Subtitle_Text:
		return compute_subtitle_geometry(s, layout, text_atlas, fonts)
	case .Composer_Text:
		return compute_composer_geometry(s, layout, text_atlas, fonts)
	case .Part_Header_Text:
		return compute_part_header_geometry(s, layout, text_atlas, fonts)
	case .Part_Label_Text:
		return compute_part_label_geometry(
			s,
			layout,
			text_atlas,
			target.sys_idx,
			target.part_idx,
			fonts,
		)
	case .Tempo_Mark:
		return compute_tempo_mark_geometry(
			s,
			layout,
			music_atlas,
			text_atlas,
			target.sys_idx,
			target.measure_idx,
		)
	case .Staff_Text_Mark:
		sys_idx := target.sys_idx
		if sys_idx < 0 || sys_idx >= layout.system_count {
			if st_ptr, st_ok := lookup_staff_text(
				s,
				target.part_idx,
				target.staff_idx,
				target.text_idx,
			); st_ok {
				if found_sys, ok_sys := find_system_index_for_measure(layout, st_ptr.measure);
				   ok_sys {
					sys_idx = found_sys
				}
			}
		}
		return compute_staff_text_geometry(
			s,
			layout,
			music_atlas,
			text_atlas,
			target.part_idx,
			target.staff_idx,
			sys_idx,
			target.text_idx,
			fonts,
		)
	case .Page_Text_Mark:
		return compute_page_text_geometry(s, layout, text_atlas, target.text_idx, fonts)
	}
	return {}
}

@(private)
make_custom_text_layout_target :: proc(
	kind: Layout_Target_Kind,
	page_idx, sys_idx, part_idx, staff_idx, measure_idx, text_idx: int,
	tg: Text_Element_Geometry,
	anchor: [2]f32,
) -> Layout_Target {
	cur_dx_pt := tg.draw_x - tg.base_x
	cur_dy_pt := tg.draw_y - tg.base_y
	return Layout_Target {
		kind        = kind,
		page_idx    = page_idx,
		sys_idx     = sys_idx,
		part_idx    = part_idx,
		staff_idx   = staff_idx,
		measure_idx = measure_idx,
		text_idx    = text_idx,
		x           = anchor.x,
		y           = anchor.y,
		min_x       = anchor.x + (tg.min_dx - cur_dx_pt),
		max_x       = anchor.x + (tg.max_dx - cur_dx_pt),
		min_y       = anchor.y + (tg.min_dy - cur_dy_pt),
		max_y       = anchor.y + (tg.max_dy - cur_dy_pt),
	}
}

@(private)
make_text_layout_target :: proc(
	kind: Layout_Target_Kind,
	sys_idx, part_idx, measure_idx: int,
	tg: Text_Element_Geometry,
	anchor: [2]f32,
) -> Layout_Target {
	cur_dx_pt := tg.draw_x - tg.base_x
	cur_dy_pt := tg.draw_y - tg.base_y
	return Layout_Target {
		kind        = kind,
		sys_idx     = sys_idx,
		part_idx    = part_idx,
		measure_idx = measure_idx,
		x           = anchor.x,
		y           = anchor.y,
		min_x       = anchor.x + (tg.min_dx - cur_dx_pt),
		max_x       = anchor.x + (tg.max_dx - cur_dx_pt),
		min_y       = anchor.y + (tg.min_dy - cur_dy_pt),
		max_y       = anchor.y + (tg.max_dy - cur_dy_pt),
	}
}
