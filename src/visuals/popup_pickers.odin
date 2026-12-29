package visuals

import "layer"
import "theory"
import win "window"

popup_open_style_picker :: proc(
	popup: ^Layout_Popup,
	title: string,
	cur_style: theory.Barline_Style,
	anchor_pos: [2]f32,
	anchor_in_screen: bool,
) {
	popup^ = Layout_Popup {
		active           = true,
		mode             = .Barline_Picker,
		anchor_pos       = anchor_pos,
		anchor_in_screen = anchor_in_screen,
		has_styles       = true,
		style_only       = true,
		cur_style        = cur_style,
		hovered_style    = -1,
	}
	tlen := min(len(title), len(popup.title_buf))
	copy(popup.title_buf[:tlen], title[:tlen])
	popup.title_len = tlen
}

popup_open_dynamic_picker :: proc(
	popup: ^Layout_Popup,
	title: string,
	cur_dynamic: theory.Dynamic_Kind,
	anchor_pos: [2]f32,
	anchor_in_screen: bool,
	has_sel_actions: bool,
) {
	popup^ = Layout_Popup {
		active           = true,
		mode             = .Dynamic_Picker,
		anchor_pos       = anchor_pos,
		anchor_in_screen = anchor_in_screen,
		style_only       = true,
		has_sel_actions  = has_sel_actions,
		cur_dynamic      = cur_dynamic,
		hovered_style    = -1,
	}
	tlen := min(len(title), len(popup.title_buf))
	copy(popup.title_buf[:tlen], title[:tlen])
	popup.title_len = tlen
}

popup_open_articulation_picker :: proc(
	popup: ^Layout_Popup,
	title: string,
	cur_articulation: theory.Articulation_Kind,
	anchor_pos: [2]f32,
	anchor_in_screen: bool,
	has_sel_actions: bool,
) {
	popup^ = Layout_Popup {
		active           = true,
		mode             = .Articulation_Picker,
		anchor_pos       = anchor_pos,
		anchor_in_screen = anchor_in_screen,
		style_only       = true,
		has_sel_actions  = has_sel_actions,
		cur_articulation = cur_articulation,
		hovered_style    = -1,
	}
	tlen := min(len(title), len(popup.title_buf))
	copy(popup.title_buf[:tlen], title[:tlen])
	popup.title_len = tlen
}

popup_open_phrase_picker :: proc(
	popup: ^Layout_Popup,
	title: string,
	cur_phrase: theory.Phrase_Kind,
	anchor_pos: [2]f32,
	anchor_in_screen: bool,
	has_sel_actions: bool,
) {
	popup^ = Layout_Popup {
		active           = true,
		mode             = .Phrase_Picker,
		anchor_pos       = anchor_pos,
		anchor_in_screen = anchor_in_screen,
		style_only       = true,
		has_sel_actions  = has_sel_actions,
		cur_phrase       = cur_phrase,
		hovered_style    = -1,
	}
	tlen := min(len(title), len(popup.title_buf))
	copy(popup.title_buf[:tlen], title[:tlen])
	popup.title_len = tlen
}

popup_open_export_picker :: proc(
	popup: ^Layout_Popup,
	title: string,
	anchor_pos: [2]f32,
	anchor_in_screen: bool,
) {
	popup^ = Layout_Popup {
		active           = true,
		mode             = .Export_Picker,
		anchor_pos       = anchor_pos,
		anchor_in_screen = anchor_in_screen,
		style_only       = true,
		hovered_style    = 0,
	}
	tlen := min(len(title), len(popup.title_buf))
	copy(popup.title_buf[:tlen], title[:tlen])
	popup.title_len = tlen
}

