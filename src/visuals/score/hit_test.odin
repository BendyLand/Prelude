package score

import "../layer"
import "../theory"

hit_test_measure :: proc(
	s: ^Score,
	layout: ^Score_Layout,
	world_pos: [2]f32,
	atlas: ^layer.Glyph_Atlas = nil,
) -> Selection {
	space := layout.space
	pad_above := space * 2.1
	pad_below := space * 3.35
	hit_sys := -1
	hit_flat_staff := -1
	hit_measure := -1
	for s_i in 0 ..< layout.system_count {
		sys := layout.systems[s_i]
		if world_pos.x < sys.music_x0 || world_pos.x > sys.x + sys.staff_w {
			continue
		}
		m_hit := -1
		for m in sys.start_measure ..< sys.end_measure {
			bx, bw := measure_x_and_w(layout, m)
			if world_pos.x >= bx && world_pos.x <= bx + bw {
				m_hit = m
				break
			}
		}
		if m_hit < 0 || m_hit >= sys.end_measure {
			continue
		}
		flat_s := 0
		p_lo, p_hi := visible_part_range(s)
		for p_idx in p_lo ..< p_hi {
			part := &s.parts[p_idx]
			for &staff in part.staves {
				cur_y := staff_y_in_system(layout, s_i, flat_s)
				if m_hit < len(staff.measures) &&
				   world_pos.y >= cur_y - pad_above &&
				   world_pos.y <= cur_y + layout.staff_h + pad_below {
					hit_sys = s_i
					hit_flat_staff = flat_s
					hit_measure = m_hit
					break
				}
				flat_s += 1
			}
			if hit_sys >= 0 {
				break
			}
		}
		if hit_sys >= 0 {
			break
		}
	}
	if hit_sys < 0 {
		return {}
	}

	beats: [MAX_MEASURE_DIVISIONS]theory.Rational
	xs: [MAX_MEASURE_DIVISIONS]f32
	div_cnt := compute_measure_division_beats(
		s,
		hit_measure,
		hit_flat_staff,
		hit_flat_staff,
		beats[:],
	)
	compute_measure_division_xs(
		s,
		layout,
		atlas,
		hit_sys,
		hit_measure,
		hit_flat_staff,
		hit_flat_staff,
		beats[:div_cnt + 1],
		xs[:div_cnt + 1],
	)
	chosen := max(0, div_cnt - 1)
	for d in 0 ..< div_cnt {
		if world_pos.x <= xs[d + 1] {
			chosen = d
			break
		}
	}
	return Selection {
		active = true,
		start_staff = hit_flat_staff,
		end_staff = hit_flat_staff,
		start_measure = hit_measure,
		end_measure = hit_measure,
		start_beat = beats[chosen],
		end_beat = beats[chosen + 1],
	}
}

select_measures_in_rect :: proc(
	s: ^Score,
	layout: ^Score_Layout,
	rx, ry, rw, rh: f32,
	atlas: ^layer.Glyph_Atlas = nil,
) -> Selection {
	world_r := layer.Rect {
		x = rx,
		y = ry,
		w = max(rw, 0.1),
		h = max(rh, 0.1),
	}
	space := layout.space
	pad_above := space * 0.4
	pad_below := space * 2.8

	// Pass 1: find all staves overlapped by the marquee rectangle
	found_staff := false
	min_s := max(int)
	max_s := -1
	for sys_idx in 0 ..< layout.system_count {
		sys := layout.systems[sys_idx]
		sys_rect := layer.Rect {
			x = sys.music_x0,
			y = sys.y - pad_above,
			w = max(0.0, (sys.x + sys.staff_w) - sys.music_x0),
			h = system_height_at(layout, sys_idx) + pad_above + pad_below,
		}
		if !layer.rects_overlap(world_r, sys_rect) {
			continue
		}
		flat_s := 0
		p_lo, p_hi := visible_part_range(s)
		for p_idx in p_lo ..< p_hi {
			part := &s.parts[p_idx]
			for &staff in part.staves {
				staff_y := staff_y_in_system(layout, sys_idx, flat_s)
				for m_idx in sys.start_measure ..< min(sys.end_measure, len(staff.measures)) {
					bx, bw := measure_x_and_w(layout, m_idx)
					bar_r := layer.Rect {
						x = bx,
						y = staff_y - pad_above,
						w = bw,
						h = layout.staff_h + pad_above + pad_below,
					}
					if layer.rects_overlap(world_r, bar_r) {
						found_staff = true
						min_s = min(min_s, flat_s)
						max_s = max(max_s, flat_s)
						break
					}
				}
				flat_s += 1
			}
		}
	}
	if !found_staff {
		return {}
	}

	// Pass 2: subdivide each overlapped measure using the finest union division across [min_s, max_s]
	found_div := false
	min_m := max(int)
	min_beat := theory.Rational{0, 1}
	max_m := -1
	max_beat := theory.Rational{0, 1}
	beats: [MAX_MEASURE_DIVISIONS]theory.Rational
	xs: [MAX_MEASURE_DIVISIONS]f32

	for sys_idx in 0 ..< layout.system_count {
		sys := layout.systems[sys_idx]
		band_y0 := staff_y_in_system(layout, sys_idx, min_s) - pad_above
		band_y1 := staff_y_in_system(layout, sys_idx, max_s) + layout.staff_h + pad_below
		if world_r.y + world_r.h <= band_y0 || world_r.y >= band_y1 {
			continue
		}
		for m_idx in sys.start_measure ..< sys.end_measure {
			bx, bw := measure_x_and_w(layout, m_idx)
			if world_r.x + world_r.w <= bx || world_r.x >= bx + bw {
				continue
			}
			div_cnt := compute_measure_division_beats(s, m_idx, min_s, max_s, beats[:])
			compute_measure_division_xs(
				s,
				layout,
				atlas,
				sys_idx,
				m_idx,
				min_s,
				max_s,
				beats[:div_cnt + 1],
				xs[:div_cnt + 1],
			)
			for d in 0 ..< div_cnt {
				if world_r.x + world_r.w > xs[d] && world_r.x < xs[d + 1] {
					if !found_div || compare_dynamic_pos(m_idx, beats[d], min_m, min_beat) < 0 {
						min_m = m_idx
						min_beat = beats[d]
					}
					if !found_div ||
					   compare_dynamic_pos(m_idx, beats[d + 1], max_m, max_beat) > 0 {
						max_m = m_idx
						max_beat = beats[d + 1]
					}
					found_div = true
				}
			}
		}
	}
	if !found_div {
		return {}
	}
	return Selection {
		active = true,
		start_staff = min_s,
		end_staff = max_s,
		start_measure = min_m,
		end_measure = max_m,
		start_beat = min_beat,
		end_beat = max_beat,
	}
}

