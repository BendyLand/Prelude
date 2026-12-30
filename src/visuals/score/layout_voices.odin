package score

import "../layer"
import "../theory"

@(private = "file")
mid_measure_sig_width :: proc(
	space, key_w, ts_w: f32,
	key_changed, time_changed: bool,
) -> f32 {
	if !key_changed && !time_changed {
		return 0.0
	}
	w := space * 0.6
	if key_changed && key_w > 0.0 {
		w += key_w + (time_changed ? space * 0.5 : space * 0.7)
	}
	if time_changed {
		w += ts_w + space * 0.7
	}
	return w
}

entry_drag_bounds :: proc(
	spans: []Entry_Span,
	target_idx: int,
	notes_x0, usable_w, space: f32,
	entries: []theory.Entry = nil,
) -> (
	lo_x, hi_x: f32,
) {
	n := len(spans)
	if target_idx < 0 || target_idx >= n {
		return notes_x0, notes_x0 + usable_w
	}
	has_entries := len(entries) >= n
	is_grace := has_entries && entries[target_idx].is_grace
	edge_pad := is_grace ? (space * 0.38) : (space * 0.55)
	peer_pad := is_grace ? (space * 0.24) : (space * 0.35)

	g_lo := target_idx
	g_hi := target_idx
	if has_entries && !is_grace && len(entries[target_idx].notes) > 0 {
		for g_lo > 0 && entries[g_lo - 1].is_grace && entries[g_lo - 1].grace_anchor == .Next {
			g_lo -= 1
		}
		for g_hi + 1 < n &&
		    entries[g_hi + 1].is_grace &&
		    entries[g_hi + 1].grace_anchor == .Prev {
			g_hi += 1
		}
	}

	eff_left_ext := max(
		spans[target_idx].left_ext,
		(spans[target_idx].cx - spans[g_lo].cx) + spans[g_lo].left_ext,
	)
	eff_right_ext := max(
		spans[target_idx].right_ext,
		(spans[g_hi].cx - spans[target_idx].cx) + spans[g_hi].right_ext,
	)
	left_edge_pad := g_lo < target_idx ? (space * 0.40) : edge_pad
	right_edge_pad := g_hi > target_idx ? (space * 0.40) : edge_pad

	left_anchor := notes_x0
	left_clear := left_edge_pad + eff_left_ext
	if g_lo > 0 {
		left_anchor = spans[g_lo - 1].cx
		left_clear = spans[g_lo - 1].right_ext + peer_pad + eff_left_ext
	}

	right_anchor := notes_x0 + usable_w
	right_clear := right_edge_pad + eff_right_ext
	if g_hi + 1 < n {
		right_anchor = spans[g_hi + 1].cx
		right_clear = spans[g_hi + 1].left_ext + peer_pad + eff_right_ext
	}

	return neighbor_corridor_bounds(left_anchor, left_clear, right_anchor, right_clear)
}

entry_handle_geometry :: proc(
	entry: ^theory.Entry,
	clef: theory.Clef,
	staff_y, line_thick, space: f32,
	d_to_written, c_to_written: int,
	beam_stem: Entry_Beam_Stem = {},
) -> (
	handle_y, note_top_y: f32,
) {
	top_center_y := staff_y + line_thick * 0.5
	if len(entry.notes) == 0 {
		r_kind, _ := theory.classify_duration(entry.duration)
		rest_top_y :=
			top_center_y +
			(r_kind == .Whole ? f32(0.85) : (r_kind == .Half ? f32(1.35) : f32(0.65))) * space
		return staff_y - space * 1.25, rest_top_y
	}
	min_step := max(int)
	max_step := min(int)
	for note in entry.notes {
		disp_p := theory.transpose_pitch(note.pitch, d_to_written, c_to_written)
		st := theory.pitch_to_staff_step(disp_p, clef)
		if st < min_step {min_step = st}
		if st > max_step {max_step = st}
	}
	high_y := top_center_y + f32(min_step) * (space * 0.5)
	eff_space := space * layer.entry_scale(entry.is_grace)
	note_top_y = high_y - eff_space * 0.55
	kind, _ := theory.classify_duration(entry.duration)
	eff_stem_up := entry.is_grace ? true : ((max_step - 4) > (4 - min_step))
	if kind != .Whole {
		if beam_stem.beamed {
			eff_stem_up = beam_stem.stem_up
			if beam_stem.stem_up {
				note_top_y = min(note_top_y, beam_stem.overhead_y)
			}
		}
		else {
			stem_up, _, stem_top, _, _ := layer.stem_geometry(
				min_step,
				max_step,
				0.0,
				eff_space,
				top_center_y,
				space,
				entry.is_grace,
			)
			eff_stem_up = stem_up
			if stem_up {
				note_top_y = min(note_top_y, stem_top)
			}
		}
	}
	if entry.articulation != .None {
		if _, _, _, art_top, _, ok := layer.articulation_placement(
			nil,
			entry.articulation,
			min_step,
			max_step,
			eff_stem_up,
			0.0,
			top_center_y,
			space,
			eff_space * 4.0,
		); ok {
			note_top_y = min(note_top_y, art_top + entry.artic_offset.y * space)
		}
	}
	handle_y = min(staff_y - space * 1.25, note_top_y - space * 0.90)
	return handle_y, note_top_y
}

