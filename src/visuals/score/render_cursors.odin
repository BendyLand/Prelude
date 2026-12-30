package score

import "../layer"
import "../theory"

draw_note_cursor :: proc(
	l: ^layer.Layer,
	layout: ^Score_Layout,
	atlas: ^layer.Glyph_Atlas,
	tool: Editor_Tool,
	target: Note_Target,
	world_pos: [2]f32,
) {
	space := layout.space
	em_size := space * 4.0
	if target.kind == .None {
		idle_ghost := [4]f32{0.18, 0.48, 0.92, 0.45}
		idle_dots := tool.is_dotted ? 1 : 0
		if tool.is_rest && !tool.is_grace {
			layer.draw_rest(
				l,
				atlas,
				tool.duration,
				idle_dots,
				world_pos.x,
				world_pos.y - 2.0 * space,
				space,
				em_size,
				idle_ghost,
			)
		}
		else {
			layer.draw_note_symbol(
				l,
				atlas,
				tool.duration,
				true,
				world_pos.x,
				world_pos.y,
				space,
				idle_ghost,
				idle_dots,
				false,
				tool.articulation,
				tool.is_grace,
			)
			if tool.is_tied {
				e_scale := layer.entry_scale(tool.is_grace)
				layer.draw_curved_ribbon(
					l,
					world_pos.x - space * 2.2 * e_scale,
					world_pos.y + space * 0.45 * e_scale,
					world_pos.x - space * 0.45 * e_scale,
					world_pos.y + space * 0.45 * e_scale,
					false,
					space * 0.55 * e_scale,
					max(0.3, space * 0.06),
					max(0.85, space * 0.20 * e_scale),
					idle_ghost,
				)
			}
		}
		return
	}
	e_scale := layer.entry_scale(target.is_grace)
	eff_space := space * e_scale
	eff_em := em_size * e_scale
	preview_kind, preview_dots := theory.classify_duration(target.effective_dur)
	if target.will_select {
		half_space := space * 0.5
		cy := target.top_center_y + f32(target.staff_step) * half_space
		head_cp := theory.notehead_glyph(preview_kind)
		head_w := layer.glyph_advance(atlas, head_cp, eff_em)
		sel_cx := target.match_note_idx >= 0 ? target.note_cx : target.cx
		pad_x := max(eff_space * 0.48, head_w * 0.35)
		pad_y := eff_space * 0.68
		box := layer.Rect {
			x = sel_cx - head_w * 0.5 - pad_x,
			y = cy - pad_y,
			w = head_w + pad_x * 2.0,
			h = pad_y * 2.0,
		}
		layer.draw_rect(l, box, {0.98, 0.76, 0.20, 0.20})
		layer.draw_rect_outline(l, box, max(1.1, space * 0.18), {0.96, 0.68, 0.12, 0.92})
		return
	}
	ghost_color := [4]f32{0.18, 0.48, 0.92, 0.78}
	if tool.is_rest && !target.is_grace {
		layer.draw_rest(
			l,
			atlas,
			preview_kind,
			preview_dots,
			target.cx,
			target.top_center_y,
			space,
			em_size,
			ghost_color,
		)
		return
	}
	half_space := space * 0.5
	cy := target.top_center_y + f32(target.staff_step) * half_space
	stem_up := target.is_grace ? true : (target.staff_step > 4)
	head_cp := theory.notehead_glyph(preview_kind)
	head_w := layer.glyph_advance(atlas, head_cp, eff_em)
	head_x := target.cx - head_w * 0.5
	if target.is_grace && target.anchor_entry_idx >= 0 {
		anc_col := [4]f32{0.14, 0.62, 0.88, 0.58}
		ring_r := space * 0.72
		layer.draw_rect_outline(
			l,
			target.anchor_cx - ring_r,
			target.anchor_cy - ring_r * 0.78,
			ring_r * 2.0,
			ring_r * 1.56,
			max(0.85, space * 0.14),
			anc_col,
		)
		ax0 := min(target.cx, target.anchor_cx) + head_w * 0.25
		ax1 := max(target.cx, target.anchor_cx) - head_w * 0.25
		ay0 := target.cx <= target.anchor_cx ? (cy + space * 0.46) : (target.anchor_cy + space * 0.52)
		ay1 := target.cx <= target.anchor_cx ? (target.anchor_cy + space * 0.52) : (cy + space * 0.46)
		if ax1 > ax0 + space * 0.30 {
			layer.draw_curved_ribbon(
				l,
				ax0,
				ay0,
				ax1,
				ay1,
				false,
				space * 0.46,
				max(0.28, space * 0.05),
				max(0.75, space * 0.16),
				anc_col,
			)
		}
	}
	if target.match_note_idx >= 0 {
		pad_x := max(eff_space * 0.48, head_w * 0.35)
		pad_y := eff_space * 0.68
		box := layer.Rect {
			x = target.note_cx - head_w * 0.5 - pad_x,
			y = cy - pad_y,
			w = head_w + pad_x * 2.0,
			h = pad_y * 2.0,
		}
		layer.draw_rect(l, box, {0.18, 0.52, 0.96, 0.16})
		layer.draw_rect_outline(l, box, max(1.1, space * 0.18), {0.18, 0.52, 0.96, 0.88})
	}
	layer.draw_ledger_lines(
		l,
		target.cx,
		target.top_center_y,
		target.staff_step,
		head_w,
		space,
		layout.line_thick,
		ghost_color,
		target.is_grace,
	)
	if target.draw_acc {
		acc_cp := theory.accidental_glyph(target.written_pitch.alter)
		acc_w := layer.glyph_advance(atlas, acc_cp, eff_em)
		layer.draw_glyph(
			l,
			atlas,
			acc_cp,
			head_x - acc_w - eff_space * 0.25,
			cy,
			eff_em,
			ghost_color,
		)
	}
	layer.draw_note_symbol(
		l,
		atlas,
		preview_kind,
		stem_up,
		target.cx,
		cy,
		space,
		ghost_color,
		preview_dots,
		target.staff_step % 2 == 0,
		.None,
		target.is_grace,
	)
	if tool.articulation != .None {
		layer.draw_articulation(
			l,
			atlas,
			tool.articulation,
			target.staff_step,
			target.staff_step,
			stem_up,
			target.cx,
			target.top_center_y,
			space,
			eff_em,
			ghost_color,
		)
	}
	if tool.is_tied {
		tie_above := !stem_up
		tie_y := cy + (tie_above ? (-eff_space * 0.48) : (eff_space * 0.48))
		layer.draw_curved_ribbon(
			l,
			target.cx - head_w * 0.42 - eff_space * 2.0,
			tie_y,
			target.cx - head_w * 0.42,
			tie_y,
			tie_above,
			eff_space * 0.55,
			max(0.3, space * 0.06),
			max(0.85, eff_space * 0.21),
			ghost_color,
		)
	}
}

