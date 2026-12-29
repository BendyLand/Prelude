package score

import "../layer"
import "../theory"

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