entry_handle_y :: proc(
	entry: ^theory.Entry,
	clef: theory.Clef,
	staff_y, line_thick, space: f32,
	d_to_written, c_to_written: int,
	beam_stem: Entry_Beam_Stem = {},
) -> f32 {
	hy, _ := entry_handle_geometry(
		entry,
		clef,
		staff_y,
		line_thick,
		space,
		d_to_written,
		c_to_written,
		beam_stem,
	)
	return hy
}

// ---------------------------------------------------------------------------
// Read-only staff, voice, system & score layout computations
staff_measure_notes_bounds :: proc(
	staff: ^Staff,
	m_idx, sys_start_m: int,
	bar_x, bar_w, space: f32,
	tr_diatonic, tr_chromatic: i8,
	display_transposed: bool,
	atlas: ^layer.Glyph_Atlas,
	right_inset: f32 = 0.0,
	left_inset: f32 = 0.0,
) -> (
	notes_x0, usable_w: f32,
) {
	notes_x0 = bar_x + left_inset
	if m_idx > sys_start_m && m_idx < len(staff.measures) {
		sm := &staff.measures[m_idx]
		prev_ts, prev_concert_key := staff_measure_end_signatures(&staff.measures[m_idx - 1])
		tr := theory.Transposition {
			diatonic  = tr_diatonic,
			chromatic = tr_chromatic,
		}
		_, _, cur_key := theory.effective_transposition(tr, sm.meta.key_sig, display_transposed)
		_, _, prev_key := theory.effective_transposition(tr, prev_concert_key, display_transposed)
		key_changed := staff.clef != .Percussion && cur_key != prev_key
		time_changed := sm.meta.time_sig != prev_ts
		key_w: f32 = key_changed ? layer.key_sig_change_width(prev_key, cur_key, space) : 0.0
		ts_w: f32 = 0.0
		if time_changed {
			em_size := space * 4.0
			ts := sm.meta.time_sig
			ts_w = max(
				layer.measure_time_num(atlas, ts.num, em_size),
				layer.measure_time_num(atlas, ts.den, em_size),
			)
		}
		notes_x0 =
			(bar_x + left_inset) +
			mid_measure_sig_width(space, key_w, ts_w, key_changed, time_changed)
	}
	usable_w = max(space * 2.0, (bar_x + bar_w - right_inset) - notes_x0)
	return notes_x0, usable_w
}

