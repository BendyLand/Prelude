package score

import "../layer"

page_margin_bounds_pt :: proc(s: ^Score, layout: ^Score_Layout, kind: Layout_Target_Kind) -> (
	cur_pt, def_pt, min_pt, max_pt: f32,
	ok: bool,
) {
	def_page := layer.default_page_setup()
	space := layout.space
	min_content_w := max(space * 20.0, 140.0)
	min_content_h := min(
		max(layout.system_h + space * 4.0, 160.0),
		s.page.height_pt * 0.65,
	)
	#partial switch kind {
	case .Margin_Left:
		max_ml :=
			layout.view_mode == .Scroll ? max(MIN_PAGE_MARGIN_PT, s.page.width_pt * 0.45) : clamp(
				s.page.width_pt - s.page.margin_right - min_content_w,
				MIN_PAGE_MARGIN_PT,
				s.page.width_pt * 0.45,
			)
		return s.page.margin_left, def_page.margin_left, MIN_PAGE_MARGIN_PT, max_ml, true
	case .Margin_Right:
		if layout.view_mode == .Scroll {
			return 0, 0, 0, 0, false
		}
		max_mr := clamp(
			s.page.width_pt - s.page.margin_left - min_content_w,
			MIN_PAGE_MARGIN_PT,
			s.page.width_pt * 0.45,
		)
		return s.page.margin_right, def_page.margin_right, MIN_PAGE_MARGIN_PT, max_mr, true
	case .Margin_Top:
		max_mt :=
			layout.view_mode == .Scroll ? max(MIN_PAGE_MARGIN_PT, s.page.height_pt * 0.40) : clamp(
				s.page.height_pt - s.page.margin_bottom - min_content_h,
				MIN_PAGE_MARGIN_PT,
				s.page.height_pt * 0.40,
			)
		return s.page.margin_top, def_page.margin_top, MIN_PAGE_MARGIN_PT, max_mt, true
	case .Margin_Bottom:
		if layout.view_mode == .Scroll {
			return 0, 0, 0, 0, false
		}
		max_mb := clamp(
			s.page.height_pt - s.page.margin_top - min_content_h,
			MIN_PAGE_MARGIN_PT,
			s.page.height_pt * 0.40,
		)
		return s.page.margin_bottom, def_page.margin_bottom, MIN_PAGE_MARGIN_PT, max_mb, true
	}
	return 0, 0, 0, 0, false
}

page_margin_is_custom :: proc(s: ^Score, layout: ^Score_Layout, kind: Layout_Target_Kind) -> bool {
	cur_pt, def_pt, _, _, ok := page_margin_bounds_pt(s, layout, kind)
	return ok && abs(cur_pt - def_pt) >= 0.05
}

compute_page_margin_target :: proc(
	s: ^Score,
	layout: ^Score_Layout,
	kind: Layout_Target_Kind,
	page_idx: int,
) -> (
	target: Layout_Target,
	ok: bool,
) {
	page_cnt := max(1, layout.page_count)
	if page_idx < 0 || page_idx >= page_cnt {
		return {}, false
	}
	cur_pt, _, min_pt, max_pt, b_ok := page_margin_bounds_pt(s, layout, kind)
	if !b_ok {
		return {}, false
	}
	px := f32(page_idx) * layout.page_step_x
	py := f32(page_idx) * layout.page_step_y
	pw := layout.view_mode == .Scroll ? layout.sheet_w : s.page.width_pt
	ph := layout.view_mode == .Scroll ? layout.sheet_h : s.page.height_pt
	corner_y := py + clamp(s.page.margin_top * 0.5, 10.0, 44.0)

	#partial switch kind {
	case .Margin_Left:
		hx := px + cur_pt
		return Layout_Target {
				kind     = .Margin_Left,
				page_idx = page_idx,
				x        = hx,
				y        = corner_y,
				min_x    = px + min_pt,
				max_x    = px + max(min_pt, max_pt),
				min_y    = corner_y,
				max_y    = corner_y,
			},
			true
	case .Margin_Right:
		hx := px + pw - cur_pt
		return Layout_Target {
				kind     = .Margin_Right,
				page_idx = page_idx,
				x        = hx,
				y        = corner_y,
				min_x    = px + pw - max(min_pt, max_pt),
				max_x    = px + pw - min_pt,
				min_y    = corner_y,
				max_y    = corner_y,
			},
			true
	case .Margin_Top:
		hx := px + s.page.margin_left + layout.space * 4.5
		hy := py + cur_pt
		return Layout_Target {
				kind     = .Margin_Top,
				page_idx = page_idx,
				x        = hx,
				y        = hy,
				min_x    = hx,
				max_x    = hx,
				min_y    = py + min_pt,
				max_y    = py + max(min_pt, max_pt),
			},
			true
	case .Margin_Bottom:
		hx := px + pw * 0.5
		hy := py + ph - cur_pt
		return Layout_Target {
				kind     = .Margin_Bottom,
				page_idx = page_idx,
				x        = hx,
				y        = hy,
				min_x    = hx,
				max_x    = hx,
				min_y    = py + ph - max(min_pt, max_pt),
				max_y    = py + ph - min_pt,
			},
			true
	}
	return {}, false
}