resolve_grace_note_target :: proc(
	s: ^Score,
	layout: ^Score_Layout,
	atlas: ^layer.Glyph_Atlas,
	mf: Staff_Measure_Frame,
	part_idx, staff_idx, measure_idx: int,
	staff_y, top_center_y: f32,
	raw_staff_step: int,
	tool_dur: theory.Note_Kind,
	is_dotted: bool,
	acc_override: theory.Accidental_Override,
	grace_free: bool,
	entries: []theory.Entry,
	spans: []Entry_Span,
	span_n: int,
	world_pos: [2]f32,
) -> Note_Target {
	space := layout.space
	half_space := space * 0.5
	g_scale := theory.GRACE_SCALE
	g_space := space * g_scale
	g_em := g_space * 4.0
	staff := &s.parts[part_idx].staves[staff_idx]
	notes_x0, usable_w := mf.notes_x0, mf.usable_w
	d_to_written, c_to_written, written_key := mf.d_to_written, mf.c_to_written, mf.written_key
	cap := mf.cap
	used := theory.voice_duration_sum(entries)
	effective_cap := theory.rational_cmp(used, cap) > 0 ? used : cap
	req_dur := theory.note_kind_to_rational(tool_dur, is_dotted)
	staff_step := raw_staff_step

	grace_neighbor_limit :: proc(spans: []Entry_Span, span_n, e_idx: int) -> f32 {
		ecx := spans[e_idx].cx
		lim := max(f32)
		if e_idx > 0 {
			lim = min(lim, abs(ecx - spans[e_idx - 1].cx) * 0.46)
		}
		if e_idx + 1 < span_n {
			lim = min(lim, abs(spans[e_idx + 1].cx - ecx) * 0.46)
		}
		return lim
	}

	// 1. Direct lock-on to an already-placed grace notehead or grace chord column
	hit_grace_idx := -1
	locked_note_idx := -1
	locked_note_cx: f32 = 0.0
	best_dist_sq := max(f32)
	for e_idx in 0 ..< span_n {
		if !entries[e_idx].is_grace || len(entries[e_idx].notes) == 0 {
			continue
		}
		ecx := spans[e_idx].cx
		nlim := grace_neighbor_limit(spans, span_n, e_idx)
		cl := layer.compute_entry_chord_layout(
			atlas,
			&entries[e_idx],
			staff.clef,
			nil,
			ecx,
			top_center_y,
			space,
			d_to_written,
			c_to_written,
		)
		note_rx := min(max(space * 0.44, cl.head_w * 0.62), nlim)
		for n_idx in 0 ..< cl.note_count {
			np := cl.notes[n_idx]
			dx := abs(world_pos.x - np.note_cx)
			if dx > note_rx {
				continue
			}
			dy := abs(world_pos.y - np.cy)
			if dy <= space * 0.48 {
				dist_sq := dx * dx + dy * dy
				if dist_sq < best_dist_sq {
					best_dist_sq = dist_sq
					hit_grace_idx = e_idx
					locked_note_idx = n_idx
					locked_note_cx = np.note_cx
					staff_step = np.staff_step
				}
			}
		}
	}

	in_staff_y :=
		world_pos.y >= staff_y - space * 3.4 &&
		world_pos.y <= staff_y + layout.staff_h + space * 3.4

	if hit_grace_idx < 0 && in_staff_y {
		best_col_dx := max(f32)
		for e_idx in 0 ..< span_n {
			if !entries[e_idx].is_grace || len(entries[e_idx].notes) == 0 {
				continue
			}
			ecx := spans[e_idx].cx
			dx := abs(world_pos.x - ecx)
			nlim := grace_neighbor_limit(spans, span_n, e_idx)
			ekind, _ := theory.classify_duration(entries[e_idx].duration)
			head_w := layer.glyph_advance(atlas, theory.notehead_glyph(ekind), g_em)
			col_rx := min(max(space * 0.34, head_w * 0.46), nlim)
			if dx <= col_rx && dx < best_col_dx {
				best_col_dx = dx
				hit_grace_idx = e_idx
			}
		}
	}

	populate_target_pitch :: proc(
		target: ^Note_Target,
		clef: theory.Clef,
		written_key: i8,
		entries: []theory.Entry,
		stop_idx: int,
		d_to_written, c_to_written: int,
		acc_override: theory.Accidental_Override,
	) -> i8 {
		bar_acc := theory.accidental_state_before(
			written_key,
			entries,
			stop_idx,
			d_to_written,
			c_to_written,
		)
		base_written := theory.staff_step_to_pitch(target.staff_step, clef, 0)
		oct := clamp(int(base_written.octave), 0, len(bar_acc.active) - 1)
		active_alter := bar_acc.active[oct][base_written.step]
		acc_alters := [theory.Accidental_Override]i8 {
			.None    = active_alter,
			.Flat    = -1,
			.Natural = 0,
			.Sharp   = 1,
		}
		written_alter := acc_alters[acc_override]
		target.written_pitch = theory.Pitch {
			step   = base_written.step,
			octave = base_written.octave,
			alter  = written_alter,
		}
		target.pitch = theory.transpose_pitch(target.written_pitch, -d_to_written, -c_to_written)
		target.draw_acc = written_alter != active_alter
		return active_alter
	}

	entry_mid_cy :: proc(
		entry: ^theory.Entry,
		clef: theory.Clef,
		top_center_y, half_space: f32,
		d_to_written, c_to_written: int,
	) -> f32 {
		if len(entry.notes) == 0 {
			return top_center_y + 4.0 * half_space
		}
		min_st := max(int)
		max_st := min(int)
		for note in entry.notes {
			wp := theory.transpose_pitch(note.pitch, d_to_written, c_to_written)
			st := theory.pitch_to_staff_step(wp, clef)
			min_st = min(min_st, st)
			max_st = max(max_st, st)
		}
		return top_center_y + f32(min_st + max_st) * 0.5 * half_space
	}

	target := Note_Target {
		part_idx         = part_idx,
		staff_idx        = staff_idx,
		measure_idx      = measure_idx,
		match_note_idx   = -1,
		top_center_y     = top_center_y,
		staff_step       = staff_step,
		clef             = staff.clef,
		is_grace         = true,
		anchor_entry_idx = -1,
	}

	if hit_grace_idx >= 0 {
		target.kind = .Existing_Entry
		target.entry_idx = hit_grace_idx
		target.cx = spans[hit_grace_idx].cx
		target.note_cx = locked_note_idx >= 0 ? locked_note_cx : spans[hit_grace_idx].cx
		target.effective_dur = entries[hit_grace_idx].duration
		target.grace_anchor = entries[hit_grace_idx].grace_anchor
		target.grace_beat = entries[hit_grace_idx].grace_beat
		if anc_idx, has_anc := find_grace_anchor_target_entry(entries, hit_grace_idx);
		   has_anc && anc_idx < span_n {
			target.anchor_entry_idx = anc_idx
			target.anchor_cx = spans[anc_idx].cx
			target.anchor_cy = entry_mid_cy(
				&entries[anc_idx],
				staff.clef,
				top_center_y,
				half_space,
				d_to_written,
				c_to_written,
			)
		}
		active_alter := populate_target_pitch(
			&target,
			staff.clef,
			written_key,
			entries,
			hit_grace_idx,
			d_to_written,
			c_to_written,
			acc_override,
		)
		entry_dur := entries[hit_grace_idx].duration
		for n, n_idx in entries[hit_grace_idx].notes {
			if locked_note_idx >= 0 && n_idx != locked_note_idx {
				continue
			}
			disp_p := theory.transpose_pitch(n.pitch, d_to_written, c_to_written)
			if disp_p.step == target.written_pitch.step &&
			   disp_p.octave == target.written_pitch.octave {
				target.match_note_idx = n_idx
				if acc_override == .None {
					target.pitch = n.pitch
					target.written_pitch = disp_p
					target.draw_acc = disp_p.alter != active_alter
				}
				if theory.rational_cmp(req_dur, entry_dur) == 0 {
					if acc_override == .None || disp_p.alter == target.written_pitch.alter {
						target.will_select = true
					}
				}
				else {
					target.effective_dur = req_dur
					target.will_select = false
				}
				break
			}
		}
		return target
	}

	if !in_staff_y {
		return {}
	}
	right_bar_limit := mf.bar_x + mf.bar_w - mf.right_inset
	if world_pos.x < notes_x0 - space * 0.35 || world_pos.x > right_bar_limit {
		return {}
	}

	g_head_w := layer.glyph_advance(atlas, theory.notehead_glyph(tool_dur), g_em)
	g_half_w := max(g_space * 0.45, g_head_w * 0.5)

	// 2. Anchor-snapping when hovering beside an existing large (regular pitched) note
	if !grace_free {
		best_anc_dist := max(f32)
		best_p_idx := -1
		best_anchor := theory.Grace_Anchor.None
		best_ins_idx := 0
		best_preview_cx: f32 = 0.0

		for p_idx in 0 ..< span_n {
			if entries[p_idx].is_grace || len(entries[p_idx].notes) == 0 {
				continue
			}
			c_lo := p_idx
			for c_lo > 0 && entries[c_lo - 1].is_grace && entries[c_lo - 1].grace_anchor == .Next {
				c_lo -= 1
			}
			c_hi := p_idx
			for c_hi + 1 < span_n &&
			    entries[c_hi + 1].is_grace &&
			    entries[c_hi + 1].grace_anchor == .Prev {
				c_hi += 1
			}

			p_cx := spans[p_idx].cx
			left_edge := spans[c_lo].cx - spans[c_lo].left_ext
			left_corridor := notes_x0 - space * 0.35
			if c_lo > 0 {
				prev_right := spans[c_lo - 1].cx + spans[c_lo - 1].right_ext
				left_corridor = max(notes_x0 - space * 0.20, (prev_right + left_edge) * 0.5 - space * 0.25)
			}
			left_snap_min := max(left_corridor, left_edge - space * 2.15)
			left_snap_max := p_cx + space * 0.18

			if world_pos.x >= left_snap_min && world_pos.x <= left_snap_max {
				ins_idx := p_idx
				for g in c_lo ..< p_idx {
					if world_pos.x < spans[g].cx {
						ins_idx = g
						break
					}
				}
				preview_cx: f32
				if c_lo == p_idx {
					preview_cx = max(
						notes_x0 + space * 0.45,
						p_cx - spans[p_idx].left_ext - space * 0.48 - g_half_w,
					)
				}
				else if ins_idx == c_lo {
					preview_cx = max(
						notes_x0 + space * 0.42,
						left_edge - space * 0.36 - g_half_w,
					)
				}
				else {
					preview_cx = (spans[ins_idx - 1].cx + spans[ins_idx].cx) * 0.5
				}
				dist := abs(world_pos.x - preview_cx)
				if dist < best_anc_dist {
					best_anc_dist = dist
					best_p_idx = p_idx
					best_anchor = .Next
					best_ins_idx = ins_idx
					best_preview_cx = preview_cx
				}
			}

			right_edge := spans[c_hi].cx + spans[c_hi].right_ext
			right_corridor := notes_x0 + usable_w - space * 0.25
			if c_hi + 1 < span_n {
				next_left := spans[c_hi + 1].cx - spans[c_hi + 1].left_ext
				// Leave priority room for the next note's pre-beat (.Next) grace zone
				right_corridor = min(right_corridor, (right_edge + next_left) * 0.5 - space * 0.30)
			}
			right_snap_min := p_cx + space * 0.18
			right_snap_max := min(right_corridor, right_edge + space * 1.65)
			if right_snap_max > right_snap_min &&
			   world_pos.x > right_snap_min &&
			   world_pos.x <= right_snap_max {
				ins_idx := c_hi + 1
				for g in p_idx + 1 ..= c_hi {
					if world_pos.x < spans[g].cx {
						ins_idx = g
						break
					}
				}
				preview_cx: f32
				if ins_idx == c_hi + 1 {
					preview_cx = min(
						notes_x0 + usable_w - space * 0.38,
						right_edge + space * 0.48 + g_half_w,
					)
				}
				else {
					preview_cx = (spans[ins_idx - 1].cx + spans[ins_idx].cx) * 0.5
				}
				dist := abs(world_pos.x - preview_cx) + space * 0.15
				if dist < best_anc_dist {
					best_anc_dist = dist
					best_p_idx = p_idx
					best_anchor = .Prev
					best_ins_idx = ins_idx
					best_preview_cx = preview_cx
				}
			}
		}

		if best_p_idx >= 0 {
			target.kind = .Insert_Grace_Entry
			target.entry_idx = best_ins_idx
			target.cx = best_preview_cx
			target.effective_dur = req_dur
			target.grace_anchor = best_anchor
			target.grace_beat = voice_entry_effective_beat(entries, best_p_idx)
			target.anchor_entry_idx = best_p_idx
			target.anchor_cx = spans[best_p_idx].cx
			target.anchor_cy = entry_mid_cy(
				&entries[best_p_idx],
				staff.clef,
				top_center_y,
				half_space,
				d_to_written,
				c_to_written,
			)
			populate_target_pitch(
				&target,
				staff.clef,
				written_key,
				entries,
				best_ins_idx,
				d_to_written,
				c_to_written,
				acc_override,
			)
			return target
		}
	}

	// 3. Free-standing / unanchored placement ("on their own" at the clicked spot in the staff)
	raw_u := clamp(measure_x_to_u(notes_x0, usable_w, space, world_pos.x), 0.0, 1.0)
	cap_f := max(f32(0.03125), theory.rational_to_f32(effective_cap))
	tick := max(0, int(raw_u * cap_f * 64.0 + 0.5))
	grace_beat := theory.rational_reduce({i32(tick), 64})
	if theory.rational_cmp(grace_beat, effective_cap) > 0 {
		grace_beat = effective_cap
	}
	preview_cx := beat_to_x(notes_x0, usable_w, space, grace_beat, effective_cap)

	ins_idx := len(entries)
	for i in 0 ..< len(entries) {
		eb := voice_entry_effective_beat(entries, i)
		cmp := theory.rational_cmp(eb, grace_beat)
		if cmp > 0 || (cmp == 0 && i < span_n && preview_cx < spans[i].cx) {
			ins_idx = i
			break
		}
	}

	target.kind = .Insert_Grace_Entry
	target.entry_idx = ins_idx
	target.cx = preview_cx
	target.effective_dur = req_dur
	target.grace_anchor = .None
	target.grace_beat = grace_beat
	populate_target_pitch(
		&target,
		staff.clef,
		written_key,
		entries,
		ins_idx,
		d_to_written,
		c_to_written,
		acc_override,
	)
	return target
}

