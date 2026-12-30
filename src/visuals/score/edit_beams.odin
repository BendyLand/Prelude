package score

import "../layer"
import "../theory"

primary_beam_handle_pos :: proc "contextless" (seg: Beam_Segment, space: f32) -> [2]f32 {
	mid_x := (seg.x0 + seg.x1) * 0.5
	mid_top_y := (seg.y0 + seg.y1) * 0.5
	hy := seg.stem_up ? (mid_top_y - space * 0.46) : (mid_top_y + seg.thick + space * 0.46)
	return {mid_x, hy}
}

@(private = "file")
beam_group_metrics :: proc(
	entries: []theory.Entry,
	members: []int,
	clef: theory.Clef,
	d_to_w, c_to_w: int,
) -> (
	group_is_grace: bool,
	auto_up: bool,
	eff_up: bool,
	overridden: bool,
) {
	if len(members) == 0 {
		return false, true, true, false
	}
	group_is_grace = entries[members[0]].is_grace
	up_dist := min(int)
	down_dist := min(int)
	step_sum := 0
	for idx in members {
		e := &entries[idx]
		min_st := max(int)
		max_st := min(int)
		for note in e.notes {
			wp := theory.transpose_pitch(note.pitch, d_to_w, c_to_w)
			st := theory.pitch_to_staff_step(wp, clef)
			min_st = min(min_st, st)
			max_st = max(max_st, st)
			step_sum += (st - 4)
		}
		up_dist = max(up_dist, 4 - min_st)
		down_dist = max(down_dist, max_st - 4)
	}
	auto_up =
		group_is_grace ? true : ((down_dist != up_dist) ? (down_dist > up_dist) : (step_sum > 0))
	eff_up, overridden = resolve_beam_group_stem_up(
		entries,
		members,
		group_is_grace,
		up_dist,
		down_dist,
		step_sum,
	)
	return
}

@(private = "file")
apply_voice_beam_group_flip :: proc(
	entries: []theory.Entry,
	members: []int,
	clef: theory.Clef,
	tr: theory.Transposition,
	concert_key: i8,
	display_transposed: bool,
	reset_auto: bool,
) -> bool {
	if len(members) < 2 {
		return false
	}
	if reset_auto {
		changed := false
		for idx in members {
			if entries[idx].stem_dir != .Auto {
				entries[idx].stem_dir = .Auto
				changed = true
			}
		}
		return changed
	}

	d_to_w, c_to_w, _ := theory.effective_transposition(tr, concert_key, display_transposed)
	_, auto_disp, eff_up, _ := beam_group_metrics(entries, members, clef, d_to_w, c_to_w)
	_, auto_concert, _, _ := beam_group_metrics(entries, members, clef, 0, 0)

	want_up := !eff_up
	target_dir: theory.Stem_Dir =
		(want_up == auto_disp && want_up == auto_concert) ? .Auto : (want_up ? .Up : .Down)

	changed := false
	for idx in members {
		if entries[idx].stem_dir != target_dir {
			entries[idx].stem_dir = target_dir
			changed = true
		}
	}
	return changed
}

flip_beam_group_at :: proc(
	s: ^Score,
	part_idx, staff_idx, measure_idx, voice_idx, entry_idx: int,
	reset_auto: bool = false,
) -> bool {
	if s == nil || part_idx < 0 || part_idx >= len(s.parts) {
		return false
	}
	part := &s.parts[part_idx]
	if staff_idx < 0 || staff_idx >= len(part.staves) {
		return false
	}
	staff := &part.staves[staff_idx]
	if measure_idx < 0 || measure_idx >= len(staff.measures) {
		return false
	}
	sm := &staff.measures[measure_idx]
	if voice_idx < 0 || voice_idx >= len(sm.voices) {
		return false
	}
	entries := sm.voices[voice_idx].entries[:]
	n := min(len(entries), MAX_VOICE_ENTRIES)
	if entry_idx < 0 || entry_idx >= n || n < 2 {
		return false
	}

	group_ids: [MAX_VOICE_ENTRIES]int
	theory.compute_entry_beam_groups(entries[:n], sm.meta.time_sig, group_ids[:n])
	gid := group_ids[entry_idx]
	if gid < 0 {
		return false
	}

	members: [MAX_VOICE_ENTRIES]int
	m := 0
	for i in 0 ..< n {
		if group_ids[i] == gid && m < len(members) {
			members[m] = i
			m += 1
		}
	}
	return apply_voice_beam_group_flip(
		entries[:n],
		members[:m],
		staff.clef,
		part.transpose,
		sm.meta.key_sig,
		!s.concert_pitch,
		reset_auto,
	)
}

