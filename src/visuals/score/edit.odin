package score

import "../layer"
import "../theory"
import "core:strings"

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

@(private = "file")
set_voice_entry_world_x :: proc(
	voice: ^theory.Voice,
	entry_idx: int,
	cap: theory.Rational,
	notes_x0, usable_w, space, clamped_x: f32,
) -> bool {
	if entry_idx < 0 || entry_idx >= len(voice.entries) {
		return false
	}
	used := theory.voice_duration_sum(voice.entries[:])
	effective_cap := theory.rational_cmp(used, cap) > 0 ? used : cap
	cap_f := max(f32(0.03125), theory.rational_to_f32(effective_cap))
	cur_off := theory.Rational{0, 1}
	for i in 0 ..< entry_idx {
		cur_off = theory.rational_add(cur_off, voice.entries[i].duration)
	}
	beat_u := clamp(theory.rational_to_f32(cur_off), 0.0, cap_f) / cap_f
	target_u := measure_x_to_u(notes_x0, usable_w, space, clamped_x)
	voice.entries[entry_idx].x_offset = target_u - beat_u
	return true
}

set_entry_world_x :: proc(
	s: ^Score,
	layout: ^Score_Layout,
	atlas: ^layer.Glyph_Atlas,
	part_idx, staff_idx, measure_idx, voice_idx, entry_idx: int,
	clamped_x: f32,
) -> bool {
	_, entry_ok := lookup_entry(s, part_idx, staff_idx, measure_idx, voice_idx, entry_idx)
	if !entry_ok {
		return false
	}
	sys_idx, sys_ok := find_system_index_for_measure(layout, measure_idx)
	if !sys_ok {
		return false
	}
	sm := &s.parts[part_idx].staves[staff_idx].measures[measure_idx]
	mf := compute_staff_measure_frame(s, layout, atlas, part_idx, staff_idx, sys_idx, measure_idx)
	return set_voice_entry_world_x(
		&sm.voices[voice_idx],
		entry_idx,
		mf.cap,
		mf.notes_x0,
		mf.usable_w,
		layout.space,
		clamped_x,
	)
}

apply_barline_drag :: proc(
	s: ^Score,
	layout: ^Score_Layout,
	sys_idx, measure_idx: int,
	clamped_x: f32,
) -> bool {
	if sys_idx < 0 || sys_idx >= layout.system_count {
		return false
	}
	sys := layout.systems[sys_idx]
	if measure_idx < sys.start_measure || measure_idx >= sys.end_measure {
		return false
	}
	ensure_active_weights_len(s, layout.total_measures)
	m_weights := active_measure_weights_ptr(s)
	if layout.view_mode == .Scroll {
		if measure_idx < 0 || measure_idx >= len(m_weights^) {
			return false
		}
		bx, _ := measure_x_and_w(layout, measure_idx)
		new_w := max(layout.space * 2.0, clamped_x - bx)
		m_weights[measure_idx] = clamp(new_w / max(1.0, layout.base_bar_w), 0.05, 16.0)
		return true
	}
	sys_widths := active_sys_widths_ptr(s)

	cur_w: [MAX_MEASURES]f32
	for m in sys.start_measure ..< min(sys.end_measure, MAX_MEASURES) {
		_, bw := measure_x_and_w(layout, m)
		cur_w[m] = bw
	}

	if measure_idx + 1 < sys.end_measure {
		bx, bw := measure_x_and_w(layout, measure_idx)
		_, next_w := measure_x_and_w(layout, measure_idx + 1)
		pair_right_x := bx + bw + next_w
		cur_w[measure_idx] = max(layout.space * 2.0, clamped_x - bx)
		cur_w[measure_idx + 1] = max(layout.space * 2.0, pair_right_x - clamped_x)
	}
	else {
		bx, _ := measure_x_and_w(layout, measure_idx)
		cur_w[measure_idx] = max(layout.space * 2.0, clamped_x - bx)
		new_sys_w := clamp(
			clamped_x - sys.x,
			sys.header_w + f32(sys.end_measure - sys.start_measure) * layout.space * 4.0,
			layout.staff_w,
		)
		for len(sys_widths^) <= sys_idx {
			append(sys_widths, 1.0)
		}
		sys_widths[sys_idx] = new_sys_w / layout.staff_w
	}

	total_w: f32 = 0.0
	for m in sys.start_measure ..< min(sys.end_measure, MAX_MEASURES) {
		total_w += cur_w[m]
	}
	bars_in_sys := f32(max(1, sys.end_measure - sys.start_measure))
	avg_w := total_w > 0.0 ? (total_w / bars_in_sys) : 1.0
	for m in sys.start_measure ..< min(sys.end_measure, MAX_MEASURES) {
		m_weights[m] = cur_w[m] / avg_w
	}
	return true
}

