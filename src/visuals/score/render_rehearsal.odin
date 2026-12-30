package score

import "../layer"
import "core:fmt"

@(private = "package")
draw_system_measure_number :: proc(
	l: ^layer.Layer,
	s: ^Score,
	layout: ^Score_Layout,
	fonts: ^layer.Fonts,
	sys_idx: int,
	color: [4]f32,
	include_editor_only: bool = false,
) {
	text_atlas: ^layer.Glyph_Atlas = fonts != nil ? &fonts.text : nil
	tg := compute_system_measure_number_geometry(
		s,
		layout,
		text_atlas,
		sys_idx,
		fonts,
		include_editor_only,
	)
	if !tg.visible {
		return
	}
	em, chosen_atlas := system_measure_number_em_and_atlas(layout.space, fonts, text_atlas)
	if chosen_atlas == nil {
		return
	}
	num_buf: [16]u8
	lbl := fmt.bprintf(num_buf[:], "%d", layout.systems[sys_idx].start_measure + 1)
	layer.draw_text(l, chosen_atlas, lbl, tg.draw_x, tg.draw_y, em, color)
}

@(private = "package")
draw_rehearsal_box_element :: proc(
	l: ^layer.Layer,
	box: layer.Rect,
	chosen_atlas: ^layer.Glyph_Atlas,
	label: string,
	text_dx, text_dy_from_top, border_thick, em: f32,
	color: [4]f32,
	fill_col: [4]f32 = {},
) {
	if fill_col.a > 0.0 {
		layer.draw_rect(l, box, fill_col)
	}
	layer.draw_rect_outline(l, box, border_thick, color)
	if chosen_atlas != nil {
		layer.draw_text(
			l,
			chosen_atlas,
			label,
			box.x + text_dx,
			box.y + text_dy_from_top,
			em,
			color,
		)
	}
}

@(private = "package")
draw_system_rehearsal_marks :: proc(
	l: ^layer.Layer,
	s: ^Score,
	layout: ^Score_Layout,
	fonts: ^layer.Fonts,
	sys_idx: int,
	color: [4]f32,
) {
	if sys_idx < 0 || sys_idx >= layout.system_count || len(s.rehearsal_marks) == 0 {
		return
	}
	sys := layout.systems[sys_idx]
	text_atlas: ^layer.Glyph_Atlas = fonts != nil ? &fonts.text : nil
	lbl_buf: [32]u8
	for rm, rm_idx in s.rehearsal_marks {
		if rm.measure < sys.start_measure || rm.measure >= min(sys.end_measure, layout.total_measures) {
			continue
		}
		lbl := format_rehearsal_mark_text(s, rm_idx, lbl_buf[:])
		if len(lbl) == 0 {
			continue
		}
		off := active_rehearsal_offset_at(s, rm_idx)
		tg, text_dx, text_dy, border_th, em, chosen_atlas := compute_rehearsal_mark_geometry_for_spec(
			s,
			layout,
			text_atlas,
			sys_idx,
			rm.measure,
			rm.kind,
			lbl,
			off,
			fonts,
		)
		if !tg.visible {
			continue
		}
		draw_rehearsal_box_element(
			l,
			tg.box,
			chosen_atlas,
			lbl,
			text_dx,
			text_dy,
			border_th,
			em,
			color,
		)
	}
}

hit_test_rehearsal_mark_at_world :: proc(
	s: ^Score,
	layout: ^Score_Layout,
	fonts: ^layer.Fonts,
	world_pos: [2]f32,
) -> (
	rm_idx, sys_idx: int,
	box: layer.Rect,
	ok: bool,
) {
	if s == nil || len(s.rehearsal_marks) == 0 {
		return -1, -1, {}, false
	}
	text_atlas: ^layer.Glyph_Atlas = fonts != nil ? &fonts.text : nil
	pad := layout.space * 0.45
	best_dist_sq := max(f32)
	best_rm := -1
	best_sys := -1
	best_box := layer.Rect{}

	for s_i in 0 ..< layout.system_count {
		sys := layout.systems[s_i]
		if world_pos.y < sys.y - layout.space * 16.0 ||
		   world_pos.y > sys.y + system_height_at(layout, s_i) + layout.space * 8.0 {
			continue
		}
		for rm, r_i in s.rehearsal_marks {
			if rm.measure < sys.start_measure || rm.measure >= sys.end_measure {
				continue
			}
			tg := compute_rehearsal_mark_geometry(s, layout, text_atlas, s_i, r_i, fonts)
			if !tg.visible {
				continue
			}
			if world_pos.x >= tg.box.x - pad &&
			   world_pos.x <= tg.box.x + tg.box.w + pad &&
			   world_pos.y >= tg.box.y - pad &&
			   world_pos.y <= tg.box.y + tg.box.h + pad {
				cx := tg.box.x + tg.box.w * 0.5
				cy := tg.box.y + tg.box.h * 0.5
				dx := world_pos.x - cx
				dy := world_pos.y - cy
				dist_sq := dx * dx + dy * dy
				if dist_sq < best_dist_sq {
					best_dist_sq = dist_sq
					best_rm = r_i
					best_sys = s_i
					best_box = tg.box
				}
			}
		}
	}
	if best_rm >= 0 {
		return best_rm, best_sys, best_box, true
	}
	return -1, -1, {}, false
}

resolve_rehearsal_target :: proc(
	s: ^Score,
	layout: ^Score_Layout,
	fonts: ^layer.Fonts,
	world_pos: [2]f32,
) -> Rehearsal_Target {
	if rm_i, sys_i, _, hit_ok := hit_test_rehearsal_mark_at_world(s, layout, fonts, world_pos);
	   hit_ok {
		return Rehearsal_Target {
			valid        = true,
			sys_idx      = sys_i,
			measure_idx  = s.rehearsal_marks[rm_i].measure,
			existing_idx = rm_i,
		}
	}
	space := layout.space
	for sys_i in 0 ..< layout.system_count {
		sys := layout.systems[sys_i]
		sys_h := system_height_at(layout, sys_i)
		if world_pos.y < sys.y - space * 6.5 || world_pos.y > sys.y + sys_h + space * 3.5 {
			continue
		}
		if world_pos.x < sys.x - space * 2.5 || world_pos.x > sys.x + sys.staff_w + space * 2.0 {
			continue
		}
		m_hi := min(sys.end_measure, layout.total_measures)
		chosen_m := sys.start_measure
		for m_i in sys.start_measure ..< m_hi {
			bx, bw := measure_x_and_w(layout, m_i)
			left_x := m_i == sys.start_measure ? (sys.x - space * 2.5) : bx
			if world_pos.x >= left_x && world_pos.x <= bx + bw {
				chosen_m = m_i
				break
			}
			if world_pos.x > bx + bw {
				chosen_m = m_i
			}
		}
		ex_idx, has_ex := find_rehearsal_mark_at_measure(s, chosen_m)
		return Rehearsal_Target {
			valid        = true,
			sys_idx      = sys_i,
			measure_idx  = chosen_m,
			existing_idx = has_ex ? ex_idx : -1,
		}
	}
	return {}
}