flip_selected_note_beam :: proc(
	s: ^Score,
	sn: Selected_Note,
	reset_auto: bool = false,
) -> bool {
	if !sn.active {
		return false
	}
	return flip_beam_group_at(
		s,
		sn.part_idx,
		sn.staff_idx,
		sn.measure_idx,
		sn.voice_idx,
		sn.entry_idx,
		reset_auto,
	)
}

flip_selection_beams :: proc(
	s: ^Score,
	sel: Selection,
	reset_auto: bool = false,
) -> bool {
	if s == nil || !sel.active {
		return false
	}
	total := measure_count(s)
	if total <= 0 {
		return false
	}
	m_lo := clamp(sel.start_measure, 0, total - 1)
	m_hi := clamp(sel.end_measure, m_lo, total - 1)
	start_b, end_b := selection_beat_bounds(s, sel)
	disp_transposed := !s.concert_pitch

	changed := false
	p_lo, p_hi := visible_part_range(s)
	flat_s := 0
	for p_idx in p_lo ..< p_hi {
		part := &s.parts[p_idx]
		for &staff in part.staves {
			if flat_s >= sel.start_staff && flat_s <= sel.end_staff {
				for m in m_lo ..= min(m_hi, len(staff.measures) - 1) {
					sm := &staff.measures[m]
					for &voice in sm.voices {
						entries := voice.entries[:]
						n := min(len(entries), MAX_VOICE_ENTRIES)
						if n < 2 {
							continue
						}
						group_ids: [MAX_VOICE_ENTRIES]int
						group_cnt := theory.compute_entry_beam_groups(
							entries[:n],
							sm.meta.time_sig,
							group_ids[:n],
						)
						if group_cnt <= 0 {
							continue
						}
						visited: [MAX_VOICE_ENTRIES]bool
						members: [MAX_VOICE_ENTRIES]int
						for i in 0 ..< n {
							gid := group_ids[i]
							if gid < 0 || gid >= MAX_VOICE_ENTRIES || visited[gid] {
								continue
							}
							visited[gid] = true
							mc := 0
							overlaps := false
							for j in i ..< n {
								if group_ids[j] == gid && mc < len(members) {
									members[mc] = j
									mc += 1
									eb := voice_entry_effective_beat(entries[:n], j)
									if compare_dynamic_pos(m, eb, m_lo, start_b) >= 0 &&
									   compare_dynamic_pos(m, eb, m_hi, end_b) < 0 {
										overlaps = true
									}
								}
							}
							if overlaps &&
							   apply_voice_beam_group_flip(
								   entries[:n],
								   members[:mc],
								   staff.clef,
								   part.transpose,
								   sm.meta.key_sig,
								   disp_transposed,
								   reset_auto,
							   ) {
								changed = true
							}
						}
					}
				}
			}
			flat_s += 1
		}
	}
	return changed
}