compute_system_base_and_bounds_y :: proc(
	s: ^Score,
	layout: ^Score_Layout,
	sys_idx: int,
) -> (
	base_y, min_sys_y, max_sys_y: f32,
	ok: bool,
) {
	if sys_idx < 0 || sys_idx >= layout.system_count {
		return 0, 0, 0, false
	}
	sys := layout.systems[sys_idx]
	space := layout.space
	if layout.view_mode == .Scroll {
		base_y = layout.first_staff_y
		min_sys_y = 8.0
		max_sys_y = max(sys.y, layout.first_staff_y + space * 48.0)
		return base_y, min_sys_y, max_sys_y, true
	}
	page_y := f32(sys.page_idx) * layout.page_step_y
	page_bottom := page_y + s.page.height_pt - s.page.margin_bottom
	cur_sys_h := system_height_at(layout, sys_idx)
	is_first_on_page := sys_idx == 0 || layout.systems[sys_idx - 1].page_idx != sys.page_idx
	if is_first_on_page {
		base_y = (sys.page_idx == 0) ? layout.first_staff_y : (page_y + s.page.margin_top)
		min_sys_y = page_y + 8.0
		max_sys_y = max(
			sys.y,
			page_y + s.page.height_pt - max(MIN_PAGE_MARGIN_PT, s.page.margin_bottom * 0.25) - cur_sys_h,
		)
	}
	else {
		prev_sys_y := layout.systems[sys_idx - 1].y
		prev_sys_h := system_height_at(layout, sys_idx - 1)
		base_y = prev_sys_y + prev_sys_h + space * 8.5
		min_sys_y = prev_sys_y + prev_sys_h + MIN_SYSTEM_CLEARANCE_SPACES * space
		max_sys_y = max(sys.y, max(min_sys_y, page_bottom - cur_sys_h))
	}
	return base_y, min_sys_y, max_sys_y, true
}

