package score

import "../layer"
import "../theory"

system_header_width :: proc(s: ^Score, atlas: ^layer.Glyph_Atlas, start_m: int) -> f32 {
	space := s.page.staff_space_pt
	em_size := space * 4.0
	fallback_w :=
		space * 0.8 + layer.glyph_advance(atlas, theory.SMUFL_G_CLEF, em_size) + space * 0.9
	max_w: f32 = 0.0
	p_lo, p_hi := visible_part_range(s)
	for p_idx in p_lo ..< p_hi {
		part := &s.parts[p_idx]
		for &staff in part.staves {
			w :=
				space * 0.8 +
				layer.glyph_advance(atlas, theory.clef_glyph(staff.clef), em_size) +
				space * 0.9
			if start_m < len(staff.measures) {
				meta := staff.measures[start_m].meta
				_, _, disp_key := theory.effective_transposition(
					part.transpose,
					meta.key_sig,
					!s.concert_pitch,
				)
				prev_ts := meta.time_sig
				prev_disp_key := disp_key
				if start_m > 0 {
					p_ts, p_ck := staff_measure_end_signatures(&staff.measures[start_m - 1])
					prev_ts = p_ts
					_, _, prev_disp_key = theory.effective_transposition(
						part.transpose,
						p_ck,
						!s.concert_pitch,
					)
				}
				if staff.clef != .Percussion {
					if start_m > 0 && disp_key == 0 && prev_disp_key != 0 {
						w += layer.key_sig_change_width(prev_disp_key, 0, space) + space * 0.6
					}
					else if disp_key != 0 {
						w += layer.key_sig_width(int(disp_key), space) + space * 0.6
					}
				}
				show_time := start_m == 0 || (start_m > 0 && meta.time_sig != prev_ts)
				if show_time {
					ts := meta.time_sig
					ts_w := max(
						layer.measure_time_num(atlas, ts.num, em_size),
						layer.measure_time_num(atlas, ts.den, em_size),
					)
					w += ts_w + space * 1.4
				}
			}
			max_w = max(max_w, w)
		}
	}
	return max_w > 0.0 ? max_w : fallback_w
}

min_measure_width :: proc(
	s: ^Score,
	layout: ^Score_Layout,
	atlas: ^layer.Glyph_Atlas,
	sys_idx, m_idx: int,
) -> f32 {
	if sys_idx < 0 || sys_idx >= layout.system_count {
		return layout.space * 4.5
	}
	sys := layout.systems[sys_idx]
	bar_x, bar_w := measure_x_and_w(layout, m_idx)
	left_inset, right_inset := measure_barline_insets(
		s,
		m_idx,
		sys.start_measure,
		sys.end_measure,
		layout.space,
	)
	max_sig: f32 = 0.0
	disp_transposed := !s.concert_pitch
	p_lo, p_hi := visible_part_range(s)
	for p_idx in p_lo ..< p_hi {
		part := &s.parts[p_idx]
		for &staff in part.staves {
			nx, _ := staff_measure_notes_bounds(
				&staff,
				m_idx,
				sys.start_measure,
				bar_x,
				bar_w,
				layout.space,
				part.transpose.diatonic,
				part.transpose.chromatic,
				disp_transposed,
				atlas,
				right_inset,
				left_inset,
			)
			max_sig = max(max_sig, nx - bar_x)
			if m_idx >= 0 && m_idx < len(staff.measures) {
				sm := &staff.measures[m_idx]
				for &v in sm.voices {
					for verse in 0 ..< theory.MAX_LYRIC_VERSES {
						lyr_w: f32 = 0.0
						for &e in v.entries {
							if e.is_grace || len(e.notes) == 0 {
								continue
							}
							if syl_ptr, ok := theory.entry_lyric_for_verse(&e, verse);
							   ok && len(syl_ptr.text) > 0 {
								lyr_w += f32(len(syl_ptr.text)) * layout.space * 0.92 + layout.space * 1.15
							}
						}
						if lyr_w > 0.0 {
							max_sig = max(max_sig, (nx - bar_x) + max(0.0, lyr_w - layout.space * 3.0))
						}
					}
				}
			}
		}
	}
	return max(layout.space * 4.5, max_sig + right_inset + layout.space * 4.0)
}

