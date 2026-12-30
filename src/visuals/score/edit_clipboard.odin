package score

import "../theory"
import "core:strings"

cut_selection :: proc(s: ^Score, sel: Selection, clip: ^Score_Clipboard) -> bool {
	if !copy_selection(s, sel, clip) {
		return false
	}
	return clear_selection_range(s, sel)
}

@(private = "file")
map_rel_offset_to_dest :: proc(
	s: ^Score,
	dst_start_m: int,
	dst_start_b: theory.Rational,
	rel_t: theory.Rational,
	is_end_anchor: bool,
) -> (
	m_idx: int,
	beat: theory.Rational,
) {
	total_bars := measure_count(s)
	if total_bars <= 0 {
		return 0, {0, 1}
	}
	cur_m := clamp(dst_start_m, 0, total_bars - 1)
	cur_b := theory.rational_reduce(dst_start_b)
	rem := theory.rational_reduce(rel_t)
	if rem.num <= 0 {
		return cur_m, cur_b
	}

	for cur_m < total_bars {
		cap := theory.measure_capacity(measure_meta_at(s, cur_m))
		avail := theory.rational_sub(cap, cur_b)
		if avail.num <= 0 {
			if cur_m + 1 >= total_bars {
				return cur_m, cap
			}
			cur_m += 1
			cur_b = {0, 1}
			continue
		}
		cmp := theory.rational_cmp(rem, avail)
		if cmp < 0 || (cmp == 0 && is_end_anchor) {
			return cur_m, theory.rational_reduce(theory.rational_add(cur_b, rem))
		}
		rem = theory.rational_sub(rem, avail)
		if cur_m + 1 >= total_bars {
			return cur_m, cap
		}
		cur_m += 1
		cur_b = {0, 1}
	}
	last_m := total_bars - 1
	return last_m, theory.measure_capacity(measure_meta_at(s, last_m))
}

