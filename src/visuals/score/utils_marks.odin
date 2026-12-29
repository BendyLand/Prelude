package score

import "../theory"

selected_note_info :: proc(
	s: ^Score,
	sn: Selected_Note,
) -> (
	concert_pitch: theory.Pitch,
	written_pitch: theory.Pitch,
	active_alter: i8,
	duration: theory.Rational,
	beat_offset: theory.Rational,
	ok: bool,
) {
	if !sn.active {
		return {}, {}, 0, {}, {}, false
	}
	entry_ptr, note_ptr, n_ok := lookup_note(
		s,
		sn.part_idx,
		sn.staff_idx,
		sn.measure_idx,
		sn.voice_idx,
		sn.entry_idx,
		sn.note_idx,
	)
	if !n_ok {
		return {}, {}, 0, {}, {}, false
	}
	part := &s.parts[sn.part_idx]
	sm := &part.staves[sn.staff_idx].measures[sn.measure_idx]
	entries := sm.voices[sn.voice_idx].entries[:]
	d_to_w, c_to_w, written_key := theory.effective_transposition(
		part.transpose,
		sm.meta.key_sig,
		!s.concert_pitch,
	)
	bar_acc := theory.accidental_state_before(written_key, entries, sn.entry_idx, d_to_w, c_to_w)
	wp := theory.transpose_pitch(note_ptr.pitch, d_to_w, c_to_w)
	oct := clamp(int(wp.octave), 0, len(bar_acc.active) - 1)
	act := bar_acc.active[oct][wp.step]
	beat := voice_entry_effective_beat(entries, sn.entry_idx)
	return note_ptr.pitch, wp, act, entry_ptr.duration, beat, true
}

selected_note_grace_state :: proc(
	s: ^Score,
	sn: Selected_Note,
) -> (
	is_grace: bool,
	anchor: theory.Grace_Anchor,
) {
	if !sn.active {
		return false, .None
	}
	if entry_ptr, ok := lookup_entry(
		s,
		sn.part_idx,
		sn.staff_idx,
		sn.measure_idx,
		sn.voice_idx,
		sn.entry_idx,
	); ok && entry_ptr.is_grace {
		return true, entry_ptr.grace_anchor
	}
	return false, .None
}

find_grace_anchor_target_entry :: proc(
	entries: []theory.Entry,
	g_idx: int,
) -> (
	anchor_idx: int,
	ok: bool,
) {
	if g_idx < 0 || g_idx >= len(entries) || !entries[g_idx].is_grace {
		return -1, false
	}
	switch entries[g_idx].grace_anchor {
	case .None:
		return -1, false
	case .Next:
		for k in g_idx + 1 ..< len(entries) {
			if entries[k].is_grace {
				if entries[k].grace_anchor == .Next {
					continue
				}
				return -1, false
			}
			if len(entries[k].notes) > 0 {
				return k, true
			}
			return -1, false
		}
	case .Prev:
		for k := g_idx - 1; k >= 0; k -= 1 {
			if entries[k].is_grace {
				if entries[k].grace_anchor == .Prev {
					continue
				}
				return -1, false
			}
			if len(entries[k].notes) > 0 {
				return k, true
			}
			return -1, false
		}
	}
	return -1, false
}

sanitize_staff_grace_anchors :: proc(staff: ^Staff) -> bool {
	if staff == nil {
		return false
	}
	changed := false
	for &sm in staff.measures {
		cap := theory.measure_capacity(sm.meta)
		for &v in sm.voices {
			for i := len(v.entries) - 1; i >= 0; i -= 1 {
				if v.entries[i].is_grace && len(v.entries[i].notes) == 0 {
					theory.destroy_entry(&v.entries[i])
					ordered_remove(&v.entries, i)
					changed = true
				}
			}
			cur_off := theory.Rational{0, 1}
			for i in 0 ..< len(v.entries) {
				e := &v.entries[i]
				if !e.is_grace {
					cur_off = theory.rational_add(cur_off, e.duration)
					continue
				}
				if e.grace_anchor != .None {
					if _, ok := find_grace_anchor_target_entry(v.entries[:], i); !ok {
						clamped_beat := cur_off
						if theory.rational_cmp(clamped_beat, cap) > 0 {
							clamped_beat = cap
						}
						e.grace_anchor = .None
						e.grace_beat = theory.rational_reduce(clamped_beat)
						changed = true
					}
				}
			}
		}
	}
	return changed
}

