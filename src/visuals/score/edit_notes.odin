package score

import "../theory"

toggle_accidental :: proc(tool: ^Editor_Tool, target: theory.Accidental_Override) {
	tool.sel_note = {}
	if tool.mode != .Note_Entry {
		tool.mode = .Note_Entry
		tool.accidental = target
	}
	else if tool.accidental == target {
		tool.accidental = .None
	}
	else {
		tool.accidental = target
	}
}

toggle_dot :: proc(tool: ^Editor_Tool) {
	tool.sel_note = {}
	if tool.mode != .Note_Entry && tool.mode != .Note_Select {
		tool.mode = .Note_Entry
		tool.is_dotted = true
	}
	else {
		tool.mode = .Note_Entry
		tool.is_dotted = !tool.is_dotted
	}
}

toggle_tie :: proc(tool: ^Editor_Tool) {
	tool.sel_note = {}
	if tool.mode != .Note_Entry {
		tool.mode = .Note_Entry
		tool.is_tied = true
		tool.is_rest = false
	}
	else {
		tool.is_tied = !tool.is_tied
		if tool.is_tied {
			tool.is_rest = false
		}
	}
}

toggle_grace :: proc(tool: ^Editor_Tool, toggle_free_only: bool = false) {
	tool.sel_note = {}
	if toggle_free_only {
		if tool.mode != .Note_Entry || !tool.is_grace {
			tool.mode = .Note_Entry
			tool.is_grace = true
			tool.grace_free = true
			tool.is_rest = false
		}
		else {
			tool.grace_free = !tool.grace_free
		}
		return
	}
	if tool.mode != .Note_Entry {
		tool.mode = .Note_Entry
		tool.is_grace = true
		tool.is_rest = false
	}
	else {
		tool.is_grace = !tool.is_grace
		if tool.is_grace {
			tool.is_rest = false
		}
	}
}

toggle_concert_pitch :: proc(s: ^Score) -> bool {
	s.concert_pitch = !s.concert_pitch
	return true
}

remove_note_at :: proc(
	s: ^Score,
	part_idx, staff_idx, measure_idx, voice_idx, entry_idx, note_idx: int,
) -> bool {
	_, _, ok := lookup_note(s, part_idx, staff_idx, measure_idx, voice_idx, entry_idx, note_idx)
	if !ok {
		return false
	}
	v := &s.parts[part_idx].staves[staff_idx].measures[measure_idx].voices[voice_idx]
	entry := &v.entries[entry_idx]
	ordered_remove(&entry.notes, note_idx)
	if len(entry.notes) == 0 {
		if entry.is_grace {
			theory.destroy_entry(entry)
			ordered_remove(&v.entries, entry_idx)
			sanitize_staff_ties(&s.parts[part_idx].staves[staff_idx])
			return true
		}
		theory.destroy_entry_lyrics(entry)
		entry.x_offset = 0.0
		entry.articulation = .None
		entry.artic_offset = {0.0, 0.0}
		sanitize_staff_grace_anchors(&s.parts[part_idx].staves[staff_idx])
		all_tail_empty := true
		for tail_i in entry_idx ..< len(v.entries) {
			if !v.entries[tail_i].is_grace && len(v.entries[tail_i].notes) > 0 {
				all_tail_empty = false
				break
			}
		}
		if all_tail_empty {
			for i := len(v.entries) - 1; i >= entry_idx; i -= 1 {
				if !v.entries[i].is_grace && len(v.entries[i].notes) == 0 {
					removed := v.entries[i]
					theory.destroy_entry(&removed)
					ordered_remove(&v.entries, i)
				}
			}
		}
	}
	sanitize_staff_ties(&s.parts[part_idx].staves[staff_idx])
	return true
}

delete_selected_note :: proc(s: ^Score, sn: ^Selected_Note) -> bool {
	if !sn.active {
		return false
	}
	cur := sn^
	sn^ = {}
	return remove_note_at(
		s,
		cur.part_idx,
		cur.staff_idx,
		cur.measure_idx,
		cur.voice_idx,
		cur.entry_idx,
		cur.note_idx,
	)
}

