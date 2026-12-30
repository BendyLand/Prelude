package visuals

import "layer"
import "theory"
import win "window"

popup_handle_event :: proc(
	popup: ^Layout_Popup,
	event: win.Event,
	text_atlas: ^layer.Glyph_Atlas,
	anchor_screen: [2]f32,
	win_w, win_h: f32,
) -> Popup_Event_Result {
	if !popup.active {
		return {}
	}

	#partial switch e in event {
	case win.Event_Text_Input:
		if popup.mode == .Rehearsal_Picker {
			text := e.text
			return popup_rehearsal_text_input(popup, text[:e.len])
		}
		if popup.mode == .Transpose_Picker || popup.mode == .Signature_Picker {
			return {handled = true}
		}
		if popup.style_only || win.ctrl_held() {
			return {handled = true}
		}
		text := e.text
		changed :=
			popup.mode == .Text_Editor ? popup_insert_ascii_bytes(popup, text[:e.len]) : popup_insert_numeric_bytes(popup, text[:e.len])
		return {handled = true, action = changed ? .Redraw : .None}

	case win.Event_Key_Down:
		if popup.mode == .Parts_Picker {
			return popup_parts_key_down(popup, e)
		}
		if popup.mode == .Rehearsal_Picker {
			return popup_rehearsal_key_down(popup, e)
		}
		if popup.mode == .Transpose_Picker {
			return popup_transpose_key_down(popup, e)
		}
		if popup.mode == .Signature_Picker {
			return popup_signature_key_down(popup, e)
		}
		if popup.style_only {
			return popup_picker_key_down(popup, e)
		}
		return popup_editor_key_down(popup, e)

	case win.Event_Mouse_Down:
		mx := f32(e.x)
		my := f32(e.y)
		rects := compute_popup_rects(anchor_screen, win_w, win_h, popup)
		if popup.mode == .Parts_Picker {
			if res, intercepted := popup_parts_mouse_down(popup, e, &rects, mx, my); intercepted {
				return res
			}
		}
		else if layer.rect_contains(rects.card, mx, my) {
			if e.button != .Left {
				return {handled = true}
			}
			if popup.mode == .Rehearsal_Picker {
				return popup_rehearsal_mouse_down(popup, e, text_atlas, &rects, mx, my)
			}
			if popup.mode == .Transpose_Picker {
				return popup_transpose_mouse_down(popup, e, &rects, mx, my)
			}
			if popup.mode == .Signature_Picker {
				return popup_signature_mouse_down(popup, e, &rects, mx, my)
			}
			if popup.style_only {
				return popup_picker_mouse_down(popup, &rects, mx, my)
			}
			return popup_editor_mouse_down(popup, e, text_atlas, &rects, mx, my)
		}
		popup_close(popup)
		if e.button == .Right {
			return {handled = true, action = .Outside_Right_Click, click_pos = {mx, my}}
		}
		return {handled = true, action = .Cancel}

	case win.Event_Mouse_Move:
		rects := compute_popup_rects(anchor_screen, win_w, win_h, popup)
		if popup.mode == .Parts_Picker {
			return popup_parts_mouse_move(popup, e, &rects)
		}
		if popup.mode == .Rehearsal_Picker {
			return popup_rehearsal_mouse_move(popup, e, text_atlas, &rects)
		}
		if popup.mode == .Transpose_Picker {
			return popup_transpose_mouse_move(popup, e, &rects)
		}
		if popup.mode == .Signature_Picker {
			return popup_signature_mouse_move(popup, e, &rects)
		}
		if popup.style_only {
			return popup_picker_mouse_move(popup, e, &rects)
		}
		return popup_editor_mouse_move(popup, e, text_atlas, &rects)

	case win.Event_Mouse_Up:
		if e.button == .Left && popup.mode == .Parts_Picker && popup.drag_part_pressed {
			return popup_parts_mouse_up(popup, e, anchor_screen, win_w, win_h)
		}
		if e.button == .Left && popup.selecting_text {
			popup.selecting_text = false
			return {handled = true}
		}
		return {}

	case win.Event_Mouse_Wheel:
		if popup.mode == .Parts_Picker {
			return popup_parts_mouse_wheel(popup, e, anchor_screen, win_w, win_h)
		}
		if popup.mode == .Text_Editor {
			if e.dy != 0 {
				step: f32 = win.shift_held() ? 0.5 : 1.0
				delta := e.dy > 0 ? step : -step
				next_sz := theory.clamp_text_size(popup.text_style.size + delta)
				if abs(next_sz - popup.text_style.size) >= 0.01 {
					popup.text_style.size = next_sz
					return {handled = true, action = .Redraw}
				}
			}
			return {handled = true}
		}
	}

	return {}
}