selected_note_beam_state :: proc(
	s: ^Score,
	sn: Selected_Note,
) -> (
	beamed: bool,
	stem_up: bool,
	overridden: bool,
) {
	if s == nil || !sn.active || sn.part_idx < 0 || sn.part_idx >= len(s.parts) {
		return false, true, false
	}
	part := &s.parts[sn.part_idx]
	if sn.staff_idx < 0 || sn.staff_idx >= len(part.staves) {
		return false, true, false
	}
	staff := &part.staves[sn.staff_idx]
	if sn.measure_idx < 0 || sn.measure_idx >= len(staff.measures) {
		return false, true, false
	}
	sm := &staff.measures[sn.measure_idx]
	if sn.voice_idx < 0 || sn.voice_idx >= len(sm.voices) {
		return false, true, false
	}
	entries := sm.voices[sn.voice_idx].entries[:]
	n := min(len(entries), MAX_VOICE_ENTRIES)
	if sn.entry_idx < 0 || sn.entry_idx >= n || n < 2 {
		return false, true, false
	}
	group_ids: [MAX_VOICE_ENTRIES]int
	theory.compute_entry_beam_groups(entries[:n], sm.meta.time_sig, group_ids[:n])
	gid := group_ids[sn.entry_idx]
	if gid < 0 {
		return false, true, false
	}
	members: [MAX_VOICE_ENTRIES]int
	mc := 0
	for i in 0 ..< n {
		if group_ids[i] == gid && mc < len(members) {
			members[mc] = i
			mc += 1
		}
	}
	if mc < 2 {
		return false, true, false
	}
	d_to_w, c_to_w, _ := theory.effective_transposition(
		part.transpose,
		sm.meta.key_sig,
		!s.concert_pitch,
	)
	_, _, eff_up, has_ov := beam_group_metrics(entries[:n], members[:mc], staff.clef, d_to_w, c_to_w)
	return true, eff_up, has_ov
}

selection_beam_state :: proc(
	s: ^Score,
	sel: Selection,
) -> (
	has_beamed: bool,
	stem_up: bool,
	any_overridden: bool,
) {
	if s == nil || !sel.active {
		return false, true, false
	}
	total := measure_count(s)
	if total <= 0 {
		return false, true, false
	}
	m_lo := clamp(sel.start_measure, 0, total - 1)
	m_hi := clamp(sel.end_measure, m_lo, total - 1)
	start_b, end_b := selection_beat_bounds(s, sel)
	disp_transposed := !s.concert_pitch

	first_seen := false
	p_lo, p_hi := visible_part_range(s)
	flat_s := 0
	for p_idx in p_lo ..< p_hi {
		part := &s.parts[p_idx]
		for &staff in part.staves {
			if flat_s >= sel.start_staff && flat_s <= sel.end_staff {
				for m in m_lo ..= min(m_hi, len(staff.measures) - 1) {
					sm := &staff.measures[m]
					d_to_w, c_to_w, _ := theory.effective_transposition(
						part.transpose,
						sm.meta.key_sig,
						disp_transposed,
					)
					for &voice in sm.voices {
						entries := voice.entries[:]
						n := min(len(entries), MAX_VOICE_ENTRIES)
						if n < 2 {
							continue
						}
						group_ids: [MAX_VOICE_ENTRIES]int
						if theory.compute_entry_beam_groups(
							entries[:n],
							sm.meta.time_sig,
							group_ids[:n],
						) <=
						   0 {
							continue
						}
						visited: [MAX_VOICE_ENTRIES]bool
						members: [MAX_VOICE_ENTRIES]int
						for i in 0 ..< n {
							gid := group_ids[i]
							if gid < 0 || gid >= MAX_VOICE_ENTRIES || visited[gid] {
								continue
							}
							visited[gid] = true
							mc := 0
							overlaps := false
							for j in i ..< n {
								if group_ids[j] == gid && mc < len(members) {
									members[mc] = j
									mc += 1
									eb := voice_entry_effective_beat(entries[:n], j)
									if compare_dynamic_pos(m, eb, m_lo, start_b) >= 0 &&
									   compare_dynamic_pos(m, eb, m_hi, end_b) < 0 {
										overlaps = true
									}
								}
							}
							if overlaps && mc >= 2 {
								_, _, eff_up, has_ov := beam_group_metrics(
									entries[:n],
									members[:mc],
									staff.clef,
									d_to_w,
									c_to_w,
								)
								has_beamed = true
								if !first_seen {
									stem_up = eff_up
									first_seen = true
								}
								if has_ov {
									any_overridden = true
								}
							}
						}
					}
				}
			}
			flat_s += 1
		}
	}
	return has_beamed, first_seen ? stem_up : true, any_overridden
}