begin_layout_drag :: proc(s: ^Score, target: Layout_Target) -> Layout_Drag {
	if target.kind == .None {
		return {}
	}
	ld := Layout_Drag {
		active = true,
		target = target,
		cur_x  = target.x,
		cur_y  = target.y,
	}
	if target.kind == .Note_Handle {
		if entry_ptr, ok := lookup_entry(
			s,
			target.part_idx,
			target.staff_idx,
			target.measure_idx,
			target.voice_idx,
			target.entry_idx,
		); ok {
			ld.orig_x_offset = entry_ptr.x_offset
		}
	}
	else if is_dynamic_layout_kind(target.kind) {
		if dm_ptr, ok := lookup_dynamic(s, target.part_idx, target.staff_idx, target.dynamic_idx);
		   ok {
			ld.orig_start_dx = dm_ptr.start_dx
			ld.orig_end_dx = dm_ptr.end_dx
			ld.orig_dy = dm_ptr.dy
		}
	}
	else if target.kind == .Phrase_Peak {
		if pm_ptr, ok := lookup_phrase(s, target.part_idx, target.staff_idx, target.phrase_idx);
		   ok {
			ld.orig_dy = pm_ptr.arch
		}
	}
	else if target.kind == .Tie_Peak {
		if _, note_ptr, ok := lookup_note(
			s,
			target.part_idx,
			target.staff_idx,
			target.measure_idx,
			target.voice_idx,
			target.entry_idx,
			target.note_idx,
		); ok {
			ld.orig_dy = note_ptr.tie_arch
		}
	}
	else if is_phrase_layout_kind(target.kind) {
		if pm_ptr, ok := lookup_phrase(s, target.part_idx, target.staff_idx, target.phrase_idx);
		   ok {
			ld.orig_start_dx = pm_ptr.start_dx
			ld.orig_end_dx = pm_ptr.end_dx
			ld.orig_dy = pm_ptr.dy
		}
	}
	else if is_text_layout_kind(target.kind) {
		if off, ok := get_text_layout_offset(s, target); ok {
			ld.orig_start_dx = off.x
			ld.orig_dy = off.y
		}
	}
	else if is_note_mark_layout_kind(target.kind) {
		if off, ok := get_note_mark_layout_offset(s, target); ok {
			ld.orig_start_dx = off.x
			ld.orig_dy = off.y
		}
	}
	else if is_page_margin_layout_kind(target.kind) {
		#partial switch target.kind {
		case .Margin_Left:
			ld.orig_x_offset = s.page.margin_left
		case .Margin_Right:
			ld.orig_x_offset = s.page.margin_right
		case .Margin_Top:
			ld.orig_dy = s.page.margin_top
		case .Margin_Bottom:
			ld.orig_dy = s.page.margin_bottom
		}
	}
	else if target.kind == .System_Pos {
		raw_sp := active_sys_y_offset_at(s, target.sys_idx)
		ld.orig_x_offset = raw_sp
		ld.orig_dy = raw_sp
	}
	else if target.kind == .Staff_Spacing {
		raw_sp := active_staff_gap_at(s, target.flat_staff)
		ld.orig_x_offset = raw_sp
		ld.orig_dy =
			clamp(
				DEFAULT_STAFF_GAP_SPACES + raw_sp,
				MIN_STAFF_GAP_SPACES,
				MAX_STAFF_GAP_SPACES,
			) -
			DEFAULT_STAFF_GAP_SPACES
	}
	return ld
}