resolve_note_target :: proc(
	s: ^Score,
	layout: ^Score_Layout,
	atlas: ^layer.Glyph_Atlas,
	tool_dur: theory.Note_Kind,
	is_dotted: bool,
	is_rest: bool,
	acc_override: theory.Accidental_Override,
	world_pos: [2]f32,
	is_grace: bool = false,
	grace_free: bool = false,
) -> Note_Target {
	sys_idx, part_idx, staff_idx, _, measure_idx, staff_y, hit_ok := locate_measure_at_world(
		s,
		layout,
		world_pos,
		layout.space * 4.5,
	)
	if !hit_ok {
		return {}
	}
	sys := layout.systems[sys_idx]
	if world_pos.x > sys.x + sys.staff_w {
		return {}
	}
	space := layout.space
	em_size := space * 4.0
	staff := &s.parts[part_idx].staves[staff_idx]
	sm := &staff.measures[measure_idx]
	top_center_y := staff_y + layout.line_thick * 0.5
	half_space := space * 0.5
	rel := (world_pos.y - top_center_y) / half_space
	staff_step := clamp(int(rel >= 0.0 ? rel + 0.5 : rel - 0.5), -10, 18)
	mf := compute_staff_measure_frame(s, layout, atlas, part_idx, staff_idx, sys_idx, measure_idx)
	notes_x0, usable_w := mf.notes_x0, mf.usable_w
	d_to_written, c_to_written, written_key := mf.d_to_written, mf.c_to_written, mf.written_key
	cap := mf.cap
	entries: []theory.Entry
	if len(sm.voices) > 0 {
		entries = sm.voices[0].entries[:]
	}
	spans: [MAX_VOICE_ENTRIES]Entry_Span
	span_n := compute_voice_entry_spans(
		entries,
		notes_x0,
		usable_w,
		space,
		cap,
		staff.clef,
		written_key,
		d_to_written,
		c_to_written,
		atlas,
		spans[:],
	)
	if is_grace && !is_rest {
		return resolve_grace_note_target(
			s,
			layout,
			atlas,
			mf,
			part_idx,
			staff_idx,
			measure_idx,
			staff_y,
			top_center_y,
			staff_step,
			tool_dur,
			is_dotted,
			acc_override,
			grace_free,
			entries,
			spans[:],
			span_n,
			world_pos,
		)
	}
	used := theory.voice_duration_sum(entries)
	effective_cap := theory.rational_cmp(used, cap) > 0 ? used : cap
	rem := theory.rational_sub(cap, used)
	has_room := theory.rational_cmp(rem, {0, 1}) > 0

	last_reg_idx := -1
	for i := span_n - 1; i >= 0; i -= 1 {
		if !entries[i].is_grace {
			last_reg_idx = i
			break
		}
	}

	append_cx := beat_to_x(notes_x0, usable_w, space, used, effective_cap)
	if last_reg_idx >= 0 {
		append_cx = max(append_cx, spans[last_reg_idx].cx + space * 1.2)
		append_cx = min(append_cx, notes_x0 + usable_w - space * 0.8)
	}

	entry_neighbor_limit :: proc(
		spans: []Entry_Span,
		span_n, e_idx, last_reg_idx: int,
		has_room: bool,
		append_cx: f32,
	) -> f32 {
		ecx := spans[e_idx].cx
		lim := max(f32)
		if e_idx > 0 {
			lim = min(lim, abs(ecx - spans[e_idx - 1].cx) * 0.45)
		}
		if e_idx + 1 < span_n {
			lim = min(lim, abs(spans[e_idx + 1].cx - ecx) * 0.45)
		}
		if e_idx == last_reg_idx && has_room && append_cx > ecx {
			lim = min(lim, (append_cx - ecx) * 0.45)
		}
		return lim
	}

	hit_idx := -1
	hit_cx: f32 = 0.0
	locked_note_idx := -1
	locked_note_cx: f32 = 0.0
	locked_note_step := staff_step

	beam_groups: [MAX_VOICE_ENTRIES]int
	beam_beamed: [MAX_VOICE_ENTRIES]bool
	beam_up: [MAX_VOICE_ENTRIES]bool
	if span_n > 0 {
		theory.compute_entry_beam_groups(entries[:span_n], cap, beam_groups[:span_n])
		compute_beam_group_stem_dirs(
			entries[:span_n],
			beam_groups[:span_n],
			staff.clef,
			d_to_written,
			c_to_written,
			beam_beamed[:span_n],
			beam_up[:span_n],
		)
	}

	// 1. Tight 2D lock-on around already-placed regular noteheads (accounting for displaced seconds):
	if !is_rest {
		best_note_dist_sq := max(f32)
		note_ry := space * 0.54
		for e_idx in 0 ..< span_n {
			if entries[e_idx].is_grace || len(entries[e_idx].notes) == 0 {
				continue
			}
			ecx := spans[e_idx].cx
			nlim := entry_neighbor_limit(spans[:], span_n, e_idx, last_reg_idx, has_room, append_cx)
			cl := layer.compute_entry_chord_layout(
				atlas,
				&entries[e_idx],
				staff.clef,
				nil,
				ecx,
				top_center_y,
				space,
				d_to_written,
				c_to_written,
				beam_beamed[e_idx],
				beam_up[e_idx],
			)
			note_rx := min(max(space * 0.56, cl.head_w * 0.52), nlim)
			for n_idx in 0 ..< cl.note_count {
				np := cl.notes[n_idx]
				dx := abs(world_pos.x - np.note_cx)
				if dx > note_rx {
					continue
				}
				dy := abs(world_pos.y - np.cy)
				if dy <= note_ry {
					dist_sq := dx * dx + dy * dy
					if dist_sq < best_note_dist_sq {
						best_note_dist_sq = dist_sq
						hit_idx = e_idx
						hit_cx = ecx
						locked_note_idx = n_idx
						locked_note_cx = np.note_cx
						locked_note_step = np.staff_step
					}
				}
			}
		}
	}

	if locked_note_idx >= 0 {
		staff_step = locked_note_step
	}
	else {
		// 2. Tight horizontal column hit for existing rests or chord-tone stacking above/below a regular note.
		in_col_y :=
			world_pos.y >= staff_y - space * 3.4 &&
			world_pos.y <= staff_y + layout.staff_h + space * 3.4
		if in_col_y {
			best_col_dx := max(f32)
			for e_idx in 0 ..< span_n {
				if entries[e_idx].is_grace {
					continue
				}
				ecx := spans[e_idx].cx
				dx := abs(world_pos.x - ecx)
				nlim := entry_neighbor_limit(
					spans[:],
					span_n,
					e_idx,
					last_reg_idx,
					has_room,
					append_cx,
				)
				col_rx: f32
				if len(entries[e_idx].notes) == 0 {
					col_rx = min(space * 0.78, nlim)
				}
				else {
					ekind, _ := theory.classify_duration(entries[e_idx].duration)
					head_w := layer.glyph_advance(atlas, theory.notehead_glyph(ekind), em_size)
					col_rx =
						is_rest ? min(max(space * 0.56, head_w * 0.52), nlim) : min(max(space * 0.45, head_w * 0.43), nlim)
				}
				if dx <= col_rx && dx < best_col_dx {
					best_col_dx = dx
					hit_idx = e_idx
					hit_cx = ecx
				}
			}
		}
	}

	target := Note_Target {
		part_idx         = part_idx,
		staff_idx        = staff_idx,
		measure_idx      = measure_idx,
		match_note_idx   = -1,
		top_center_y     = top_center_y,
		staff_step       = staff_step,
		clef             = staff.clef,
		anchor_entry_idx = -1,
	}
	req_dur := theory.note_kind_to_rational(tool_dur, is_dotted)
	stop_idx := len(entries)
	if hit_idx >= 0 {
		target.kind = .Existing_Entry
		target.entry_idx = hit_idx
		target.cx = hit_cx
		target.note_cx = locked_note_idx >= 0 ? locked_note_cx : hit_cx
		entry_dur := entries[hit_idx].duration
		if len(entries[hit_idx].notes) == 0 {
			if is_rest {
				if theory.rational_cmp(req_dur, entry_dur) != 0 &&
				   can_resize_entry_duration(entries, cap, hit_idx, req_dur) {
					target.effective_dur = req_dur
				}
				else {
					target.effective_dur = entry_dur
				}
			}
			else {
				max_avail := entry_max_resizable_duration(entries, cap, hit_idx)
				if theory.rational_cmp(req_dur, max_avail) <= 0 {
					target.effective_dur = req_dur
				}
				else if fit_dur, fit_ok := theory.largest_standard_dur_le(max_avail, is_dotted);
				   fit_ok {
					target.effective_dur = fit_dur
				}
				else {
					target.effective_dur = entry_dur
				}
			}
		}
		else {
			target.effective_dur = entry_dur
		}
		stop_idx = hit_idx
	}
	else if has_room {
		in_append_y :=
			world_pos.y >= staff_y - space * 3.2 &&
			world_pos.y <= staff_y + layout.staff_h + space * 3.2
		if !in_append_y {
			return {}
		}
		append_min_x := max(notes_x0 - space * 0.25, append_cx - space * 2.2)
		append_max_x := min(notes_x0 + usable_w, append_cx + space * 10.0)
		if last_reg_idx >= 0 {
			last_idx := last_reg_idx
			last_cx := spans[last_idx].cx
			last_nlim := entry_neighbor_limit(
				spans[:],
				span_n,
				last_idx,
				last_reg_idx,
				has_room,
				append_cx,
			)
			last_rx: f32
			if len(entries[last_idx].notes) == 0 {
				last_rx = min(space * 0.78, last_nlim)
			}
			else {
				lkind, _ := theory.classify_duration(entries[last_idx].duration)
				lhead_w := layer.glyph_advance(atlas, theory.notehead_glyph(lkind), em_size)
				last_rx = min(max(space * 0.56, lhead_w * 0.52), last_nlim)
			}
			cushion := min(
				space * 0.42,
				max(space * 0.14, (append_cx - last_cx - last_rx) * 0.35),
			)
			append_min_x = max(last_cx + last_rx + cushion, append_cx - space * 2.4)
			append_max_x = min(notes_x0 + usable_w, append_cx + space * 8.5)
		}
		if world_pos.x < append_min_x || world_pos.x > append_max_x {
			return {}
		}
		fit_dur, fit_ok := req_dur, true
		if theory.rational_cmp(req_dur, rem) > 0 {
			fit_dur, fit_ok = theory.largest_standard_dur_le(rem, is_dotted)
		}
		if !fit_ok {
			return {}
		}
		target.kind = .Append_Entry
		target.entry_idx = len(entries)
		target.cx = append_cx
		target.effective_dur = fit_dur
		stop_idx = len(entries)
	}
	else {
		return {}
	}
	bar_acc := theory.accidental_state_before(
		written_key,
		entries,
		stop_idx,
		d_to_written,
		c_to_written,
	)
	base_written := theory.staff_step_to_pitch(staff_step, staff.clef, 0)
	oct := clamp(int(base_written.octave), 0, len(bar_acc.active) - 1)
	active_alter := bar_acc.active[oct][base_written.step]
	acc_alters := [theory.Accidental_Override]i8 {
		.None    = active_alter,
		.Flat    = -1,
		.Natural = 0,
		.Sharp   = 1,
	}
	written_alter := acc_alters[acc_override]
	target.written_pitch = theory.Pitch {
		step   = base_written.step,
		octave = base_written.octave,
		alter  = written_alter,
	}
	target.pitch = theory.transpose_pitch(target.written_pitch, -d_to_written, -c_to_written)
	target.draw_acc = !is_rest && (written_alter != active_alter)
	if target.kind == .Existing_Entry && !is_rest {
		entry_dur := entries[target.entry_idx].duration
		e_cl := layer.compute_entry_chord_layout(
			atlas,
			&entries[target.entry_idx],
			staff.clef,
			nil,
			target.cx,
			top_center_y,
			space,
			d_to_written,
			c_to_written,
			beam_beamed[target.entry_idx],
			beam_up[target.entry_idx],
		)
		for n, n_idx in entries[target.entry_idx].notes {
			if locked_note_idx >= 0 && n_idx != locked_note_idx {
				continue
			}
			disp_p := theory.transpose_pitch(n.pitch, d_to_written, c_to_written)
			if disp_p.step == target.written_pitch.step &&
			   disp_p.octave == target.written_pitch.octave {
				target.match_note_idx = n_idx
				if n_idx < e_cl.note_count {
					target.note_cx = e_cl.notes[n_idx].note_cx
				}
				if acc_override == .None {
					target.pitch = n.pitch
					target.written_pitch = disp_p
					target.draw_acc = disp_p.alter != active_alter
				}
				cmp := theory.rational_cmp(req_dur, entry_dur)
				if cmp == 0 {
					if acc_override == .None || disp_p.alter == target.written_pitch.alter {
						target.will_select = true
					}
				}
				else if can_resize_entry_duration(entries, cap, target.entry_idx, req_dur) {
					target.effective_dur = req_dur
					target.will_select = false
				}
				else {
					return {}
				}
				break
			}
		}
	}
	return target
}

