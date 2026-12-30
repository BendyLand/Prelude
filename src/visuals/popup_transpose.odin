package visuals

import "core:fmt"
import "layer"
import "score"
import "theory"
import win "window"

popup_open_transpose_for_score :: proc(
	drag: ^Drag_State,
	s: ^score.Score,
	sel: score.Selection,
	tool: score.Editor_Tool,
) -> bool {
	if !drag.transpose_prefs_init {
		drag.transpose_prefs_init = true
		drag.last_transpose_up = true
		drag.last_transpose_interval = .Major_2nd
		drag.last_transpose_diatonic_step = 1
	}
	title_buf: [64]u8
	title_str: string
	sample_p: theory.Pitch
	sample_k: i8
	has_sample := false
	if tool.mode == .Note_Select && tool.sel_note.active {
		_, wp, _, _, _, ok := score.selected_note_info(s, tool.sel_note)
		if ok {
			part := &s.parts[tool.sel_note.part_idx]
			sm := &part.staves[tool.sel_note.staff_idx].measures[tool.sel_note.measure_idx]
			_, _, sample_k = theory.effective_transposition(
				part.transpose,
				sm.meta.key_sig,
				!s.concert_pitch,
			)
			sample_p = wp
			has_sample = true
		}
		title_str = fmt.bprintf(
			title_buf[:],
			"Transpose Note (Bar %d)",
			tool.sel_note.measure_idx + 1,
		)
	}
	else {
		sample_p, sample_k, has_sample = score.selection_preview_written_pitch(s, sel)
		if sel.start_measure == sel.end_measure {
			if score.selection_is_submeasure(s, sel) {
				b_buf: [32]u8
				sb, eb := score.selection_beat_bounds(s, sel)
				meta := score.measure_meta_at(s, sel.start_measure)
				btag := theory.format_beat_range(b_buf[:], sb, eb, meta.time_sig)
				title_str = fmt.bprintf(
					title_buf[:],
					"Transpose (Bar %d, %s)",
					sel.start_measure + 1,
					btag,
				)
			}
			else {
				title_str = fmt.bprintf(
					title_buf[:],
					"Transpose Selection (Bar %d)",
					sel.start_measure + 1,
				)
			}
		}
		else {
			title_str = fmt.bprintf(
				title_buf[:],
				"Transpose Selection (Bars %d-%d)",
				sel.start_measure + 1,
				sel.end_measure + 1,
			)
		}
	}
	popup_open_transpose_picker(
		&drag.popup,
		title_str,
		drag.last_transpose_up,
		drag.last_transpose_diatonic,
		drag.last_transpose_interval,
		drag.last_transpose_diatonic_step,
		drag.last_transpose_octaves,
		sample_p,
		sample_k,
		has_sample,
		{BTN_RANGE_TRANSPOSE_X + BTN_SIZE * 0.5, BTN_ROW2_Y + BTN_SIZE + 4.0},
		true,
	)
	return true
}

popup_open_transpose_picker :: proc(
	popup: ^Layout_Popup,
	title: string,
	up: bool,
	diatonic_mode: bool,
	interval: theory.Transpose_Interval,
	diatonic_step: int,
	octaves: int,
	sample_pitch: theory.Pitch,
	sample_key: i8,
	has_sample: bool,
	anchor_pos: [2]f32,
	anchor_in_screen: bool,
) {
	popup^ = Layout_Popup {
		active                  = true,
		mode                    = .Transpose_Picker,
		anchor_pos              = anchor_pos,
		anchor_in_screen        = anchor_in_screen,
		transpose_up            = up,
		transpose_diatonic      = diatonic_mode,
		transpose_interval      = interval,
		transpose_diatonic_step = clamp(diatonic_step, 1, 7),
		transpose_octaves       = clamp(octaves, 0, 2),
		transpose_sample_pitch  = sample_pitch,
		transpose_sample_key    = sample_key,
		transpose_has_sample    = has_sample,
		hovered_style           = -1,
	}
	tlen := min(len(title), len(popup.title_buf))
	copy(popup.title_buf[:tlen], title[:tlen])
	popup.title_len = tlen
}