update_layout_drag :: proc(
	s: ^Score,
	layout: ^Score_Layout,
	atlas: ^layer.Glyph_Atlas,
	ld: ^Layout_Drag,
	world_pos: [2]f32,
) -> bool {
	if !ld.active {
		return false
	}
	t := ld.target
	clamped_x := clamp(world_pos.x, t.min_x, t.max_x)
	if abs(clamped_x - t.x) > 0.05 {
		ld.moved = true
	}
	ld.cur_x = clamped_x

	if is_curve_peak_layout_kind(t.kind) {
		nx := t.norm_x
		ny := t.norm_y
		if abs(nx) < 0.001 && abs(ny) < 0.001 {
			ny = 1.0
		}
		raw_proj := (world_pos.x - t.x) * nx + (world_pos.y - t.y) * ny
		clamped_proj := clamp(raw_proj, t.min_y, t.max_y)
		if abs(clamped_proj) > 0.05 {
			ld.moved = true
		}
		ld.cur_x = t.x + nx * clamped_proj
		ld.cur_y = t.y + ny * clamped_proj
		inv_space := 1.0 / max(1.0, layout.space)
		new_arch := ld.orig_dy + clamped_proj * inv_space
		if t.kind == .Phrase_Peak {
			pm_ptr, ok := lookup_phrase(s, t.part_idx, t.staff_idx, t.phrase_idx)
			if !ok {
				return false
			}
			pm_ptr.arch = new_arch
			return true
		}
		_, note_ptr, ok := lookup_note(
			s,
			t.part_idx,
			t.staff_idx,
			t.measure_idx,
			t.voice_idx,
			t.entry_idx,
			t.note_idx,
		)
		if !ok {
			return false
		}
		note_ptr.tie_arch = new_arch
		return true
	}

	if is_dynamic_layout_kind(t.kind) {
		clamped_y := clamp(world_pos.y, t.min_y, t.max_y)
		if abs(clamped_y - t.y) > 0.05 {
			ld.moved = true
		}
		ld.cur_y = clamped_y
		dm_ptr, ok := lookup_dynamic(s, t.part_idx, t.staff_idx, t.dynamic_idx)
		if !ok {
			return false
		}
		inv_space := 1.0 / max(1.0, layout.space)
		dx_sp := (clamped_x - t.x) * inv_space
		dy_sp := (clamped_y - t.y) * inv_space
		#partial switch t.kind {
		case .Dynamic_Point, .Dynamic_Start:
			dm_ptr.start_dx = ld.orig_start_dx + dx_sp
			dm_ptr.dy = ld.orig_dy + dy_sp
		case .Dynamic_End:
			dm_ptr.end_dx = ld.orig_end_dx + dx_sp
			dm_ptr.dy = ld.orig_dy + dy_sp
		case .Dynamic_Body:
			dm_ptr.start_dx = ld.orig_start_dx + dx_sp
			dm_ptr.end_dx = ld.orig_end_dx + dx_sp
			dm_ptr.dy = ld.orig_dy + dy_sp
		}
		return true
	}

	if is_phrase_layout_kind(t.kind) {
		clamped_y := clamp(world_pos.y, t.min_y, t.max_y)
		if abs(clamped_y - t.y) > 0.05 {
			ld.moved = true
		}
		ld.cur_y = clamped_y
		pm_ptr, ok := lookup_phrase(s, t.part_idx, t.staff_idx, t.phrase_idx)
		if !ok {
			return false
		}
		inv_space := 1.0 / max(1.0, layout.space)
		dx_sp := (clamped_x - t.x) * inv_space
		dy_sp := (clamped_y - t.y) * inv_space
		#partial switch t.kind {
		case .Phrase_Start:
			pm_ptr.start_dx = ld.orig_start_dx + dx_sp
			pm_ptr.dy = ld.orig_dy + dy_sp
		case .Phrase_End:
			pm_ptr.end_dx = ld.orig_end_dx + dx_sp
			pm_ptr.dy = ld.orig_dy + dy_sp
		case .Phrase_Body:
			pm_ptr.start_dx = ld.orig_start_dx + dx_sp
			pm_ptr.end_dx = ld.orig_end_dx + dx_sp
			pm_ptr.dy = ld.orig_dy + dy_sp
		}
		return true
	}

	if is_text_layout_kind(t.kind) {
		clamped_y := clamp(world_pos.y, t.min_y, t.max_y)
		if abs(clamped_y - t.y) > 0.05 {
			ld.moved = true
		}
		ld.cur_y = clamped_y
		off_ptr, ok := lookup_text_layout_offset_mut(s, t)
		if !ok {
			return false
		}
		inv_space := 1.0 / max(1.0, layout.space)
		dx_sp := (clamped_x - t.x) * inv_space
		dy_sp := (clamped_y - t.y) * inv_space
		off_ptr.x = ld.orig_start_dx + dx_sp
		off_ptr.y = ld.orig_dy + dy_sp
		return true
	}

	if is_note_mark_layout_kind(t.kind) {
		clamped_y := clamp(world_pos.y, t.min_y, t.max_y)
		if abs(clamped_y - t.y) > 0.05 {
			ld.moved = true
		}
		ld.cur_y = clamped_y
		off_ptr, ok := lookup_note_mark_layout_offset_mut(s, t)
		if !ok {
			return false
		}
		inv_space := 1.0 / max(1.0, layout.space)
		dx_sp := (clamped_x - t.x) * inv_space
		dy_sp := (clamped_y - t.y) * inv_space
		off_ptr.x = ld.orig_start_dx + dx_sp
		off_ptr.y = ld.orig_dy + dy_sp
		return true
	}

	if is_page_margin_layout_kind(t.kind) {
		clamped_y := clamp(world_pos.y, t.min_y, t.max_y)
		if abs(clamped_y - t.y) > 0.05 {
			ld.moved = true
		}
		ld.cur_y = clamped_y
		#partial switch t.kind {
		case .Margin_Left:
			s.page.margin_left = max(MIN_PAGE_MARGIN_PT, ld.orig_x_offset + (clamped_x - t.x))
		case .Margin_Right:
			s.page.margin_right = max(MIN_PAGE_MARGIN_PT, ld.orig_x_offset - (clamped_x - t.x))
		case .Margin_Top:
			s.page.margin_top = max(MIN_PAGE_MARGIN_PT, ld.orig_dy + (clamped_y - t.y))
		case .Margin_Bottom:
			s.page.margin_bottom = max(MIN_PAGE_MARGIN_PT, ld.orig_dy - (clamped_y - t.y))
		}
		return true
	}

	if t.kind == .System_Pos {
		if t.sys_idx < 0 || t.sys_idx >= MAX_SYSTEMS {
			return false
		}
		clamped_y := clamp(world_pos.y, t.min_y, t.max_y)
		if abs(clamped_y - t.y) > 0.05 {
			ld.moved = true
		}
		ld.cur_y = clamped_y
		offs := active_sys_y_offsets_ptr(s)
		ensure_zero_f32_slice_len(offs, t.sys_idx + 1)
		base_sp := ld.orig_dy
		if base_y, _, _, b_ok := compute_system_base_and_bounds_y(s, layout, t.sys_idx); b_ok {
			// Match the pre-drag effective offset at t.y so clamped values never have a deadzone
			orig_sys_y := t.y - layout.space * 2.0
			base_sp = (orig_sys_y - base_y) / max(1.0, layout.space)
		}
		offs[t.sys_idx] = base_sp + (clamped_y - t.y) / max(1.0, layout.space)
		return true
	}

	if t.kind == .Staff_Spacing {
		if t.flat_staff <= 0 || t.flat_staff >= MAX_STAVES {
			return false
		}
		clamped_y := clamp(world_pos.y, t.min_y, t.max_y)
		if abs(clamped_y - t.y) > 0.05 {
			ld.moved = true
		}
		ld.cur_y = clamped_y
		gaps := active_staff_gaps_ptr(s)
		ensure_zero_f32_slice_len(gaps, t.flat_staff + 1)
		mult := max(1.0, t.norm_y)
		delta_sp := (clamped_y - t.y) / (max(1.0, layout.space) * mult)
		gaps[t.flat_staff] = clamp(
			ld.orig_dy + delta_sp,
			MIN_STAFF_GAP_SPACES - DEFAULT_STAFF_GAP_SPACES,
			MAX_STAFF_GAP_SPACES - DEFAULT_STAFF_GAP_SPACES,
		)
		return true
	}

	if t.kind == .Note_Handle {
		return set_entry_world_x(
			s,
			layout,
			atlas,
			t.part_idx,
			t.staff_idx,
			t.measure_idx,
			t.voice_idx,
			t.entry_idx,
			clamped_x,
		)
	}
	return true
}