selected_note_articulation :: proc(s: ^Score, sn: Selected_Note) -> theory.Articulation_Kind {
	if !sn.active {
		return .None
	}
	if entry_ptr, ok := lookup_entry(
		s,
		sn.part_idx,
		sn.staff_idx,
		sn.measure_idx,
		sn.voice_idx,
		sn.entry_idx,
	); ok && len(entry_ptr.notes) > 0 {
		return entry_ptr.articulation
	}
	return .None
}

selected_note_tie_state :: proc(s: ^Score, sn: Selected_Note) -> (tie_start, tie_end: bool) {
	if !sn.active {
		return false, false
	}
	if _, note_ptr, ok := lookup_note(
		s,
		sn.part_idx,
		sn.staff_idx,
		sn.measure_idx,
		sn.voice_idx,
		sn.entry_idx,
		sn.note_idx,
	); ok {
		return note_ptr.tie_start, note_ptr.tie_end
	}
	return false, false
}

get_note_mark_layout_offset :: proc(s: ^Score, target: Layout_Target) -> ([2]f32, bool) {
	#partial switch target.kind {
	case .Accidental:
		_, note_ptr, ok := lookup_note(
			s,
			target.part_idx,
			target.staff_idx,
			target.measure_idx,
			target.voice_idx,
			target.entry_idx,
			target.note_idx,
		)
		if !ok {
			return {}, false
		}
		return note_ptr.acc_offset, true
	case .Articulation_Mark:
		entry_ptr, ok := lookup_entry(
			s,
			target.part_idx,
			target.staff_idx,
			target.measure_idx,
			target.voice_idx,
			target.entry_idx,
		)
		if !ok || len(entry_ptr.notes) == 0 || entry_ptr.articulation == .None {
			return {}, false
		}
		return entry_ptr.artic_offset, true
	}
	return {}, false
}

lookup_note_mark_layout_offset_mut :: proc(s: ^Score, target: Layout_Target) -> (^[2]f32, bool) {
	#partial switch target.kind {
	case .Accidental:
		_, note_ptr, ok := lookup_note(
			s,
			target.part_idx,
			target.staff_idx,
			target.measure_idx,
			target.voice_idx,
			target.entry_idx,
			target.note_idx,
		)
		if !ok {
			return nil, false
		}
		return &note_ptr.acc_offset, true
	case .Articulation_Mark:
		entry_ptr, ok := lookup_entry(
			s,
			target.part_idx,
			target.staff_idx,
			target.measure_idx,
			target.voice_idx,
			target.entry_idx,
		)
		if !ok || len(entry_ptr.notes) == 0 || entry_ptr.articulation == .None {
			return nil, false
		}
		return &entry_ptr.artic_offset, true
	}
	return nil, false
}

next_voice_entry_coords :: proc(
	staff: ^Staff,
	voice_idx, m_idx, e_idx: int,
	skip_grace: bool = false,
) -> (
	next_m, next_e: int,
	entry_ptr: ^theory.Entry,
	ok: bool,
) {
	if staff == nil || m_idx < 0 || m_idx >= len(staff.measures) || voice_idx < 0 {
		return 0, 0, nil, false
	}
	cur_m := m_idx
	cur_e := e_idx + 1
	for cur_m < len(staff.measures) {
		sm := &staff.measures[cur_m]
		if voice_idx < len(sm.voices) {
			for cur_e < len(sm.voices[voice_idx].entries) {
				cand := &sm.voices[voice_idx].entries[cur_e]
				if !skip_grace || !cand.is_grace {
					return cur_m, cur_e, cand, true
				}
				cur_e += 1
			}
		}
		if cur_m > m_idx {
			break
		}
		cur_m += 1
		cur_e = 0
	}
	return 0, 0, nil, false
}

