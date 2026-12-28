package score

import "../layer"
import "../theory"

// Maps sorted division boundary beats [0, ..., cap] for measure `m_idx` across staves `s_lo ..= s_hi`
// to monotonically increasing world X boundaries [bar_x, ..., bar_x + bar_w], placing interior split
// lines cleanly in the engraving whitespace between adjacent notes, accidentals, and dynamics.
compute_measure_division_xs :: proc(
	s: ^Score,
	layout: ^Score_Layout,
	atlas: ^layer.Glyph_Atlas,
	sys_idx, m_idx, s_lo, s_hi: int,
	beats: []theory.Rational,
	out_xs: []f32,
) -> int {
	n := min(len(beats), len(out_xs))
	if n <= 0 {
		return 0
	}
	bar_x, bar_w := measure_x_and_w(layout, m_idx)
	if n == 1 {
		out_xs[0] = bar_x
		return 1
	}
	out_xs[0] = bar_x
	out_xs[n - 1] = bar_x + bar_w
	if n == 2 {
		return 2
	}
	if sys_idx < 0 || sys_idx >= layout.system_count {
		for i in 1 ..< n - 1 {
			t := f32(i) / f32(n - 1)
			out_xs[i] = bar_x + bar_w * t
		}
		return n
	}

	space := layout.space
	sys := layout.systems[sys_idx]
	total_staves := max(1, total_staff_count(s))
	lo_s := clamp(s_lo, 0, total_staves - 1)
	hi_s := clamp(s_hi, lo_s, total_staves - 1)
	cap := beats[n - 1]

	nom_notes_x0 := bar_x
	nom_right := bar_x + bar_w
	p_lo, p_hi := visible_part_range(s)
	flat_s := 0
	for p_idx in p_lo ..< p_hi {
		part := &s.parts[p_idx]
		for _, st_idx in part.staves {
			if flat_s >= lo_s && flat_s <= hi_s {
				mf := compute_staff_measure_frame(s, layout, atlas, p_idx, st_idx, sys_idx, m_idx)
				nom_notes_x0 = max(nom_notes_x0, mf.notes_x0)
				nom_right = min(nom_right, mf.bar_x + mf.bar_w - mf.right_inset)
			}
			flat_s += 1
		}
	}
	nom_usable_w := max(space * 2.0, nom_right - nom_notes_x0)

	spans: [MAX_VOICE_ENTRIES]Entry_Span
	lead_pad := space * 0.95

	for i in 1 ..< n - 1 {
		b_prev := beats[i - 1]
		b := beats[i]
		nom_x := beat_to_x(nom_notes_x0, nom_usable_w, space, b, cap)

		has_prev_right := false
		prev_max_right := bar_x
		has_end_at_b := false
		end_max_right := bar_x
		has_start_at_b := false
		start_min_left := bar_x + bar_w

		cur_flat := 0
		for p_idx in p_lo ..< p_hi {
			part := &s.parts[p_idx]
			for &staff, st_idx in part.staves {
				staff_y := staff_y_in_system(layout, sys_idx, cur_flat)
				if cur_flat >= lo_s && cur_flat <= hi_s {
					mf := compute_staff_measure_frame(
						s,
						layout,
						atlas,
						p_idx,
						st_idx,
						sys_idx,
						m_idx,
					)
					if m_idx >= 0 && m_idx < len(staff.measures) {
						sm := &staff.measures[m_idx]
						for &voice in sm.voices {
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
							cur_off := theory.Rational{0, 1}
							for e_idx in 0 ..< span_n {
								if theory.rational_cmp(cur_off, b_prev) == 0 {
									prev_max_right = max(
										prev_max_right,
										spans[e_idx].cx + spans[e_idx].right_ext,
									)
									has_prev_right = true
								}
								else if theory.rational_cmp(cur_off, b) == 0 {
									start_min_left = min(
										start_min_left,
										spans[e_idx].cx - spans[e_idx].left_ext,
									)
									has_start_at_b = true
								}
								cur_off = theory.rational_add(
									cur_off,
									voice.entries[e_idx].duration,
								)
							}
						}
					}

					for dm in staff.dynamics {
						if dm.end_measure < m_idx || dm.start_measure > m_idx {
							continue
						}
						dg := compute_dynamic_system_geometry(
							s,
							layout,
							atlas,
							p_idx,
							st_idx,
							sys_idx,
							staff_y,
							dm,
							staff.dynamics[:],
						)
						if !dg.visible {
							continue
						}
						if !theory.dynamic_is_spanner(dm.kind) {
							if dm.start_measure == m_idx {
								if theory.rational_cmp(dm.start_beat, b_prev) == 0 {
									prev_max_right = max(prev_max_right, dg.x0 + dg.half_w)
									has_prev_right = true
								}
								else if theory.rational_cmp(dm.start_beat, b) == 0 {
									start_min_left = min(start_min_left, dg.x0 - dg.half_w)
									has_start_at_b = true
								}
							}
						}
						else {
							if dm.start_measure == m_idx &&
							   theory.rational_cmp(dm.start_beat, b) == 0 {
								start_min_left = min(start_min_left, dg.x0)
								has_start_at_b = true
							}
							if dm.end_measure == m_idx &&
							   theory.rational_cmp(dm.end_beat, b) == 0 {
								end_max_right = max(end_max_right, dg.x1)
								has_end_at_b = true
							}
						}
					}
				}
				cur_flat += 1
			}
		}

		split_x := nom_x - lead_pad
		if has_start_at_b {
			left_bound := prev_max_right
			has_left := has_prev_right
			if has_end_at_b && (!has_left || end_max_right > left_bound) {
				left_bound = end_max_right
				has_left = true
			}
			if has_left {
				gap := start_min_left - left_bound
				if gap <= lead_pad * 2.0 {
					split_x = (left_bound + start_min_left) * 0.5
				}
				else {
					split_x = start_min_left - lead_pad
				}
			}
			else {
				split_x = start_min_left - lead_pad
			}
		}
		else if has_end_at_b {
			split_x = end_max_right + space * 0.55
		}
		else if has_prev_right {
			b_prev_x := beat_to_x(nom_notes_x0, nom_usable_w, space, b_prev, cap)
			right_est := max(nom_x - space * 0.65, (b_prev_x + nom_x) * 0.5)
			if right_est - prev_max_right <= lead_pad * 2.0 {
				split_x = max(prev_max_right + space * 0.35, (prev_max_right + nom_x) * 0.5)
			}
			else {
				split_x = nom_x - lead_pad
			}
		}

		out_xs[i] = split_x
	}

	min_slice := min(space * 0.6, bar_w / f32(max(2, n)))
	for i in 1 ..< n - 1 {
		lo := out_xs[i - 1] + min_slice
		hi := (bar_x + bar_w) - min_slice * f32((n - 1) - i)
		out_xs[i] = hi >= lo ? clamp(out_xs[i], lo, hi) : lo
	}

	return n
}

