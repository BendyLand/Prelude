package visuals

import "core:fmt"
import "core:strings"
import "layer"
import "score"
import win "window"

popup_open_rehearsal_picker :: proc(
	popup: ^Layout_Popup,
	title: string,
	cur_mnum_mode: score.Measure_Number_Mode,
	cur_rehearsal: score.Rehearsal_Mark_Kind,
	custom_text: string,
	target_measure: int,
	preview_letter: string,
	anchor_pos: [2]f32,
	anchor_in_screen: bool,
	has_sel_actions: bool,
) {
	popup^ = Layout_Popup {
		active                  = true,
		mode                    = .Rehearsal_Picker,
		anchor_pos              = anchor_pos,
		anchor_in_screen        = anchor_in_screen,
		has_sel_actions         = has_sel_actions,
		cur_mnum_mode           = cur_mnum_mode,
		cur_rehearsal           = cur_rehearsal,
		rehearsal_measure       = max(0, target_measure),
		rehearsal_input_focused = cur_rehearsal == .Custom && len(custom_text) > 0,
		hovered_style           = -1,
	}
	tlen := min(len(title), len(popup.title_buf))
	copy(popup.title_buf[:tlen], title[:tlen])
	popup.title_len = tlen

	plen := min(len(preview_letter), len(popup.rehearsal_preview_let))
	if plen > 0 {
		copy(popup.rehearsal_preview_let[:plen], preview_letter[:plen])
	}
	else {
		popup.rehearsal_preview_let[0] = 'A'
		plen = 1
	}
	popup.rehearsal_preview_len = u8(plen)

	layer.text_buf_set(&popup.input, custom_text)
	popup.sel_anchor = 0
	popup.caret = popup.input.len
}

@(private)
popup_rehearsal_text_input :: proc(popup: ^Layout_Popup, src: []u8) -> Popup_Event_Result {
	if win.ctrl_held() {
		return {handled = true}
	}
	if !popup.rehearsal_input_focused {
		// Ignore single shortcut activation letter 'h'/'H' arriving on the same frame the popup opened
		if len(src) == 1 && (src[0] == 'h' || src[0] == 'H') && popup.input.len == 0 {
			return {handled = true}
		}
		popup.rehearsal_input_focused = true
	}
	changed := popup_insert_ascii_bytes(popup, src)
	return {handled = true, action = changed ? .Redraw : .None}
}

