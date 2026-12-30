package visuals

import "core:fmt"
import "score"

@(private)
open_export_picker_menu :: proc(drag: ^Drag_State, s: ^score.Score) -> bool {
	if score.measure_count(s) <= 0 {
		return false
	}
	score.cancel_layout_drag(s, &drag.layout)
	score.cancel_dynamic_drag(&drag.dyn_drag)
	score.cancel_phrase_drag(&drag.phrase_drag)
	drag.popup_target = {}
	drag.popup_style_target = .None

	popup_open_export_picker(
		&drag.popup,
		"Save / Export Score",
		{BTN_EXPORT_X + BTN_SIZE * 0.5, BTN_ROW1_Y + BTN_SIZE + 4.0},
		true,
	)
	return true
}

@(private)
open_rehearsal_picker_menu :: proc(
	drag: ^Drag_State,
	s: ^score.Score,
	sel: ^score.Selection,
	tool: ^score.Editor_Tool,
	anchor_world: [2]f32 = {},
	from_toolbar: bool = true,
) -> bool {
	total_bars := score.measure_count(s)
	if total_bars <= 0 {
		return false
	}
	score.cancel_layout_drag(s, &drag.layout)
	score.cancel_dynamic_drag(&drag.dyn_drag)
	score.cancel_phrase_drag(&drag.phrase_drag)
	drag.popup_target = {}
	drag.popup_style_target = .None

	has_sel := sel.active && tool.mode == .Select
	target_m := has_sel ? clamp(sel.start_measure, 0, total_bars - 1) : 0
	cur_reh := tool.rehearsal_kind != .None ? tool.rehearsal_kind : .Measure_Number
	custom_str := score.editor_tool_rehearsal_custom_str(tool)

	title_buf: [64]u8
	title_str: string
	if has_sel {
		if rm_idx, found := score.find_rehearsal_mark_at_measure(s, target_m); found {
			rm := s.rehearsal_marks[rm_idx]
			cur_reh = rm.kind
			if rm.kind == .Custom {
				custom_str = rm.label
			}
		}
		if sel.start_measure == sel.end_measure {
			title_str = fmt.bprintf(title_buf[:], "Measure # & Rehearsal (Bar %d)", target_m + 1)
		}
		else {
			title_str = fmt.bprintf(
				title_buf[:],
				"Measure # & Rehearsal (Bars %d-%d)",
				sel.start_measure + 1,
				sel.end_measure + 1,
			)
		}
	}
	else {
		title_str = "Measure Numbers & Rehearsal Marks"
	}

	let_buf: [8]u8
	let_preview := score.preview_rehearsal_text_at_measure(s, target_m, .Letter, "", let_buf[:])
	anc :=
		from_toolbar ? [2]f32{BTN_REHEARSAL_X + BTN_SIZE * 0.5, BTN_ROW2_Y + BTN_SIZE + 4.0} : anchor_world
	popup_open_rehearsal_picker(
		&drag.popup,
		title_str,
		s.measure_numbers,
		cur_reh,
		custom_str,
		target_m,
		let_preview,
		anc,
		from_toolbar,
		has_sel,
	)
	return true
}

@(private)
open_transpose_picker_menu :: proc(
	drag: ^Drag_State,
	s: ^score.Score,
	sel: ^score.Selection,
	tool: ^score.Editor_Tool,
) -> bool {
	if score.measure_count(s) <= 0 {
		return false
	}
	if !(tool.mode == .Note_Select && tool.sel_note.active) && tool.mode != .Select {
		set_editor_mode(s, tool, sel, drag, .Select)
	}
	else {
		reset_editor_interaction(s, drag)
	}
	if tool.mode == .Select && !sel.active {
		sel^ = score.select_all_measures(s)
	}
	return popup_open_transpose_for_score(drag, s, sel^, tool^)
}

@(private)
open_signature_picker_menu :: proc(
	drag: ^Drag_State,
	s: ^score.Score,
	sel: ^score.Selection,
	tool: ^score.Editor_Tool,
	anchor_world: [2]f32 = {},
	from_toolbar: bool = true,
) -> bool {
	total_bars := score.measure_count(s)
	if total_bars <= 0 {
		return false
	}
	if !sel.active {
		if tool.mode == .Note_Select && tool.sel_note.active {
			m_idx := clamp(tool.sel_note.measure_idx, 0, total_bars - 1)
			staves := max(1, score.total_staff_count(s))
			set_editor_mode(s, tool, sel, drag, .Select)
			sel^ = score.Selection {
				active        = true,
				start_staff   = 0,
				end_staff     = staves - 1,
				start_measure = m_idx,
				end_measure   = m_idx,
			}
		}
		else {
			set_editor_mode(s, tool, sel, drag, .Select)
			staves := max(1, score.total_staff_count(s))
			sel^ = score.Selection {
				active        = true,
				start_staff   = 0,
				end_staff     = staves - 1,
				start_measure = 0,
				end_measure   = 0,
			}
		}
	}
	else {
		reset_editor_interaction(s, drag)
	}

	anc :=
		from_toolbar ? [2]f32{BTN_TIME_KEY_X + BTN_SIZE * 0.5, BTN_ROW2_Y + BTN_SIZE + 4.0} : anchor_world
	return popup_open_signatures_for_score(drag, s, sel^, anc, from_toolbar)
}