@(private = "file")
compute_system_staff_offsets :: proc(
	s: ^Score,
	sys_idx, total_staves: int,
	staff_h, staff_step_y, space: f32,
	use_sys_overrides: bool,
) -> (
	offs: [MAX_STAVES]f32,
	sys_h: f32,
) {
	cur_staff_off: f32 = 0.0
	clamped_staves := min(max(1, total_staves), MAX_STAVES)
	for flat_s in 0 ..< clamped_staves {
		offs[flat_s] = cur_staff_off
		if flat_s + 1 < clamped_staves {
			gap_delta :=
				use_sys_overrides ? effective_staff_gap_at(s, sys_idx, flat_s + 1) : active_staff_gap_at(s, flat_s + 1)
			eff_gap_sp := clamp(
				DEFAULT_STAFF_GAP_SPACES + gap_delta,
				MIN_STAFF_GAP_SPACES,
				MAX_STAFF_GAP_SPACES,
			)
			cur_staff_off += staff_h + eff_gap_sp * space
		}
	}
	sys_h = offs[clamped_staves - 1] + staff_h
	if total_staves > MAX_STAVES {
		sys_h += f32(total_staves - MAX_STAVES) * staff_step_y
	}
	return offs, sys_h
}

compute_score_layout_mode :: proc(
	s: ^Score,
	atlas: ^layer.Glyph_Atlas,
	view_mode: View_Mode,
) -> Score_Layout {
	page := s.page
	space := page.staff_space_pt
	staff_w := max(space * 12.0, page.width_pt - page.margin_left - page.margin_right)
	line_thick: f32 = max(0.6, space * 0.12)
	staff_h := 4.0 * space + line_thick
	staff_step_y := staff_h + space * DEFAULT_STAFF_GAP_SPACES

	total_staves := max(1, total_staff_count(s))
	staff_y_off, system_h := compute_system_staff_offsets(
		s,
		0,
		total_staves,
		staff_h,
		staff_step_y,
		space,
		false,
	)
	system_gap := space * 8.5
	system_step_y := system_h + system_gap

	total_measures := max(1, measure_count(s))
	_, is_iso := isolated_part_index(s)
	has_headers := len(s.title) > 0 || len(s.subtitle) > 0 || len(s.composer) > 0 || is_iso
	top_offset: f32 = has_headers ? 60.0 : 48.0
	first_staff_y := page.margin_top + top_offset

	open_header_w := system_header_width(s, atlas, 0)
	base_bar_w := max(space * 10.0, (staff_w - open_header_w) / f32(DEFAULT_BARS_PER_SYSTEM))

	is_horiz := view_mode == .Page_Horizontal
	page_step_x: f32 = is_horiz ? (page.width_pt + layer.PAGE_GAP_PT) : 0.0
	page_step_y: f32 = (view_mode == .Page_Vertical) ? (page.height_pt + layer.PAGE_GAP_PT) : 0.0

	layout := Score_Layout {
		view_mode      = view_mode,
		staff_w        = staff_w,
		base_bar_w     = base_bar_w,
		space          = space,
		line_thick     = line_thick,
		staff_h        = staff_h,
		staff_step_y   = staff_step_y,
		system_h       = system_h,
		system_step_y  = system_step_y,
		first_staff_y  = first_staff_y,
		total_staves   = total_staves,
		total_measures = total_measures,
		page_count     = 1,
		sheet_w        = page.width_pt,
		sheet_h        = page.height_pt,
		page_step_x    = page_step_x,
		page_step_y    = page_step_y,
		canvas_w       = page.width_pt,
		canvas_h       = page.height_pt,
		staff_y_off    = staff_y_off,
	}

	m_weights := active_measure_weights(s)
	sys_y_offs := active_sys_y_offsets(s)

	if view_mode == .Scroll {
		sys_x := page.margin_left
		music_x0 := sys_x + open_header_w
		sys0_off_pt := (len(sys_y_offs) > 0 ? sys_y_offs[0] : 0.0) * space
		sys0_y := max(8.0, first_staff_y + sys0_off_pt)
		m_limit := min(total_measures, MAX_MEASURES)
		cur_bar_x := music_x0
		for m in 0 ..< m_limit {
			w_m := (m < len(m_weights) && m_weights[m] > 0.0) ? m_weights[m] : 1.0
			bw := max(space * 4.5, base_bar_w * w_m)
			layout.measure_x[m] = cur_bar_x
			layout.measure_w[m] = bw
			cur_bar_x += bw
		}
		sys0_offs, sys0_h := compute_system_staff_offsets(
			s,
			0,
			total_staves,
			staff_h,
			staff_step_y,
			space,
			true,
		)
		layout.staff_y_off = sys0_offs
		layout.system_h = sys0_h
		layout.system_step_y = sys0_h + system_gap
		total_music_w := max(space * 4.5, cur_bar_x - music_x0)
		sys_staff_w := open_header_w + total_music_w
		layout.systems[0] = System_Layout {
			page_idx      = 0,
			start_measure = 0,
			end_measure   = total_measures,
			page_x        = 0.0,
			x             = sys_x,
			y             = sys0_y,
			header_w      = open_header_w,
			music_x0      = music_x0,
			staff_w       = sys_staff_w,
			measure_w     = total_music_w / f32(max(1, total_measures)),
			system_h      = sys0_h,
			staff_y_off   = sys0_offs,
		}
		layout.system_count = 1

		cur_bar_x = music_x0
		for m in 0 ..< m_limit {
			min_m := min_measure_width(s, &layout, atlas, 0, m)
			if layout.measure_w[m] < min_m {
				layout.measure_w[m] = min_m
			}
			layout.measure_x[m] = cur_bar_x
			cur_bar_x += layout.measure_w[m]
		}
		total_music_w = max(space * 4.5, cur_bar_x - music_x0)
		sys_staff_w = open_header_w + total_music_w
		layout.systems[0].staff_w = sys_staff_w
		layout.systems[0].measure_w = total_music_w / f32(max(1, total_measures))

		layout.sheet_w = page.margin_left + sys_staff_w + page.margin_right
		layout.sheet_h = max(
			space * 32.0,
			sys0_y + sys0_h + max(page.margin_bottom, space * 6.0),
		)
		layout.canvas_w = layout.sheet_w
		layout.canvas_h = layout.sheet_h
		return layout
	}

	breaks := active_breaks(s)
	sys_widths := active_sys_widths(s)

	sys_start := 0
	cur_page := 0
	sys_on_page := 0

	for sys_start < total_measures && layout.system_count < MAX_SYSTEMS {
		sys_end := sys_start + 1
		for sys_end < total_measures {
			brk := sys_end < len(breaks) ? breaks[sys_end] : .Auto
			if brk == .Force_Next {
				break
			}
			if brk == .Auto && (sys_end - sys_start) >= DEFAULT_BARS_PER_SYSTEM {
				break
			}
			sys_end += 1
		}

		sys_idx := layout.system_count
		sys_offs, cur_sys_h := compute_system_staff_offsets(
			s,
			sys_idx,
			total_staves,
			staff_h,
			staff_step_y,
			space,
			true,
		)
		off_pt := (sys_idx < len(sys_y_offs) ? sys_y_offs[sys_idx] : 0.0) * space
		page_y := f32(cur_page) * page_step_y
		page_bottom := page_y + page.height_pt - page.margin_bottom
		base_y := (cur_page == 0) ? first_staff_y : (page_y + page.margin_top)
		min_y_on_page := page_y + 8.0
		if sys_on_page > 0 {
			prev_sys_y := layout.systems[sys_idx - 1].y
			prev_sys_h := layout.systems[sys_idx - 1].system_h
			base_y = prev_sys_y + prev_sys_h + system_gap
			min_y_on_page = prev_sys_y + prev_sys_h + MIN_SYSTEM_CLEARANCE_SPACES * space
		}
		cur_y := max(min_y_on_page, base_y + off_pt)
		if sys_on_page > 0 && cur_y + cur_sys_h > page_bottom {
			cur_page += 1
			page_y = f32(cur_page) * page_step_y
			page_bottom = page_y + page.height_pt - page.margin_bottom
			base_y = page_y + page.margin_top
			min_y_on_page = page_y + 8.0
			cur_y = max(min_y_on_page, base_y + off_pt)
			sys_on_page = 0
		}
		if sys_on_page == 0 {
			max_first_y := max(
				base_y,
				page_y + page.height_pt - max(MIN_PAGE_MARGIN_PT, page.margin_bottom * 0.25) - cur_sys_h,
			)
			cur_y = min(cur_y, max_first_y)
		}

		page_x := f32(cur_page) * page_step_x
		sys_x := page_x + page.margin_left
		header_w := system_header_width(s, atlas, sys_start)
		music_x0 := sys_x + header_w
		bars_in_sys := max(1, sys_end - sys_start)
		sys_ratio: f32 = 1.0
		if sys_idx < len(sys_widths) && sys_widths[sys_idx] > 0.0 {
			sys_ratio = clamp(sys_widths[sys_idx], 0.05, 1.0)
		}
		min_sys_w := min(staff_w, header_w + f32(bars_in_sys) * space * 4.5)
		sys_staff_w := clamp(staff_w * sys_ratio, min_sys_w, staff_w)
		avail_music_w := max(f32(bars_in_sys) * space * 4.0, sys_staff_w - header_w)
		measure_w := avail_music_w / f32(bars_in_sys)

		weight_sum: f32 = 0.0
		for m in sys_start ..< sys_end {
			w_m := (m < len(m_weights) && m_weights[m] > 0.0) ? m_weights[m] : 1.0
			weight_sum += w_m
		}
		if weight_sum <= 0.0 {
			weight_sum = f32(bars_in_sys)
		}

		min_bar_w := min(space * 4.0, avail_music_w / f32(bars_in_sys))
		clamped_sum: f32 = 0.0
		free_sum: f32 = 0.0
		for m in sys_start ..< min(sys_end, MAX_MEASURES) {
			w_m := (m < len(m_weights) && m_weights[m] > 0.0) ? m_weights[m] : 1.0
			raw_w := avail_music_w * (w_m / weight_sum)
			if raw_w < min_bar_w {
				layout.measure_w[m] = min_bar_w
				clamped_sum += min_bar_w
			}
			else {
				layout.measure_w[m] = raw_w
				free_sum += raw_w
			}
		}
		if clamped_sum > 0.0 && free_sum > 0.001 {
			rem_w := max(0.0, avail_music_w - clamped_sum)
			scale := rem_w / free_sum
			for m in sys_start ..< min(sys_end, MAX_MEASURES) {
				if layout.measure_w[m] > min_bar_w {
					layout.measure_w[m] *= scale
				}
			}
		}

		cur_bar_x := music_x0
		for m in sys_start ..< min(sys_end, MAX_MEASURES) {
			layout.measure_x[m] = cur_bar_x
			cur_bar_x += layout.measure_w[m]
		}

		layout.systems[layout.system_count] = System_Layout {
			page_idx      = cur_page,
			start_measure = sys_start,
			end_measure   = sys_end,
			page_x        = page_x,
			x             = sys_x,
			y             = cur_y,
			header_w      = header_w,
			music_x0      = music_x0,
			staff_w       = sys_staff_w,
			measure_w     = measure_w,
			system_h      = cur_sys_h,
			staff_y_off   = sys_offs,
		}
		layout.system_count += 1
		sys_on_page += 1
		sys_start = sys_end
	}

	layout.page_count = max(1, cur_page + 1)
	layout.canvas_w = page.width_pt + f32(layout.page_count - 1) * page_step_x
	layout.canvas_h = page.height_pt + f32(layout.page_count - 1) * page_step_y
	return layout
}