compute_beam_group_stem_dirs :: proc(
	entries: []theory.Entry,
	beam_groups: []int,
	clef: theory.Clef,
	d_to_written, c_to_written: int,
	out_beamed: []bool,
	out_stem_up: []bool,
) {
	n := min(len(entries), len(beam_groups), len(out_beamed), len(out_stem_up), MAX_VOICE_ENTRIES)
	for i in 0 ..< n {
		out_beamed[i] = false
		out_stem_up[i] = true
	}
	if n < 2 {
		return
	}
	visited: [MAX_VOICE_ENTRIES]bool
	members: [MAX_VOICE_ENTRIES]int
	for start_i in 0 ..< n {
		gid := beam_groups[start_i]
		if gid < 0 || gid >= MAX_VOICE_ENTRIES || visited[gid] {
			continue
		}
		visited[gid] = true
		m := 0
		for scan_i in start_i ..< n {
			if beam_groups[scan_i] == gid && m < len(members) {
				members[m] = scan_i
				m += 1
			}
		}
		if m < 2 {
			continue
		}
		group_is_grace := entries[members[0]].is_grace
		up_dist := min(int)
		down_dist := min(int)
		step_sum := 0
		for k in 0 ..< m {
			e := &entries[members[k]]
			min_st := max(int)
			max_st := min(int)
			for note in e.notes {
				wp := theory.transpose_pitch(note.pitch, d_to_written, c_to_written)
				st := theory.pitch_to_staff_step(wp, clef)
				min_st = min(min_st, st)
				max_st = max(max_st, st)
				step_sum += (st - 4)
			}
			up_dist = max(up_dist, 4 - min_st)
			down_dist = max(down_dist, max_st - 4)
		}
		stem_up, _ := resolve_beam_group_stem_up(
			entries[:n],
			members[:m],
			group_is_grace,
			up_dist,
			down_dist,
			step_sum,
		)
		for k in 0 ..< m {
			idx := members[k]
			out_beamed[idx] = true
			out_stem_up[idx] = stem_up
		}
	}
}