prev_voice_entry_coords :: proc(
	staff: ^Staff,
	voice_idx, m_idx, e_idx: int,
	skip_grace: bool = false,
) -> (
	prev_m, prev_e: int,
	entry_ptr: ^theory.Entry,
	ok: bool,
) {
	if staff == nil || m_idx < 0 || m_idx >= len(staff.measures) || voice_idx < 0 {
		return 0, 0, nil, false
	}
	cur_m := m_idx
	cur_e := e_idx - 1
	for cur_m >= 0 {
		sm := &staff.measures[cur_m]
		if voice_idx < len(sm.voices) {
			if cur_e >= len(sm.voices[voice_idx].entries) {
				cur_e = len(sm.voices[voice_idx].entries) - 1
			}
			for cur_e >= 0 {
				cand := &sm.voices[voice_idx].entries[cur_e]
				if !skip_grace || !cand.is_grace {
					return cur_m, cur_e, cand, true
				}
				cur_e -= 1
			}
		}
		if cur_m < m_idx {
			break
		}
		cur_m -= 1
		if cur_m >= 0 && voice_idx < len(staff.measures[cur_m].voices) {
			cur_e = len(staff.measures[cur_m].voices[voice_idx].entries) - 1
		}
	}
	return 0, 0, nil, false
}

sanitize_staff_ties :: proc(staff: ^Staff) -> bool {
	if staff == nil {
		return false
	}
	changed := sanitize_staff_grace_anchors(staff)
	max_v := 0
	for &sm in staff.measures {
		max_v = max(max_v, len(sm.voices))
	}
	for v_idx in 0 ..< max_v {
		for m_idx in 0 ..< len(staff.measures) {
			sm := &staff.measures[m_idx]
			if v_idx >= len(sm.voices) {
				continue
			}
			entries := sm.voices[v_idx].entries[:]
			for &entry, e_idx in entries {
				if len(entry.notes) == 0 {
					continue
				}
				skip_g := !entry.is_grace
				_, _, prev_e, has_prev := prev_voice_entry_coords(
					staff,
					v_idx,
					m_idx,
					e_idx,
					skip_g,
				)
				_, _, next_e, has_next := next_voice_entry_coords(
					staff,
					v_idx,
					m_idx,
					e_idx,
					skip_g,
				)
				for &note in entry.notes {
					if note.tie_end {
						matched_prev := false
						if has_prev && len(prev_e.notes) > 0 {
							for pn in prev_e.notes {
								if pn.pitch == note.pitch && pn.tie_start {
									matched_prev = true
									break
								}
							}
						}
						if !matched_prev {
							note.tie_end = false
							changed = true
						}
					}
					if note.tie_start {
						matched_next := false
						if has_next && len(next_e.notes) > 0 {
							for nn in next_e.notes {
								if nn.pitch == note.pitch && nn.tie_end {
									matched_next = true
									break
								}
							}
						}
						if !matched_next {
							note.tie_start = false
							changed = true
						}
					}
					if !note.tie_start && !note.tie_end && abs(note.tie_arch) >= 0.0005 {
						note.tie_arch = 0.0
						changed = true
					}
				}
			}
		}
	}
	return changed
}

entry_max_resizable_duration :: proc(
	entries: []theory.Entry,
	cap: theory.Rational,
	entry_idx: int,
) -> theory.Rational {
	if entry_idx < 0 || entry_idx >= len(entries) {
		return {0, 1}
	}
	if entries[entry_idx].is_grace {
		return {16, 1}
	}
	avail := entries[entry_idx].duration
	for i in entry_idx + 1 ..< len(entries) {
		if entries[i].is_grace {
			continue
		}
		if len(entries[i].notes) > 0 {
			return avail
		}
		avail = theory.rational_add(avail, entries[i].duration)
	}
	used := theory.voice_duration_sum(entries)
	if theory.rational_cmp(cap, used) > 0 {
		avail = theory.rational_add(avail, theory.rational_sub(cap, used))
	}
	return avail
}

can_resize_entry_duration :: proc(
	entries: []theory.Entry,
	cap: theory.Rational,
	entry_idx: int,
	new_dur: theory.Rational,
) -> bool {
	if entry_idx < 0 || entry_idx >= len(entries) || new_dur.num <= 0 || new_dur.den <= 0 {
		return false
	}
	max_dur := entry_max_resizable_duration(entries, cap, entry_idx)
	return theory.rational_cmp(new_dur, max_dur) <= 0
}