compute_score_layout :: proc(s: ^Score, atlas: ^layer.Glyph_Atlas) -> Score_Layout {
	return compute_score_layout_mode(s, atlas, s.view_mode)
}

fit_score_camera :: proc(s: ^Score, layout: ^Score_Layout, win_w, win_h: f32) -> layer.Camera {
	focus_w := s.page.width_pt
	focus_h := layout.view_mode == .Scroll ? layout.sheet_h : s.page.height_pt
	return layer.fit_camera_to_canvas(
		focus_w,
		focus_h,
		layout.canvas_w,
		layout.canvas_h,
		win_w,
		win_h,
	)
}

barline_drag_bounds :: proc(
	s: ^Score,
	layout: ^Score_Layout,
	atlas: ^layer.Glyph_Atlas,
	sys_idx, m_idx: int,
) -> (
	lo_x, hi_x: f32,
) {
	if sys_idx < 0 || sys_idx >= layout.system_count {
		return 0.0, 0.0
	}
	sys := layout.systems[sys_idx]
	bar_x, bar_w := measure_x_and_w(layout, m_idx)
	right_bar_x := bar_x + bar_w
	min_cur := min_measure_width(s, layout, atlas, sys_idx, m_idx)

	if layout.view_mode == .Scroll {
		lo_x = min(right_bar_x, bar_x + min_cur)
		hi_x = max(right_bar_x, bar_x + max(min_cur, layout.base_bar_w * 6.0))
		return lo_x, hi_x
	}

	if m_idx + 1 < sys.end_measure {
		_, next_w := measure_x_and_w(layout, m_idx + 1)
		pair_right_x := right_bar_x + next_w
		min_next := min_measure_width(s, layout, atlas, sys_idx, m_idx + 1)
		lo_x = min(right_bar_x, bar_x + min_cur)
		hi_x = max(right_bar_x, pair_right_x - min_next)
		if lo_x > hi_x {
			lo_x = right_bar_x
			hi_x = right_bar_x
		}
		return lo_x, hi_x
	}

	lo_x = min(right_bar_x, bar_x + min_cur)
	hi_x = max(right_bar_x, sys.x + layout.staff_w)
	return lo_x, hi_x
}