@(private)
popup_rehearsal_key_down :: proc(
	popup: ^Layout_Popup,
	e: win.Event_Key_Down,
) -> Popup_Event_Result {
	if popup.rehearsal_input_focused {
		tbuf := &popup.input
		caret_ptr := &popup.caret
		anchor_ptr := &popup.sel_anchor
		if e.ctrl {
			#partial switch e.key {
			case .A:
				anchor_ptr^ = 0
				caret_ptr^ = tbuf.len
				return {handled = true, action = .Redraw}
			case .C, .Insert:
				popup_copy_to_clipboard(popup)
				return {handled = true}
			case .X:
				return {handled = true, action = popup_cut_to_clipboard(popup) ? .Redraw : .None}
			case .V:
				return {handled = true, action = popup_paste_from_clipboard(popup) ? .Redraw : .None}
			}
		}
		#partial switch e.key {
		case .Escape:
			popup_close(popup)
			return {handled = true, action = .Cancel}
		case .Tab:
			popup.rehearsal_input_focused = false
			popup.selecting_text = false
			return {handled = true, action = .Redraw}
		case .Enter:
			saved_buf := popup.input
			trimmed := strings.trim_space(layer.text_buf_str(&saved_buf))
			if len(trimmed) == 0 {
				return {handled = true}
			}
			popup_close(popup)
			return {
				handled = true,
				action = .Select_Rehearsal_Mark,
				selected_rehearsal = .Custom,
				text_buf = saved_buf,
			}
		case .Backspace:
			if lo, hi, has_sel := sel_range_bounds(anchor_ptr^, caret_ptr^, tbuf.len); has_sel {
				layer.text_buf_delete_range(tbuf, lo, hi)
				caret_ptr^ = lo
				anchor_ptr^ = lo
				return {handled = true, action = .Redraw}
			}
			if layer.text_buf_backspace(tbuf, caret_ptr, e.ctrl) {
				anchor_ptr^ = caret_ptr^
				return {handled = true, action = .Redraw}
			}
			return {handled = true}
		case .Delete:
			if lo, hi, has_sel := sel_range_bounds(anchor_ptr^, caret_ptr^, tbuf.len); has_sel {
				layer.text_buf_delete_range(tbuf, lo, hi)
				caret_ptr^ = lo
				anchor_ptr^ = lo
				return {handled = true, action = .Redraw}
			}
			if layer.text_buf_delete(tbuf, caret_ptr) {
				anchor_ptr^ = caret_ptr^
				return {handled = true, action = .Redraw}
			}
			return {handled = true}
		case .Left:
			if e.shift {
				if caret_ptr^ > 0 {
					caret_ptr^ -= 1
					return {handled = true, action = .Redraw}
				}
				return {handled = true}
			}
			if lo, _, has_sel := sel_range_bounds(anchor_ptr^, caret_ptr^, tbuf.len); has_sel {
				caret_ptr^ = lo
				anchor_ptr^ = lo
				return {handled = true, action = .Redraw}
			}
			if caret_ptr^ > 0 {
				caret_ptr^ -= 1
				anchor_ptr^ = caret_ptr^
				return {handled = true, action = .Redraw}
			}
			return {handled = true}
		case .Right:
			if e.shift {
				if caret_ptr^ < tbuf.len {
					caret_ptr^ += 1
					return {handled = true, action = .Redraw}
				}
				return {handled = true}
			}
			if _, hi, has_sel := sel_range_bounds(anchor_ptr^, caret_ptr^, tbuf.len); has_sel {
				caret_ptr^ = hi
				anchor_ptr^ = hi
				return {handled = true, action = .Redraw}
			}
			if caret_ptr^ < tbuf.len {
				caret_ptr^ += 1
				anchor_ptr^ = caret_ptr^
				return {handled = true, action = .Redraw}
			}
			return {handled = true}
		case .Home:
			caret_ptr^ = 0
			if !e.shift {
				anchor_ptr^ = 0
			}
			return {handled = true, action = .Redraw}
		case .End:
			caret_ptr^ = tbuf.len
			if !e.shift {
				anchor_ptr^ = caret_ptr^
			}
			return {handled = true, action = .Redraw}
		}
		return {handled = true}
	}

	#partial switch e.key {
	case .Escape, .H:
		popup_close(popup)
		return {handled = true, action = .Cancel}
	case .Tab:
		popup.rehearsal_input_focused = true
		popup.sel_anchor = 0
		popup.caret = popup.input.len
		return {handled = true, action = .Redraw}
	case .Num_1:
		popup_close(popup)
		return {
			handled = true,
			action = .Select_Rehearsal_Mark,
			selected_rehearsal = .Measure_Number,
		}
	case .Num_2:
		popup_close(popup)
		return {
			handled = true,
			action = .Select_Rehearsal_Mark,
			selected_rehearsal = .Letter,
		}
	case .Backspace, .Delete:
		popup_close(popup)
		return {handled = true, action = .Clear_Rehearsal_Marks}
	case .Enter:
		chosen := popup.cur_rehearsal != .None ? popup.cur_rehearsal : .Measure_Number
		if popup.hovered_style == 3 {
			chosen = .Measure_Number
		}
		else if popup.hovered_style == 4 {
			chosen = .Letter
		}
		saved_buf := popup.input
		popup_close(popup)
		return {
			handled = true,
			action = .Select_Rehearsal_Mark,
			selected_rehearsal = chosen,
			text_buf = saved_buf,
		}
	}
	return {handled = true}
}

