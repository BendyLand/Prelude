package score

import "../layer"
import "../theory"
import "core:math"

measure_u_to_x :: proc(notes_x0, usable_w, space, u: f32) -> f32 {
	left_pad := min(space * 1.8, usable_w * 0.20)
	right_pad := min(space * 0.5, usable_w * 0.08)
	span := max(space * 1.0, usable_w - left_pad - right_pad)
	x_b0 := notes_x0 + left_pad
	x_b1 := x_b0 + span
	x_hi := notes_x0 + usable_w
	if u < 0.0 {
		return x_b0 + clamp(u, -1.0, 0.0) * left_pad
	}
	if u <= 1.0 {
		return x_b0 + u * span
	}
	return x_b1 + clamp(u - 1.0, 0.0, 1.0) * max(0.0, x_hi - x_b1)
}

measure_x_to_u :: proc(notes_x0, usable_w, space, x: f32) -> f32 {
	left_pad := min(space * 1.8, usable_w * 0.20)
	right_pad := min(space * 0.5, usable_w * 0.08)
	span := max(space * 1.0, usable_w - left_pad - right_pad)
	x_b0 := notes_x0 + left_pad
	x_b1 := x_b0 + span
	x_hi := notes_x0 + usable_w
	if x < x_b0 {
		return left_pad > 0.001 ? clamp((x - x_b0) / left_pad, -1.0, 0.0) : 0.0
	}
	if x <= x_b1 {
		return span > 0.001 ? clamp((x - x_b0) / span, 0.0, 1.0) : 0.0
	}
	rem := x_hi - x_b1
	return rem > 0.001 ? 1.0 + clamp((x - x_b1) / rem, 0.0, 1.0) : 1.0
}

beat_frac_to_x :: proc(notes_x0, usable_w, space, off_f, cap_f: f32) -> f32 {
	safe_cap := max(f32(0.03125), cap_f)
	clamped_off := clamp(off_f, 0.0, safe_cap)
	return measure_u_to_x(notes_x0, usable_w, space, clamped_off / safe_cap)
}

beat_to_x :: proc(notes_x0, usable_w, space: f32, offset, cap: theory.Rational) -> f32 {
	return beat_frac_to_x(
		notes_x0,
		usable_w,
		space,
		theory.rational_to_f32(offset),
		theory.rational_to_f32(cap),
	)
}

neighbor_corridor_bounds :: proc(
	left_anchor, left_clear, right_anchor, right_clear: f32,
) -> (
	lo_x, hi_x: f32,
) {
	lo_x = left_anchor + left_clear
	hi_x = right_anchor - right_clear
	if lo_x > hi_x {
		avail := max(0.0, right_anchor - left_anchor)
		total_clear := left_clear + right_clear
		if avail > 0.5 && total_clear > 0.0 {
			scale := (avail * 0.85) / total_clear
			lo_x = left_anchor + left_clear * scale
			hi_x = right_anchor - right_clear * scale
		}
		if lo_x > hi_x {
			mid := (left_anchor + right_anchor) * 0.5
			lo_x = mid
			hi_x = mid
		}
	}
	return lo_x, hi_x
}

barline_handle_y :: proc(sys_y, space: f32) -> f32 {
	return sys_y - space * 1.55
}

barline_total_width :: proc(
	style: theory.Barline_Style,
	space: f32,
) -> (
	total_w: f32,
	dots_left, dots_right: bool,
) {
	w0, w1, w2, gap_w, dot_span, _, dl, dr := theory.barline_spec(style, space)
	strokes_w := w0 + (w1 > 0.0 ? (gap_w + w1) : 0.0) + (w2 > 0.0 ? (gap_w + w2) : 0.0)
	total_w = strokes_w + (dl ? dot_span : 0.0) + (dr ? dot_span : 0.0)
	return total_w, dl, dr
}

barline_geometry :: proc(
	style: theory.Barline_Style,
	boundary_x, sys_right_x, space: f32,
	is_sys_end: bool,
	is_opening: bool = false,
) -> (
	left_x, right_x, center_x: f32,
) {
	thin_w := max(1.0, space * 0.18)
	total_w, dots_left, dots_right := barline_total_width(style, space)
	return layer.barline_bounds(
		boundary_x,
		sys_right_x,
		thin_w,
		total_w,
		is_sys_end,
		is_opening,
		dots_left,
		dots_right,
	)
}

measure_barline_insets :: proc(
	s: ^Score,
	m_idx, sys_start_m, sys_end_m: int,
	space: f32,
) -> (
	left_inset, right_inset: f32,
) {
	if m_idx == sys_start_m {
		if open_style, has_open := system_opening_barline(s, sys_start_m); has_open {
			open_w, _, _ := barline_total_width(open_style, space)
			left_inset = space * 0.25 + open_w + space * 0.25
		}
	}
	else if m_idx > sys_start_m {
		prev_style := barline_style_at(s, m_idx - 1)
		_, prev_rx, _ := barline_geometry(prev_style, 0.0, 0.0, space, false, false)
		thin_w := max(1.0, space * 0.18)
		left_inset = max(0.0, prev_rx - thin_w)
	}

	is_sys_end := m_idx == sys_end_m - 1
	cur_style := effective_right_barline(s, m_idx, is_sys_end)
	if cur_style != .Single_Thin && cur_style != .Dashed && cur_style != .Invisible {
		cur_lx, _, _ := barline_geometry(cur_style, 0.0, 0.0, space, is_sys_end, false)
		right_inset = max(0.0, -cur_lx)
	}
	return left_inset, right_inset
}