playhead_world_geometry :: proc(
	s: ^Score,
	layout: ^Score_Layout,
	atlas: ^layer.Glyph_Atlas,
	measure_idx: int,
	beat_frac: f32,
) -> (
	sys_idx: int,
	x: f32,
	ok: bool,
) {
	if measure_idx < 0 || measure_idx >= layout.total_measures {
		return -1, 0.0, false
	}
	found_idx, sys_ok := find_system_index_for_measure(layout, measure_idx)
	if !sys_ok {
		return -1, 0.0, false
	}
	found_sys := layout.systems[found_idx]
	bar_x, bar_w := measure_x_and_w(layout, measure_idx)
	left_inset, right_inset := measure_barline_insets(
		s,
		measure_idx,
		found_sys.start_measure,
		found_sys.end_measure,
		layout.space,
	)
	notes_x0 := bar_x + left_inset
	disp_transposed := !s.concert_pitch
	p_lo, p_hi := visible_part_range(s)
	for p_idx in p_lo ..< p_hi {
		part := &s.parts[p_idx]
		for &staff in part.staves {
			nx, _ := staff_measure_notes_bounds(
				&staff,
				measure_idx,
				found_sys.start_measure,
				bar_x,
				bar_w,
				layout.space,
				part.transpose.diatonic,
				part.transpose.chromatic,
				disp_transposed,
				atlas,
				right_inset,
				left_inset,
			)
			notes_x0 = max(notes_x0, nx)
		}
	}
	usable_w := max(layout.space * 2.0, (bar_x + bar_w - right_inset) - notes_x0)
	frac := clamp(beat_frac, 0.0, 1.0)
	return found_idx, beat_frac_to_x(notes_x0, usable_w, layout.space, frac, 1.0), true
}