finish_layout_drag :: proc(s: ^Score, layout: ^Score_Layout, ld: ^Layout_Drag) -> bool {
	if !ld.active {
		return false
	}
	moved := ld.moved
	target := ld.target
	cur_x := ld.cur_x
	ld^ = {}
	if !moved {
		return false
	}
	switch target.kind {
	case .None:
		return false
	case .Note_Handle,
	     .Dynamic_Point,
	     .Dynamic_Start,
	     .Dynamic_End,
	     .Dynamic_Body,
	     .Phrase_Start,
	     .Phrase_End,
	     .Phrase_Body,
	     .Phrase_Peak,
	     .Tie_Peak,
	     .Title_Text,
	     .Subtitle_Text,
	     .Composer_Text,
	     .Part_Header_Text,
	     .Part_Label_Text,
	     .Tempo_Mark,
	     .Staff_Text_Mark,
	     .Page_Text_Mark,
	     .Margin_Left,
	     .Margin_Right,
	     .Margin_Top,
	     .Margin_Bottom,
	     .System_Pos,
	     .Staff_Spacing,
	     .Accidental,
	     .Articulation_Mark:
		return true
	case .Barline:
		return apply_barline_drag(s, layout, target.sys_idx, target.measure_idx, cur_x)
	}
	return false
}

cancel_layout_drag :: proc(s: ^Score, ld: ^Layout_Drag) -> bool {
	if !ld.active {
		return false
	}
	t := ld.target
	if t.kind == .Note_Handle {
		if entry_ptr, ok := lookup_entry(
			s,
			t.part_idx,
			t.staff_idx,
			t.measure_idx,
			t.voice_idx,
			t.entry_idx,
		); ok {
			entry_ptr.x_offset = ld.orig_x_offset
		}
	}
	else if is_dynamic_layout_kind(t.kind) {
		if dm_ptr, ok := lookup_dynamic(s, t.part_idx, t.staff_idx, t.dynamic_idx); ok {
			dm_ptr.start_dx = ld.orig_start_dx
			dm_ptr.end_dx = ld.orig_end_dx
			dm_ptr.dy = ld.orig_dy
		}
	}
	else if t.kind == .Phrase_Peak {
		if pm_ptr, ok := lookup_phrase(s, t.part_idx, t.staff_idx, t.phrase_idx); ok {
			pm_ptr.arch = ld.orig_dy
		}
	}
	else if t.kind == .Tie_Peak {
		if _, note_ptr, ok := lookup_note(
			s,
			t.part_idx,
			t.staff_idx,
			t.measure_idx,
			t.voice_idx,
			t.entry_idx,
			t.note_idx,
		); ok {
			note_ptr.tie_arch = ld.orig_dy
		}
	}
	else if is_phrase_layout_kind(t.kind) {
		if pm_ptr, ok := lookup_phrase(s, t.part_idx, t.staff_idx, t.phrase_idx); ok {
			pm_ptr.start_dx = ld.orig_start_dx
			pm_ptr.end_dx = ld.orig_end_dx
			pm_ptr.dy = ld.orig_dy
		}
	}
	else if is_text_layout_kind(t.kind) {
		if off_ptr, ok := lookup_text_layout_offset_mut(s, t); ok {
			off_ptr.x = ld.orig_start_dx
			off_ptr.y = ld.orig_dy
		}
	}
	else if is_note_mark_layout_kind(t.kind) {
		if off_ptr, ok := lookup_note_mark_layout_offset_mut(s, t); ok {
			off_ptr.x = ld.orig_start_dx
			off_ptr.y = ld.orig_dy
		}
	}
	else if is_page_margin_layout_kind(t.kind) {
		#partial switch t.kind {
		case .Margin_Left:
			s.page.margin_left = ld.orig_x_offset
		case .Margin_Right:
			s.page.margin_right = ld.orig_x_offset
		case .Margin_Top:
			s.page.margin_top = ld.orig_dy
		case .Margin_Bottom:
			s.page.margin_bottom = ld.orig_dy
		}
	}
	else if t.kind == .System_Pos {
		if t.sys_idx >= 0 && t.sys_idx < MAX_SYSTEMS {
			offs := active_sys_y_offsets_ptr(s)
			if t.sys_idx < len(offs^) || has_f32_offset(ld.orig_x_offset) {
				ensure_zero_f32_slice_len(offs, t.sys_idx + 1)
				offs[t.sys_idx] = ld.orig_x_offset
			}
		}
	}
	else if t.kind == .Staff_Spacing {
		if t.flat_staff > 0 && t.flat_staff < MAX_STAVES {
			gaps := active_staff_gaps_ptr(s)
			if t.flat_staff < len(gaps^) || has_f32_offset(ld.orig_x_offset) {
				ensure_zero_f32_slice_len(gaps, t.flat_staff + 1)
				gaps[t.flat_staff] = ld.orig_x_offset
			}
		}
	}
	ld^ = {}
	return true
}