@(private = "file")
popup_transpose_apply_result :: proc(popup: ^Layout_Popup) -> Popup_Event_Result {
	res := Popup_Event_Result {
		handled                 = true,
		action                  = .Apply_Transpose,
		transpose_up            = popup.transpose_up,
		transpose_diatonic      = popup.transpose_diatonic,
		transpose_interval      = popup.transpose_interval,
		transpose_diatonic_step = clamp(popup.transpose_diatonic_step, 1, 7),
		transpose_octaves       = clamp(popup.transpose_octaves, 0, 2),
	}
	popup_close(popup)
	return res
}

@(private)
popup_transpose_key_down :: proc(
	popup: ^Layout_Popup,
	e: win.Event_Key_Down,
) -> Popup_Event_Result {
	#partial switch e.key {
	case .Escape, .I:
		popup_close(popup)
		return {handled = true, action = .Cancel}
	case .Enter:
		return popup_transpose_apply_result(popup)
	case .Tab:
		popup.transpose_diatonic = !popup.transpose_diatonic
		popup.hovered_style = -1
		return {handled = true, action = .Redraw}
	case .Up, .Equals:
		if !popup.transpose_up {
			popup.transpose_up = true
			return {handled = true, action = .Redraw}
		}
		return {handled = true}
	case .Down, .Minus:
		if popup.transpose_up {
			popup.transpose_up = false
			return {handled = true, action = .Redraw}
		}
		return {handled = true}
	case .Left:
		if popup.transpose_diatonic {
			popup.transpose_diatonic_step =
				popup.transpose_diatonic_step > 1 ? (popup.transpose_diatonic_step - 1) : 7
		}
		else {
			n := len(theory.Transpose_Interval)
			cur := int(popup.transpose_interval)
			popup.transpose_interval = theory.Transpose_Interval((cur + n - 1) % n)
		}
		return {handled = true, action = .Redraw}
	case .Right:
		if popup.transpose_diatonic {
			popup.transpose_diatonic_step = (popup.transpose_diatonic_step % 7) + 1
		}
		else {
			n := len(theory.Transpose_Interval)
			cur := int(popup.transpose_interval)
			popup.transpose_interval = theory.Transpose_Interval((cur + 1) % n)
		}
		return {handled = true, action = .Redraw}
	case .Num_0:
		popup.transpose_octaves = 0
		return {handled = true, action = .Redraw}
	case .Num_1:
		if !popup.transpose_diatonic {
			popup.transpose_interval = .Chromatic_Semitone
			return {handled = true, action = .Redraw}
		}
		return {handled = true}
	case .Num_2:
		if popup.transpose_diatonic {
			popup.transpose_diatonic_step = 1
		}
		else {
			popup.transpose_interval =
				popup.transpose_interval == .Major_2nd ? .Minor_2nd : .Major_2nd
		}
		return {handled = true, action = .Redraw}
	case .Num_3:
		if popup.transpose_diatonic {
			popup.transpose_diatonic_step = 2
		}
		else {
			popup.transpose_interval =
				popup.transpose_interval == .Major_3rd ? .Minor_3rd : .Major_3rd
		}
		return {handled = true, action = .Redraw}
	case .Num_4:
		if popup.transpose_diatonic {
			popup.transpose_diatonic_step = 3
		}
		else {
			popup.transpose_interval =
				popup.transpose_interval == .Perfect_4th ? .Augmented_4th : .Perfect_4th
		}
		return {handled = true, action = .Redraw}
	case .Num_5:
		if popup.transpose_diatonic {
			popup.transpose_diatonic_step = 4
		}
		else {
			popup.transpose_interval =
				popup.transpose_interval == .Perfect_5th ? .Diminished_5th : .Perfect_5th
		}
		return {handled = true, action = .Redraw}
	case .Num_6:
		if popup.transpose_diatonic {
			popup.transpose_diatonic_step = 5
		}
		else {
			popup.transpose_interval =
				popup.transpose_interval == .Major_6th ? .Minor_6th : .Major_6th
		}
		return {handled = true, action = .Redraw}
	case .Num_7:
		if popup.transpose_diatonic {
			popup.transpose_diatonic_step = 6
		}
		else {
			popup.transpose_interval =
				popup.transpose_interval == .Major_7th ? .Minor_7th : .Major_7th
		}
		return {handled = true, action = .Redraw}
	case .Num_8:
		if popup.transpose_diatonic {
			popup.transpose_diatonic_step = 7
		}
		else {
			popup.transpose_interval = .Perfect_Octave
		}
		return {handled = true, action = .Redraw}
	}
	return {handled = true}
}