paste_selection_at :: proc(
	s: ^Score,
	dst_start_staff: int,
	dst_start_measure: int,
	dst_start_beat: theory.Rational,
	clip: ^Score_Clipboard,
	out_sel: ^Selection = nil,
) -> bool {
	if s == nil || !clipboard_has_content(clip) {
		return false
	}
	total_staves := total_staff_count(s)
	total_bars := measure_count(s)
	if total_staves <= 0 || total_bars <= 0 {
		return false
	}

	s0 := clamp(dst_start_staff, 0, total_staves - 1)
	s1 := min(total_staves - 1, s0 + len(clip.staves) - 1)
	m0 := clamp(dst_start_measure, 0, total_bars - 1)
	m0_cap := theory.measure_capacity(measure_meta_at(s, m0))
	b0 :=
		(dst_start_beat.den > 0 && dst_start_beat.num > 0) ? theory.rational_reduce(dst_start_beat) : theory.Rational{0, 1}
	if theory.rational_cmp(b0, m0_cap) >= 0 {
		if m0 + 1 >= measure_count(s) && measure_count(s) < MAX_MEASURES {
			insert_measure(s, measure_count(s))
		}
		if m0 + 1 < measure_count(s) {
			m0 += 1
			b0 = {0, 1}
		}
		else {
			b0 = {0, 1}
		}
	}

	Span_Window :: struct {
		m_idx:  int,
		win_lo: theory.Rational,
		win_hi: theory.Rational,
		rel_lo: theory.Rational,
		rel_hi: theory.Rational,
		cap:    theory.Rational,
	}
	windows := make([dynamic]Span_Window, 0, 8)
	defer delete(windows)

	rem_span := clip.total_span
	cur_m := m0
	cur_b := b0
	cur_rel := theory.Rational{0, 1}

	for rem_span.num > 0 {
		if cur_m >= measure_count(s) {
			if !insert_measure(s, measure_count(s)) {
				break
			}
		}
		cap := theory.measure_capacity(measure_meta_at(s, cur_m))
		avail := theory.rational_sub(cap, cur_b)
		if avail.num <= 0 {
			cur_m += 1
			cur_b = {0, 1}
			continue
		}
		take := theory.rational_cmp(rem_span, avail) < 0 ? rem_span : avail
		win_hi := theory.rational_reduce(theory.rational_add(cur_b, take))
		rel_hi := theory.rational_reduce(theory.rational_add(cur_rel, take))
		append(
			&windows,
			Span_Window {
				m_idx  = cur_m,
				win_lo = cur_b,
				win_hi = win_hi,
				rel_lo = cur_rel,
				rel_hi = rel_hi,
				cap    = cap,
			},
		)
		rem_span = theory.rational_sub(rem_span, take)
		cur_rel = rel_hi
		cur_m += 1
		cur_b = {0, 1}
	}

	if len(windows) == 0 {
		return false
	}

	end_win := windows[len(windows) - 1]
	end_m := end_win.m_idx
	end_b := end_win.win_hi

	for dst_flat in s0 ..= s1 {
		cs := &clip.staves[dst_flat - s0]
		p_idx, st_idx, ok := staff_at_flat_index(s, dst_flat)
		if !ok {
			continue
		}
		dst_part := &s.parts[p_idx]
		dst_staff := &dst_part.staves[st_idx]

		for w in windows {
			if w.m_idx >= len(dst_staff.measures) {
				continue
			}
			sm := &dst_staff.measures[w.m_idx]
			cap := theory.measure_capacity(sm.meta)
			ts := (sm.meta.time_sig.num > 0 && sm.meta.time_sig.den > 0) ? sm.meta.time_sig : theory.Rational{4, 4}
			max_v := max(len(sm.voices), len(cs.voices))
			if max_v == 0 {
				continue
			}

			rebuilt_voices := make([dynamic]theory.Voice, 0, max_v)
			for v_idx in 0 ..< max_v {
				old_e: []theory.Entry =
					v_idx < len(sm.voices) ? sm.voices[v_idx].entries[:] : nil
				cv_ptr: ^Clip_Voice = v_idx < len(cs.voices) ? &cs.voices[v_idx] : nil
				new_e := splice_measure_voice(
					old_e,
					cap,
					ts,
					w.win_lo,
					w.win_hi,
					w.rel_lo,
					w.rel_hi,
					cv_ptr,
					cs.src_transpose,
					cs.src_clef,
					dst_part.transpose,
					dst_staff.clef,
					sm.meta.key_sig,
				)
				if len(new_e) > 0 || len(rebuilt_voices) > 0 {
					append(&rebuilt_voices, theory.Voice{entries = new_e})
				}
			}

			for len(rebuilt_voices) > 0 &&
			    len(rebuilt_voices[len(rebuilt_voices) - 1].entries) == 0 {
				last_v := pop(&rebuilt_voices)
				delete(last_v.entries)
			}

			clear_measure(sm)
			delete(sm.voices)
			sm.voices = rebuilt_voices
		}

		for d_i := len(dst_staff.dynamics) - 1; d_i >= 0; d_i -= 1 {
			dm := dst_staff.dynamics[d_i]
			if !theory.dynamic_is_spanner(dm.kind) {
				if compare_dynamic_pos(dm.start_measure, dm.start_beat, m0, b0) >= 0 &&
				   compare_dynamic_pos(dm.start_measure, dm.start_beat, end_m, end_b) < 0 {
					ordered_remove(&dst_staff.dynamics, d_i)
				}
			}
			else {
				if compare_dynamic_pos(dm.start_measure, dm.start_beat, m0, b0) >= 0 &&
				   compare_dynamic_pos(dm.end_measure, dm.end_beat, end_m, end_b) <= 0 {
					ordered_remove(&dst_staff.dynamics, d_i)
				}
			}
		}
		for p_i := len(dst_staff.phrases) - 1; p_i >= 0; p_i -= 1 {
			pm := dst_staff.phrases[p_i]
			if compare_dynamic_pos(pm.start_measure, pm.start_beat, m0, b0) >= 0 &&
			   compare_dynamic_pos(pm.end_measure, pm.end_beat, end_m, end_b) <= 0 {
				ordered_remove(&dst_staff.phrases, p_i)
			}
		}
		for t_i := len(dst_staff.texts) - 1; t_i >= 0; t_i -= 1 {
			st := dst_staff.texts[t_i]
			if compare_dynamic_pos(st.measure, st.beat, m0, b0) >= 0 &&
			   compare_dynamic_pos(st.measure, st.beat, end_m, end_b) < 0 {
				delete(st.text)
				ordered_remove(&dst_staff.texts, t_i)
			}
		}

		for cd in cs.dynamics {
			dm_s, db_s := map_rel_offset_to_dest(s, m0, b0, cd.rel_start, false)
			dm_e, db_e := dm_s, db_s
			if theory.dynamic_is_spanner(cd.kind) {
				dm_e, db_e = map_rel_offset_to_dest(s, m0, b0, cd.rel_end, true)
			}
			append(
				&dst_staff.dynamics,
				theory.Dynamic_Mark {
					kind          = cd.kind,
					start_measure = dm_s,
					start_beat    = db_s,
					end_measure   = dm_e,
					end_beat      = db_e,
					start_dx      = cd.start_dx,
					end_dx        = cd.end_dx,
					dy            = cd.dy,
				},
			)
		}
		for cp in cs.phrases {
			pm_s, pb_s := map_rel_offset_to_dest(s, m0, b0, cp.rel_start, false)
			pm_e, pb_e := map_rel_offset_to_dest(s, m0, b0, cp.rel_end, true)
			if compare_dynamic_pos(pm_e, pb_e, pm_s, pb_s) > 0 {
				append(
					&dst_staff.phrases,
					theory.Phrase_Mark {
						kind          = cp.kind,
						start_measure = pm_s,
						start_beat    = pb_s,
						end_measure   = pm_e,
						end_beat      = pb_e,
						start_dx      = cp.start_dx,
						end_dx        = cp.end_dx,
						dy            = cp.dy,
						arch          = cp.arch,
					},
				)
			}
		}
		for ct in cs.texts {
			tm, tb := map_rel_offset_to_dest(s, m0, b0, ct.rel_beat, false)
			append(
				&dst_staff.texts,
				Staff_Text {
					text    = strings.clone(ct.text),
					measure = tm,
					beat    = tb,
					offset  = ct.offset,
					style   = ct.style,
				},
			)
		}

		sanitize_staff_ties(dst_staff)
	}

	if out_sel != nil {
		out_sel^ = Selection {
			active        = true,
			start_staff   = s0,
			end_staff     = s1,
			start_measure = m0,
			end_measure   = end_m,
			start_beat    = b0,
			end_beat      = end_b,
		}
	}
	return true
}