compute_staff_position_target :: proc(
	s: ^Score,
	layout: ^Score_Layout,
	sys_idx, flat_staff: int,
) -> (
	target: Layout_Target,
	ok: bool,
) {
	if sys_idx < 0 ||
	   sys_idx >= layout.system_count ||
	   flat_staff < 0 ||
	   flat_staff >= min(layout.total_staves, MAX_STAVES) {
		return {}, false
	}
	part_idx, staff_idx, p_ok := staff_at_flat_index(s, flat_staff)
	if !p_ok {
		return {}, false
	}
	sys := layout.systems[sys_idx]
	space := layout.space
	staff_y := staff_y_in_system(layout, sys_idx, flat_staff)
	hx := sys.x
	hy := staff_y + space * 2.0

	if flat_staff == 0 {
		_, min_sys_y, max_sys_y, b_ok := compute_system_base_and_bounds_y(s, layout, sys_idx)
		if !b_ok {
			return {}, false
		}
		return Layout_Target {
				kind       = .System_Pos,
				page_idx   = sys.page_idx,
				sys_idx    = sys_idx,
				flat_staff = 0,
				part_idx   = part_idx,
				staff_idx  = staff_idx,
				x          = hx,
				y          = hy,
				min_x      = hx,
				max_x      = hx,
				min_y      = hy + (min_sys_y - sys.y),
				max_y      = hy + (max_sys_y - sys.y),
			},
			true
	}

	same_page_before := 0
	for k := sys_idx - 1; k >= 0; k -= 1 {
		if layout.systems[k].page_idx == sys.page_idx {
			same_page_before += 1
		}
		else {
			break
		}
	}
	mult := f32(same_page_before + 1)
	cur_raw_sp := effective_staff_gap_at(s, sys_idx, flat_staff)
	cur_eff_sp :=
		clamp(
			DEFAULT_STAFF_GAP_SPACES + cur_raw_sp,
			MIN_STAFF_GAP_SPACES,
			MAX_STAFF_GAP_SPACES,
		) -
		DEFAULT_STAFF_GAP_SPACES
	min_delta_sp := MIN_STAFF_GAP_SPACES - DEFAULT_STAFF_GAP_SPACES
	max_delta_sp := MAX_STAFF_GAP_SPACES - DEFAULT_STAFF_GAP_SPACES
	return Layout_Target {
			kind       = .Staff_Spacing,
			page_idx   = sys.page_idx,
			sys_idx    = sys_idx,
			flat_staff = flat_staff,
			part_idx   = part_idx,
			staff_idx  = staff_idx,
			x          = hx,
			y          = hy,
			min_x      = hx,
			max_x      = hx,
			min_y      = hy + (min_delta_sp - cur_eff_sp) * space,
			max_y      = hy + (max_delta_sp - cur_eff_sp) * space,
			norm_y     = mult,
		},
		true
}