compute_staff_measure_frame :: proc(
	s: ^Score,
	layout: ^Score_Layout,
	atlas: ^layer.Glyph_Atlas,
	part_idx, staff_idx, sys_idx, m_idx: int,
) -> Staff_Measure_Frame {
	sys := layout.systems[sys_idx]
	part := &s.parts[part_idx]
	staff := &part.staves[staff_idx]
	bar_x, bar_w := measure_x_and_w(layout, m_idx)
	left_inset, right_inset := measure_barline_insets(
		s,
		m_idx,
		sys.start_measure,
		sys.end_measure,
		layout.space,
	)
	disp_transposed := !s.concert_pitch
	notes_x0, usable_w := staff_measure_notes_bounds(
		staff,
		m_idx,
		sys.start_measure,
		bar_x,
		bar_w,
		layout.space,
		part.transpose.diatonic,
		part.transpose.chromatic,
		disp_transposed,
		atlas,
		right_inset,
		left_inset,
	)
	key_sig: i8 = 0
	cap := theory.Rational{4, 4}
	if m_idx >= 0 && m_idx < len(staff.measures) {
		meta := staff.measures[m_idx].meta
		key_sig = meta.key_sig
		cap = theory.measure_capacity(meta)
	}
	d_to_written, c_to_written, written_key := theory.effective_transposition(
		part.transpose,
		key_sig,
		disp_transposed,
	)
	return Staff_Measure_Frame {
		bar_x = bar_x,
		bar_w = bar_w,
		left_inset = left_inset,
		right_inset = right_inset,
		notes_x0 = notes_x0,
		usable_w = usable_w,
		d_to_written = d_to_written,
		c_to_written = c_to_written,
		written_key = written_key,
		cap = cap,
	}
}