draw_erase_cursor :: proc(
	l: ^layer.Layer,
	s: ^Score,
	layout: ^Score_Layout,
	atlas: ^layer.Glyph_Atlas,
	target: Erase_Target,
) {
	if !target.valid {
		return
	}
	space := layout.space
	em_size := space * 4.0
	entry_ptr, ok := lookup_entry(
		s,
		target.part_idx,
		target.staff_idx,
		target.measure_idx,
		target.voice_idx,
		target.entry_idx,
	)
	if !ok {
		return
	}
	kind, dots := theory.classify_duration(entry_ptr.duration)
	err_fill := [4]f32{0.92, 0.24, 0.22, 0.22}
	err_border := [4]f32{0.90, 0.22, 0.20, 0.94}
	err_ink := [4]f32{0.88, 0.18, 0.18, 0.90}

	if target.is_rest {
		box := layer.Rect {
			x = target.cx - space * 1.1,
			y = target.top_center_y + space * 0.4,
			w = space * 2.2,
			h = space * 3.2,
		}
		layer.draw_rect(l, box, err_fill)
		layer.draw_rect_outline(l, box, max(1.1, space * 0.18), err_border)
		layer.draw_rest(
			l,
			atlas,
			kind,
			dots,
			target.cx,
			target.top_center_y,
			space,
			em_size,
			err_ink,
		)
		return
	}

	e_scale := layer.entry_scale(entry_ptr.is_grace)
	eff_space := space * e_scale
	eff_em := em_size * e_scale
	head_cp := theory.notehead_glyph(kind)
	head_w := layer.glyph_advance(atlas, head_cp, eff_em)
	pad_x := max(eff_space * 0.50, head_w * 0.36)
	pad_y := eff_space * 0.72
	box := layer.Rect {
		x = target.cx - head_w * 0.5 - pad_x,
		y = target.cy - pad_y,
		w = head_w + pad_x * 2.0,
		h = pad_y * 2.0,
	}
	layer.draw_rect(l, box, err_fill)
	layer.draw_rect_outline(l, box, max(1.2, space * 0.19), err_border)
	layer.draw_glyph(l, atlas, head_cp, target.cx - head_w * 0.5, target.cy, eff_em, err_ink)
	layer.draw_line(
		l,
		box.x + eff_space * 0.22,
		box.y + eff_space * 0.22,
		box.x + box.w - eff_space * 0.22,
		box.y + box.h - eff_space * 0.22,
		max(1.0, space * 0.18),
		err_border,
	)
}