compute_voice_entry_spans :: proc(
	entries: []theory.Entry,
	notes_x0, usable_w, space: f32,
	cap: theory.Rational,
	clef: theory.Clef,
	written_key: i8,
	d_to_written, c_to_written: int,
	atlas: ^layer.Glyph_Atlas,
	out: []Entry_Span,
	ignore_x_offset_idx: int = -1,
) -> int {
	n := min(len(entries), len(out))
	if n <= 0 {
		return 0
	}
	em_size := space * 4.0
	bar_acc := theory.bar_accidentals_init(written_key)
	used := theory.voice_duration_sum(entries[:n])
	effective_cap := theory.rational_cmp(used, cap) > 0 ? used : cap
	cap_f := max(f32(0.03125), theory.rational_to_f32(effective_cap))
	cur_off := theory.Rational{0, 1}
	any_reg_custom := false
	any_grace := false
	beam_groups: [MAX_VOICE_ENTRIES]int
	beam_beamed: [MAX_VOICE_ENTRIES]bool
	beam_up: [MAX_VOICE_ENTRIES]bool
	theory.compute_entry_beam_groups(entries[:n], cap, beam_groups[:n])
	compute_beam_group_stem_dirs(
		entries[:n],
		beam_groups[:n],
		clef,
		d_to_written,
		c_to_written,
		beam_beamed[:n],
		beam_up[:n],
	)

	for i in 0 ..< n {
		entry := &entries[i]
		scale := layer.entry_scale(entry.is_grace)
		eff_space := space * scale
		kind, dots := theory.classify_duration(entry.duration)
		dot_span := layer.augmentation_dots_span(dots, eff_space)
		l_ext: f32 = 0.0
		r_ext: f32 = 0.0
		if len(entry.notes) == 0 {
			rw := layer.glyph_advance(atlas, theory.rest_glyph(kind), em_size)
			l_ext = rw * 0.5
			r_ext = rw * 0.5 + dot_span
		}
		else {
			cl := layer.compute_entry_chord_layout(
				atlas,
				entry,
				clef,
				&bar_acc,
				0.0,
				0.0,
				space,
				d_to_written,
				c_to_written,
				beam_beamed[i],
				beam_up[i],
			)
			l_ext = max(cl.head_w * 0.5, -min(cl.min_head_x, cl.min_acc_x))
			r_ext = max(cl.head_w * 0.5, cl.max_head_r + dot_span)
			if cl.stem_up && !beam_beamed[i] {
				if _, has_flag := theory.flag_glyph(kind, true); has_flag {
					r_ext = max(r_ext, cl.head_w * 0.5 + eff_space * 0.75)
				}
			}
		}

		x_off := (i == ignore_x_offset_idx) ? f32(0.0) : entry.x_offset
		if entry.is_grace {
			any_grace = true
			gb_f := clamp(theory.rational_to_f32(entry.grace_beat), 0.0, cap_f)
			beat_u := gb_f / cap_f
			out[i] = Entry_Span {
				cx        = measure_u_to_x(notes_x0, usable_w, space, beat_u + x_off),
				left_ext  = l_ext,
				right_ext = r_ext,
			}
		}
		else {
			off_f := clamp(theory.rational_to_f32(cur_off), 0.0, cap_f)
			beat_u := off_f / cap_f
			if abs(x_off) >= 0.0005 {
				any_reg_custom = true
			}
			out[i] = Entry_Span {
				cx        = measure_u_to_x(notes_x0, usable_w, space, beat_u + x_off),
				left_ext  = l_ext,
				right_ext = r_ext,
			}
			cur_off = theory.rational_add(cur_off, entry.duration)
		}
	}

	if !any_grace {
		if any_reg_custom {
			for i in 0 ..< n {
				x_off := (i == ignore_x_offset_idx) ? f32(0.0) : entries[i].x_offset
				if abs(x_off) >= 0.0005 {
					lo_x, hi_x := entry_drag_bounds(out[:n], i, notes_x0, usable_w, space)
					out[i].cx = clamp(out[i].cx, lo_x, hi_x)
				}
			}
			for i := n - 1; i >= 0; i -= 1 {
				x_off := (i == ignore_x_offset_idx) ? f32(0.0) : entries[i].x_offset
				if abs(x_off) >= 0.0005 {
					lo_x, hi_x := entry_drag_bounds(out[:n], i, notes_x0, usable_w, space)
					out[i].cx = clamp(out[i].cx, lo_x, hi_x)
				}
			}
		}
		return n
	}

	// Clamp any custom horizontal offsets on regular entries against neighboring regular entries first
	if any_reg_custom {
		for i in 0 ..< n {
			x_off := (i == ignore_x_offset_idx) ? f32(0.0) : entries[i].x_offset
			if !entries[i].is_grace && abs(x_off) >= 0.0005 {
				prev_reg := -1
				for p := i - 1; p >= 0; p -= 1 {
					if !entries[p].is_grace {
						prev_reg = p
						break
					}
				}
				next_reg := -1
				for q in i + 1 ..< n {
					if !entries[q].is_grace {
						next_reg = q
						break
					}
				}
				l_anc := prev_reg >= 0 ? out[prev_reg].cx : notes_x0
				l_clr :=
					(prev_reg >= 0 ? (out[prev_reg].right_ext + space * 0.35) : (space * 0.55)) +
					out[i].left_ext
				r_anc := next_reg >= 0 ? out[next_reg].cx : (notes_x0 + usable_w)
				r_clr :=
					(next_reg >= 0 ? (out[next_reg].left_ext + space * 0.35) : (space * 0.55)) +
					out[i].right_ext
				lo_x, hi_x := neighbor_corridor_bounds(l_anc, l_clr, r_anc, r_clr)
				out[i].cx = clamp(out[i].cx, lo_x, hi_x)
			}
		}
	}

	gap_to_principal := space * 0.48
	gap_between_graces := space * 0.36

	// Position `.Next` grace clusters tucked immediately before their anchored large note
	idx := 0
	for idx < n {
		if !entries[idx].is_grace || entries[idx].grace_anchor != .Next {
			idx += 1
			continue
		}
		g0 := idx
		g1 := idx
		for g1 + 1 < n && entries[g1 + 1].is_grace && entries[g1 + 1].grace_anchor == .Next {
			g1 += 1
		}
		idx = g1 + 1
		if g1 + 1 >= n || entries[g1 + 1].is_grace || len(entries[g1 + 1].notes) == 0 {
			continue
		}
		p_idx := g1 + 1
		cluster_w := gap_to_principal
		for k in g0 ..= g1 {
			cluster_w += out[k].left_ext + out[k].right_ext
			if k > g0 {
				cluster_w += gap_between_graces
			}
		}

		min_left_edge := notes_x0 + space * 0.42
		if g0 > 0 {
			min_left_edge = max(min_left_edge, out[g0 - 1].cx + out[g0 - 1].right_ext + space * 0.30)
		}

		// If the very first beat has `.Next` grace notes that would collide with the clef/time-sig/barline,
		// nudge the beat-0 principal note right slightly (when not manually pinned) to make engraving room.
		p_xoff := (p_idx == ignore_x_offset_idx) ? f32(0.0) : entries[p_idx].x_offset
		if g0 == 0 && abs(p_xoff) < 0.0005 {
			needed_p_cx := min_left_edge + cluster_w + out[p_idx].left_ext
			if needed_p_cx > out[p_idx].cx {
				max_p_cx := notes_x0 + usable_w - space * 0.55 - out[p_idx].right_ext
				for q in p_idx + 1 ..< n {
					if !entries[q].is_grace {
						max_p_cx = min(
							max_p_cx,
							out[q].cx - out[q].left_ext - space * 0.65 - out[p_idx].right_ext,
						)
						break
					}
				}
				if max_p_cx > out[p_idx].cx {
					out[p_idx].cx = min(needed_p_cx, max_p_cx)
				}
			}
		}

		p_left_edge := out[p_idx].cx - out[p_idx].left_ext
		avail_w := p_left_edge - min_left_edge
		scale_gap: f32 = 1.0
		if avail_w < cluster_w && cluster_w > 0.001 {
			scale_gap = clamp(avail_w / cluster_w, 0.25, 1.0)
		}

		cur_right := p_left_edge - gap_to_principal * scale_gap
		for k := g1; k >= g0; k -= 1 {
			base_cx := cur_right - out[k].right_ext * scale_gap
			cur_right = base_cx - out[k].left_ext * scale_gap - gap_between_graces * scale_gap
			gx_off := (k == ignore_x_offset_idx) ? f32(0.0) : entries[k].x_offset
			if abs(gx_off) >= 0.0005 {
				base_u := measure_x_to_u(notes_x0, usable_w, space, base_cx)
				out[k].cx = measure_u_to_x(notes_x0, usable_w, space, base_u + gx_off)
			}
			else {
				out[k].cx = base_cx
			}
		}
	}

	// Position `.Prev` grace clusters tucked immediately after their anchored large note
	idx = 0
	for idx < n {
		if !entries[idx].is_grace || entries[idx].grace_anchor != .Prev {
			idx += 1
			continue
		}
		g0 := idx
		g1 := idx
		for g1 + 1 < n && entries[g1 + 1].is_grace && entries[g1 + 1].grace_anchor == .Prev {
			g1 += 1
		}
		idx = g1 + 1
		if g0 <= 0 || entries[g0 - 1].is_grace || len(entries[g0 - 1].notes) == 0 {
			continue
		}
		p_idx := g0 - 1
		cluster_w := gap_to_principal
		for k in g0 ..= g1 {
			cluster_w += out[k].left_ext + out[k].right_ext
			if k > g0 {
				cluster_w += gap_between_graces
			}
		}

		max_right_edge := notes_x0 + usable_w - space * 0.38
		if g1 + 1 < n {
			max_right_edge = min(
				max_right_edge,
				out[g1 + 1].cx - out[g1 + 1].left_ext - space * 0.30,
			)
		}

		p_right_edge := out[p_idx].cx + out[p_idx].right_ext
		avail_w := max_right_edge - p_right_edge
		scale_gap: f32 = 1.0
		if avail_w < cluster_w && cluster_w > 0.001 {
			scale_gap = clamp(avail_w / cluster_w, 0.25, 1.0)
		}

		cur_left := p_right_edge + gap_to_principal * scale_gap
		for k in g0 ..= g1 {
			base_cx := cur_left + out[k].left_ext * scale_gap
			cur_left = base_cx + out[k].right_ext * scale_gap + gap_between_graces * scale_gap
			gx_off := (k == ignore_x_offset_idx) ? f32(0.0) : entries[k].x_offset
			if abs(gx_off) >= 0.0005 {
				base_u := measure_x_to_u(notes_x0, usable_w, space, base_cx)
				out[k].cx = measure_u_to_x(notes_x0, usable_w, space, base_u + gx_off)
			}
			else {
				out[k].cx = base_cx
			}
		}
	}

	// Prevent unanchored `.None` grace notes without custom x_offset from stacking identically on top of a neighbor
	for i in 1 ..< n {
		x_off := (i == ignore_x_offset_idx) ? f32(0.0) : entries[i].x_offset
		if entries[i].is_grace && entries[i].grace_anchor == .None && abs(x_off) < 0.0005 {
			min_cx := out[i - 1].cx + out[i - 1].right_ext + space * 0.28 + out[i].left_ext
			max_cx := notes_x0 + usable_w - space * 0.38 - out[i].right_ext
			if out[i].cx < min_cx && min_cx <= max_cx {
				out[i].cx = min_cx
			}
		}
	}

	// Final corridor clamp for any grace notes with custom x_offset
	for i in 0 ..< n {
		x_off := (i == ignore_x_offset_idx) ? f32(0.0) : entries[i].x_offset
		if entries[i].is_grace && abs(x_off) >= 0.0005 {
			lo_x, hi_x := entry_drag_bounds(out[:n], i, notes_x0, usable_w, space, entries[:n])
			out[i].cx = clamp(out[i].cx, lo_x, hi_x)
		}
	}

	return n
}

