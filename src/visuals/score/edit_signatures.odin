package score

import "../theory"

sanitize_time_signature :: proc(ts: theory.Rational) -> theory.Rational {
	num := clamp(ts.num > 0 ? ts.num : 4, 1, 32)
	den := ts.den
	switch den {
	case 1, 2, 4, 8, 16, 32:
	case:
		den = 4
	}
	return {num, den}
}

@(private = "file")
refit_measure_voices_to_time_sig :: proc(
	staff: ^Staff,
	m_idx: int,
	old_ts, new_ts: theory.Rational,
) -> bool {
	if staff == nil || m_idx < 0 || m_idx >= len(staff.measures) {
		return false
	}
	sm := &staff.measures[m_idx]
	old_cap := theory.rational_reduce(old_ts)
	new_cap := theory.rational_reduce(new_ts)
	if theory.rational_cmp(old_cap, new_cap) == 0 && old_ts == new_ts {
		return false
	}

	changed := false
	for v_idx := len(sm.voices) - 1; v_idx >= 0; v_idx -= 1 {
		v := &sm.voices[v_idx]
		if len(v.entries) == 0 {
			continue
		}
		used := theory.voice_duration_sum(v.entries[:])

		if theory.rational_cmp(used, new_cap) > 0 {
			// New measure capacity is smaller: fit/split entries within [0, new_cap)
			rebuilt := make([dynamic]theory.Entry, 0, len(v.entries) + 2)
			cur_b := theory.Rational{0, 1}
			for &oe, oe_i in v.entries {
				if oe.is_grace {
					eb := voice_entry_effective_beat(v.entries[:], oe_i)
					if theory.rational_cmp(eb, new_cap) < 0 ||
					   (theory.rational_cmp(eb, new_cap) == 0 && oe.grace_anchor == .Prev) {
						cp_g := clone_existing_entry(&oe)
						if cp_g.grace_anchor == .None &&
						   theory.rational_cmp(cp_g.grace_beat, new_cap) > 0 {
							cp_g.grace_beat = new_cap
						}
						append(&rebuilt, cp_g)
					}
					continue
				}
				next_b := theory.rational_add(cur_b, oe.duration)
				if theory.rational_cmp(cur_b, new_cap) >= 0 {
					continue
				}
				if theory.rational_cmp(next_b, new_cap) <= 0 {
					cp_e := clone_existing_entry(&oe)
					if theory.rational_cmp(next_b, new_cap) == 0 {
						// Keep cross-barline tie_start intact if matching note follows in m_idx+1;
						// sanitize_staff_ties will clean up any unmatched boundary ties.
					}
					append(&rebuilt, cp_e)
				}
				else {
					if len(oe.notes) == 0 {
						emit_metric_rest_entries(&rebuilt, cur_b, new_cap, new_ts)
					}
					else {
						trimmed := make([]theory.Note, len(oe.notes))
						for n, ni in oe.notes {
							tn := n
							tn.tie_start = false
							trimmed[ni] = tn
						}
						emit_metric_note_entries(
							&rebuilt,
							cur_b,
							new_cap,
							new_ts,
							trimmed,
							oe.lyrics[:],
							oe.articulation,
							oe.tremolo,
							false,
							false,
						)
						delete(trimmed)
					}
				}
				cur_b = next_b
			}

			has_notes := false
			for &ne in rebuilt {
				if len(ne.notes) > 0 {
					has_notes = true
					break
				}
			}
			for &oe in v.entries {
				theory.destroy_entry(&oe)
			}
			delete(v.entries)
			if has_notes {
				v.entries = rebuilt
			}
			else {
				for &ne in rebuilt {
					theory.destroy_entry(&ne)
				}
				delete(rebuilt)
				v.entries = nil
			}
			changed = true
		}
		else if theory.rational_cmp(new_cap, old_cap) > 0 {
			// New measure capacity is larger: if the voice has pitched notes and trailing rests
			// that previously padded out to `old_cap`, re-pad trailing rests cleanly to `new_cap`.
			has_notes := false
			had_trailing_rest := false
			for &oe in v.entries {
				if len(oe.notes) > 0 {
					has_notes = true
					had_trailing_rest = false
				}
				else if !oe.is_grace {
					had_trailing_rest = true
				}
			}
			if has_notes && had_trailing_rest && theory.rational_cmp(used, old_cap) == 0 {
				for len(v.entries) > 0 &&
				    !v.entries[len(v.entries) - 1].is_grace &&
				    len(v.entries[len(v.entries) - 1].notes) == 0 {
					last_r := pop(&v.entries)
					theory.destroy_entry(&last_r)
				}
				notes_end := theory.voice_duration_sum(v.entries[:])
				if theory.rational_cmp(notes_end, new_cap) < 0 {
					emit_metric_rest_entries(&v.entries, notes_end, new_cap, new_ts)
				}
				changed = true
			}
		}

		if len(v.entries) == 0 && v_idx == len(sm.voices) - 1 {
			delete(v.entries)
			ordered_remove(&sm.voices, v_idx)
		}
	}

	// Clamp any intra-measure signature changes, dynamics, phrases, and staff texts to `new_cap`
	for sc_i := len(sm.sig_changes) - 1; sc_i >= 0; sc_i -= 1 {
		if theory.rational_cmp(sm.sig_changes[sc_i].anchor.beat, new_cap) >= 0 {
			ordered_remove(&sm.sig_changes, sc_i)
			changed = true
		}
	}
	for &dm in staff.dynamics {
		if dm.start_measure == m_idx && theory.rational_cmp(dm.start_beat, new_cap) >= 0 {
			dm.start_beat = prev_grid_multiple_lt(new_cap, {1, max(i32(1), new_ts.den)})
			changed = true
		}
		if dm.end_measure == m_idx && theory.rational_cmp(dm.end_beat, new_cap) > 0 {
			dm.end_beat = new_cap
			changed = true
		}
	}
	for &pm in staff.phrases {
		if pm.start_measure == m_idx && theory.rational_cmp(pm.start_beat, new_cap) >= 0 {
			pm.start_beat = prev_grid_multiple_lt(new_cap, {1, max(i32(1), new_ts.den)})
			changed = true
		}
		if pm.end_measure == m_idx && theory.rational_cmp(pm.end_beat, new_cap) > 0 {
			pm.end_beat = new_cap
			changed = true
		}
	}
	for &st in staff.texts {
		if st.measure == m_idx && theory.rational_cmp(st.beat, new_cap) >= 0 {
			st.beat = prev_grid_multiple_lt(new_cap, {1, max(i32(1), new_ts.den)})
			changed = true
		}
	}
	return changed
}