@(private)
popup_rehearsal_mouse_down :: proc(
	popup: ^Layout_Popup,
	e: win.Event_Mouse_Down,
	text_atlas: ^layer.Glyph_Atlas,
	rects: ^Popup_Rects,
	mx, my: f32,
) -> Popup_Event_Result {
	for i in 0 ..< 3 {
		if layer.rect_contains(rects.reh_mnum_btns[i], mx, my) {
			next_mode := score.Measure_Number_Mode(i)
			popup.cur_mnum_mode = next_mode
			popup.rehearsal_input_focused = false
			return {
				handled = true,
				action = .Set_Measure_Number_Mode,
				selected_mnum_mode = next_mode,
			}
		}
	}

	kinds := [2]score.Rehearsal_Mark_Kind{.Measure_Number, .Letter}
	for k, i in kinds {
		if layer.rect_contains(rects.reh_kind_btns[i], mx, my) {
			popup_close(popup)
			return {
				handled = true,
				action = .Select_Rehearsal_Mark,
				selected_rehearsal = k,
			}
		}
	}

	if layer.rect_contains(rects.input, mx, my) {
		popup.rehearsal_input_focused = true
		if e.clicks >= 2 {
			popup.sel_anchor = 0
			popup.caret = popup.input.len
			popup.selecting_text = false
			return {handled = true, action = .Redraw}
		}
		next_caret := layer.caret_from_click(
			text_atlas,
			layer.text_buf_str(&popup.input),
			rects.input.x + POPUP_PAD_X,
			mx,
			POPUP_INPUT_EM,
		)
		if !win.shift_held() {
			popup.sel_anchor = next_caret
		}
		popup.caret = next_caret
		popup.selecting_text = true
		return {handled = true, action = .Redraw}
	}

	popup.rehearsal_input_focused = false

	if layer.rect_contains(rects.reh_custom_apply_btn, mx, my) {
		saved_buf := popup.input
		trimmed := strings.trim_space(layer.text_buf_str(&saved_buf))
		if len(trimmed) == 0 {
			layer.text_buf_set(&saved_buf, "A")
		}
		popup_close(popup)
		return {
			handled = true,
			action = .Select_Rehearsal_Mark,
			selected_rehearsal = .Custom,
			text_buf = saved_buf,
		}
	}

	if popup.has_sel_actions {
		if layer.rect_contains(rects.btn_apply, mx, my) {
			chosen := popup.cur_rehearsal != .None ? popup.cur_rehearsal : .Measure_Number
			saved_buf := popup.input
			popup_close(popup)
			return {
				handled = true,
				action = .Arm_Rehearsal_Tool,
				selected_rehearsal = chosen,
				text_buf = saved_buf,
			}
		}
		if layer.rect_contains(rects.btn_reset, mx, my) {
			popup_close(popup)
			return {handled = true, action = .Clear_Rehearsal_Marks}
		}
	}
	else if layer.rect_contains(rects.btn_reset, mx, my) {
		popup_close(popup)
		return {handled = true, action = .Clear_Rehearsal_Marks}
	}

	return {handled = true, action = .Redraw}
}

@(private)
popup_rehearsal_mouse_move :: proc(
	popup: ^Layout_Popup,
	e: win.Event_Mouse_Move,
	text_atlas: ^layer.Glyph_Atlas,
	rects: ^Popup_Rects,
) -> Popup_Event_Result {
	if popup.selecting_text && popup.rehearsal_input_focused {
		next_caret := layer.caret_from_click(
			text_atlas,
			layer.text_buf_str(&popup.input),
			rects.input.x + POPUP_PAD_X,
			f32(e.x),
			POPUP_INPUT_EM,
		)
		if next_caret != popup.caret {
			popup.caret = next_caret
			return {handled = true, action = .Redraw}
		}
		return {handled = true}
	}

	mx := f32(e.x)
	my := f32(e.y)
	next_hov := -1
	if layer.rect_contains(rects.card, mx, my) {
		for i in 0 ..< 3 {
			if layer.rect_contains(rects.reh_mnum_btns[i], mx, my) {
				next_hov = i
				break
			}
		}
		if next_hov < 0 {
			for i in 0 ..< 2 {
				if layer.rect_contains(rects.reh_kind_btns[i], mx, my) {
					next_hov = 3 + i
					break
				}
			}
		}
		if next_hov < 0 && layer.rect_contains(rects.reh_custom_apply_btn, mx, my) {
			next_hov = 5
		}
	}
	if next_hov != popup.hovered_style {
		popup.hovered_style = next_hov
		return {handled = true, action = .Redraw}
	}
	return {}
}