apply_erase_target :: proc(s: ^Score, target: Erase_Target) -> bool {
	if !target.valid {
		return false
	}
	if !target.is_rest {
		return remove_note_at(
			s,
			target.part_idx,
			target.staff_idx,
			target.measure_idx,
			target.voice_idx,
			target.entry_idx,
			target.note_idx,
		)
	}
	_, ok := lookup_entry(
		s,
		target.part_idx,
		target.staff_idx,
		target.measure_idx,
		target.voice_idx,
		target.entry_idx,
	)
	if !ok {
		return false
	}
	v := &s.parts[target.part_idx].staves[target.staff_idx].measures[target.measure_idx].voices[target.voice_idx]
	for tail_i in target.entry_idx ..< len(v.entries) {
		if !v.entries[tail_i].is_grace && len(v.entries[tail_i].notes) > 0 {
			return false
		}
	}
	removed := false
	for i := len(v.entries) - 1; i >= target.entry_idx; i -= 1 {
		if !v.entries[i].is_grace && len(v.entries[i].notes) == 0 {
			rem_e := v.entries[i]
			theory.destroy_entry(&rem_e)
			ordered_remove(&v.entries, i)
			removed = true
		}
	}
	if removed {
		sanitize_staff_ties(&s.parts[target.part_idx].staves[target.staff_idx])
	}
	return removed
}

resize_voice_entry_duration :: proc(
	v: ^theory.Voice,
	cap: theory.Rational,
	entry_idx: int,
	new_dur: theory.Rational,
	coalesce_following_rests: bool = true,
) -> bool {
	if v == nil || !can_resize_entry_duration(v.entries[:], cap, entry_idx, new_dur) {
		return false
	}
	old_dur := v.entries[entry_idx].duration
	cmp := theory.rational_cmp(new_dur, old_dur)
	if cmp == 0 {
		return false
	}
	if v.entries[entry_idx].is_grace {
		v.entries[entry_idx].duration = new_dur
		return true
	}
	if cmp < 0 {
		rem := theory.rational_sub(old_dur, new_dur)
		if coalesce_following_rests {
			i := entry_idx + 1
			for i < len(v.entries) {
				if v.entries[i].is_grace {
					i += 1
					continue
				}
				if len(v.entries[i].notes) > 0 {
					break
				}
				rem = theory.rational_add(rem, v.entries[i].duration)
				removed := v.entries[i]
				theory.destroy_entry(&removed)
				ordered_remove(&v.entries, i)
			}
		}
		v.entries[entry_idx].duration = new_dur
		v.entries[entry_idx].x_offset = 0.0
		ins_at := entry_idx + 1
		for ins_at < len(v.entries) &&
		    v.entries[ins_at].is_grace &&
		    v.entries[ins_at].grace_anchor == .Prev {
			ins_at += 1
		}
		theory.inject_remainder_rests(&v.entries, ins_at, rem)
		return true
	}

	needed := theory.rational_sub(new_dur, old_dur)
	freed := theory.Rational{0, 1}
	next_reg_idx := len(v.entries)
	i := entry_idx + 1
	for i < len(v.entries) {
		if v.entries[i].is_grace {
			i += 1
			continue
		}
		if len(v.entries[i].notes) > 0 {
			next_reg_idx = i
			break
		}
		freed = theory.rational_add(freed, v.entries[i].duration)
		removed := v.entries[i]
		theory.destroy_entry(&removed)
		ordered_remove(&v.entries, i)
		if theory.rational_cmp(freed, needed) >= 0 {
			// Locate next regular entry index for any leftover rest injection
			next_reg_idx = len(v.entries)
			for q in i ..< len(v.entries) {
				if !v.entries[q].is_grace {
					next_reg_idx = q
					break
				}
			}
			break
		}
	}
	v.entries[entry_idx].duration = new_dur
	v.entries[entry_idx].x_offset = 0.0
	if theory.rational_cmp(freed, needed) > 0 {
		leftover := theory.rational_sub(freed, needed)
		ins_at := next_reg_idx
		for ins_at > entry_idx + 1 &&
		    v.entries[ins_at - 1].is_grace &&
		    v.entries[ins_at - 1].grace_anchor == .Next {
			ins_at -= 1
		}
		theory.inject_remainder_rests(&v.entries, ins_at, leftover)
	}
	return true
}