resolve_erase_target :: proc(
	s: ^Score,
	layout: ^Score_Layout,
	atlas: ^layer.Glyph_Atlas,
	world_pos: [2]f32,
	include_rests: bool = true,
) -> Erase_Target {
	space := layout.space
	em_size := space * 4.0
	spans: [MAX_VOICE_ENTRIES]Entry_Span

	best_note := Erase_Target{}
	best_note_dist_sq := max(f32)
	best_rest := Erase_Target{}
	best_rest_dist_sq := max(f32)

	for sys_idx in 0 ..< layout.system_count {
		sys := layout.systems[sys_idx]
		if world_pos.y < sys.y - space * 5.5 ||
		   world_pos.y > sys.y + system_height_at(layout, sys_idx) + space * 5.5 {
			continue
		}
		flat_s := 0
		p_lo, p_hi := visible_part_range(s)
		for p_idx in p_lo ..< p_hi {
			part := &s.parts[p_idx]
			for &staff, s_idx in part.staves {
				staff_y := staff_y_in_system(layout, sys_idx, flat_s)
				if world_pos.y >= staff_y - space * 5.5 &&
				   world_pos.y <= staff_y + layout.staff_h + space * 5.5 {
					top_center_y := staff_y + layout.line_thick * 0.5
					for m_idx in sys.start_measure ..< min(sys.end_measure, len(staff.measures)) {
						bx, bw := measure_x_and_w(layout, m_idx)
						if world_pos.x < bx - space * 1.2 || world_pos.x > bx + bw + space * 1.2 {
							continue
						}
						sm := &staff.measures[m_idx]
						mf := compute_staff_measure_frame(
							s,
							layout,
							atlas,
							p_idx,
							s_idx,
							sys_idx,
							m_idx,
						)
						for &voice, v_idx in sm.voices {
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
							beam_groups: [MAX_VOICE_ENTRIES]int
							beam_beamed: [MAX_VOICE_ENTRIES]bool
							beam_up: [MAX_VOICE_ENTRIES]bool
							if n > 0 {
								theory.compute_entry_beam_groups(
									voice.entries[:n],
									mf.cap,
									beam_groups[:n],
								)
								compute_beam_group_stem_dirs(
									voice.entries[:n],
									beam_groups[:n],
									staff.clef,
									mf.d_to_written,
									mf.c_to_written,
									beam_beamed[:n],
									beam_up[:n],
								)
							}
							for e_idx in 0 ..< n {
								entry := &voice.entries[e_idx]
								cx := spans[e_idx].cx
								if len(entry.notes) > 0 {
									e_scale := layer.entry_scale(entry.is_grace)
									cl := layer.compute_entry_chord_layout(
										atlas,
										entry,
										staff.clef,
										nil,
										cx,
										top_center_y,
										space,
										mf.d_to_written,
										mf.c_to_written,
										beam_beamed[e_idx],
										beam_up[e_idx],
									)
									hit_rx := max(space * 0.70 * e_scale, cl.head_w * 0.78)
									hit_ry := space * (entry.is_grace ? f32(0.56) : f32(0.72))
									for n_idx in 0 ..< cl.note_count {
										np := cl.notes[n_idx]
										dx := abs(world_pos.x - np.note_cx)
										if dx > hit_rx {
											continue
										}
										dy := abs(world_pos.y - np.cy)
										if dy <= hit_ry {
											dist_sq := dx * dx + dy * dy
											if dist_sq < best_note_dist_sq {
												best_note_dist_sq = dist_sq
												best_note = Erase_Target {
													valid        = true,
													is_rest      = false,
													part_idx     = p_idx,
													staff_idx    = s_idx,
													measure_idx  = m_idx,
													voice_idx    = v_idx,
													entry_idx    = e_idx,
													note_idx     = n_idx,
													cx           = np.note_cx,
													cy           = np.cy,
													top_center_y = top_center_y,
													staff_step   = np.staff_step,
												}
											}
										}
									}
								}
								else if include_rests && !entry.is_grace {
									all_trailing_rests := true
									for tail_i in e_idx ..< len(voice.entries) {
										if !voice.entries[tail_i].is_grace &&
										   len(voice.entries[tail_i].notes) > 0 {
											all_trailing_rests = false
											break
										}
									}
									if all_trailing_rests {
										rest_cy := top_center_y + 2.0 * space
										dx := abs(world_pos.x - cx)
										dy := abs(world_pos.y - rest_cy)
										if dx <= space * 1.15 && dy <= space * 1.75 {
											dist_sq := dx * dx + dy * dy
											if dist_sq < best_rest_dist_sq {
												best_rest_dist_sq = dist_sq
												best_rest = Erase_Target {
													valid        = true,
													is_rest      = true,
													part_idx     = p_idx,
													staff_idx    = s_idx,
													measure_idx  = m_idx,
													voice_idx    = v_idx,
													entry_idx    = e_idx,
													note_idx     = -1,
													cx           = cx,
													cy           = rest_cy,
													top_center_y = top_center_y,
													staff_step   = 4,
												}
											}
										}
									}
								}
							}
						}
					}
				}
				flat_s += 1
			}
		}
	}
	if best_note.valid {
		return best_note
	}
	return best_rest
}