apply_layout_target_value :: proc(
	s: ^Score,
	layout: ^Score_Layout,
	atlas: ^layer.Glyph_Atlas,
	target: Layout_Target,
	local_val: f32,
	local_val_y: f32 = 0.0,
	text_atlas: ^layer.Glyph_Atlas = nil,
) -> bool {
	metrics, ok := layout_target_metrics(s, layout, atlas, target, text_atlas)
	if !ok {
		return false
	}
	clamped_local := clamp(local_val, metrics.min_val, metrics.max_val)
	if target.kind == .Phrase_Peak {
		pm_ptr, pm_ok := lookup_phrase(s, target.part_idx, target.staff_idx, target.phrase_idx)
		if !pm_ok {
			return false
		}
		pm_ptr.arch = clamped_local / max(1.0, layout.space)
		return true
	}
	if target.kind == .Tie_Peak {
		_, note_ptr, n_ok := lookup_note(
			s,
			target.part_idx,
			target.staff_idx,
			target.measure_idx,
			target.voice_idx,
			target.entry_idx,
			target.note_idx,
		)
		if !n_ok {
			return false
		}
		note_ptr.tie_arch = clamped_local / max(1.0, layout.space)
		return true
	}
	if is_text_layout_kind(target.kind) {
		off_ptr, off_ok := lookup_text_layout_offset_mut(s, target)
		if !off_ok {
			return false
		}
		inv_space := 1.0 / max(1.0, layout.space)
		clamped_y := clamp(local_val_y, metrics.min_val_y, metrics.max_val_y)
		off_ptr.x = clamped_local * inv_space
		off_ptr.y = clamped_y * inv_space
		return true
	}
	if is_note_mark_layout_kind(target.kind) {
		off_ptr, off_ok := lookup_note_mark_layout_offset_mut(s, target)
		if !off_ok {
			return false
		}
		inv_space := 1.0 / max(1.0, layout.space)
		clamped_y := clamp(local_val_y, metrics.min_val_y, metrics.max_val_y)
		off_ptr.x = clamped_local * inv_space
		off_ptr.y = clamped_y * inv_space
		return true
	}
	if is_page_margin_layout_kind(target.kind) {
		#partial switch target.kind {
		case .Margin_Left:
			s.page.margin_left = clamped_local
		case .Margin_Right:
			s.page.margin_right = clamped_local
		case .Margin_Top:
			s.page.margin_top = clamped_local
		case .Margin_Bottom:
			s.page.margin_bottom = clamped_local
		}
		return true
	}
	if target.kind == .System_Pos {
		if target.sys_idx < 0 || target.sys_idx >= MAX_SYSTEMS {
			return false
		}
		offs := active_sys_y_offsets_ptr(s)
		ensure_zero_f32_slice_len(offs, target.sys_idx + 1)
		offs[target.sys_idx] = clamped_local / max(1.0, layout.space)
		return true
	}
	if target.kind == .Staff_Spacing {
		if target.flat_staff <= 0 || target.flat_staff >= MAX_STAVES {
			return false
		}
		gaps := active_staff_gaps_ptr(s)
		ensure_zero_f32_slice_len(gaps, target.flat_staff + 1)
		gaps[target.flat_staff] = clamp(
			clamped_local / max(1.0, layout.space),
			MIN_STAFF_GAP_SPACES - DEFAULT_STAFF_GAP_SPACES,
			MAX_STAFF_GAP_SPACES - DEFAULT_STAFF_GAP_SPACES,
		)
		return true
	}
	if is_dynamic_layout_kind(target.kind) {
		dm_ptr, dm_ok := lookup_dynamic(s, target.part_idx, target.staff_idx, target.dynamic_idx)
		if !dm_ok {
			return false
		}
		inv_space := 1.0 / max(1.0, layout.space)
		clamped_y := clamp(local_val_y, metrics.min_val_y, metrics.max_val_y)
		if target.kind == .Dynamic_End {
			dm_ptr.end_dx = clamped_local * inv_space
		}
		else if target.kind == .Dynamic_Body {
			delta_dx := clamped_local * inv_space - dm_ptr.start_dx
			dm_ptr.start_dx += delta_dx
			dm_ptr.end_dx += delta_dx
		}
		else {
			dm_ptr.start_dx = clamped_local * inv_space
		}
		dm_ptr.dy = clamped_y * inv_space
		return true
	}
	if is_phrase_layout_kind(target.kind) {
		pm_ptr, pm_ok := lookup_phrase(s, target.part_idx, target.staff_idx, target.phrase_idx)
		if !pm_ok {
			return false
		}
		inv_space := 1.0 / max(1.0, layout.space)
		clamped_y := clamp(local_val_y, metrics.min_val_y, metrics.max_val_y)
		if target.kind == .Phrase_End {
			pm_ptr.end_dx = clamped_local * inv_space
		}
		else if target.kind == .Phrase_Body {
			delta_dx := clamped_local * inv_space - pm_ptr.start_dx
			pm_ptr.start_dx += delta_dx
			pm_ptr.end_dx += delta_dx
		}
		else {
			pm_ptr.start_dx = clamped_local * inv_space
		}
		pm_ptr.dy = clamped_y * inv_space
		return true
	}
	bar_x, _ := measure_x_and_w(layout, target.measure_idx)
	clamped_world_x := bar_x + clamped_local
	#partial switch target.kind {
	case .Note_Handle:
		return set_entry_world_x(
			s,
			layout,
			atlas,
			target.part_idx,
			target.staff_idx,
			target.measure_idx,
			target.voice_idx,
			target.entry_idx,
			clamped_world_x,
		)
	case .Barline:
		return apply_barline_drag(s, layout, target.sys_idx, target.measure_idx, clamped_world_x)
	}
	return false
}