layout_target_metrics :: proc(
	s: ^Score,
	layout: ^Score_Layout,
	atlas: ^layer.Glyph_Atlas,
	target: Layout_Target,
	text_atlas: ^layer.Glyph_Atlas = nil,
) -> (
	m: Layout_Target_Metrics,
	ok: bool,
) {
	space := layout.space
	switch target.kind {
	case .None:
		return {}, false
	case .Barline:
		if target.sys_idx < 0 || target.sys_idx >= layout.system_count {
			return {}, false
		}
		sys := layout.systems[target.sys_idx]
		bhy := barline_handle_y(sys.y, space)
		if target.measure_idx == -1 {
			if target.sys_idx != 0 {
				return {}, false
			}
			open_style, has_open := system_opening_barline(s, 0)
			_, _, open_cx := barline_geometry(
				has_open ? open_style : .Single_Thin,
				sys.music_x0 + space * 0.25,
				sys.x + sys.staff_w,
				space,
				false,
				true,
			)
			return Layout_Target_Metrics {
					cur_val = 0.0,
					default_val = 0.0,
					min_val = 0.0,
					max_val = 0.0,
					world_pos = {open_cx, bhy},
				},
				true
		}
		if target.measure_idx < sys.start_measure || target.measure_idx >= sys.end_measure {
			return {}, false
		}
		bar_x, bar_w := measure_x_and_w(layout, target.measure_idx)
		lo_x, hi_x := barline_drag_bounds(s, layout, atlas, target.sys_idx, target.measure_idx)
		bars_in_sys := f32(max(1, sys.end_measure - sys.start_measure))
		def_w :=
			layout.view_mode == .Scroll ? layout.base_bar_w : max(space * 4.0, (layout.staff_w - sys.header_w) / bars_in_sys)
		return Layout_Target_Metrics {
				cur_val = bar_w,
				default_val = def_w,
				min_val = max(0.0, lo_x - bar_x),
				max_val = max(0.0, hi_x - bar_x),
				world_pos = {bar_x + bar_w, bhy},
			},
			true
	case .Note_Handle:
		_, entry_ok := lookup_entry(
			s,
			target.part_idx,
			target.staff_idx,
			target.measure_idx,
			target.voice_idx,
			target.entry_idx,
		)
		if !entry_ok {
			return {}, false
		}
		sys_idx, sys_ok := find_system_index_for_measure(layout, target.measure_idx)
		if !sys_ok {
			return {}, false
		}
		flat_s, flat_ok := staff_flat_index(s, target.part_idx, target.staff_idx)
		if !flat_ok {
			return {}, false
		}
		staff_y := staff_y_in_system(layout, sys_idx, flat_s)
		staff := &s.parts[target.part_idx].staves[target.staff_idx]
		sm := &staff.measures[target.measure_idx]
		voice := &sm.voices[target.voice_idx]

		mf := compute_staff_measure_frame(
			s,
			layout,
			atlas,
			target.part_idx,
			target.staff_idx,
			sys_idx,
			target.measure_idx,
		)
		spans: [MAX_VOICE_ENTRIES]Entry_Span
		span_n := compute_voice_entry_spans(
			voice.entries[:],
			mf.notes_x0,
			mf.usable_w,
			space,
			mf.cap,
			staff.clef,
			mf.written_key,
			mf.d_to_written,
			mf.c_to_written,
			atlas,
			spans[:],
		)
		if target.entry_idx >= span_n {
			return {}, false
		}
		beam_stems: [MAX_VOICE_ENTRIES]Entry_Beam_Stem
		beam_segs: [MAX_BEAM_SEGMENTS]Beam_Segment
		compute_voice_beams(
			voice.entries[:span_n],
			spans[:span_n],
			sm.meta.time_sig,
			staff.clef,
			staff_y + layout.line_thick * 0.5,
			space,
			mf.d_to_written,
			mf.c_to_written,
			atlas,
			beam_stems[:span_n],
			beam_segs[:],
		)
		lo_x, hi_x := entry_drag_bounds(
			spans[:span_n],
			target.entry_idx,
			mf.notes_x0,
			mf.usable_w,
			space,
			voice.entries[:span_n],
		)
		def_spans: [MAX_VOICE_ENTRIES]Entry_Span
		compute_voice_entry_spans(
			voice.entries[:],
			mf.notes_x0,
			mf.usable_w,
			space,
			mf.cap,
			staff.clef,
			mf.written_key,
			mf.d_to_written,
			mf.c_to_written,
			atlas,
			def_spans[:],
			target.entry_idx,
		)
		def_x := def_spans[target.entry_idx].cx
		cx := spans[target.entry_idx].cx
		hy := entry_handle_y(
			&voice.entries[target.entry_idx],
			staff.clef,
			staff_y,
			layout.line_thick,
			space,
			mf.d_to_written,
			mf.c_to_written,
			beam_stems[target.entry_idx],
		)
		return Layout_Target_Metrics {
				cur_val = cx - mf.bar_x,
				default_val = def_x - mf.bar_x,
				min_val = lo_x - mf.bar_x,
				max_val = hi_x - mf.bar_x,
				world_pos = {cx, hy},
			},
			true
	case .Dynamic_Point, .Dynamic_Start, .Dynamic_End, .Dynamic_Body:
		dm_ptr, dm_ok := lookup_dynamic(s, target.part_idx, target.staff_idx, target.dynamic_idx)
		if !dm_ok || target.sys_idx < 0 || target.sys_idx >= layout.system_count {
			return {}, false
		}
		flat_s, flat_ok := staff_flat_index(s, target.part_idx, target.staff_idx)
		if !flat_ok {
			return {}, false
		}
		sys := layout.systems[target.sys_idx]
		staff_y := staff_y_in_system(layout, target.sys_idx, flat_s)
		staff := &s.parts[target.part_idx].staves[target.staff_idx]
		dg := compute_dynamic_system_geometry(
			s,
			layout,
			atlas,
			target.part_idx,
			target.staff_idx,
			target.sys_idx,
			staff_y,
			dm_ptr^,
			staff.dynamics[:],
		)
		if !dg.visible {
			return {}, false
		}
		sys_right_x := sys.x + sys.staff_w
		is_end := target.kind == .Dynamic_End
		cur_dx_pt := (is_end ? dm_ptr.end_dx : dm_ptr.start_dx) * space
		cur_dy_pt := dm_ptr.dy * space
		base_x := is_end ? dg.base_x1 : dg.base_x0
		min_dx := sys.x - base_x
		max_dx := (sys_right_x + space * 0.5) - base_x
		if target.kind == .Dynamic_Start && dg.ends_on_sys {
			max_dx = max(min_dx, (dg.x1 - space * 1.4) - base_x)
		}
		else if target.kind == .Dynamic_End && dg.starts_on_sys {
			min_dx = min(max_dx, (dg.x0 + space * 1.4) - base_x)
		}
		anchor_x := is_end ? dg.x1 : dg.x0
		return Layout_Target_Metrics {
				cur_val = cur_dx_pt,
				default_val = 0.0,
				min_val = min_dx,
				max_val = max_dx,
				has_y = true,
				cur_val_y = cur_dy_pt,
				default_val_y = 0.0,
				min_val_y = dg.min_y - dg.base_cy,
				max_val_y = dg.max_y - dg.base_cy,
				world_pos = {anchor_x, dg.handle_y},
			},
			true
	case .Phrase_Peak:
		pm_ptr, pm_ok := lookup_phrase(s, target.part_idx, target.staff_idx, target.phrase_idx)
		if !pm_ok || target.sys_idx < 0 || target.sys_idx >= layout.system_count {
			return {}, false
		}
		flat_s, flat_ok := staff_flat_index(s, target.part_idx, target.staff_idx)
		if !flat_ok {
			return {}, false
		}
		staff_y := staff_y_in_system(layout, target.sys_idx, flat_s)
		pg := compute_phrase_system_geometry(
			s,
			layout,
			atlas,
			target.part_idx,
			target.staff_idx,
			target.sys_idx,
			staff_y,
			pm_ptr^,
		)
		if !pg.visible || pg.is_portamento {
			return {}, false
		}
		return Layout_Target_Metrics {
				cur_val = pm_ptr.arch * space,
				default_val = 0.0,
				min_val = pg.min_arch_delta_pt,
				max_val = pg.max_arch_delta_pt,
				has_y = false,
				world_pos = {pg.peak_x, pg.peak_y},
			},
			true
	case .Tie_Peak:
		_, note_ptr, n_ok := lookup_note(
			s,
			target.part_idx,
			target.staff_idx,
			target.measure_idx,
			target.voice_idx,
			target.entry_idx,
			target.note_idx,
		)
		if !n_ok || (!note_ptr.tie_start && !note_ptr.tie_end) {
			return {}, false
		}
		flat_s, flat_ok := staff_flat_index(s, target.part_idx, target.staff_idx)
		if !flat_ok {
			return {}, false
		}
		sys_idx := target.sys_idx
		if sys_idx < 0 || sys_idx >= layout.system_count {
			found_sys, sys_ok := find_system_index_for_measure(layout, target.measure_idx)
			if !sys_ok {
				return {}, false
			}
			sys_idx = found_sys
		}
		sys := layout.systems[sys_idx]
		staff_y := staff_y_in_system(layout, sys_idx, flat_s)
		top_center_y := staff_y + layout.line_thick * 0.5
		staff := &s.parts[target.part_idx].staves[target.staff_idx]
		spans: [MAX_VOICE_ENTRIES]Entry_Span
		beam_stems: [MAX_VOICE_ENTRIES]Entry_Beam_Stem
		beam_segs: [MAX_BEAM_SEGMENTS]Beam_Segment
		tie_arcs: [MAX_MEASURE_TIE_ARCS]Tie_Arc_Geometry
		for m_idx in sys.start_measure ..< min(sys.end_measure, len(staff.measures)) {
			sm := &staff.measures[m_idx]
			if target.voice_idx < 0 || target.voice_idx >= len(sm.voices) {
				continue
			}
			mf := compute_staff_measure_frame(
				s,
				layout,
				atlas,
				target.part_idx,
				target.staff_idx,
				sys_idx,
				m_idx,
			)
			voice := &sm.voices[target.voice_idx]
			n := compute_voice_entry_spans(
				voice.entries[:],
				mf.notes_x0,
				mf.usable_w,
				space,
				mf.cap,
				staff.clef,
				mf.written_key,
				mf.d_to_written,
				mf.c_to_written,
				atlas,
				spans[:],
			)
			compute_voice_beams(
				voice.entries[:n],
				spans[:n],
				sm.meta.time_sig,
				staff.clef,
				top_center_y,
				space,
				mf.d_to_written,
				mf.c_to_written,
				atlas,
				beam_stems[:n],
				beam_segs[:],
			)
			arc_n := collect_voice_measure_tie_arcs(
				s,
				layout,
				atlas,
				target.part_idx,
				target.staff_idx,
				sys_idx,
				m_idx,
				target.voice_idx,
				mf,
				spans[:n],
				beam_stems[:n],
				top_center_y,
				tie_arcs[:],
			)
			for i in 0 ..< arc_n {
				arc := tie_arcs[i]
				if arc.measure_idx == target.measure_idx &&
				   arc.entry_idx == target.entry_idx &&
				   arc.note_idx == target.note_idx {
					return Layout_Target_Metrics {
							cur_val = note_ptr.tie_arch * space,
							default_val = 0.0,
							min_val = arc.min_arch_delta_pt,
							max_val = arc.max_arch_delta_pt,
							has_y = false,
							world_pos = {arc.peak_x, arc.peak_y},
						},
						true
				}
			}
		}
		return Layout_Target_Metrics {
				cur_val = note_ptr.tie_arch * space,
				default_val = 0.0,
				min_val = -space * 5.0,
				max_val = space * 5.0,
				has_y = false,
				world_pos = {target.x, target.y},
			},
			true
	case .Phrase_Start, .Phrase_End, .Phrase_Body:
		pm_ptr, pm_ok := lookup_phrase(s, target.part_idx, target.staff_idx, target.phrase_idx)
		if !pm_ok || target.sys_idx < 0 || target.sys_idx >= layout.system_count {
			return {}, false
		}
		flat_s, flat_ok := staff_flat_index(s, target.part_idx, target.staff_idx)
		if !flat_ok {
			return {}, false
		}
		sys := layout.systems[target.sys_idx]
		staff_y := staff_y_in_system(layout, target.sys_idx, flat_s)
		pg := compute_phrase_system_geometry(
			s,
			layout,
			atlas,
			target.part_idx,
			target.staff_idx,
			target.sys_idx,
			staff_y,
			pm_ptr^,
		)
		if !pg.visible {
			return {}, false
		}
		sys_right_x := sys.x + sys.staff_w
		is_end := target.kind == .Phrase_End
		cur_dx_pt := (is_end ? pm_ptr.end_dx : pm_ptr.start_dx) * space
		cur_dy_pt := pm_ptr.dy * space
		base_x := is_end ? pg.base_x1 : pg.base_x0
		base_y := is_end ? pg.base_y1 : pg.base_y0
		min_dx := sys.x - base_x
		max_dx := (sys_right_x + space * 0.5) - base_x
		if target.kind == .Phrase_Start && pg.ends_on_sys {
			max_dx = max(min_dx, (pg.x1 - space * 1.4) - base_x)
		}
		else if target.kind == .Phrase_End && pg.starts_on_sys {
			min_dx = min(max_dx, (pg.x0 + space * 1.4) - base_x)
		}
		anchor_x := is_end ? pg.x1 : pg.x0
		anchor_y := is_end ? pg.y1 : pg.y0
		return Layout_Target_Metrics {
				cur_val = cur_dx_pt,
				default_val = 0.0,
				min_val = min_dx,
				max_val = max_dx,
				has_y = true,
				cur_val_y = cur_dy_pt,
				default_val_y = 0.0,
				min_val_y = pg.min_y - base_y,
				max_val_y = pg.max_y - base_y,
				world_pos = {anchor_x, anchor_y},
			},
			true
	case .Title_Text,
	     .Subtitle_Text,
	     .Composer_Text,
	     .Part_Header_Text,
	     .Part_Label_Text,
	     .Tempo_Mark,
	     .Staff_Text_Mark,
	     .Page_Text_Mark,
	     .Lyric_Mark,
	     .Measure_Number,
	     .Rehearsal_Mark:
		tg := compute_text_layout_geometry(s, layout, atlas, text_atlas, target)
		if !tg.visible {
			return {}, false
		}
		off, off_ok := get_text_layout_offset(s, target)
		if !off_ok {
			return {}, false
		}
		return Layout_Target_Metrics {
				cur_val = off.x * space,
				default_val = 0.0,
				min_val = tg.min_dx,
				max_val = tg.max_dx,
				has_y = true,
				cur_val_y = off.y * space,
				default_val_y = 0.0,
				min_val_y = tg.min_dy,
				max_val_y = tg.max_dy,
				world_pos = {tg.handle_x, tg.handle_y},
			},
			true
	case .Margin_Left, .Margin_Right, .Margin_Top, .Margin_Bottom:
		cur_pt, def_pt, min_pt, max_pt, b_ok := page_margin_bounds_pt(s, layout, target.kind)
		mt, t_ok := compute_page_margin_target(s, layout, target.kind, target.page_idx)
		if !b_ok || !t_ok {
			return {}, false
		}
		return Layout_Target_Metrics {
				cur_val = cur_pt,
				default_val = def_pt,
				min_val = min_pt,
				max_val = max(min_pt, max_pt),
				has_y = false,
				world_pos = {mt.x, mt.y},
			},
			true
	case .System_Pos:
		base_y, min_sys_y, max_sys_y, b_ok := compute_system_base_and_bounds_y(
			s,
			layout,
			target.sys_idx,
		)
		st, t_ok := compute_staff_position_target(s, layout, target.sys_idx, 0)
		if !b_ok || !t_ok {
			return {}, false
		}
		cur_off_pt := layout.systems[target.sys_idx].y - base_y
		return Layout_Target_Metrics {
				cur_val = cur_off_pt,
				default_val = 0.0,
				min_val = min_sys_y - base_y,
				max_val = max(min_sys_y - base_y, max_sys_y - base_y),
				has_y = false,
				world_pos = {st.x, st.y},
			},
			true
	case .Staff_Spacing:
		st, t_ok := compute_staff_position_target(s, layout, target.sys_idx, target.flat_staff)
		if !t_ok || target.flat_staff <= 0 {
			return {}, false
		}
		cur_raw_sp := effective_staff_gap_at(s, target.sys_idx, target.flat_staff)
		cur_eff_sp :=
			clamp(
				DEFAULT_STAFF_GAP_SPACES + cur_raw_sp,
				MIN_STAFF_GAP_SPACES,
				MAX_STAFF_GAP_SPACES,
			) -
			DEFAULT_STAFF_GAP_SPACES
		min_pt := (MIN_STAFF_GAP_SPACES - DEFAULT_STAFF_GAP_SPACES) * space
		max_pt := (MAX_STAFF_GAP_SPACES - DEFAULT_STAFF_GAP_SPACES) * space
		return Layout_Target_Metrics {
				cur_val = cur_eff_sp * space,
				default_val = 0.0,
				min_val = min_pt,
				max_val = max_pt,
				has_y = false,
				world_pos = {st.x, st.y},
			},
			true
	case .Accidental, .Articulation_Mark:
		mg := compute_note_mark_layout_geometry(s, layout, atlas, target)
		if !mg.visible {
			return {}, false
		}
		off, off_ok := get_note_mark_layout_offset(s, target)
		if !off_ok {
			return {}, false
		}
		return Layout_Target_Metrics {
				cur_val = off.x * space,
				default_val = 0.0,
				min_val = mg.min_dx,
				max_val = mg.max_dx,
				has_y = true,
				cur_val_y = off.y * space,
				default_val_y = 0.0,
				min_val_y = mg.min_dy,
				max_val_y = mg.max_dy,
				world_pos = {mg.handle_x, mg.handle_y},
			},
			true
	}
	return {}, false
}
