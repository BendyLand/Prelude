package score

import "../theory"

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