@(private)
popup_transpose_mouse_down :: proc(
	popup: ^Layout_Popup,
	e: win.Event_Mouse_Down,
	rects: ^Popup_Rects,
	mx, my: f32,
) -> Popup_Event_Result {
	for i in 0 ..< 2 {
		if layer.rect_contains(rects.tr_dir_btns[i], mx, my) {
			popup.transpose_up = (i == 0)
			return {handled = true, action = .Redraw}
		}
		if layer.rect_contains(rects.tr_mode_btns[i], mx, my) {
			next_diatonic := (i == 1)
			if popup.transpose_diatonic != next_diatonic {
				if next_diatonic {
					d := int(theory.TRANSPOSE_INTERVAL_DELTAS[popup.transpose_interval].diatonic)
					popup.transpose_diatonic_step = clamp(d == 0 ? 1 : d, 1, 7)
				}
				popup.transpose_diatonic = next_diatonic
				popup.hovered_style = -1
			}
			return {handled = true, action = .Redraw}
		}
	}

	iv_count := popup.transpose_diatonic ? 7 : len(theory.Transpose_Interval)
	for i in 0 ..< iv_count {
		if layer.rect_contains(rects.tr_interval_btns[i], mx, my) {
			if popup.transpose_diatonic {
				popup.transpose_diatonic_step = i + 1
			}
			else {
				popup.transpose_interval = theory.Transpose_Interval(i)
			}
			if e.clicks >= 2 {
				return popup_transpose_apply_result(popup)
			}
			return {handled = true, action = .Redraw}
		}
	}

	for i in 0 ..< 3 {
		if layer.rect_contains(rects.tr_oct_btns[i], mx, my) {
			popup.transpose_octaves = i
			return {handled = true, action = .Redraw}
		}
	}

	if layer.rect_contains(rects.btn_apply, mx, my) {
		return popup_transpose_apply_result(popup)
	}
	if layer.rect_contains(rects.btn_cancel, mx, my) {
		popup_close(popup)
		return {handled = true, action = .Cancel}
	}

	return {handled = true}
}

@(private)
popup_transpose_mouse_move :: proc(
	popup: ^Layout_Popup,
	e: win.Event_Mouse_Move,
	rects: ^Popup_Rects,
) -> Popup_Event_Result {
	mx := f32(e.x)
	my := f32(e.y)
	next_hov := -1
	if layer.rect_contains(rects.card, mx, my) {
		for i in 0 ..< 2 {
			if layer.rect_contains(rects.tr_dir_btns[i], mx, my) {
				next_hov = i
				break
			}
			if layer.rect_contains(rects.tr_mode_btns[i], mx, my) {
				next_hov = 2 + i
				break
			}
		}
		if next_hov < 0 {
			iv_count := popup.transpose_diatonic ? 7 : len(theory.Transpose_Interval)
			for i in 0 ..< iv_count {
				if layer.rect_contains(rects.tr_interval_btns[i], mx, my) {
					next_hov = 10 + i
					break
				}
			}
		}
		if next_hov < 0 {
			for i in 0 ..< 3 {
				if layer.rect_contains(rects.tr_oct_btns[i], mx, my) {
					next_hov = 30 + i
					break
				}
			}
		}
		if next_hov < 0 && layer.rect_contains(rects.btn_apply, mx, my) {
			next_hov = 40
		}
		else if next_hov < 0 && layer.rect_contains(rects.btn_cancel, mx, my) {
			next_hov = 41
		}
	}
	if next_hov != popup.hovered_style {
		popup.hovered_style = next_hov
		return {handled = true, action = .Redraw}
	}
	return {}
}