@(private)
popup_picker_key_down :: proc(
	popup: ^Layout_Popup,
	e: win.Event_Key_Down,
) -> Popup_Event_Result {
	if popup.mode == .Export_Picker {
		exp_cnt :: len(Export_Format)
		cur_idx :=
			(popup.hovered_style >= 0 && popup.hovered_style < exp_cnt) ? popup.hovered_style : 0
		#partial switch e.key {
		case .Escape:
			popup_close(popup)
			return {handled = true, action = .Cancel}
		case .Enter:
			chosen := Export_Format(cur_idx)
			popup_close(popup)
			return {handled = true, action = .Select_Export_Format, selected_export = chosen}
		case .Num_1 ..= .Num_4:
			chosen := Export_Format(int(e.key) - int(win.Key.Num_1))
			popup_close(popup)
			return {handled = true, action = .Select_Export_Format, selected_export = chosen}
		case .T:
			popup_close(popup)
			return {handled = true, action = .Select_Export_Format, selected_export = .TOML}
		case .X:
			popup_close(popup)
			return {handled = true, action = .Select_Export_Format, selected_export = .MusicXML}
		case .M:
			popup_close(popup)
			return {handled = true, action = .Select_Export_Format, selected_export = .MIDI}
		case .P:
			popup_close(popup)
			return {handled = true, action = .Select_Export_Format, selected_export = .PDF}
		case .Up, .Left:
			popup.hovered_style = (cur_idx - 1) %% exp_cnt
			return {handled = true, action = .Redraw}
		case .Down, .Right:
			popup.hovered_style = (cur_idx + 1) %% exp_cnt
			return {handled = true, action = .Redraw}
		}
		return {handled = true}
	}
	if popup.mode == .Phrase_Picker {
		phr_cnt :: len(PHRASE_PICKER_KINDS)
		cur_idx := 0
		for k, idx in PHRASE_PICKER_KINDS {
			if k == popup.cur_phrase {
				cur_idx = idx
				break
			}
		}
		if popup.hovered_style >= 0 && popup.hovered_style < phr_cnt {
			cur_idx = popup.hovered_style
		}
		#partial switch e.key {
		case .Escape, .S:
			popup_close(popup)
			return {handled = true, action = .Cancel}
		case .Enter:
			chosen := PHRASE_PICKER_KINDS[cur_idx]
			popup_close(popup)
			return {handled = true, action = .Select_Phrase, selected_phrase = chosen}
		case .Backspace, .Delete:
			popup_close(popup)
			return {handled = true, action = .Clear_Phrases}
		case .Left, .Up:
			popup.hovered_style = (cur_idx - 1) %% phr_cnt
			return {handled = true, action = .Redraw}
		case .Right, .Down:
			popup.hovered_style = (cur_idx + 1) %% phr_cnt
			return {handled = true, action = .Redraw}
		}
		return {handled = true}
	}
	if popup.mode == .Articulation_Picker {
		art_cnt :: len(ARTICULATION_PICKER_KINDS)
		cur_idx := 3 // default Accent
		for k, idx in ARTICULATION_PICKER_KINDS {
			if k == popup.cur_articulation {
				cur_idx = idx
				break
			}
		}
		if popup.hovered_style >= 0 && popup.hovered_style < art_cnt {
			cur_idx = popup.hovered_style
		}
		#partial switch e.key {
		case .Escape, .A:
			popup_close(popup)
			return {handled = true, action = .Cancel}
		case .Enter:
			chosen := ARTICULATION_PICKER_KINDS[cur_idx]
			popup_close(popup)
			return {handled = true, action = .Select_Articulation, selected_articulation = chosen}
		case .Backspace, .Delete:
			popup_close(popup)
			return {handled = true, action = .Clear_Articulation}
		case .Left:
			popup.hovered_style = (cur_idx - 1) %% art_cnt
			return {handled = true, action = .Redraw}
		case .Right:
			popup.hovered_style = (cur_idx + 1) %% art_cnt
			return {handled = true, action = .Redraw}
		case .Up, .Down:
			popup.hovered_style = (cur_idx + 5) %% art_cnt
			return {handled = true, action = .Redraw}
		}
		return {handled = true}
	}
	if popup.mode == .Dynamic_Picker {
		dyn_cnt :: len(DYNAMIC_PICKER_KINDS)
		cur_idx := 4 // default MF
		for k, idx in DYNAMIC_PICKER_KINDS {
			if k == popup.cur_dynamic {
				cur_idx = idx
				break
			}
		}
		if popup.hovered_style >= 0 && popup.hovered_style < dyn_cnt {
			cur_idx = popup.hovered_style
		}
		#partial switch e.key {
		case .Escape, .D:
			popup_close(popup)
			return {handled = true, action = .Cancel}
		case .Enter:
			chosen := DYNAMIC_PICKER_KINDS[cur_idx]
			popup_close(popup)
			return {handled = true, action = .Select_Dynamic, selected_dynamic = chosen}
		case .Backspace, .Delete:
			if popup.has_sel_actions {
				popup_close(popup)
				return {handled = true, action = .Clear_Dynamics}
			}
		case .Left:
			popup.hovered_style = (cur_idx - 1) %% dyn_cnt
			return {handled = true, action = .Redraw}
		case .Right:
			popup.hovered_style = (cur_idx + 1) %% dyn_cnt
			return {handled = true, action = .Redraw}
		case .Up:
			popup.hovered_style = (cur_idx - 5) %% dyn_cnt
			return {handled = true, action = .Redraw}
		case .Down:
			popup.hovered_style = (cur_idx + 5) %% dyn_cnt
			return {handled = true, action = .Redraw}
		}
		return {handled = true}
	}
	if popup.style_only {
		#partial switch e.key {
		case .Escape, .B:
			popup_close(popup)
			return {handled = true, action = .Cancel}
		case .Enter:
			chosen :=
				popup.hovered_style >= 0 && popup.hovered_style < len(theory.Barline_Style) ? theory.Barline_Style(popup.hovered_style) : popup.cur_style
			popup_close(popup)
			return {handled = true, action = .Select_Style, selected_style = chosen}
		case .Left:
			cur_idx := popup.hovered_style >= 0 ? popup.hovered_style : int(popup.cur_style)
			popup.hovered_style = (cur_idx - 1) %% len(theory.Barline_Style)
			return {handled = true, action = .Redraw}
		case .Right:
			cur_idx := popup.hovered_style >= 0 ? popup.hovered_style : int(popup.cur_style)
			popup.hovered_style = (cur_idx + 1) %% len(theory.Barline_Style)
			return {handled = true, action = .Redraw}
		case .Up, .Down:
			cur_idx := popup.hovered_style >= 0 ? popup.hovered_style : int(popup.cur_style)
			popup.hovered_style = (cur_idx + 5) %% len(theory.Barline_Style)
			return {handled = true, action = .Redraw}
		}
		return {handled = true}
	}
	return {handled = true}
}