resolve_dynamic_target :: proc(
	s: ^Score,
	layout: ^Score_Layout,
	atlas: ^layer.Glyph_Atlas,
	world_pos: [2]f32,
	allow_bar_end: bool = false,
) -> Dynamic_Target {
	sys_idx, part_idx, staff_idx, flat_staff, measure_idx, staff_y, hit_ok :=
		locate_measure_at_world(s, layout, world_pos, layout.space * 4.5)
	if !hit_ok {
		return {}
	}
	part := &s.parts[part_idx]
	staff := &part.staves[staff_idx]
	sm := &staff.measures[measure_idx]
	disp_transposed := !s.concert_pitch
	mf := compute_staff_measure_frame(s, layout, atlas, part_idx, staff_idx, sys_idx, measure_idx)
	cap := mf.cap
	notes_x0, usable_w := mf.notes_x0, mf.usable_w

	best_beat := theory.Rational{0, 1}
	best_x := beat_to_x(notes_x0, usable_w, layout.space, best_beat, cap)
	best_dist := abs(world_pos.x - best_x)

	// Candidate 1: snap directly to existing voice entries in this measure
	if len(sm.voices) > 0 && len(sm.voices[0].entries) > 0 {
		entries := sm.voices[0].entries[:]
		spans: [MAX_VOICE_ENTRIES]Entry_Span
		span_n := compute_voice_entry_spans(
			entries,
			notes_x0,
			usable_w,
			layout.space,
			cap,
			staff.clef,
			mf.written_key,
			mf.d_to_written,
			mf.c_to_written,
			atlas,
			spans[:],
		)
		cur_off := theory.Rational{0, 1}
		any_reg_cand := false
		for e_idx in 0 ..< span_n {
			if entries[e_idx].is_grace {
				continue
			}
			cx := spans[e_idx].cx
			d := abs(world_pos.x - cx)
			if !any_reg_cand || d < best_dist {
				best_dist = d
				best_beat = cur_off
				best_x = cx
				any_reg_cand = true
			}
			cur_off = theory.rational_add(cur_off, entries[e_idx].duration)
		}
	}

	// Candidate 2: snap to beat grid subdivisions (so empty or sparse measures remain Beat-addressable)
	beat_den := max(i32(1), cap.den)
	beat_cnt := clamp(int(cap.num), 1, 16)
	for b_i in 0 ..< beat_cnt {
		cand_beat := theory.rational_reduce({i32(b_i), beat_den})
		cand_x := staff_beat_to_world_x(
			s,
			layout,
			atlas,
			part_idx,
			staff_idx,
			sys_idx,
			measure_idx,
			cand_beat,
			false,
		)
		d := abs(world_pos.x - cand_x)
		if d + layout.space * 0.25 < best_dist {
			best_dist = d
			best_beat = cand_beat
			best_x = cand_x
		}
	}

	if allow_bar_end {
		end_x := max(
			notes_x0 + layout.space,
			(mf.bar_x + mf.bar_w - mf.right_inset) - layout.space * 0.45,
		)
		if abs(world_pos.x - end_x) < best_dist {
			best_beat = cap
			best_x = end_x
		}
	}

	dyn_y := staff_dynamic_y(
		staff,
		measure_idx,
		measure_idx,
		staff_y,
		layout.staff_h,
		layout.line_thick,
		layout.space,
		part.transpose.diatonic,
		part.transpose.chromatic,
		disp_transposed,
	)

	existing_idx := -1
	for dm, d_idx in staff.dynamics {
		if dm.start_measure == measure_idx && theory.rational_cmp(dm.start_beat, best_beat) == 0 {
			existing_idx = d_idx
			break
		}
	}

	return Dynamic_Target {
		valid = true,
		part_idx = part_idx,
		staff_idx = staff_idx,
		flat_staff = flat_staff,
		measure_idx = measure_idx,
		beat = best_beat,
		measure_cap = cap,
		world_x = best_x,
		dyn_y = dyn_y,
		existing_idx = existing_idx,
	}
}