paste_selection :: proc(s: ^Score, sel: ^Selection, clip: ^Score_Clipboard) -> bool {
	if s == nil || sel == nil || !sel.active || !clipboard_has_content(clip) {
		return false
	}
	start_b, _ := selection_beat_bounds(s, sel^)
	return paste_selection_at(s, sel.start_staff, sel.start_measure, start_b, clip, sel)
}

selection_for_selected_note :: proc(
	s: ^Score,
	sn: Selected_Note,
) -> (
	sel: Selection,
	ok: bool,
) {
	if s == nil || !sn.active {
		return {}, false
	}
	entry_ptr, e_ok := lookup_entry(
		s,
		sn.part_idx,
		sn.staff_idx,
		sn.measure_idx,
		sn.voice_idx,
		sn.entry_idx,
	)
	if !e_ok {
		return {}, false
	}
	flat_s, f_ok := staff_flat_index(s, sn.part_idx, sn.staff_idx)
	if !f_ok {
		return {}, false
	}
	entries := s.parts[sn.part_idx].staves[sn.staff_idx].measures[sn.measure_idx].voices[sn.voice_idx].entries[:]
	eb := voice_entry_effective_beat(entries, sn.entry_idx)
	dur := entry_ptr.is_grace ? theory.Rational{1, 16} : entry_ptr.duration
	cap := measure_effective_capacity(s, sn.measure_idx, flat_s, flat_s)
	end_b := theory.rational_add(eb, dur)
	if theory.rational_cmp(end_b, cap) > 0 {
		end_b = cap
	}
	return Selection {
			active        = true,
			start_staff   = flat_s,
			end_staff     = flat_s,
			start_measure = sn.measure_idx,
			end_measure   = sn.measure_idx,
			start_beat    = eb,
			end_beat      = end_b,
		},
		true
}