is_system_range_locked :: proc(
	breaks: []Measure_Break,
	start_measure, end_measure, total_measures: int,
) -> bool {
	if total_measures <= 1 || end_measure <= start_measure {
		return false
	}
	for m in start_measure + 1 ..< end_measure {
		if m >= len(breaks) || breaks[m] != .Lock_Prev {
			return false
		}
	}
	if start_measure > 0 {
		if start_measure >= len(breaks) || breaks[start_measure] != .Force_Next {
			return false
		}
	}
	if end_measure < total_measures {
		if end_measure >= len(breaks) || breaks[end_measure] != .Force_Next {
			return false
		}
	}
	return true
}

measure_x_and_w :: proc(layout: ^Score_Layout, m_idx: int) -> (bar_x, bar_w: f32) {
	if m_idx >= 0 && m_idx < MAX_MEASURES && m_idx < layout.total_measures {
		return layout.measure_x[m_idx], layout.measure_w[m_idx]
	}
	return 0.0, layout.space * 4.0
}

find_system_index_for_measure :: proc(
	layout: ^Score_Layout,
	m_idx: int,
) -> (
	sys_idx: int,
	ok: bool,
) {
	for i in 0 ..< layout.system_count {
		sys := layout.systems[i]
		if m_idx >= sys.start_measure && m_idx < sys.end_measure {
			return i, true
		}
	}
	return -1, false
}

locate_measure_at_world :: proc(
	s: ^Score,
	layout: ^Score_Layout,
	world_pos: [2]f32,
	pad_y: f32,
) -> (
	sys_idx, part_idx, staff_idx, flat_staff, measure_idx: int,
	staff_y: f32,
	ok: bool,
) {
	best_dist_y := max(f32)
	best_sys := -1
	best_p := 0
	best_st := 0
	best_flat := 0
	best_m := 0
	best_y: f32 = 0.0

	for s_i in 0 ..< layout.system_count {
		sys := layout.systems[s_i]
		if world_pos.x < sys.music_x0 || world_pos.x > sys.x + sys.staff_w {
			continue
		}
		if world_pos.y < sys.y - pad_y ||
		   world_pos.y > sys.y + system_height_at(layout, s_i) + pad_y {
			continue
		}
		m_hit := -1
		for m in sys.start_measure ..< sys.end_measure {
			bx, bw := measure_x_and_w(layout, m)
			if world_pos.x >= bx && world_pos.x <= bx + bw {
				m_hit = m
				break
			}
		}
		if m_hit < 0 || m_hit >= sys.end_measure {
			continue
		}

		flat_s := 0
		p_lo, p_hi := visible_part_range(s)
		for p_idx in p_lo ..< p_hi {
			part := &s.parts[p_idx]
			for &staff, st_idx in part.staves {
				cur_y := staff_y_in_system(layout, s_i, flat_s)
				if m_hit < len(staff.measures) {
					dist_y: f32 = 0.0
					if world_pos.y < cur_y {
						dist_y = cur_y - world_pos.y
					}
					else if world_pos.y > cur_y + layout.staff_h {
						dist_y = world_pos.y - (cur_y + layout.staff_h)
					}
					if dist_y <= pad_y && dist_y < best_dist_y {
						best_dist_y = dist_y
						best_sys = s_i
						best_p = p_idx
						best_st = st_idx
						best_flat = flat_s
						best_m = m_hit
						best_y = cur_y
					}
				}
				flat_s += 1
			}
		}
	}
	if best_sys >= 0 {
		return best_sys, best_p, best_st, best_flat, best_m, best_y, true
	}
	return -1, 0, 0, 0, 0, 0.0, false
}

compute_ribbon_arch_and_peak :: proc(
	x0, y0, x1, y1: f32,
	default_above: bool,
	default_arch_h: f32,
	arch_offset_sp: f32,
	space, min_arch_pt, max_arch_pt: f32,
) -> (
	eff_above: bool,
	eff_arch_h: f32,
	peak_x, peak_y: f32,
	down_nx, down_ny: f32,
	min_delta_pt, max_delta_pt: f32,
) {
	dx := x1 - x0
	dy := y1 - y0
	span := math.sqrt_f32(dx * dx + dy * dy)
	if span <= 0.001 {
		down_nx = 0.0
		down_ny = 1.0
	}
	else {
		down_nx = -dy / span
		down_ny = dx / span
	}
	default_signed := default_above ? (-default_arch_h) : default_arch_h
	signed_pt := clamp(default_signed + arch_offset_sp * space, -max_arch_pt, max_arch_pt)
	if signed_pt <= 0.0 {
		eff_above = true
		eff_arch_h = max(min_arch_pt, -signed_pt)
	}
	else {
		eff_above = false
		eff_arch_h = max(min_arch_pt, signed_pt)
	}
	out_nx := eff_above ? (-down_nx) : down_nx
	out_ny := eff_above ? (-down_ny) : down_ny
	mid_x := (x0 + x1) * 0.5
	mid_y := (y0 + y1) * 0.5
	peak_x = mid_x + out_nx * eff_arch_h
	peak_y = mid_y + out_ny * eff_arch_h
	min_delta_pt = -max_arch_pt - default_signed
	max_delta_pt = max_arch_pt - default_signed
	return
}