// General beat-anchored signature mutation engine.
// - When `change.anchor.beat == {0, 1}` (on a barline): updates `sm.meta` across `[m_lo, m_hi]`
//   (stopping at the next existing change when `!has_end_anchor`, or bounded to `end_measure`
//   when `has_end_anchor`, mirroring `apply_score_tempo`).
// - When `change.anchor.beat > {0, 1}` (future mid-measure change): records a beat-anchored
//   `Signature_Change` in `sm.sig_changes` at `(m_lo, beat)` and propagates downstream bars.
apply_signature_change :: proc(
	s: ^Score,
	change: theory.Signature_Change,
	has_end_measure: bool = false,
	end_measure: int = -1,
) -> bool {
	if s == nil || change.fields == {} {
		return false
	}
	total := measure_count(s)
	if total <= 0 {
		return false
	}

	m_lo := clamp(change.anchor.measure, 0, total - 1)
	beat :=
		(change.anchor.beat.num > 0 && change.anchor.beat.den > 0) ? theory.rational_reduce(change.anchor.beat) : theory.Rational{0, 1}
	bar_cap := theory.measure_capacity(measure_meta_at(s, m_lo))
	if theory.rational_cmp(beat, bar_cap) >= 0 {
		beat = {0, 1}
	}

	target_ts := sanitize_time_signature(change.time_sig)
	target_key := clamp(change.key_sig, -7, 7)

	orig_start_ts, orig_start_key := score_signature_at(s, {measure = m_lo, beat = beat})

	time_m_hi := total - 1
	key_m_hi := total - 1
	if has_end_measure && end_measure >= m_lo {
		clamped_end := clamp(end_measure, m_lo, total - 1)
		time_m_hi = clamped_end
		key_m_hi = clamped_end
	}
	else {
		for m in m_lo + 1 ..< total {
			m_meta := measure_meta_at(s, m)
			if m_meta.time_sig != orig_start_ts {
				time_m_hi = m - 1
				break
			}
		}
		for m in m_lo + 1 ..< total {
			m_meta := measure_meta_at(s, m)
			if m_meta.key_sig != orig_start_key {
				key_m_hi = m - 1
				break
			}
		}
	}

	changed := false
	for &part in s.parts {
		for &staff in part.staves {
			staff_changed := false
			if beat.num > 0 {
				if m_lo < len(staff.measures) {
					ins := change
					ins.anchor = {measure = m_lo, beat = beat}
					ins.time_sig = target_ts
					ins.key_sig = target_key
					if insert_or_update_measure_sig_change(&staff.measures[m_lo], ins) {
						staff_changed = true
					}
				}
			}
			else if m_lo < len(staff.measures) {
				sm0 := &staff.measures[m_lo]
				if len(sm0.sig_changes) > 0 {
					for sc_i := len(sm0.sig_changes) - 1; sc_i >= 0; sc_i -= 1 {
						sm0.sig_changes[sc_i].fields -= change.fields
						if sm0.sig_changes[sc_i].fields == {} {
							ordered_remove(&sm0.sig_changes, sc_i)
						}
					}
					staff_changed = true
				}
			}

			first_full_m := beat.num > 0 ? (m_lo + 1) : m_lo
			if .Time in change.fields {
				for m in first_full_m ..= min(time_m_hi, len(staff.measures) - 1) {
					old_ts := staff.measures[m].meta.time_sig
					if old_ts != target_ts {
						staff.measures[m].meta.time_sig = target_ts
						refit_measure_voices_to_time_sig(&staff, m, old_ts, target_ts)
						staff_changed = true
					}
				}
			}
			if .Key in change.fields {
				for m in first_full_m ..= min(key_m_hi, len(staff.measures) - 1) {
					if staff.measures[m].meta.key_sig != target_key {
						staff.measures[m].meta.key_sig = target_key
						staff_changed = true
					}
				}
			}

			if staff_changed {
				sanitize_staff_ties(&staff)
				changed = true
			}
		}
	}
	return changed
}