step_selection_beat_grid :: proc(
	s: ^Score,
	sel: ^Selection,
	dir: int,
	extend: bool = false,
) -> bool {
	if s == nil || sel == nil || !sel.active || dir == 0 {
		return false
	}
	total_bars := measure_count(s)
	total_staves := total_staff_count(s)
	if total_bars <= 0 || total_staves <= 0 {
		return false
	}
	s_lo := clamp(sel.start_staff, 0, total_staves - 1)
	s_hi := clamp(sel.end_staff, s_lo, total_staves - 1)
	m_lo := clamp(sel.start_measure, 0, total_bars - 1)
	m_hi := clamp(sel.end_measure, m_lo, total_bars - 1)
	start_b, end_b := selection_beat_bounds(s, sel^)

	beat_step_for_bar :: proc(s: ^Score, m_idx, s_lo, s_hi: int) -> (cap, step: theory.Rational) {
		cap = measure_effective_capacity(s, m_idx, s_lo, s_hi)
		ts := measure_meta_at(s, m_idx).time_sig
		if ts.num <= 0 || ts.den <= 0 {
			ts = {4, 4}
		}
		if ts.den == 8 && ts.num >= 6 && ts.num % 3 == 0 {
			return cap, {3, 8}
		}
		return cap, {1, max(i32(1), ts.den)}
	}

	if dir > 0 {
		if !extend {
			cap, step := beat_step_for_bar(s, m_lo, s_lo, s_hi)
			next_b0 := next_grid_multiple_gt(start_b, step)
			if theory.rational_cmp(next_b0, cap) < 0 {
				next_b1 := theory.rational_add(next_b0, step)
				if theory.rational_cmp(next_b1, cap) > 0 {
					next_b1 = cap
				}
				sel.start_measure = m_lo
				sel.end_measure = m_lo
				sel.start_beat = next_b0
				sel.end_beat = next_b1
				return true
			}
			if m_lo + 1 >= total_bars {
				return false
			}
			next_m := m_lo + 1
			ncap, nstep := beat_step_for_bar(s, next_m, s_lo, s_hi)
			nb1 := theory.rational_cmp(nstep, ncap) < 0 ? nstep : ncap
			sel.start_measure = next_m
			sel.end_measure = next_m
			sel.start_beat = {0, 1}
			sel.end_beat = nb1
			return true
		}

		cap_hi, step_hi := beat_step_for_bar(s, m_hi, s_lo, s_hi)
		next_end := next_grid_multiple_gt(end_b, step_hi)
		if theory.rational_cmp(end_b, cap_hi) < 0 {
			if theory.rational_cmp(next_end, cap_hi) > 0 {
				next_end = cap_hi
			}
			sel.end_beat = next_end
			return true
		}
		if m_hi + 1 >= total_bars {
			return false
		}
		next_m := m_hi + 1
		ncap, nstep := beat_step_for_bar(s, next_m, s_lo, s_hi)
		sel.end_measure = next_m
		sel.end_beat = theory.rational_cmp(nstep, ncap) < 0 ? nstep : ncap
		return true
	}

	if !extend {
		cap, step := beat_step_for_bar(s, m_lo, s_lo, s_hi)
		if start_b.num > 0 {
			prev_b0 := prev_grid_multiple_lt(start_b, step)
			prev_b1 := theory.rational_add(prev_b0, step)
			if theory.rational_cmp(prev_b1, cap) > 0 {
				prev_b1 = cap
			}
			sel.start_measure = m_lo
			sel.end_measure = m_lo
			sel.start_beat = prev_b0
			sel.end_beat = prev_b1
			return true
		}
		if m_lo == m_hi &&
		   theory.rational_cmp(end_b, cap) == 0 &&
		   theory.rational_cmp(cap, step) > 0 {
			sel.end_beat = step
			return true
		}
		if m_lo <= 0 {
			return false
		}
		prev_m := m_lo - 1
		pcap, pstep := beat_step_for_bar(s, prev_m, s_lo, s_hi)
		pb0 := prev_grid_multiple_lt(pcap, pstep)
		sel.start_measure = prev_m
		sel.end_measure = prev_m
		sel.start_beat = pb0
		sel.end_beat = pcap
		return true
	}

	_, step_lo := beat_step_for_bar(s, m_lo, s_lo, s_hi)
	if start_b.num > 0 {
		sel.start_beat = prev_grid_multiple_lt(start_b, step_lo)
		return true
	}
	if m_lo <= 0 {
		return false
	}
	prev_m := m_lo - 1
	pcap, pstep := beat_step_for_bar(s, prev_m, s_lo, s_hi)
	sel.start_measure = prev_m
	sel.start_beat = prev_grid_multiple_lt(pcap, pstep)
	return true
}
