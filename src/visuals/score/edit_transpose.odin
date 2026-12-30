package score

import "../theory"

@(private = "file")
Transpose_Op_Kind :: enum u8 {
	Exact_Deltas,
	Diatonic_In_Key,
	Chromatic_Semitones,
}

@(private = "file")
apply_pitch_transpose_op :: proc(
	p: theory.Pitch,
	op: Transpose_Op_Kind,
	diatonic_delta, chromatic_delta: int,
	concert_key_sig: i8,
) -> theory.Pitch {
	switch op {
	case .Exact_Deltas:
		return theory.transpose_pitch(p, diatonic_delta, chromatic_delta)
	case .Diatonic_In_Key:
		return theory.transpose_pitch_diatonic_in_key(p, diatonic_delta, concert_key_sig)
	case .Chromatic_Semitones:
		return theory.transpose_pitch_semitones(p, chromatic_delta, concert_key_sig)
	}
	return p
}

@(private = "file")
deduplicate_sorted_chord_notes :: proc(notes: ^[dynamic]theory.Note) -> bool {
	if notes == nil || len(notes^) <= 1 {
		return false
	}
	removed := false
	i := 1
	for i < len(notes^) {
		if notes[i].pitch == notes[i - 1].pitch {
			notes[i - 1].tie_start ||= notes[i].tie_start
			notes[i - 1].tie_end ||= notes[i].tie_end
			ordered_remove(notes, i)
			removed = true
		}
		else {
			i += 1
		}
	}
	return removed
}

@(private = "file")
entry_in_selection_transpose_window :: proc(
	entries: []theory.Entry,
	e_idx, m, m_lo, m_hi: int,
	start_b, end_b, m_hi_cap: theory.Rational,
) -> bool {
	eb := voice_entry_effective_beat(entries, e_idx)
	if compare_dynamic_pos(m, eb, m_lo, start_b) < 0 {
		return false
	}
	cmp_hi := compare_dynamic_pos(m, eb, m_hi, end_b)
	if cmp_hi < 0 {
		return true
	}
	if cmp_hi == 0 &&
	   entries[e_idx].is_grace &&
	   entries[e_idx].grace_anchor == .None &&
	   theory.rational_cmp(end_b, m_hi_cap) >= 0 {
		return true
	}
	return false
}

@(private = "file")
apply_selection_transpose_op :: proc(
	s: ^Score,
	sel: Selection,
	op: Transpose_Op_Kind,
	diatonic_delta, chromatic_delta: int,
) -> bool {
	if s == nil || !sel.active {
		return false
	}
	switch op {
	case .Exact_Deltas:
		if diatonic_delta == 0 && chromatic_delta == 0 {
			return false
		}
	case .Diatonic_In_Key:
		if diatonic_delta == 0 {
			return false
		}
	case .Chromatic_Semitones:
		if chromatic_delta == 0 {
			return false
		}
	}

	total := measure_count(s)
	if total <= 0 {
		return false
	}
	m_lo := clamp(sel.start_measure, 0, total - 1)
	m_hi := clamp(sel.end_measure, m_lo, total - 1)
	start_b, end_b := selection_beat_bounds(s, sel)
	m_hi_cap := measure_effective_capacity(s, m_hi, sel.start_staff, sel.end_staff)
	p_lo, p_hi := visible_part_range(s)

	changed := false
	flat_s := 0
	for p_idx in p_lo ..< p_hi {
		for &staff in s.parts[p_idx].staves {
			if flat_s >= sel.start_staff &&
			   flat_s <= sel.end_staff &&
			   staff.clef != .Percussion {
				staff_changed := false
				for m in m_lo ..= min(m_hi, len(staff.measures) - 1) {
					sm := &staff.measures[m]
					key_sig := sm.meta.key_sig
					for &voice in sm.voices {
						entries := voice.entries[:]
						for &entry, e_idx in entries {
							if len(entry.notes) == 0 {
								continue
							}
							if !entry_in_selection_transpose_window(
								entries,
								e_idx,
								m,
								m_lo,
								m_hi,
								start_b,
								end_b,
								m_hi_cap,
							) {
								continue
							}
							entry_changed := false
							for &note in entry.notes {
								next_p := apply_pitch_transpose_op(
									note.pitch,
									op,
									diatonic_delta,
									chromatic_delta,
									key_sig,
								)
								if next_p != note.pitch {
									note.pitch = next_p
									entry_changed = true
								}
							}
							if entry_changed {
								if len(entry.notes) > 1 {
									theory.sort_chord_notes(entry.notes[:])
									deduplicate_sorted_chord_notes(&entry.notes)
								}
								staff_changed = true
								changed = true
							}
						}
					}
				}
				if staff_changed {
					sanitize_staff_ties(&staff)
				}
			}
			flat_s += 1
		}
	}
	return changed
}

transpose_selection_by_deltas :: proc(
	s: ^Score,
	sel: Selection,
	diatonic_delta, chromatic_delta: int,
) -> bool {
	return apply_selection_transpose_op(s, sel, .Exact_Deltas, diatonic_delta, chromatic_delta)
}

