package visuals

import "core:fmt"
import "layer"
import "score"
import "theory"
import win "window"

popup_open_signatures_for_score :: proc(
	drag: ^Drag_State,
	s: ^score.Score,
	sel: score.Selection,
	anchor_pos: [2]f32,
	anchor_in_screen: bool,
) -> bool {
	total_bars := score.measure_count(s)
	if total_bars <= 0 {
		return false
	}
	target_m := sel.active ? clamp(sel.start_measure, 0, total_bars - 1) : 0
	cur_meta := score.measure_meta_at(s, target_m)
	cur_ts := score.sanitize_time_signature(cur_meta.time_sig)
	cur_key := clamp(cur_meta.key_sig, -7, 7)

	prev_key: i8 = cur_key
	if target_m > 0 {
		for &part in s.parts {
			for &st in part.staves {
				if target_m - 1 < len(st.measures) {
					_, prev_key = score.staff_measure_end_signatures(&st.measures[target_m - 1])
					break
				}
			}
			break
		}
	}

	preview_clef := theory.Clef.Treble
	part_tr := theory.Transposition{}
	flat_s := sel.active ? max(0, sel.start_staff) : 0
	if p_idx, st_idx, ok := score.staff_at_flat_index(s, flat_s); ok {
		part_tr = s.parts[p_idx].transpose
		if s.parts[p_idx].staves[st_idx].clef != .Percussion {
			preview_clef = s.parts[p_idx].staves[st_idx].clef
		}
	}

	title_buf: [64]u8
	title_str: string
	if sel.active && sel.end_measure > sel.start_measure {
		title_str = fmt.bprintf(
			title_buf[:],
			"Time & Key Signature (Bars %d-%d)",
			sel.start_measure + 1,
			sel.end_measure + 1,
		)
	}
	else {
		title_str = fmt.bprintf(
			title_buf[:],
			"Time & Key Signature (from Bar %d)",
			target_m + 1,
		)
	}

	popup_open_signature_picker(
		&drag.popup,
		title_str,
		cur_ts,
		cur_key,
		prev_key,
		drag.last_sig_is_minor,
		preview_clef,
		part_tr,
		!s.concert_pitch,
		target_m,
		anchor_pos,
		anchor_in_screen,
	)
	return true
}

popup_open_signature_picker :: proc(
	popup: ^Layout_Popup,
	title: string,
	cur_ts: theory.Rational,
	cur_key: i8,
	prev_key: i8,
	is_minor: bool,
	clef: theory.Clef,
	part_tr: theory.Transposition,
	disp_transposed: bool,
	target_measure: int,
	anchor_pos: [2]f32,
	anchor_in_screen: bool,
) {
	popup^ = Layout_Popup {
		active              = true,
		mode                = .Signature_Picker,
		anchor_pos          = anchor_pos,
		anchor_in_screen    = anchor_in_screen,
		sig_time            = score.sanitize_time_signature(cur_ts),
		sig_key             = clamp(cur_key, -7, 7),
		sig_prev_key        = clamp(prev_key, -7, 7),
		sig_is_minor        = is_minor,
		sig_clef            = clef,
		sig_part_tr         = part_tr,
		sig_disp_transposed = disp_transposed,
		sig_target_measure  = max(0, target_measure),
		hovered_style       = -1,
	}
	tlen := min(len(title), len(popup.title_buf))
	copy(popup.title_buf[:tlen], title[:tlen])
	popup.title_len = tlen
}

@(private = "file")
popup_signature_apply_result :: proc(popup: ^Layout_Popup) -> Popup_Event_Result {
	res := Popup_Event_Result {
		handled      = true,
		action       = .Apply_Signature,
		sig_time     = score.sanitize_time_signature(popup.sig_time),
		sig_key      = clamp(popup.sig_key, -7, 7),
		sig_is_minor = popup.sig_is_minor,
	}
	popup_close(popup)
	return res
}

@(private)
popup_signature_key_down :: proc(
	popup: ^Layout_Popup,
	e: win.Event_Key_Down,
) -> Popup_Event_Result {
	#partial switch e.key {
	case .Escape, .K:
		popup_close(popup)
		return {handled = true, action = .Cancel}
	case .Enter:
		return popup_signature_apply_result(popup)
	case .Backspace, .Delete:
		popup_close(popup)
		return {handled = true, action = .Reset_Signature}
	case .Tab, .M:
		popup.sig_is_minor = !popup.sig_is_minor
		return {handled = true, action = .Redraw}
	case .Left, .Minus:
		next_k := clamp(popup.sig_key - 1, -7, 7)
		if next_k != popup.sig_key {
			popup.sig_key = next_k
			return {handled = true, action = .Redraw}
		}
		return {handled = true}
	case .Right, .Equals:
		next_k := clamp(popup.sig_key + 1, -7, 7)
		if next_k != popup.sig_key {
			popup.sig_key = next_k
			return {handled = true, action = .Redraw}
		}
		return {handled = true}
	case .Up:
		if e.shift {
			popup.sig_time.den = theory.step_beat_unit(popup.sig_time.den, 1)
		}
		else {
			popup.sig_time.num = clamp(popup.sig_time.num + 1, 1, 32)
		}
		return {handled = true, action = .Redraw}
	case .Down:
		if e.shift {
			popup.sig_time.den = theory.step_beat_unit(popup.sig_time.den, -1)
		}
		else {
			popup.sig_time.num = clamp(popup.sig_time.num - 1, 1, 32)
		}
		return {handled = true, action = .Redraw}
	case .Num_1 ..= .Num_7:
		idx := int(e.key) - int(win.Key.Num_1)
		if idx >= 0 && idx < len(theory.TIME_SIG_PRESETS) {
			popup.sig_time = theory.TIME_SIG_PRESETS[idx]
			return {handled = true, action = .Redraw}
		}
	}
	return {handled = true}
}