compute_voice_beams :: proc(
	entries: []theory.Entry,
	spans: []Entry_Span,
	time_sig: theory.Rational,
	clef: theory.Clef,
	top_center_y, space: f32,
	d_to_written, c_to_written: int,
	atlas: ^layer.Glyph_Atlas,
	out_stems: []Entry_Beam_Stem,
	out_segments: []Beam_Segment,
) -> int {
	n := min(len(entries), len(spans), len(out_stems), MAX_VOICE_ENTRIES)
	for i in 0 ..< n {
		out_stems[i] = {}
	}
	if n < 2 {
		return 0
	}

	group_ids: [MAX_VOICE_ENTRIES]int
	group_cnt := theory.compute_entry_beam_groups(entries[:n], time_sig, group_ids[:n])
	if group_cnt <= 0 {
		return 0
	}

	onsets: [MAX_VOICE_ENTRIES]theory.Rational
	cur_off := theory.Rational{0, 1}
	for i in 0 ..< n {
		onsets[i] = cur_off
		if !entries[i].is_grace {
			cur_off = theory.rational_add(cur_off, entries[i].duration)
		}
	}

	mid_y := top_center_y + 2.0 * space

	visited_gid: [MAX_VOICE_ENTRIES]bool
	members: [MAX_VOICE_ENTRIES]int
	lvl: [MAX_VOICE_ENTRIES]int
	stem_x: [MAX_VOICE_ENTRIES]f32
	high_y: [MAX_VOICE_ENTRIES]f32
	low_y: [MAX_VOICE_ENTRIES]f32

	seg_cnt := 0
	for start_i in 0 ..< n {
		gid := group_ids[start_i]
		if gid < 0 || gid >= MAX_VOICE_ENTRIES || visited_gid[gid] {
			continue
		}
		visited_gid[gid] = true
		m := 0
		for scan_i in start_i ..< n {
			if group_ids[scan_i] == gid && m < len(members) {
				members[m] = scan_i
				m += 1
			}
		}
		if m < 2 {
			continue
		}

		group_is_grace := entries[members[0]].is_grace
		scale := layer.entry_scale(group_is_grace)
		eff_space := space * scale
		em_size := eff_space * 4.0
		stem_thick := group_is_grace ? max(0.58, space * 0.095) : max(0.7, space * 0.12)
		beam_thick := eff_space * 0.50
		beam_gap := eff_space * 0.25
		beam_stride := beam_thick + beam_gap

		max_lvl := 1
		up_dist := min(int)
		down_dist := min(int)
		step_sum := 0

		for k in 0 ..< m {
			e := &entries[members[k]]
			kind, _ := theory.classify_duration(e.duration)
			lk := max(1, theory.beam_level(kind))
			lvl[k] = lk
			max_lvl = max(max_lvl, lk)

			min_st := max(int)
			max_st := min(int)
			for note in e.notes {
				wp := theory.transpose_pitch(note.pitch, d_to_written, c_to_written)
				st := theory.pitch_to_staff_step(wp, clef)
				min_st = min(min_st, st)
				max_st = max(max_st, st)
				step_sum += (st - 4)
			}
			up_dist = max(up_dist, 4 - min_st)
			down_dist = max(down_dist, max_st - 4)
			high_y[k] = top_center_y + f32(min_st) * (space * 0.5)
			low_y[k] = top_center_y + f32(max_st) * (space * 0.5)
		}

		stem_up, is_overridden := resolve_beam_group_stem_up(
			entries[:n],
			members[:m],
			group_is_grace,
			up_dist,
			down_dist,
			step_sum,
		)

		for k in 0 ..< m {
			i := members[k]
			kind, _ := theory.classify_duration(entries[i].duration)
			head_w := layer.glyph_advance(atlas, theory.notehead_glyph(kind), em_size)
			head_x := spans[i].cx - head_w * 0.5
			stem_x[k] = stem_up ? (head_x + head_w - stem_thick) : head_x
		}

		span_dx := max(0.001, stem_x[m - 1] - stem_x[0])
		anchor_0 := stem_up ? high_y[0] : low_y[0]
		anchor_last := stem_up ? high_y[m - 1] : low_y[m - 1]
		raw_dy := (anchor_last - anchor_0) * 0.5

		if m >= 3 {
			lo_end := min(anchor_0, anchor_last)
			hi_end := max(anchor_0, anchor_last)
			for k in 1 ..< m - 1 {
				ak := stem_up ? high_y[k] : low_y[k]
				if ak < lo_end - 0.01 || ak > hi_end + 0.01 {
					raw_dy = 0.0
					break
				}
			}
		}

		max_dy := min(m == 2 ? eff_space * 1.15 : eff_space * 1.45, span_dx * 0.20)
		slope_dy := clamp(raw_dy, -max_dy, max_dy)
		slope_per_pt := slope_dy / span_dx

		stack_h := beam_thick + f32(max_lvl - 1) * beam_stride
		min_outer_len :=
			group_is_grace ? max(space * 2.15, stack_h + space * 1.25) : max(space * 3.35, stack_h + space * 1.85)
		stem_reach_y := group_is_grace ? (top_center_y + 2.35 * space) : mid_y
		stem_reach_down_y := group_is_grace ? (top_center_y + 1.65 * space) : mid_y

		y0_outer: f32
		if stem_up {
			y0_outer = max(f32)
			for k in 0 ..< m {
				req_top := min(high_y[k] - min_outer_len, stem_reach_y)
				y0_outer = min(y0_outer, req_top - (stem_x[k] - stem_x[0]) * slope_per_pt)
			}
		}
		else {
			y0_outer = -max(f32)
			for k in 0 ..< m {
				req_bot := max(low_y[k] + min_outer_len, stem_reach_down_y)
				y0_outer = max(y0_outer, req_bot - (stem_x[k] - stem_x[0]) * slope_per_pt)
			}
		}

		for k in 0 ..< m {
			i := members[k]
			sx := stem_x[k]
			yo_edge := y0_outer + (sx - stem_x[0]) * slope_per_pt
			yo_mid := y0_outer + ((sx + stem_thick * 0.5) - stem_x[0]) * slope_per_pt
			s_top, s_bot: f32
			if stem_up {
				s_top = yo_mid + beam_thick * 0.5
				s_bot = low_y[k] - eff_space * 0.14
			}
			else {
				s_top = high_y[k] + eff_space * 0.14
				s_bot = yo_mid - beam_thick * 0.5
			}
			out_stems[i] = Entry_Beam_Stem {
				beamed     = true,
				stem_up    = stem_up,
				stem_x     = sx,
				stem_top   = s_top,
				stem_bot   = s_bot,
				stem_thick = stem_thick,
				overhead_y = yo_edge,
			}
		}

		level_top_y :: proc(
			x, x0, y0_out, slope: f32,
			is_up: bool,
			level: int,
			b_thick, b_stride: f32,
		) -> f32 {
			yo := y0_out + (x - x0) * slope
			if is_up {
				return yo + f32(level - 1) * b_stride
			}
			return (yo - b_thick) - f32(level - 1) * b_stride
		}

		// Primary beam (Level 1) spans outer left edge of first stem to outer right edge of last stem
		first_e_i16 := i16(members[0])
		p_x0 := stem_x[0]
		p_x1 := stem_x[m - 1] + stem_thick
		if p_x1 > p_x0 + 0.1 && seg_cnt < len(out_segments) {
			out_segments[seg_cnt] = Beam_Segment {
				x0         = p_x0,
				y0         = level_top_y(
					p_x0,
					stem_x[0],
					y0_outer,
					slope_per_pt,
					stem_up,
					1,
					beam_thick,
					beam_stride,
				),
				x1         = p_x1,
				y1         = level_top_y(
					p_x1,
					stem_x[0],
					y0_outer,
					slope_per_pt,
					stem_up,
					1,
					beam_thick,
					beam_stride,
				),
				thick      = beam_thick,
				entry_idx  = first_e_i16,
				is_primary = true,
				is_custom  = is_overridden,
				stem_up    = stem_up,
			}
			seg_cnt += 1
		}

		// Secondary (16th) & tertiary (32nd) beams and isolated fractional stubs
		for level in 2 ..= max_lvl {
			k := 0
			for k < m {
				if lvl[k] < level {
					k += 1
					continue
				}
				r_end := k
				for r_end + 1 < m &&
				    lvl[r_end + 1] >= level &&
				    (group_is_grace ||
						    !theory.beam_breaks_sublevel(level, onsets[members[r_end + 1]])) {
					r_end += 1
				}
				if r_end > k {
					bx0 := stem_x[k]
					bx1 := stem_x[r_end] + stem_thick
					if bx1 > bx0 + 0.1 && seg_cnt < len(out_segments) {
						out_segments[seg_cnt] = Beam_Segment {
							x0        = bx0,
							y0        = level_top_y(
								bx0,
								stem_x[0],
								y0_outer,
								slope_per_pt,
								stem_up,
								level,
								beam_thick,
								beam_stride,
							),
							x1        = bx1,
							y1        = level_top_y(
								bx1,
								stem_x[0],
								y0_outer,
								slope_per_pt,
								stem_up,
								level,
								beam_thick,
								beam_stride,
							),
							thick     = beam_thick,
							entry_idx = first_e_i16,
							is_custom = is_overridden,
							stem_up   = stem_up,
						}
						seg_cnt += 1
					}
					k = r_end + 1
				}
				else {
					points_right := theory.isolated_beamlet_points_right(
						k,
						m,
						onsets[members[k]],
						level,
					)
					bx0, bx1: f32
					if points_right {
						gap :=
							(k + 1 < m) ? max(eff_space * 0.5, stem_x[k + 1] - stem_x[k]) : eff_space * 2.4
						stub_w := min(eff_space * 1.15, gap * 0.46)
						bx0 = stem_x[k]
						bx1 = stem_x[k] + stem_thick + stub_w
					}
					else {
						gap :=
							(k > 0) ? max(eff_space * 0.5, stem_x[k] - (stem_x[k - 1] + stem_thick)) : eff_space * 2.4
						stub_w := min(eff_space * 1.15, gap * 0.46)
						bx0 = stem_x[k] - stub_w
						bx1 = stem_x[k] + stem_thick
					}
					if bx1 > bx0 + 0.1 && seg_cnt < len(out_segments) {
						out_segments[seg_cnt] = Beam_Segment {
							x0        = bx0,
							y0        = level_top_y(
								bx0,
								stem_x[0],
								y0_outer,
								slope_per_pt,
								stem_up,
								level,
								beam_thick,
								beam_stride,
							),
							x1        = bx1,
							y1        = level_top_y(
								bx1,
								stem_x[0],
								y0_outer,
								slope_per_pt,
								stem_up,
								level,
								beam_thick,
								beam_stride,
							),
							thick     = beam_thick,
							entry_idx = first_e_i16,
							is_custom = is_overridden,
							stem_up   = stem_up,
						}
						seg_cnt += 1
					}
					k += 1
				}
			}
		}
	}

	return seg_cnt
}