reset_layout_target :: proc(s: ^Score, layout: ^Score_Layout, target: Layout_Target) -> bool {
	switch target.kind {
	case .None:
		return false
	case .Dynamic_Point, .Dynamic_Start, .Dynamic_End, .Dynamic_Body:
		dm_ptr, ok := lookup_dynamic(s, target.part_idx, target.staff_idx, target.dynamic_idx)
		if !ok || !theory.dynamic_has_custom_offset(dm_ptr^) {
			return false
		}
		dm_ptr.start_dx = 0.0
		dm_ptr.end_dx = 0.0
		dm_ptr.dy = 0.0
		return true
	case .Phrase_Peak:
		pm_ptr, ok := lookup_phrase(s, target.part_idx, target.staff_idx, target.phrase_idx)
		if !ok || abs(pm_ptr.arch) < 0.0005 {
			return false
		}
		pm_ptr.arch = 0.0
		return true
	case .Tie_Peak:
		_, note_ptr, ok := lookup_note(
			s,
			target.part_idx,
			target.staff_idx,
			target.measure_idx,
			target.voice_idx,
			target.entry_idx,
			target.note_idx,
		)
		if !ok || abs(note_ptr.tie_arch) < 0.0005 {
			return false
		}
		note_ptr.tie_arch = 0.0
		return true
	case .Phrase_Start, .Phrase_End, .Phrase_Body:
		pm_ptr, ok := lookup_phrase(s, target.part_idx, target.staff_idx, target.phrase_idx)
		if !ok || !theory.phrase_has_custom_offset(pm_ptr^) {
			return false
		}
		pm_ptr.start_dx = 0.0
		pm_ptr.end_dx = 0.0
		pm_ptr.dy = 0.0
		if target.kind == .Phrase_Body {
			pm_ptr.arch = 0.0
		}
		return true
	case .Title_Text,
	     .Subtitle_Text,
	     .Composer_Text,
	     .Part_Header_Text,
	     .Part_Label_Text,
	     .Tempo_Mark,
	     .Staff_Text_Mark,
	     .Page_Text_Mark:
		cur_off, ok := get_text_layout_offset(s, target)
		if !ok || !has_vec2_offset(cur_off) {
			return false
		}
		if off_ptr, mut_ok := lookup_text_layout_offset_mut(s, target); mut_ok {
			off_ptr^ = {0.0, 0.0}
			return true
		}
		return false
	case .Margin_Left:
		def := layer.default_page_setup().margin_left
		if abs(s.page.margin_left - def) < 0.01 {
			return false
		}
		s.page.margin_left = def
		return true
	case .Margin_Right:
		def := layer.default_page_setup().margin_right
		if abs(s.page.margin_right - def) < 0.01 {
			return false
		}
		s.page.margin_right = def
		return true
	case .Margin_Top:
		def := layer.default_page_setup().margin_top
		if abs(s.page.margin_top - def) < 0.01 {
			return false
		}
		s.page.margin_top = def
		return true
	case .Margin_Bottom:
		def := layer.default_page_setup().margin_bottom
		if abs(s.page.margin_bottom - def) < 0.01 {
			return false
		}
		s.page.margin_bottom = def
		return true
	case .System_Pos:
		offs := active_sys_y_offsets_ptr(s)
		if target.sys_idx < 0 ||
		   target.sys_idx >= len(offs^) ||
		   !has_f32_offset(offs[target.sys_idx]) {
			return false
		}
		offs[target.sys_idx] = 0.0
		return true
	case .Staff_Spacing:
		gaps := active_staff_gaps_ptr(s)
		if target.flat_staff <= 0 ||
		   target.flat_staff >= len(gaps^) ||
		   !has_f32_offset(gaps[target.flat_staff]) {
			return false
		}
		gaps[target.flat_staff] = 0.0
		return true
	case .Accidental, .Articulation_Mark:
		cur_off, ok := get_note_mark_layout_offset(s, target)
		if !ok || !has_vec2_offset(cur_off) {
			return false
		}
		if off_ptr, mut_ok := lookup_note_mark_layout_offset_mut(s, target); mut_ok {
			off_ptr^ = {0.0, 0.0}
			return true
		}
		return false
	case .Note_Handle:
		entry_ptr, ok := lookup_entry(
			s,
			target.part_idx,
			target.staff_idx,
			target.measure_idx,
			target.voice_idx,
			target.entry_idx,
		)
		if !ok || abs(entry_ptr.x_offset) < 0.0005 {
			return false
		}
		entry_ptr.x_offset = 0.0
		return true
	case .Barline:
		if target.measure_idx == -1 {
			return set_measure_barline(s, -1, .Single_Thin)
		}
		if target.sys_idx < 0 || target.sys_idx >= layout.system_count {
			return false
		}
		sys := layout.systems[target.sys_idx]
		changed := false
		def_style: theory.Barline_Style =
			target.measure_idx == layout.total_measures - 1 ? .Final : .Single_Thin
		if set_measure_barline(s, target.measure_idx, def_style) {
			changed = true
		}
		m_weights := active_measure_weights_ptr(s)
		if layout.view_mode == .Scroll {
			if target.measure_idx >= 0 &&
			   target.measure_idx < len(m_weights^) &&
			   abs(m_weights[target.measure_idx] - 1.0) >= 0.0005 {
				m_weights[target.measure_idx] = 1.0
				changed = true
			}
			return changed
		}
		sys_widths := active_sys_widths_ptr(s)
		for m in sys.start_measure ..< min(sys.end_measure, len(m_weights^)) {
			if abs(m_weights[m] - 1.0) >= 0.0005 {
				m_weights[m] = 1.0
				changed = true
			}
		}
		if target.sys_idx < len(sys_widths^) && abs(sys_widths[target.sys_idx] - 1.0) >= 0.0005 {
			sys_widths[target.sys_idx] = 1.0
			changed = true
		}
		return changed
	}
	return false
}

