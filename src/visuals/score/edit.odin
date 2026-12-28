package score

import "../theory"

clear_selection :: proc(s: ^Score, sel: Selection) -> bool {
	return clear_selection_range(s, sel)
}

step_selection_horizontal :: proc(
	s: ^Score,
	sel: ^Selection,
	dir: int,
	extend: bool = false,
) -> bool {
	if !sel.active || dir == 0 {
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
	beats: [MAX_MEASURE_DIVISIONS]theory.Rational

	if dir > 0 {
		div_cnt := compute_measure_division_beats(s, m_hi, s_lo, s_hi, beats[:])
		found_idx := -1
		for i in 1 ..= div_cnt {
			if theory.rational_cmp(beats[i], end_b) > 0 {
				found_idx = i
				break
			}
		}
		next_m := m_hi
		seg_b0 := theory.Rational{0, 1}
		seg_b1 := theory.Rational{0, 1}
		if found_idx > 0 {
			seg_b0 = beats[found_idx - 1]
			seg_b1 = beats[found_idx]
		}
		else {
			if m_hi + 1 >= total_bars {
				return false
			}
			next_m = m_hi + 1
			next_cnt := compute_measure_division_beats(s, next_m, s_lo, s_hi, beats[:])
			seg_b0 = beats[0]
			seg_b1 = beats[min(1, next_cnt)]
		}
		if extend {
			sel.start_measure = m_lo
			sel.start_beat = start_b
			sel.end_measure = next_m
			sel.end_beat = seg_b1
		}
		else {
			sel.start_measure = next_m
			sel.end_measure = next_m
			sel.start_beat = seg_b0
			sel.end_beat = seg_b1
		}
		return true
	}

	div_cnt := compute_measure_division_beats(s, m_lo, s_lo, s_hi, beats[:])
	found_idx := -1
	for i := div_cnt - 1; i >= 0; i -= 1 {
		if theory.rational_cmp(beats[i], start_b) < 0 {
			found_idx = i
			break
		}
	}
	prev_m := m_lo
	seg_b0 := theory.Rational{0, 1}
	seg_b1 := theory.Rational{0, 1}
	if found_idx >= 0 {
		seg_b0 = beats[found_idx]
		seg_b1 = beats[min(found_idx + 1, div_cnt)]
	}
	else {
		if m_lo <= 0 {
			return false
		}
		prev_m = m_lo - 1
		prev_cnt := compute_measure_division_beats(s, prev_m, s_lo, s_hi, beats[:])
		seg_b0 = beats[max(0, prev_cnt - 1)]
		seg_b1 = beats[prev_cnt]
	}
	if extend {
		sel.start_measure = prev_m
		sel.start_beat = seg_b0
		sel.end_measure = m_hi
		sel.end_beat = end_b
	}
	else {
		sel.start_measure = prev_m
		sel.end_measure = prev_m
		sel.start_beat = seg_b0
		sel.end_beat = seg_b1
	}
	return true
}

add_measure_at_selection :: proc(s: ^Score, sel: ^Selection) -> bool {
	target_idx := sel.active ? sel.end_measure + 1 : measure_count(s)
	if !insert_measure(s, target_idx) {
		return false
	}
	if sel.active {
		sel.start_measure = target_idx
		sel.end_measure = target_idx
		sel.start_beat = {0, 1}
		sel.end_beat = measure_effective_capacity(s, target_idx, sel.start_staff, sel.end_staff)
	}
	return true
}

remove_measures_at_selection :: proc(s: ^Score, sel: ^Selection) -> bool {
	total := measure_count(s)
	if total <= 1 {
		return false
	}
	if !sel.active {
		return remove_measure(s, total - 1)
	}
	m_lo := clamp(sel.start_measure, 0, total - 1)
	m_hi := clamp(sel.end_measure, m_lo, total - 1)
	removed_any := false
	for m := m_hi; m >= m_lo; m -= 1 {
		if measure_count(s) <= 1 {
			break
		}
		if remove_measure(s, m) {
			removed_any = true
		}
	}
	if !removed_any {
		return false
	}
	new_total := measure_count(s)
	clamped := clamp(m_lo, 0, max(0, new_total - 1))
	sel.start_measure = clamped
	sel.end_measure = clamped
	sel.start_beat = {0, 1}
	sel.end_beat = measure_effective_capacity(s, clamped, sel.start_staff, sel.end_staff)
	return true
}

toggle_measure_break :: proc(s: ^Score, m_idx: int, target: Measure_Break) -> bool {
	total := measure_count(s)
	if m_idx <= 0 || m_idx >= total {
		return false
	}
	ensure_active_breaks_len(s, total)
	breaks := active_breaks_ptr(s)
	breaks[m_idx] = (breaks[m_idx] == target) ? .Auto : target
	return true
}

set_measure_barline :: proc(s: ^Score, m_idx: int, style: theory.Barline_Style) -> bool {
	if m_idx == -1 {
		if s.start_barline == style {
			return false
		}
		s.start_barline = style
		return true
	}
	total := measure_count(s)
	if m_idx < 0 || m_idx >= total {
		return false
	}
	if barline_style_at(s, m_idx) == style {
		return false
	}
	ensure_barlines_len(s, total)
	s.barlines[m_idx] = style
	return true
}

apply_selection_barline :: proc(s: ^Score, sel: Selection, style: theory.Barline_Style) -> bool {
	if !sel.active {
		return false
	}
	total := measure_count(s)
	if total <= 0 {
		return false
	}
	m_start := clamp(sel.start_measure, 0, total - 1)
	m_end := clamp(sel.end_measure, m_start, total - 1)

	if style == .Repeat_Start {
		if m_start == 0 {
			return set_measure_barline(s, -1, .Repeat_Start)
		}
		prev := barline_style_at(s, m_start - 1)
		combined: theory.Barline_Style =
			(prev == .Repeat_End || prev == .Repeat_Both) ? .Repeat_Both : .Repeat_Start
		return set_measure_barline(s, m_start - 1, combined)
	}

	if style == .Repeat_End {
		cur := barline_style_at(s, m_end)
		combined: theory.Barline_Style =
			(cur == .Repeat_Start || cur == .Repeat_Both) ? .Repeat_Both : .Repeat_End
		return set_measure_barline(s, m_end, combined)
	}

	if style == .Single_Thin {
		changed := false
		cur_end := barline_style_at(s, m_end)
		if cur_end == .Repeat_Both {
			changed = set_measure_barline(s, m_end, .Repeat_Start) || changed
		}
		else if cur_end != .Single_Thin {
			changed = set_measure_barline(s, m_end, .Single_Thin) || changed
		}
		if m_start == 0 && s.start_barline != .Single_Thin {
			changed = set_measure_barline(s, -1, .Single_Thin) || changed
		}
		else if m_start > 0 {
			prev := barline_style_at(s, m_start - 1)
			if prev == .Repeat_Start {
				changed = set_measure_barline(s, m_start - 1, .Single_Thin) || changed
			}
			else if prev == .Repeat_Both {
				changed = set_measure_barline(s, m_start - 1, .Repeat_End) || changed
			}
		}
		return changed
	}

	return set_measure_barline(s, m_end, style)
}

push_measure_next_line :: proc(s: ^Score, layout: ^Score_Layout, m_idx: int) -> bool {
	if layout.view_mode == .Scroll {
		return false
	}
	total := measure_count(s)
	sys_idx, ok := find_system_index_for_measure(layout, m_idx)
	if !ok {
		return false
	}
	sys := layout.systems[sys_idx]
	if m_idx <= sys.start_measure || m_idx >= total {
		return false
	}
	ensure_active_breaks_len(s, total)
	breaks := active_breaks_ptr(s)
	breaks[m_idx] = .Force_Next
	return true
}

pull_measure_prev_line :: proc(s: ^Score, layout: ^Score_Layout, m_idx: int) -> bool {
	if layout.view_mode == .Scroll {
		return false
	}
	total := measure_count(s)
	sys_idx, ok := find_system_index_for_measure(layout, m_idx)
	if !ok {
		return false
	}
	sys := layout.systems[sys_idx]
	if m_idx <= 0 || m_idx != sys.start_measure || m_idx >= total {
		return false
	}
	ensure_active_breaks_len(s, total)
	breaks := active_breaks_ptr(s)
	breaks[m_idx] = .Lock_Prev
	return true
}

lock_system :: proc(s: ^Score, layout: ^Score_Layout, m_idx: int) -> bool {
	if layout.view_mode == .Scroll {
		return false
	}
	total := measure_count(s)
	sys_idx, ok := find_system_index_for_measure(layout, m_idx)
	if !ok || total <= 1 {
		return false
	}
	sys := layout.systems[sys_idx]
	ensure_active_breaks_len(s, total)
	breaks := active_breaks_ptr(s)
	for m in sys.start_measure + 1 ..< sys.end_measure {
		breaks[m] = .Lock_Prev
	}
	if sys.start_measure > 0 {
		breaks[sys.start_measure] = .Force_Next
	}
	if sys.end_measure < total {
		breaks[sys.end_measure] = .Force_Next
	}
	return true
}

unlock_system :: proc(s: ^Score, layout: ^Score_Layout, m_idx: int) -> bool {
	if layout.view_mode == .Scroll {
		return false
	}
	sys_idx, ok := find_system_index_for_measure(layout, m_idx)
	if !ok {
		return false
	}
	sys := layout.systems[sys_idx]
	breaks := active_breaks_ptr(s)
	changed := false
	end_clamped := min(sys.end_measure + 1, len(breaks^))
	for m in sys.start_measure ..< end_clamped {
		if breaks[m] != .Auto {
			breaks[m] = .Auto
			changed = true
		}
	}
	return changed
}

toggle_system_lock :: proc(s: ^Score, layout: ^Score_Layout, m_idx: int) -> bool {
	if layout.view_mode == .Scroll {
		return false
	}
	total := measure_count(s)
	sys_idx, ok := find_system_index_for_measure(layout, m_idx)
	if !ok {
		return false
	}
	sys := layout.systems[sys_idx]
	if is_system_range_locked(active_breaks(s), sys.start_measure, sys.end_measure, total) {
		return unlock_system(s, layout, m_idx)
	}
	return lock_system(s, layout, m_idx)
}