staff_beat_to_world_x :: proc(
	s: ^Score,
	layout: ^Score_Layout,
	atlas: ^layer.Glyph_Atlas,
	part_idx, staff_idx, sys_idx, m_idx: int,
	beat: theory.Rational,
	is_end_anchor: bool = false,
) -> f32 {
	if sys_idx < 0 ||
	   sys_idx >= layout.system_count ||
	   part_idx < 0 ||
	   part_idx >= len(s.parts) ||
	   staff_idx < 0 ||
	   staff_idx >= len(s.parts[part_idx].staves) {
		return 0.0
	}
	staff := &s.parts[part_idx].staves[staff_idx]
	mf := compute_staff_measure_frame(s, layout, atlas, part_idx, staff_idx, sys_idx, m_idx)
	if m_idx < 0 || m_idx >= len(staff.measures) {
		return mf.notes_x0 + layout.space * 1.5
	}
	sm := &staff.measures[m_idx]
	if is_end_anchor && theory.rational_cmp(beat, mf.cap) >= 0 {
		return max(
			mf.notes_x0 + layout.space,
			(mf.bar_x + mf.bar_w - mf.right_inset) - layout.space * 0.45,
		)
	}

	if len(sm.voices) > 0 && len(sm.voices[0].entries) > 0 {
		entries := sm.voices[0].entries[:]
		spans: [MAX_VOICE_ENTRIES]Entry_Span
		span_n := compute_voice_entry_spans(
			entries,
			mf.notes_x0,
			mf.usable_w,
			layout.space,
			mf.cap,
			staff.clef,
			mf.written_key,
			mf.d_to_written,
			mf.c_to_written,
			atlas,
			spans[:],
		)
		cur_off := theory.Rational{0, 1}
		for e_idx in 0 ..< span_n {
			if !entries[e_idx].is_grace {
				if theory.rational_cmp(cur_off, beat) == 0 {
					return spans[e_idx].cx
				}
				cur_off = theory.rational_add(cur_off, entries[e_idx].duration)
			}
		}
		for e_idx in 0 ..< span_n {
			if entries[e_idx].is_grace &&
			   entries[e_idx].grace_anchor == .None &&
			   theory.rational_cmp(entries[e_idx].grace_beat, beat) == 0 {
				return spans[e_idx].cx
			}
		}
		used := theory.voice_duration_sum(entries)
		eff_cap := theory.rational_cmp(used, mf.cap) > 0 ? used : mf.cap
		return beat_to_x(mf.notes_x0, mf.usable_w, layout.space, beat, eff_cap)
	}

	return beat_to_x(mf.notes_x0, mf.usable_w, layout.space, beat, mf.cap)
}