@(private)
draw_rehearsal_picker :: proc(
	l: ^layer.Layer,
	fonts: ^layer.Fonts,
	popup: ^Layout_Popup,
	rects: ^Popup_Rects,
) {
	text_atlas := &fonts.text
	bold_atlas := layer.resolve_text_atlas(fonts, .Sans, true, false)
	c := rects.card

	layer.draw_text(
		l,
		text_atlas,
		"System & Page-Break Measure Numbers:",
		c.x + 10.0,
		c.y + 39.0,
		10.4,
		{0.68, 0.74, 0.82, 1.0},
	)
	for i in 0 ..< 3 {
		mode := score.Measure_Number_Mode(i)
		r := rects.reh_mnum_btns[i]
		selected := popup.cur_mnum_mode == mode
		hovered := popup.hovered_style == i
		bg :=
			selected ? [4]f32{0.22, 0.46, 0.82, 1.0} : (hovered ? [4]f32{0.26, 0.30, 0.36, 1.0} : [4]f32{0.19, 0.21, 0.25, 1.0})
		border :=
			hovered ? [4]f32{0.96, 0.74, 0.24, 1.0} : (selected ? [4]f32{0.44, 0.70, 1.0, 1.0} : [4]f32{0.29, 0.32, 0.37, 1.0})
		fg :=
			(selected || hovered) ? [4]f32{0.99, 0.99, 1.0, 1.0} : [4]f32{0.86, 0.89, 0.94, 1.0}
		layer.draw_rect(l, r, bg)
		layer.draw_rect_outline(l, r, hovered ? 1.4 : 1.0, border)
		layer.draw_text_centered(l, text_atlas, score.measure_number_mode_label(mode), r, 10.4, fg)
	}

	layer.draw_text(
		l,
		text_atlas,
		"Boxed Bold Measure # & Rehearsal Letters:",
		c.x + 10.0,
		c.y + 89.0,
		10.4,
		{0.68, 0.74, 0.82, 1.0},
	)

	num_buf: [16]u8
	bar_num_str := fmt.bprintf(num_buf[:], "%d", max(1, popup.rehearsal_measure + 1))
	plen := min(int(popup.rehearsal_preview_len), len(popup.rehearsal_preview_let))
	let_str := plen > 0 ? string(popup.rehearsal_preview_let[:plen]) : "A"

	kinds := [2]score.Rehearsal_Mark_Kind{.Measure_Number, .Letter}
	titles := [2]string{"Boxed Measure #", "Rehearsal Letter"}
	subs := [2]string{"Tracks bar #", "Auto A, B, C..."}
	badges := [2]string{bar_num_str, let_str}

	for i in 0 ..< 2 {
		kr := rects.reh_kind_btns[i]
		selected := popup.cur_rehearsal == kinds[i]
		hovered := popup.hovered_style == 3 + i
		bg :=
			selected ? [4]f32{0.22, 0.46, 0.82, 1.0} : (hovered ? [4]f32{0.26, 0.30, 0.36, 1.0} : [4]f32{0.19, 0.21, 0.25, 1.0})
		border :=
			hovered ? [4]f32{0.96, 0.74, 0.24, 1.0} : (selected ? [4]f32{0.44, 0.70, 1.0, 1.0} : [4]f32{0.29, 0.32, 0.37, 1.0})
		fg :=
			(selected || hovered) ? [4]f32{0.99, 0.99, 1.0, 1.0} : [4]f32{0.90, 0.93, 0.98, 1.0}
		sub_fg :=
			(selected || hovered) ? [4]f32{0.86, 0.92, 1.0, 0.95} : [4]f32{0.62, 0.68, 0.76, 1.0}

		layer.draw_rect(l, kr, bg)
		layer.draw_rect_outline(l, kr, hovered ? 1.4 : 1.0, border)

		sq := layer.Rect{kr.x + 7.0, kr.y + 9.0, 28.0, 28.0}
		layer.draw_rect_outline(l, sq, 1.6, fg)
		sq_em: f32 = len(badges[i]) > 2 ? 10.0 : 12.2
		layer.draw_text_centered(l, bold_atlas, badges[i], sq, sq_em, fg)

		layer.draw_text_clipped(
			l,
			text_atlas,
			titles[i],
			kr.x + 41.0,
			kr.y + 20.0,
			kr.w - 45.0,
			10.6,
			fg,
		)
		layer.draw_text_clipped(
			l,
			text_atlas,
			subs[i],
			kr.x + 41.0,
			kr.y + 34.5,
			kr.w - 45.0,
			9.5,
			sub_fg,
		)
	}

	raw_in := layer.text_buf_str(&popup.input)
	draw_popup_input_box(
		l,
		text_atlas,
		rects.input,
		raw_in,
		popup.caret,
		popup.sel_anchor,
		popup.rehearsal_input_focused,
	)
	if len(raw_in) == 0 && !popup.rehearsal_input_focused {
		layer.draw_text_clipped(
			l,
			text_atlas,
			"Custom label (e.g. A1, Intro)...",
			rects.input.x + POPUP_PAD_X,
			layer.text_baseline_in_rect(text_atlas, rects.input, 10.5),
			rects.input.w - POPUP_PAD_X * 2.0,
			10.5,
			{0.48, 0.52, 0.60, 1.0},
		)
	}
	draw_popup_btn(
		l,
		text_atlas,
		"Set Box",
		rects.reh_custom_apply_btn,
		popup.cur_rehearsal == .Custom || popup.hovered_style == 5,
	)

	layer.draw_rect(l, c.x + 10.0, c.y + 183.0, c.w - 20.0, 1.0, {0.25, 0.28, 0.33, 0.9})

	if popup.has_sel_actions {
		draw_popup_btn(l, text_atlas, "Stamp on Bars", rects.btn_apply, false)
		draw_popup_btn(l, text_atlas, "Clear Mark", rects.btn_reset, false)
	}
	else {
		draw_popup_btn(l, text_atlas, "Exit Rehearsal Tool", rects.btn_reset, false)
	}
}
