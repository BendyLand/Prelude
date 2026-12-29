package score

import "../layer"
import "../theory"

@(private = "file")
mid_measure_sig_width :: proc(
	space, ts_w: f32,
	key_changed: bool,
	cur_fifths: int,
	time_changed: bool,
) -> f32 {
	if !key_changed && !time_changed {
		return 0.0
	}
	w := space * 0.6
	if key_changed && cur_fifths != 0 {
		w += layer.key_sig_width(cur_fifths, space) + space * 0.5
	}
	if time_changed {
		w += ts_w + space * 0.6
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
		prev_meta := staff.measures[m_idx - 1].meta
		tr := theory.Transposition {
			diatonic  = tr_diatonic,
			chromatic = tr_chromatic,
		}
		_, _, cur_key := theory.effective_transposition(tr, sm.meta.key_sig, display_transposed)
		_, _, prev_key := theory.effective_transposition(tr, prev_meta.key_sig, display_transposed)
		key_changed := cur_key != prev_key
		time_changed := sm.meta.time_sig != prev_meta.time_sig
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
			mid_measure_sig_width(space, ts_w, key_changed, int(cur_key), time_changed)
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
		stem_up :=
			group_is_grace ? true : ((down_dist != up_dist) ? (down_dist > up_dist) : (step_sum > 0))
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

		stem_up :=
			group_is_grace ? true : ((down_dist != up_dist) ? (down_dist > up_dist) : (step_sum > 0))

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
				req_bot := max(low_y[k] + min_outer_len, mid_y)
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
		p_x0 := stem_x[0]
		p_x1 := stem_x[m - 1] + stem_thick
		if p_x1 > p_x0 + 0.1 && seg_cnt < len(out_segments) {
			out_segments[seg_cnt] = Beam_Segment {
				x0    = p_x0,
				y0    = level_top_y(
					p_x0,
					stem_x[0],
					y0_outer,
					slope_per_pt,
					stem_up,
					1,
					beam_thick,
					beam_stride,
				),
				x1    = p_x1,
				y1    = level_top_y(
					p_x1,
					stem_x[0],
					y0_outer,
					slope_per_pt,
					stem_up,
					1,
					beam_thick,
					beam_stride,
				),
				thick = beam_thick,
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
							x0    = bx0,
							y0    = level_top_y(
								bx0,
								stem_x[0],
								y0_outer,
								slope_per_pt,
								stem_up,
								level,
								beam_thick,
								beam_stride,
							),
							x1    = bx1,
							y1    = level_top_y(
								bx1,
								stem_x[0],
								y0_outer,
								slope_per_pt,
								stem_up,
								level,
								beam_thick,
								beam_stride,
							),
							thick = beam_thick,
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
							x0    = bx0,
							y0    = level_top_y(
								bx0,
								stem_x[0],
								y0_outer,
								slope_per_pt,
								stem_up,
								level,
								beam_thick,
								beam_stride,
							),
							x1    = bx1,
							y1    = level_top_y(
								bx1,
								stem_x[0],
								y0_outer,
								slope_per_pt,
								stem_up,
								level,
								beam_thick,
								beam_stride,
							),
							thick = beam_thick,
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
				if disp_key != 0 {
					w += layer.key_sig_width(int(disp_key), space) + space * 0.6
				}
				show_time :=
					start_m == 0 ||
					(start_m > 0 && meta.time_sig != staff.measures[start_m - 1].meta.time_sig)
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