hit_test_beam_at_world :: proc(
	s: ^Score,
	layout: ^Score_Layout,
	atlas: ^layer.Glyph_Atlas,
	world_pos: [2]f32,
	include_handle: bool = false,
) -> (
	part_idx, staff_idx, measure_idx, voice_idx, entry_idx: int,
	ok: bool,
) {
	if s == nil || layout == nil || layout.system_count <= 0 {
		return 0, 0, 0, 0, 0, false
	}
	space := layout.space
	bar_pad_x := space * 0.35
	bar_pad_y := space * 0.45
	handle_tol := space * 0.72
	best_dist_sq := max(f32)

	spans: [MAX_VOICE_ENTRIES]Entry_Span
	beam_stems: [MAX_VOICE_ENTRIES]Entry_Beam_Stem
	beam_segs: [MAX_BEAM_SEGMENTS]Beam_Segment

	p_lo, p_hi := visible_part_range(s)
	for sys_idx in 0 ..< layout.system_count {
		sys := layout.systems[sys_idx]
		sys_h := system_height_at(layout, sys_idx)
		if world_pos.x < sys.x - space * 2.0 ||
		   world_pos.x > sys.x + sys.staff_w + space * 2.0 ||
		   world_pos.y < sys.y - space * 6.0 ||
		   world_pos.y > sys.y + sys_h + space * 6.0 {
			continue
		}

		flat_s := 0
		for p_i in p_lo ..< p_hi {
			part := &s.parts[p_i]
			for &staff, st_i in part.staves {
				staff_y := staff_y_in_system(layout, sys_idx, flat_s)
				flat_s += 1
				if world_pos.y < staff_y - space * 5.5 ||
				   world_pos.y > staff_y + layout.staff_h + space * 5.5 {
					continue
				}
				top_center_y := staff_y + layout.line_thick * 0.5
				m_hi := min(sys.end_measure, len(staff.measures))
				for m_i in sys.start_measure ..< m_hi {
					bx, bw := measure_x_and_w(layout, m_i)
					if world_pos.x < bx - space || world_pos.x > bx + bw + space {
						continue
					}
					sm := &staff.measures[m_i]
					mf := compute_staff_measure_frame(s, layout, atlas, p_i, st_i, sys_idx, m_i)
					for &voice, v_i in sm.voices {
						if len(voice.entries) < 2 {
							continue
						}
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
						seg_n := compute_voice_beams(
							voice.entries[:span_n],
							spans[:span_n],
							sm.meta.time_sig,
							staff.clef,
							top_center_y,
							space,
							mf.d_to_written,
							mf.c_to_written,
							atlas,
							beam_stems[:span_n],
							beam_segs[:],
						)
						for k in 0 ..< seg_n {
							seg := beam_segs[k]
							if include_handle && seg.is_primary {
								hp := primary_beam_handle_pos(seg, space)
								hdx := abs(world_pos.x - hp.x)
								hdy := abs(world_pos.y - hp.y)
								if hdx <= handle_tol && hdy <= handle_tol {
									d2 := hdx * hdx + hdy * hdy
									if d2 < best_dist_sq {
										best_dist_sq = d2
										part_idx = p_i
										staff_idx = st_i
										measure_idx = m_i
										voice_idx = v_i
										entry_idx = int(seg.entry_idx)
										ok = true
									}
								}
							}
							if world_pos.x < seg.x0 - bar_pad_x ||
							   world_pos.x > seg.x1 + bar_pad_x {
								continue
							}
							t := clamp(
								(world_pos.x - seg.x0) / max(0.001, seg.x1 - seg.x0),
								0.0,
								1.0,
							)
							top_y := seg.y0 + (seg.y1 - seg.y0) * t
							mid_y := top_y + seg.thick * 0.5
							half_h := seg.thick * 0.5 + bar_pad_y
							dy := abs(world_pos.y - mid_y)
							if dy <= half_h {
								dx: f32 = 0.0
								if world_pos.x < seg.x0 {
									dx = seg.x0 - world_pos.x
								}
								else if world_pos.x > seg.x1 {
									dx = world_pos.x - seg.x1
								}
								d2 := dx * dx + dy * dy
								if d2 < best_dist_sq {
									best_dist_sq = d2
									part_idx = p_i
									staff_idx = st_i
									measure_idx = m_i
									voice_idx = v_i
									entry_idx = int(seg.entry_idx)
									ok = true
								}
							}
						}
					}
				}
			}
		}
	}
	return
}