@(private)
popup_signature_mouse_down :: proc(
	popup: ^Layout_Popup,
	e: win.Event_Mouse_Down,
	rects: ^Popup_Rects,
	mx, my: f32,
) -> Popup_Event_Result {
	for ts, i in theory.TIME_SIG_PRESETS {
		if layer.rect_contains(rects.sig_ts_presets[i], mx, my) {
			popup.sig_time = ts
			if e.clicks >= 2 {
				return popup_signature_apply_result(popup)
			}
			return {handled = true, action = .Redraw}
		}
	}
	if layer.rect_contains(rects.sig_num_dec, mx, my) {
		popup.sig_time.num = clamp(popup.sig_time.num - 1, 1, 32)
		return {handled = true, action = .Redraw}
	}
	if layer.rect_contains(rects.sig_num_inc, mx, my) {
		popup.sig_time.num = clamp(popup.sig_time.num + 1, 1, 32)
		return {handled = true, action = .Redraw}
	}
	if layer.rect_contains(rects.sig_den_dec, mx, my) {
		popup.sig_time.den = theory.step_beat_unit(popup.sig_time.den, -1)
		return {handled = true, action = .Redraw}
	}
	if layer.rect_contains(rects.sig_den_inc, mx, my) {
		popup.sig_time.den = theory.step_beat_unit(popup.sig_time.den, 1)
		return {handled = true, action = .Redraw}
	}
	if layer.rect_contains(rects.sig_key_modes[0], mx, my) {
		popup.sig_is_minor = false
		return {handled = true, action = .Redraw}
	}
	if layer.rect_contains(rects.sig_key_modes[1], mx, my) {
		popup.sig_is_minor = true
		return {handled = true, action = .Redraw}
	}
	if layer.rect_contains(rects.sig_key_flat, mx, my) {
		popup.sig_key = clamp(popup.sig_key - 1, -7, 7)
		return {handled = true, action = .Redraw}
	}
	if layer.rect_contains(rects.sig_key_sharp, mx, my) {
		popup.sig_key = clamp(popup.sig_key + 1, -7, 7)
		return {handled = true, action = .Redraw}
	}
	if layer.rect_contains(rects.btn_apply, mx, my) {
		return popup_signature_apply_result(popup)
	}
	if layer.rect_contains(rects.btn_reset, mx, my) {
		popup_close(popup)
		return {handled = true, action = .Reset_Signature}
	}
	if layer.rect_contains(rects.btn_cancel, mx, my) {
		popup_close(popup)
		return {handled = true, action = .Cancel}
	}
	return {handled = true}
}

@(private)
popup_signature_mouse_move :: proc(
	popup: ^Layout_Popup,
	e: win.Event_Mouse_Move,
	rects: ^Popup_Rects,
) -> Popup_Event_Result {
	mx := f32(e.x)
	my := f32(e.y)
	next_hov := -1
	if layer.rect_contains(rects.card, mx, my) {
		for i in 0 ..< len(theory.TIME_SIG_PRESETS) {
			if layer.rect_contains(rects.sig_ts_presets[i], mx, my) {
				next_hov = i
				break
			}
		}
		if next_hov < 0 {
			switch {
			case layer.rect_contains(rects.sig_num_dec, mx, my):
				next_hov = 10
			case layer.rect_contains(rects.sig_num_inc, mx, my):
				next_hov = 11
			case layer.rect_contains(rects.sig_den_dec, mx, my):
				next_hov = 12
			case layer.rect_contains(rects.sig_den_inc, mx, my):
				next_hov = 13
			case layer.rect_contains(rects.sig_key_modes[0], mx, my):
				next_hov = 20
			case layer.rect_contains(rects.sig_key_modes[1], mx, my):
				next_hov = 21
			case layer.rect_contains(rects.sig_key_flat, mx, my):
				next_hov = 22
			case layer.rect_contains(rects.sig_key_sharp, mx, my):
				next_hov = 23
			case layer.rect_contains(rects.btn_apply, mx, my):
				next_hov = 30
			case layer.rect_contains(rects.btn_reset, mx, my):
				next_hov = 31
			case layer.rect_contains(rects.btn_cancel, mx, my):
				next_hov = 32
			}
		}
	}
	if next_hov != popup.hovered_style {
		popup.hovered_style = next_hov
		return {handled = true, action = .Redraw}
	}
	return {}
}