@(private = "file")
link_incoming_tie_if_matching :: proc(
	staff: ^Staff,
	voice_idx, m_idx, e_idx: int,
	pitch: theory.Pitch,
	skip_grace: bool = true,
) -> bool {
	_, _, prev_e, has_prev := prev_voice_entry_coords(staff, voice_idx, m_idx, e_idx, skip_grace)
	if !has_prev || len(prev_e.notes) == 0 {
		return false
	}
	for &pn in prev_e.notes {
		if pn.pitch == pitch {
			pn.tie_start = true
			return true
		}
	}
	return false
}

apply_note_target :: proc(
	s: ^Score,
	target: Note_Target,
	tool_dur: theory.Note_Kind,
	is_dotted: bool,
	is_rest: bool,
	acc_override: theory.Accidental_Override,
	artic: theory.Articulation_Kind = .None,
	is_tied: bool = false,
) -> (
	mutated: bool,
	selected: Selected_Note,
) {
	#partial switch target.kind {
	case .None:
		return false, {}
	case .Insert_Grace_Entry:
		if is_rest {
			return false, {}
		}
		staff := &s.parts[target.part_idx].staves[target.staff_idx]
		sm := &staff.measures[target.measure_idx]
		if len(sm.voices) == 0 {
			append(&sm.voices, theory.Voice{})
		}
		v := &sm.voices[0]
		ins_idx := clamp(target.entry_idx, 0, len(v.entries))
		entry := theory.Entry {
			duration     = target.effective_dur,
			articulation = artic,
			is_grace     = true,
			grace_anchor = target.grace_anchor,
			grace_beat   = target.grace_beat,
		}
		tied_in :=
			is_tied &&
			link_incoming_tie_if_matching(
				staff,
				0,
				target.measure_idx,
				ins_idx,
				target.pitch,
				false,
			)
		append(&entry.notes, theory.Note{pitch = target.pitch, tie_end = tied_in})
		inject_at(&v.entries, ins_idx, entry)
		sanitize_staff_ties(staff)
		return true, {}
	case .Append_Entry:
		staff := &s.parts[target.part_idx].staves[target.staff_idx]
		sm := &staff.measures[target.measure_idx]
		if len(sm.voices) == 0 {
			append(&sm.voices, theory.Voice{})
		}
		v := &sm.voices[0]
		onset_beat := theory.voice_duration_sum(v.entries[:])
		ins_idx := len(v.entries)
		for ins_idx > 0 &&
		    v.entries[ins_idx - 1].is_grace &&
		    v.entries[ins_idx - 1].grace_anchor == .None &&
		    theory.rational_cmp(v.entries[ins_idx - 1].grace_beat, onset_beat) > 0 {
			ins_idx -= 1
		}
		entry := theory.Entry {
			duration     = target.effective_dur,
			articulation = is_rest ? .None : artic,
		}
		if !is_rest {
			tied_in :=
				is_tied &&
				link_incoming_tie_if_matching(
					staff,
					0,
					target.measure_idx,
					ins_idx,
					target.pitch,
					true,
				)
			append(&entry.notes, theory.Note{pitch = target.pitch, tie_end = tied_in})
		}
		inject_at(&v.entries, ins_idx, entry)
		return true, {}
	case .Existing_Entry:
		part := &s.parts[target.part_idx]
		staff := &part.staves[target.staff_idx]
		sm := &staff.measures[target.measure_idx]
		if len(sm.voices) == 0 || target.entry_idx >= len(sm.voices[0].entries) {
			return false, {}
		}
		cap := theory.measure_capacity(sm.meta)
		v := &sm.voices[0]
		entry := &v.entries[target.entry_idx]
		req_dur := theory.note_kind_to_rational(tool_dur, is_dotted)
		if is_rest {
			if len(entry.notes) == 0 {
				cmp := theory.rational_cmp(req_dur, entry.duration)
				if cmp != 0 &&
				   resize_voice_entry_duration(v, cap, target.entry_idx, req_dur, cmp > 0) {
					return true, {}
				}
				return false, {}
			}
			clear(&entry.notes)
			entry.x_offset = 0.0
			entry.articulation = .None
			entry.artic_offset = {0.0, 0.0}
			sanitize_staff_ties(staff)
			return true, {}
		}
		if len(entry.notes) == 0 {
			max_avail := entry_max_resizable_duration(v.entries[:], cap, target.entry_idx)
			place_dur := entry.duration
			if theory.rational_cmp(req_dur, max_avail) <= 0 {
				place_dur = req_dur
			}
			else if fit_dur, fit_ok := theory.largest_standard_dur_le(max_avail, is_dotted);
			   fit_ok {
				place_dur = fit_dur
			}
			if theory.rational_cmp(place_dur, entry.duration) != 0 {
				resize_voice_entry_duration(v, cap, target.entry_idx, place_dur, false)
			}
			placed_entry := &v.entries[target.entry_idx]
			placed_entry.x_offset = 0.0
			placed_entry.articulation = artic
			placed_entry.artic_offset = {0.0, 0.0}
			tied_in :=
				is_tied &&
				link_incoming_tie_if_matching(
					staff,
					0,
					target.measure_idx,
					target.entry_idx,
					target.pitch,
				)
			append(&placed_entry.notes, theory.Note{pitch = target.pitch, tie_end = tied_in})
			return true, {}
		}
		d_to_written, c_to_written, _ := theory.effective_transposition(
			part.transpose,
			sm.meta.key_sig,
			!s.concert_pitch,
		)
		for &n, n_idx in entry.notes {
			disp_p := theory.transpose_pitch(n.pitch, d_to_written, c_to_written)
			if disp_p.step == target.written_pitch.step &&
			   disp_p.octave == target.written_pitch.octave {
				cmp := theory.rational_cmp(req_dur, entry.duration)
				if cmp != 0 &&
				   !can_resize_entry_duration(v.entries[:], cap, target.entry_idx, req_dur) {
					return false, {}
				}
				mut := false
				sel_idx := n_idx
				if acc_override != .None && disp_p.alter != target.written_pitch.alter {
					n.pitch = target.pitch
					n.tie_start = false
					n.tie_end = false
					n.tie_arch = 0.0
					theory.sort_chord_notes(entry.notes[:])
					sel_idx = find_note_pitch_index(entry.notes[:], target.pitch)
					sanitize_staff_ties(staff)
					mut = true
				}
				if artic != .None && entry.articulation != artic {
					entry.articulation = artic
					mut = true
				}
				if cmp == 0 {
					// same duration; select the note
					return mut, Selected_Note {
						active = true,
						part_idx = target.part_idx,
						staff_idx = target.staff_idx,
						measure_idx = target.measure_idx,
						voice_idx = 0,
						entry_idx = target.entry_idx,
						note_idx = sel_idx,
					}
				}
				// different duration; update entry duration in place
				if resize_voice_entry_duration(v, cap, target.entry_idx, req_dur, true) {
					sanitize_staff_ties(staff)
					return true, {}
				}
				return mut, {}
			}
		}
		if artic != .None && entry.articulation == .None {
			entry.articulation = artic
		}
		tied_in :=
			is_tied &&
			link_incoming_tie_if_matching(
				staff,
				0,
				target.measure_idx,
				target.entry_idx,
				target.pitch,
				!entry.is_grace,
			)
		append(&entry.notes, theory.Note{pitch = target.pitch, tie_end = tied_in})
		theory.sort_chord_notes(entry.notes[:])
		return true, {}
	}
	return false, {}
}