@(private)
popup_picker_mouse_down :: proc(
	popup: ^Layout_Popup,
	rects: ^Popup_Rects,
	mx, my: f32,
) -> Popup_Event_Result {
	if popup.mode == .Export_Picker {
		for i in 0 ..< len(Export_Format) {
			if layer.rect_contains(rects.export_btns[i], mx, my) {
				chosen := Export_Format(i)
				popup_close(popup)
				return {handled = true, action = .Select_Export_Format, selected_export = chosen}
			}
		}
		return {handled = true}
	}
	if popup.mode == .Phrase_Picker {
		for i in 0 ..< len(PHRASE_PICKER_KINDS) {
			if layer.rect_contains(rects.phrase_btns[i], mx, my) {
				chosen := PHRASE_PICKER_KINDS[i]
				popup_close(popup)
				return {handled = true, action = .Select_Phrase, selected_phrase = chosen}
			}
		}
		if popup.has_sel_actions {
			if layer.rect_contains(rects.btn_apply, mx, my) {
				chosen := popup.cur_phrase != .None ? popup.cur_phrase : .Slur
				popup_close(popup)
				return {handled = true, action = .Arm_Phrase_Tool, selected_phrase = chosen}
			}
			if layer.rect_contains(rects.btn_reset, mx, my) {
				popup_close(popup)
				return {handled = true, action = .Clear_Phrases}
			}
		}
		else if layer.rect_contains(rects.btn_reset, mx, my) {
			popup_close(popup)
			return {handled = true, action = .Clear_Phrases}
		}
		return {handled = true}
	}
	if popup.mode == .Articulation_Picker {
		for i in 0 ..< len(ARTICULATION_PICKER_KINDS) {
			if layer.rect_contains(rects.artic_btns[i], mx, my) {
				chosen := ARTICULATION_PICKER_KINDS[i]
				popup_close(popup)
				return {
					handled = true,
					action = .Select_Articulation,
					selected_articulation = chosen,
				}
			}
		}
		if popup.has_sel_actions {
			if layer.rect_contains(rects.btn_apply, mx, my) {
				chosen := popup.cur_articulation != .None ? popup.cur_articulation : .Accent
				popup_close(popup)
				return {
					handled = true,
					action = .Arm_Articulation_Tool,
					selected_articulation = chosen,
				}
			}
			if layer.rect_contains(rects.btn_reset, mx, my) {
				popup_close(popup)
				return {handled = true, action = .Clear_Articulation}
			}
		}
		else if layer.rect_contains(rects.btn_reset, mx, my) {
			popup_close(popup)
			return {handled = true, action = .Clear_Articulation}
		}
		return {handled = true}
	}
	if popup.mode == .Dynamic_Picker {
		for i in 0 ..< len(DYNAMIC_PICKER_KINDS) {
			if layer.rect_contains(rects.dyn_btns[i], mx, my) {
				chosen := DYNAMIC_PICKER_KINDS[i]
				popup_close(popup)
				return {handled = true, action = .Select_Dynamic, selected_dynamic = chosen}
			}
		}
		if popup.has_sel_actions {
			if layer.rect_contains(rects.btn_apply, mx, my) {
				chosen := popup.cur_dynamic != .None ? popup.cur_dynamic : .MF
				popup_close(popup)
				return {handled = true, action = .Arm_Dynamic_Tool, selected_dynamic = chosen}
			}
			if layer.rect_contains(rects.btn_reset, mx, my) {
				popup_close(popup)
				return {handled = true, action = .Clear_Dynamics}
			}
		}
		return {handled = true}
	}
	if popup.has_styles {
		for i in 0 ..< len(theory.Barline_Style) {
			if layer.rect_contains(rects.style_btns[i], mx, my) {
				next_style := theory.Barline_Style(i)
				popup_close(popup)
				return {handled = true, action = .Select_Style, selected_style = next_style}
			}
		}
	}
	return {handled = true}
}