@(private = "file")
normalize_saved_style :: proc "contextless" (
	style, def: theory.Text_Style,
) -> theory.Text_Style {
	eff := theory.resolve_text_style(style, def)
	if theory.text_style_matches_default(eff, def) {
		return {}
	}
	return eff
}

apply_text_edit_target :: proc(
	s: ^Score,
	target: Text_Edit_Target,
	raw_text: string,
	new_style: theory.Text_Style,
) -> bool {
	trimmed := strings.trim_space(raw_text)
	if len(trimmed) == 0 {
		if target.is_new {
			return false
		}
		return remove_text_edit_target(s, target)
	}
	def_style := text_edit_target_default_style(target.kind)
	stored_style := normalize_saved_style(new_style, def_style)

	switch target.kind {
	case .None:
		return false
	case .Title:
		changed := s.title != trimmed || s.title_style != stored_style
		if !changed {
			return false
		}
		delete(s.title)
		s.title = strings.clone(trimmed)
		s.title_style = stored_style
		return true
	case .Subtitle:
		changed := s.subtitle != trimmed || s.subtitle_style != stored_style
		if !changed {
			return false
		}
		delete(s.subtitle)
		s.subtitle = strings.clone(trimmed)
		s.subtitle_style = stored_style
		return true
	case .Composer:
		changed := s.composer != trimmed || s.composer_style != stored_style
		if !changed {
			return false
		}
		delete(s.composer)
		s.composer = strings.clone(trimmed)
		s.composer_style = stored_style
		return true
	case .Part_Header:
		if target.part_idx < 0 || target.part_idx >= len(s.parts) {
			return false
		}
		p := &s.parts[target.part_idx]
		changed := p.name != trimmed || p.header_style != stored_style
		if !changed {
			return false
		}
		delete(p.name)
		p.name = strings.clone(trimmed)
		p.header_style = stored_style
		return true
	case .Part_Label:
		if target.part_idx < 0 || target.part_idx >= len(s.parts) {
			return false
		}
		p := &s.parts[target.part_idx]
		changed := p.name != trimmed || p.label_style != stored_style
		if !changed {
			return false
		}
		delete(p.name)
		p.name = strings.clone(trimmed)
		p.label_style = stored_style
		return true
	case .Staff_Text:
		if target.part_idx < 0 ||
		   target.part_idx >= len(s.parts) ||
		   target.staff_idx < 0 ||
		   target.staff_idx >= len(s.parts[target.part_idx].staves) {
			return false
		}
		staff := &s.parts[target.part_idx].staves[target.staff_idx]
		if target.is_new {
			if len(trimmed) == 0 {
				return false
			}
			append(
				&staff.texts,
				Staff_Text {
					text    = strings.clone(trimmed),
					measure = max(0, target.measure_idx),
					beat    = theory.rational_reduce(target.beat),
					offset  = target.pos,
					style   = stored_style,
				},
			)
			return true
		}
		st_ptr, ok := lookup_staff_text(s, target.part_idx, target.staff_idx, target.text_idx)
		if !ok {
			return false
		}
		if len(trimmed) == 0 {
			delete(st_ptr.text)
			ordered_remove(&staff.texts, target.text_idx)
			return true
		}
		changed := st_ptr.text != trimmed || st_ptr.style != stored_style
		if !changed {
			return false
		}
		delete(st_ptr.text)
		st_ptr.text = strings.clone(trimmed)
		st_ptr.style = stored_style
		return true
	case .Page_Text:
		if target.is_new {
			if len(trimmed) == 0 {
				return false
			}
			append(
				&s.page_texts,
				Page_Text {
					text     = strings.clone(trimmed),
					page_idx = max(0, target.page_idx),
					pos      = target.pos,
					style    = stored_style,
				},
			)
			return true
		}
		pt_ptr, ok := lookup_page_text(s, target.text_idx)
		if !ok {
			return false
		}
		if len(trimmed) == 0 {
			delete(pt_ptr.text)
			ordered_remove(&s.page_texts, target.text_idx)
			return true
		}
		changed := pt_ptr.text != trimmed || pt_ptr.style != stored_style
		if !changed {
			return false
		}
		delete(pt_ptr.text)
		pt_ptr.text = strings.clone(trimmed)
		pt_ptr.style = stored_style
		return true
	}
	return false
}