transpose_selection_interval :: proc(
	s: ^Score,
	sel: Selection,
	interval: theory.Transpose_Interval,
	up: bool,
	extra_octaves: int = 0,
) -> bool {
	d, c := theory.transpose_interval_deltas(interval, up, extra_octaves)
	return transpose_selection_by_deltas(s, sel, d, c)
}

transpose_selection_diatonic :: proc(s: ^Score, sel: Selection, diatonic_steps: int) -> bool {
	return apply_selection_transpose_op(s, sel, .Diatonic_In_Key, diatonic_steps, 0)
}

transpose_selection_semitones :: proc(s: ^Score, sel: Selection, semitones: int) -> bool {
	return apply_selection_transpose_op(s, sel, .Chromatic_Semitones, 0, semitones)
}

@(private = "file")
apply_selected_note_transpose_op :: proc(
	s: ^Score,
	sn: ^Selected_Note,
	op: Transpose_Op_Kind,
	diatonic_delta, chromatic_delta: int,
) -> bool {
	if s == nil || sn == nil || !sn.active {
		return false
	}
	entry_ptr, note_ptr, ok := lookup_note(
		s,
		sn.part_idx,
		sn.staff_idx,
		sn.measure_idx,
		sn.voice_idx,
		sn.entry_idx,
		sn.note_idx,
	)
	if !ok {
		return false
	}
	staff := &s.parts[sn.part_idx].staves[sn.staff_idx]
	if staff.clef == .Percussion {
		return false
	}
	key_sig := staff.measures[sn.measure_idx].meta.key_sig
	next_p := apply_pitch_transpose_op(
		note_ptr.pitch,
		op,
		diatonic_delta,
		chromatic_delta,
		key_sig,
	)
	if next_p == note_ptr.pitch {
		return false
	}
	for other, o_idx in entry_ptr.notes {
		if o_idx != sn.note_idx && other.pitch == next_p {
			return false
		}
	}
	note_ptr.pitch = next_p
	note_ptr.tie_start = false
	note_ptr.tie_end = false
	note_ptr.tie_arch = 0.0
	if len(entry_ptr.notes) > 1 {
		theory.sort_chord_notes(entry_ptr.notes[:])
	}
	sn.note_idx = find_note_pitch_index(entry_ptr.notes[:], next_p)
	sanitize_staff_ties(staff)
	return true
}

transpose_selected_note_by_deltas :: proc(
	s: ^Score,
	sn: ^Selected_Note,
	diatonic_delta, chromatic_delta: int,
) -> bool {
	return apply_selected_note_transpose_op(s, sn, .Exact_Deltas, diatonic_delta, chromatic_delta)
}

transpose_selected_note_interval :: proc(
	s: ^Score,
	sn: ^Selected_Note,
	interval: theory.Transpose_Interval,
	up: bool,
	extra_octaves: int = 0,
) -> bool {
	d, c := theory.transpose_interval_deltas(interval, up, extra_octaves)
	return transpose_selected_note_by_deltas(s, sn, d, c)
}

transpose_selected_note_diatonic :: proc(
	s: ^Score,
	sn: ^Selected_Note,
	diatonic_steps: int,
) -> bool {
	return apply_selected_note_transpose_op(s, sn, .Diatonic_In_Key, diatonic_steps, 0)
}

selection_preview_written_pitch :: proc(
	s: ^Score,
	sel: Selection,
) -> (
	written_pitch: theory.Pitch,
	written_key_sig: i8,
	ok: bool,
) {
	if s == nil || !sel.active {
		return {}, 0, false
	}
	total := measure_count(s)
	if total <= 0 {
		return {}, 0, false
	}
	m_lo := clamp(sel.start_measure, 0, total - 1)
	m_hi := clamp(sel.end_measure, m_lo, total - 1)
	start_b, end_b := selection_beat_bounds(s, sel)
	m_hi_cap := measure_effective_capacity(s, m_hi, sel.start_staff, sel.end_staff)
	p_lo, p_hi := visible_part_range(s)

	flat_s := 0
	for p_idx in p_lo ..< p_hi {
		part := &s.parts[p_idx]
		for &staff in part.staves {
			if flat_s >= sel.start_staff &&
			   flat_s <= sel.end_staff &&
			   staff.clef != .Percussion {
				for m in m_lo ..= min(m_hi, len(staff.measures) - 1) {
					sm := &staff.measures[m]
					for &voice in sm.voices {
						entries := voice.entries[:]
						for &entry, e_idx in entries {
							if len(entry.notes) == 0 {
								continue
							}
							if entry_in_selection_transpose_window(
								entries,
								e_idx,
								m,
								m_lo,
								m_hi,
								start_b,
								end_b,
								m_hi_cap,
							) {
								d_to_w, c_to_w, w_key := theory.effective_transposition(
									part.transpose,
									sm.meta.key_sig,
									!s.concert_pitch,
								)
								wp := theory.transpose_pitch(entry.notes[0].pitch, d_to_w, c_to_w)
								return wp, w_key, true
							}
						}
					}
				}
			}
			flat_s += 1
		}
	}
	return {}, 0, false
}