measure_beat_to_division_x :: proc(
	s: ^Score,
	layout: ^Score_Layout,
	atlas: ^layer.Glyph_Atlas,
	sys_idx, m_idx, s_lo, s_hi: int,
	target_beat: theory.Rational,
	is_end: bool,
) -> f32 {
	bar_x, bar_w := measure_x_and_w(layout, m_idx)
	if !is_end && target_beat.num <= 0 {
		return bar_x
	}
	beats: [MAX_MEASURE_DIVISIONS]theory.Rational
	xs: [MAX_MEASURE_DIVISIONS]f32
	div_cnt := compute_measure_division_beats(s, m_idx, s_lo, s_hi, beats[:])
	if div_cnt <= 0 {
		return is_end ? (bar_x + bar_w) : bar_x
	}
	if is_end && theory.rational_cmp(target_beat, beats[div_cnt]) >= 0 {
		return bar_x + bar_w
	}
	pt_cnt := compute_measure_division_xs(
		s,
		layout,
		atlas,
		sys_idx,
		m_idx,
		s_lo,
		s_hi,
		beats[:div_cnt + 1],
		xs[:div_cnt + 1],
	)
	if pt_cnt < 2 {
		return is_end ? (bar_x + bar_w) : bar_x
	}
	for i in 0 ..< pt_cnt {
		cmp := theory.rational_cmp(target_beat, beats[i])
		if cmp == 0 {
			return xs[i]
		}
		if cmp < 0 {
			if i == 0 {
				return xs[0]
			}
			b0_f := theory.rational_to_f32(beats[i - 1])
			b1_f := theory.rational_to_f32(beats[i])
			tb_f := theory.rational_to_f32(target_beat)
			span := max(f32(0.0001), b1_f - b0_f)
			u := clamp((tb_f - b0_f) / span, 0.0, 1.0)
			return xs[i - 1] + (xs[i] - xs[i - 1]) * u
		}
	}
	return xs[pt_cnt - 1]
}

selection_system_x_span :: proc(
	s: ^Score,
	layout: ^Score_Layout,
	atlas: ^layer.Glyph_Atlas,
	sys_idx: int,
	sel: Selection,
) -> (
	x0, x1: f32,
	ok: bool,
) {
	if !sel.active || sys_idx < 0 || sys_idx >= layout.system_count {
		return 0.0, 0.0, false
	}
	staves := total_staff_count(s)
	if staves <= 0 || layout.total_measures <= 0 {
		return 0.0, 0.0, false
	}
	s_lo := clamp(sel.start_staff, 0, staves - 1)
	s_hi := clamp(sel.end_staff, s_lo, staves - 1)
	m_lo := clamp(sel.start_measure, 0, layout.total_measures - 1)
	m_hi := clamp(sel.end_measure, m_lo, layout.total_measures - 1)
	sys := layout.systems[sys_idx]
	ov_lo := max(sys.start_measure, m_lo)
	ov_hi := min(sys.end_measure - 1, m_hi)
	if ov_lo > ov_hi {
		return 0.0, 0.0, false
	}

	start_b, end_b := selection_beat_bounds(s, sel)
	bx0, _ := measure_x_and_w(layout, ov_lo)
	bx1, bw1 := measure_x_and_w(layout, ov_hi)
	x0 = bx0
	if ov_lo == m_lo && start_b.num > 0 {
		x0 = measure_beat_to_division_x(
			s,
			layout,
			atlas,
			sys_idx,
			ov_lo,
			s_lo,
			s_hi,
			start_b,
			false,
		)
	}
	x1 = bx1 + bw1
	end_cap := measure_effective_capacity(s, m_hi, s_lo, s_hi)
	if ov_hi == m_hi && theory.rational_cmp(end_b, end_cap) < 0 {
		x1 = measure_beat_to_division_x(s, layout, atlas, sys_idx, ov_hi, s_lo, s_hi, end_b, true)
	}
	if x1 <= x0 + 1.0 {
		x1 = min(bx1 + bw1, x0 + 1.0)
	}
	return x0, x1, true
}