reset_text_edit_target_style :: proc(s: ^Score, target: Text_Edit_Target) -> bool {
	switch target.kind {
	case .None:
		return false
	case .Title:
		if s.title_style == {} && !has_vec2_offset(s.title_offset) {
			return false
		}
		s.title_style = {}
		s.title_offset = {0.0, 0.0}
		return true
	case .Subtitle:
		if s.subtitle_style == {} && !has_vec2_offset(s.subtitle_offset) {
			return false
		}
		s.subtitle_style = {}
		s.subtitle_offset = {0.0, 0.0}
		return true
	case .Composer:
		if s.composer_style == {} && !has_vec2_offset(s.composer_offset) {
			return false
		}
		s.composer_style = {}
		s.composer_offset = {0.0, 0.0}
		return true
	case .Part_Header:
		if target.part_idx < 0 || target.part_idx >= len(s.parts) {
			return false
		}
		p := &s.parts[target.part_idx]
		if p.header_style == {} && !has_vec2_offset(p.header_offset) {
			return false
		}
		p.header_style = {}
		p.header_offset = {0.0, 0.0}
		return true
	case .Part_Label:
		if target.part_idx < 0 || target.part_idx >= len(s.parts) {
			return false
		}
		p := &s.parts[target.part_idx]
		changed := p.label_style != {}
		p.label_style = {}
		if target.sys_idx >= 0 &&
		   target.sys_idx < len(p.label_offsets) &&
		   has_vec2_offset(p.label_offsets[target.sys_idx]) {
			p.label_offsets[target.sys_idx] = {0.0, 0.0}
			changed = true
		}
		return changed
	case .Staff_Text:
		if target.is_new {
			return false
		}
		st_ptr, ok := lookup_staff_text(s, target.part_idx, target.staff_idx, target.text_idx)
		if !ok || st_ptr.style == {} {
			return false
		}
		st_ptr.style = {}
		return true
	case .Page_Text:
		if target.is_new {
			return false
		}
		pt_ptr, ok := lookup_page_text(s, target.text_idx)
		if !ok || (pt_ptr.style == {} && !has_vec2_offset(pt_ptr.offset)) {
			return false
		}
		pt_ptr.style = {}
		pt_ptr.offset = {0.0, 0.0}
		return true
	}
	return false
}

remove_text_edit_target :: proc(s: ^Score, target: Text_Edit_Target) -> bool {
	#partial switch target.kind {
	case .Title:
		if len(s.title) == 0 && s.title_style == {} && !has_vec2_offset(s.title_offset) {
			return false
		}
		delete(s.title)
		s.title = strings.clone("")
		s.title_style = {}
		s.title_offset = {0.0, 0.0}
		return true
	case .Subtitle:
		if len(s.subtitle) == 0 && s.subtitle_style == {} && !has_vec2_offset(s.subtitle_offset) {
			return false
		}
		delete(s.subtitle)
		s.subtitle = strings.clone("")
		s.subtitle_style = {}
		s.subtitle_offset = {0.0, 0.0}
		return true
	case .Composer:
		if len(s.composer) == 0 && s.composer_style == {} && !has_vec2_offset(s.composer_offset) {
			return false
		}
		delete(s.composer)
		s.composer = strings.clone("")
		s.composer_style = {}
		s.composer_offset = {0.0, 0.0}
		return true
	case .Part_Header:
		if target.part_idx < 0 || target.part_idx >= len(s.parts) {
			return false
		}
		p := &s.parts[target.part_idx]
		if len(p.name) == 0 && p.header_style == {} && !has_vec2_offset(p.header_offset) {
			return false
		}
		delete(p.name)
		p.name = strings.clone("")
		p.header_style = {}
		p.header_offset = {0.0, 0.0}
		return true
	case .Part_Label:
		if target.part_idx < 0 || target.part_idx >= len(s.parts) {
			return false
		}
		p := &s.parts[target.part_idx]
		has_off := false
		for off in p.label_offsets {
			if has_vec2_offset(off) {
				has_off = true
				break
			}
		}
		if len(p.name) == 0 && p.label_style == {} && !has_off {
			return false
		}
		delete(p.name)
		p.name = strings.clone("")
		p.label_style = {}
		clear(&p.label_offsets)
		return true
	case .Staff_Text:
		if target.is_new {
			return false
		}
		st_ptr, ok := lookup_staff_text(s, target.part_idx, target.staff_idx, target.text_idx)
		if !ok {
			return false
		}
		delete(st_ptr.text)
		ordered_remove(&s.parts[target.part_idx].staves[target.staff_idx].texts, target.text_idx)
		return true
	case .Page_Text:
		if target.is_new {
			return false
		}
		pt_ptr, ok := lookup_page_text(s, target.text_idx)
		if !ok {
			return false
		}
		delete(pt_ptr.text)
		ordered_remove(&s.page_texts, target.text_idx)
		return true
	}
	return false
}

delete_or_reset_text_edit_target :: proc(s: ^Score, target: Text_Edit_Target) -> bool {
	if target.kind == .Staff_Text || target.kind == .Page_Text {
		return remove_text_edit_target(s, target)
	}
	return reset_text_edit_target_style(s, target)
}