resolve_dynamic_at_world :: proc(
	s: ^Score,
	layout: ^Score_Layout,
	atlas: ^layer.Glyph_Atlas,
	world_pos: [2]f32,
) -> (
	part_idx, staff_idx, dynamic_idx: int,
	ok: bool,
) {
	sys_idx, p_idx, st_idx, _, measure_idx, _, hit_ok := locate_measure_at_world(
		s,
		layout,
		world_pos,
		layout.space * 5.0,
	)
	if !hit_ok {
		return 0, 0, 0, false
	}
	staff := &s.parts[p_idx].staves[st_idx]
	if len(staff.dynamics) == 0 {
		return 0, 0, 0, false
	}
	best_idx := -1
	best_dist := max(f32)
	for dm, i in staff.dynamics {
		if measure_idx < dm.start_measure || measure_idx > dm.end_measure {
			continue
		}
		x0 := staff_beat_to_world_x(
			s,
			layout,
			atlas,
			p_idx,
			st_idx,
			sys_idx,
			max(dm.start_measure, layout.systems[sys_idx].start_measure),
			dm.start_measure >= layout.systems[sys_idx].start_measure ? dm.start_beat : theory.Rational{0, 1},
			false,
		)
		d := abs(world_pos.x - x0)
		if theory.dynamic_is_spanner(dm.kind) {
			sys := layout.systems[sys_idx]
			em := min(dm.end_measure, sys.end_measure - 1)
			eb :=
				dm.end_measure < sys.end_measure ? dm.end_beat : theory.measure_capacity(staff.measures[em].meta)
			x1 := staff_beat_to_world_x(s, layout, atlas, p_idx, st_idx, sys_idx, em, eb, true)
			if world_pos.x >= min(x0, x1) - layout.space &&
			   world_pos.x <= max(x0, x1) + layout.space {
				d = min(d, layout.space * 0.5)
			}
		}
		if d < best_dist {
			best_dist = d
			best_idx = i
		}
	}
	if best_idx >= 0 && best_dist <= layout.space * 3.0 {
		return p_idx, st_idx, best_idx, true
	}
	return 0, 0, 0, false
}