@(private)
popup_picker_mouse_move :: proc(
	popup: ^Layout_Popup,
	e: win.Event_Mouse_Move,
	rects: ^Popup_Rects,
) -> Popup_Event_Result {
	if popup.mode == .Export_Picker {
		mx := f32(e.x)
		my := f32(e.y)
		next_hover := -1
		if layer.rect_contains(rects.card, mx, my) {
			for i in 0 ..< len(Export_Format) {
				if layer.rect_contains(rects.export_btns[i], mx, my) {
					next_hover = i
					break
				}
			}
		}
		if next_hover != popup.hovered_style {
			popup.hovered_style = next_hover
			return {handled = true, action = .Redraw}
		}
		return {}
	}
	if popup.mode == .Phrase_Picker {
		mx := f32(e.x)
		my := f32(e.y)
		next_hover := -1
		if layer.rect_contains(rects.card, mx, my) {
			for i in 0 ..< len(PHRASE_PICKER_KINDS) {
				if layer.rect_contains(rects.phrase_btns[i], mx, my) {
					next_hover = i
					break
				}
			}
		}
		if next_hover != popup.hovered_style {
			popup.hovered_style = next_hover
			return {handled = true, action = .Redraw}
		}
		return {}
	}
	if popup.mode == .Articulation_Picker {
		mx := f32(e.x)
		my := f32(e.y)
		next_hover := -1
		if layer.rect_contains(rects.card, mx, my) {
			for i in 0 ..< len(ARTICULATION_PICKER_KINDS) {
				if layer.rect_contains(rects.artic_btns[i], mx, my) {
					next_hover = i
					break
				}
			}
		}
		if next_hover != popup.hovered_style {
			popup.hovered_style = next_hover
			return {handled = true, action = .Redraw}
		}
		return {}
	}
	if popup.mode == .Dynamic_Picker {
		mx := f32(e.x)
		my := f32(e.y)
		next_hover := -1
		if layer.rect_contains(rects.card, mx, my) {
			for i in 0 ..< len(DYNAMIC_PICKER_KINDS) {
				if layer.rect_contains(rects.dyn_btns[i], mx, my) {
					next_hover = i
					break
				}
			}
		}
		if next_hover != popup.hovered_style {
			popup.hovered_style = next_hover
			return {handled = true, action = .Redraw}
		}
		return {}
	}
	if popup.has_styles {
		mx := f32(e.x)
		my := f32(e.y)
		next_hover := -1
		if layer.rect_contains(rects.card, mx, my) {
			for i in 0 ..< len(theory.Barline_Style) {
				if layer.rect_contains(rects.style_btns[i], mx, my) {
					next_hover = i
					break
				}
			}
		}
		if next_hover != popup.hovered_style {
			popup.hovered_style = next_hover
			return {handled = true, action = .Redraw}
		}
	}
	return {}
}