draw_dynamic_cursor :: proc(
	l: ^layer.Layer,
	s: ^Score,
	layout: ^Score_Layout,
	fonts: ^layer.Fonts,
	kind: theory.Dynamic_Kind,
	target: Dynamic_Target,
	drag: Dynamic_Drag,
	world_pos: [2]f32,
) {
	if kind == .None {
		return
	}
	space := layout.space
	ghost_col := [4]f32{0.18, 0.48, 0.92, 0.80}

	if drag.active {
		if dm, ok := resolve_dynamic_drag_mark(drag, kind); ok {
			p_idx := drag.start.part_idx
			st_idx := drag.start.staff_idx
			flat_s := drag.start.flat_staff
			for sys_i in 0 ..< layout.system_count {
				staff_y := staff_y_in_system(layout, sys_i, flat_s)
				draw_dynamic_mark_on_system(
					l,
					s,
					layout,
					fonts,
					p_idx,
					st_idx,
					sys_i,
					staff_y,
					dm,
					s.parts[p_idx].staves[st_idx].dynamics[:],
					ghost_col,
				)
			}
			return
		}
	}

	if target.valid {
		preview_dd := Dynamic_Drag {
			active = true,
			start  = target,
			cur    = target,
		}
		if dm, ok := resolve_dynamic_drag_mark(preview_dd, kind); ok {
			for sys_i in 0 ..< layout.system_count {
				staff_y := staff_y_in_system(layout, sys_i, target.flat_staff)
				draw_dynamic_mark_on_system(
					l,
					s,
					layout,
					fonts,
					target.part_idx,
					target.staff_idx,
					sys_i,
					staff_y,
					dm,
					s.parts[target.part_idx].staves[target.staff_idx].dynamics[:],
					ghost_col,
				)
			}
			return
		}
	}

	idle_col := [4]f32{0.18, 0.48, 0.92, 0.45}
	box := layer.Rect {
		world_pos.x - space * 2.2,
		world_pos.y - space * 1.4,
		space * 4.4,
		space * 2.8,
	}
	layer.draw_dynamic_icon(l, &fonts.music, &fonts.italic, kind, box, idle_col)
}

draw_phrase_cursor :: proc(
	l: ^layer.Layer,
	s: ^Score,
	layout: ^Score_Layout,
	fonts: ^layer.Fonts,
	kind: theory.Phrase_Kind,
	target: Phrase_Target,
	drag: Phrase_Drag,
	world_pos: [2]f32,
) {
	if kind == .None {
		return
	}
	space := layout.space
	ghost_col := [4]f32{0.18, 0.48, 0.92, 0.80}

	if drag.active {
		if pm, ok := resolve_phrase_drag_mark(s, drag, kind); ok {
			p_idx := drag.start.part_idx
			st_idx := drag.start.staff_idx
			flat_s := drag.start.flat_staff
			for sys_i in 0 ..< layout.system_count {
				staff_y := staff_y_in_system(layout, sys_i, flat_s)
				draw_phrase_mark_on_system(
					l,
					s,
					layout,
					fonts,
					p_idx,
					st_idx,
					sys_i,
					staff_y,
					pm,
					ghost_col,
				)
			}
			return
		}
	}

	if target.valid {
		preview_pd := Phrase_Drag {
			active = true,
			start  = target,
			cur    = target,
		}
		if pm, ok := resolve_phrase_drag_mark(s, preview_pd, kind); ok {
			for sys_i in 0 ..< layout.system_count {
				staff_y := staff_y_in_system(layout, sys_i, target.flat_staff)
				draw_phrase_mark_on_system(
					l,
					s,
					layout,
					fonts,
					target.part_idx,
					target.staff_idx,
					sys_i,
					staff_y,
					pm,
					ghost_col,
				)
			}
			return
		}
	}

	idle_col := [4]f32{0.18, 0.48, 0.92, 0.45}
	box := layer.Rect {
		world_pos.x - space * 2.4,
		world_pos.y - space * 1.4,
		space * 4.8,
		space * 2.8,
	}
	layer.draw_phrase_icon(l, &fonts.music, &fonts.italic, kind, box, idle_col, false)
}