resolve_phrase_target :: proc(
	s: ^Score,
	layout: ^Score_Layout,
	atlas: ^layer.Glyph_Atlas,
	world_pos: [2]f32,
) -> Phrase_Target {
	dt := resolve_dynamic_target(s, layout, atlas, world_pos, false)
	if !dt.valid {
		return {}
	}
	sys_idx, sys_ok := find_system_index_for_measure(layout, dt.measure_idx)
	if !sys_ok {
		return {}
	}
	staff_y := staff_y_in_system(layout, sys_idx, dt.flat_staff)
	return Phrase_Target {
		valid = true,
		part_idx = dt.part_idx,
		staff_idx = dt.staff_idx,
		flat_staff = dt.flat_staff,
		measure_idx = dt.measure_idx,
		beat = dt.beat,
		measure_cap = dt.measure_cap,
		world_x = dt.world_x,
		staff_y = staff_y,
	}
}

resolve_phrase_at_world :: proc(
	s: ^Score,
	layout: ^Score_Layout,
	atlas: ^layer.Glyph_Atlas,
	world_pos: [2]f32,
) -> (
	part_idx, staff_idx, phrase_idx: int,
	ok: bool,
) {
	sys_idx, p_idx, st_idx, _, measure_idx, _, hit_ok := locate_measure_at_world(
		s,
		layout,
		world_pos,
		layout.space * 5.0,
	)
	if !hit_ok {
		return 0, 0, 0, false
	}
	staff := &s.parts[p_idx].staves[st_idx]
	if len(staff.phrases) == 0 {
		return 0, 0, 0, false
	}
	best_idx := -1
	best_dist := max(f32)
	sys := layout.systems[sys_idx]
	for pm, i in staff.phrases {
		if measure_idx < pm.start_measure || measure_idx > pm.end_measure {
			continue
		}
		sm := max(pm.start_measure, sys.start_measure)
		sb := pm.start_measure >= sys.start_measure ? pm.start_beat : theory.Rational{0, 1}
		em := min(pm.end_measure, sys.end_measure - 1)
		eb :=
			pm.end_measure < sys.end_measure ? pm.end_beat : theory.measure_capacity(staff.measures[em].meta)
		x0 := staff_beat_to_world_x(s, layout, atlas, p_idx, st_idx, sys_idx, sm, sb, false)
		x1 := staff_beat_to_world_x(s, layout, atlas, p_idx, st_idx, sys_idx, em, eb, true)
		d := min(abs(world_pos.x - x0), abs(world_pos.x - x1))
		if world_pos.x >= min(x0, x1) - layout.space && world_pos.x <= max(x0, x1) + layout.space {
			d = min(d, layout.space * 0.5)
		}
		if d < best_dist {
			best_dist = d
			best_idx = i
		}
	}
	if best_idx >= 0 && best_dist <= layout.space * 3.0 {
		return p_idx, st_idx, best_idx, true
	}
	return 0, 0, 0, false
}