apply_selection_signatures :: proc(
	s: ^Score,
	sel: Selection,
	time_sig: theory.Rational,
	key_sig: i8,
	set_time: bool = true,
	set_key: bool = true,
) -> bool {
	fields := theory.Signature_Change_Fields{}
	if set_time {
		fields += {.Time}
	}
	if set_key {
		fields += {.Key}
	}
	if fields == {} {
		return false
	}
	m_lo := sel.active ? max(0, sel.start_measure) : 0
	has_range := sel.active && sel.end_measure > sel.start_measure
	return apply_signature_change(
		s,
		theory.Signature_Change {
			anchor   = {measure = m_lo, beat = {0, 1}},
			fields   = fields,
			time_sig = time_sig,
			key_sig  = key_sig,
		},
		has_range,
		sel.end_measure,
	)
}

reset_selection_signatures :: proc(s: ^Score, sel: Selection) -> bool {
	if s == nil {
		return false
	}
	total := measure_count(s)
	if total <= 0 {
		return false
	}
	m_lo := sel.active ? clamp(sel.start_measure, 0, total - 1) : 0
	inherit_ts := theory.Rational{4, 4}
	inherit_key: i8 = 0
	if m_lo > 0 {
		for &part in s.parts {
			for &staff in part.staves {
				if m_lo - 1 < len(staff.measures) {
					inherit_ts, inherit_key = staff_measure_end_signatures(
						&staff.measures[m_lo - 1],
					)
					break
				}
			}
			break
		}
	}
	has_range := sel.active && sel.end_measure > sel.start_measure
	return apply_signature_change(
		s,
		theory.Signature_Change {
			anchor   = {measure = m_lo, beat = {0, 1}},
			fields   = {.Time, .Key},
			time_sig = inherit_ts,
			key_sig  = inherit_key,
		},
		has_range,
		sel.end_measure,
	)
}

measure_has_signature_change :: proc(s: ^Score, m_idx: int) -> bool {
	if s == nil || m_idx <= 0 || m_idx >= measure_count(s) {
		return false
	}
	cur := measure_meta_at(s, m_idx)
	prev_ts := cur.time_sig
	prev_key := cur.key_sig
	for &part in s.parts {
		for &staff in part.staves {
			if m_idx - 1 < len(staff.measures) {
				prev_ts, prev_key = staff_measure_end_signatures(&staff.measures[m_idx - 1])
				break
			}
		}
		break
	}
	return cur.time_sig != prev_ts || cur.key_sig != prev_key
}