draw_articulation_cursor :: proc(
	l: ^layer.Layer,
	layout: ^Score_Layout,
	atlas: ^layer.Glyph_Atlas,
	kind: theory.Articulation_Kind,
	target: Articulation_Target,
	world_pos: [2]f32,
) {
	if kind == .None {
		return
	}
	space := layout.space
	em_size := space * 4.0
	if target.valid {
		lane_w := space * 2.2
		will_remove := target.existing == kind
		lane_col := will_remove ? [4]f32{0.92, 0.34, 0.24, 0.12} : [4]f32{0.18, 0.52, 0.96, 0.10}
		layer.draw_rect(
			l,
			target.cx - lane_w * 0.5,
			target.top_center_y - space * 0.8,
			lane_w,
			layout.staff_h + space * 1.6,
			lane_col,
		)
		ghost_col := will_remove ? [4]f32{0.92, 0.28, 0.22, 0.88} : [4]f32{0.16, 0.50, 0.94, 0.86}
		layer.draw_articulation(
			l,
			atlas,
			kind,
			target.min_step,
			target.max_step,
			target.stem_up,
			target.cx,
			target.top_center_y,
			space,
			em_size,
			ghost_col,
		)
		return
	}
	if cp, ok := theory.articulation_glyph(kind, true); ok {
		layer.draw_glyph_centered(
			l,
			atlas,
			cp,
			world_pos.x,
			world_pos.y,
			em_size,
			{0.18, 0.48, 0.92, 0.48},
		)
	}
}

draw_rehearsal_cursor :: proc(
	l: ^layer.Layer,
	s: ^Score,
	layout: ^Score_Layout,
	fonts: ^layer.Fonts,
	kind: Rehearsal_Mark_Kind,
	custom_label: string,
	target: Rehearsal_Target,
	world_pos: [2]f32,
) {
	act_kind := kind != .None ? kind : .Measure_Number
	space := layout.space
	text_atlas: ^layer.Glyph_Atlas = fonts != nil ? &fonts.text : nil
	lbl_buf: [32]u8

	if target.valid && target.sys_idx >= 0 && target.sys_idx < layout.system_count {
		sys := layout.systems[target.sys_idx]
		bx, bw := measure_x_and_w(layout, target.measure_idx)
		will_remove := false
		if target.existing_idx >= 0 && target.existing_idx < len(s.rehearsal_marks) {
			ex := s.rehearsal_marks[target.existing_idx]
			eff_custom := len(custom_label) > 0 ? custom_label : "A"
			will_remove =
				ex.kind == act_kind && (act_kind != .Custom || ex.label == eff_custom)
		}
		bar_tint := will_remove ? [4]f32{0.92, 0.30, 0.24, 0.10} : [4]f32{0.18, 0.52, 0.96, 0.08}
		layer.draw_rect(
			l,
			bx,
			sys.y - space * 0.4,
			bw,
			system_height_at(layout, target.sys_idx) + space * 0.8,
			bar_tint,
		)
		lbl := preview_rehearsal_text_at_measure(
			s,
			target.measure_idx,
			act_kind,
			custom_label,
			lbl_buf[:],
		)
		off :=
			target.existing_idx >= 0 ? active_rehearsal_offset_at(s, target.existing_idx) : [2]f32{}
		tg, text_dx, text_dy, border_th, em, chosen_atlas := compute_rehearsal_mark_geometry_for_spec(
			s,
			layout,
			text_atlas,
			target.sys_idx,
			target.measure_idx,
			act_kind,
			lbl,
			off,
			fonts,
		)
		if tg.visible {
			fg := will_remove ? [4]f32{0.90, 0.24, 0.20, 0.90} : [4]f32{0.16, 0.48, 0.94, 0.88}
			bg := will_remove ? [4]f32{0.96, 0.34, 0.30, 0.14} : [4]f32{0.20, 0.54, 0.98, 0.14}
			draw_rehearsal_box_element(
				l,
				tg.box,
				chosen_atlas,
				lbl,
				text_dx,
				text_dy,
				border_th,
				em,
				fg,
				bg,
			)
			return
		}
	}

	lbl := act_kind == .Measure_Number ? "1" : (act_kind == .Custom && len(custom_label) > 0 ? custom_label : "A")
	em, chosen_atlas := rehearsal_mark_em_and_atlas(space, fonts, text_atlas)
	box_w, box_h, text_dx, text_dy, border_th := compute_rehearsal_box_metrics(
		chosen_atlas,
		lbl,
		space,
		em,
	)
	idle_box := layer.Rect {
		x = world_pos.x - box_w * 0.5,
		y = world_pos.y - box_h * 0.5,
		w = box_w,
		h = box_h,
	}
	draw_rehearsal_box_element(
		l,
		idle_box,
		chosen_atlas,
		lbl,
		text_dx,
		text_dy,
		border_th,
		em,
		{0.18, 0.48, 0.92, 0.55},
		{0.20, 0.54, 0.98, 0.08},
	)
}