resolve_articulation_target :: proc(
	s: ^Score,
	layout: ^Score_Layout,
	atlas: ^layer.Glyph_Atlas,
	world_pos: [2]f32,
) -> Articulation_Target {
	space := layout.space
	spans: [MAX_VOICE_ENTRIES]Entry_Span
	beam_stems: [MAX_VOICE_ENTRIES]Entry_Beam_Stem
	beam_segs: [MAX_BEAM_SEGMENTS]Beam_Segment

	best := Articulation_Target{}
	best_dist_sq := max(f32)

	for sys_idx in 0 ..< layout.system_count {
		sys := layout.systems[sys_idx]
		if world_pos.y < sys.y - space * 5.5 ||
		   world_pos.y > sys.y + system_height_at(layout, sys_idx) + space * 5.5 {
			continue
		}
		flat_s := 0
		p_lo, p_hi := visible_part_range(s)
		for p_idx in p_lo ..< p_hi {
			part := &s.parts[p_idx]
			for &staff, s_idx in part.staves {
				staff_y := staff_y_in_system(layout, sys_idx, flat_s)
				if world_pos.y >= staff_y - space * 5.5 &&
				   world_pos.y <= staff_y + layout.staff_h + space * 5.5 {
					top_center_y := staff_y + layout.line_thick * 0.5
					for m_idx in sys.start_measure ..< min(sys.end_measure, len(staff.measures)) {
						bx, bw := measure_x_and_w(layout, m_idx)
						if world_pos.x < bx - space * 1.4 || world_pos.x > bx + bw + space * 1.4 {
							continue
						}
						sm := &staff.measures[m_idx]
						mf := compute_staff_measure_frame(
							s,
							layout,
							atlas,
							p_idx,
							s_idx,
							sys_idx,
							m_idx,
						)
						for &voice, v_idx in sm.voices {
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
							for e_idx in 0 ..< n {
								entry := &voice.entries[e_idx]
								if len(entry.notes) == 0 {
									continue
								}
								cx := spans[e_idx].cx
								dx := abs(world_pos.x - cx)
								if dx > space * 2.2 {
									continue
								}
								min_step := max(int)
								max_step := min(int)
								min_dy := max(f32)
								for note in entry.notes {
									wp := theory.transpose_pitch(
										note.pitch,
										mf.d_to_written,
										mf.c_to_written,
									)
									st := theory.pitch_to_staff_step(wp, staff.clef)
									if st < min_step {min_step = st}
									if st > max_step {max_step = st}
									ncy := top_center_y + f32(st) * (space * 0.5)
									min_dy = min(min_dy, abs(world_pos.y - ncy))
								}
								eff_stem_up :=
									entry.is_grace ? true : ((max_step - 4) > (4 - min_step))
								kind, _ := theory.classify_duration(entry.duration)
								if kind != .Whole {
									if beam_stems[e_idx].beamed {
										eff_stem_up = beam_stems[e_idx].stem_up
									}
									else {
										eff_stem_up, _, _, _, _ = layer.stem_geometry(
											min_step,
											max_step,
											0.0,
											space * layer.entry_scale(entry.is_grace),
											top_center_y,
											space,
											entry.is_grace,
										)
									}
								}
								// Allow clicking either near the notehead or near the staff/articulation zone
								staff_mid_y := top_center_y + space * 2.0
								vert_d := min(min_dy, abs(world_pos.y - staff_mid_y) * 0.75)
								dist_sq := dx * dx + vert_d * vert_d * 0.35
								if dist_sq < best_dist_sq {
									best_dist_sq = dist_sq
									best = Articulation_Target {
										valid        = true,
										part_idx     = p_idx,
										staff_idx    = s_idx,
										measure_idx  = m_idx,
										voice_idx    = v_idx,
										entry_idx    = e_idx,
										cx           = cx,
										top_center_y = top_center_y,
										min_step     = min_step,
										max_step     = max_step,
										stem_up      = eff_stem_up,
										existing     = entry.articulation,
									}
								}
							}
						}
					}
				}
				flat_s += 1
			}
		}
	}
	return best
}