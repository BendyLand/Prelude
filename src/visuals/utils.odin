package visuals

import "core:fmt"
import "core:strconv"
import "core:strings"
import "layer"
import "theory"
import win "window"

format_popup_val :: proc(buf: []u8, val: f32) -> string {
	raw := fmt.bprintf(buf, "%.2f", val)
	end := len(raw)
	for end > 0 && raw[end - 1] == '0' {
		end -= 1
	}
	if end > 0 && raw[end - 1] == '.' {
		end -= 1
	}
	if end == 0 || (end == 1 && raw[0] == '-') {
		return "0"
	}
	return raw[:end]
}

compute_popup_rects :: proc(
	anchor_screen: [2]f32,
	win_w, win_h: f32,
	popup: ^Layout_Popup,
) -> Popup_Rects {
	is_dyn := popup.mode == .Dynamic_Picker
	is_artic := popup.mode == .Articulation_Picker
	is_phrase := popup.mode == .Phrase_Picker
	is_reh := popup.mode == .Rehearsal_Picker
	is_sig := popup.mode == .Signature_Picker
	is_tr := popup.mode == .Transpose_Picker
	is_parts := popup.mode == .Parts_Picker
	is_export := popup.mode == .Export_Picker
	is_text_ed := popup.mode == .Text_Editor
	card_w :=
		is_text_ed ? POPUP_CARD_W_TEXT : (is_sig ? POPUP_CARD_W_SIG : (is_reh ? POPUP_CARD_W_REHEARSAL : (is_tr ? POPUP_CARD_W_TRANSPOSE : (is_parts ? POPUP_CARD_W_PARTS : POPUP_CARD_W))))
	card_h: f32
	if is_text_ed {
		card_h = POPUP_CARD_H_TEXT
	}
	else if is_sig {
		card_h = POPUP_CARD_H_SIG
	}
	else if is_reh {
		card_h = popup.has_sel_actions ? POPUP_CARD_H_REHEARSAL_SEL : POPUP_CARD_H_REHEARSAL
	}
	else if is_tr {
		card_h = POPUP_CARD_H_TRANSPOSE
	}
	else if is_parts {
		vis_rows := popup.part_count > 1 ? min(popup.part_count, PARTS_VISIBLE_ROWS) : 1
		list_y0_rel: f32 = popup.part_count > 1 ? 78.0 : 48.0
		list_bot_rel := list_y0_rel + f32(vis_rows) * 29.0 - 3.0
		card_h = (list_bot_rel + 8.0) + 8.0 + 26.0 + 10.0
	}
	else if is_dyn {
		card_h = popup.has_sel_actions ? POPUP_CARD_H_DYN_SEL : POPUP_CARD_H_DYN_PICKER
	}
	else if is_artic {
		card_h = POPUP_CARD_H_ARTIC_PICKER
	}
	else if is_phrase {
		card_h = POPUP_CARD_H_PHRASE_PICKER
	}
	else if is_export {
		card_h = POPUP_CARD_H_EXPORT_PICKER
	}
	else if popup.style_only {
		card_h = POPUP_CARD_H_PICKER
	}
	else if popup.has_styles {
		card_h = POPUP_CARD_H_STYLES
	}
	else if popup.has_y {
		card_h = POPUP_CARD_H_XY
	}
	else {
		card_h = POPUP_CARD_H_BASE
	}

	from_toolbar := popup.anchor_in_screen
	cx := anchor_screen.x - card_w * 0.5
	if from_toolbar && anchor_screen.x > win_w * 0.65 {
		cx = anchor_screen.x - card_w
	}
	cy := from_toolbar ? anchor_screen.y : (anchor_screen.y + 12.0)
	min_cy := from_toolbar ? (BTN_ROW1_Y + BTN_SIZE + 4.0) : (layer.TOOLBAR_H + 4.0)
	max_y := max(min_cy, win_h - layer.STATUS_H - card_h - 6.0)
	if !from_toolbar && cy > max_y {
		cy = anchor_screen.y - card_h - 12.0
	}
	cx = clamp(cx, 8.0, max(8.0, win_w - card_w - 8.0))
	cy = clamp(cy, min_cy, max_y)

	action_y := popup.has_styles ? (cy + 172.0) : (popup.has_y ? (cy + 134.0) : (cy + 84.0))
	rects := Popup_Rects {
		card       = {cx, cy, card_w, card_h},
		input      = {cx + 10.0, cy + 50.0, card_w - 72.0, 26.0},
		btn_dec    = {cx + card_w - 58.0, cy + 50.0, 22.0, 26.0},
		btn_inc    = {cx + card_w - 32.0, cy + 50.0, 22.0, 26.0},
		input_y    = {cx + 10.0, cy + 98.0, card_w - 72.0, 26.0},
		btn_dec_y  = {cx + card_w - 58.0, cy + 98.0, 22.0, 26.0},
		btn_inc_y  = {cx + card_w - 32.0, cy + 98.0, 22.0, 26.0},
		btn_apply  = {cx + 10.0, action_y, 82.0, 26.0},
		btn_reset  = {cx + 98.0, action_y, 80.0, 26.0},
		btn_cancel = {cx + 184.0, action_y, 82.0, 26.0},
	}
	if is_text_ed {
		rects.input = {cx + 10.0, cy + 32.0, card_w - 20.0, 28.0}
		row2_y := cy + 68.0
		for i in 0 ..< 3 {
			rects.text_font_btns[i] = {cx + 10.0 + f32(i) * 64.0, row2_y, 60.0, 25.0}
		}
		rects.text_bold_btn = {cx + 210.0, row2_y, 50.0, 25.0}
		rects.text_italic_btn = {cx + 264.0, row2_y, 50.0, 25.0}

		row3_y := cy + 100.0
		rects.text_size_dec = {cx + 10.0, row3_y, 25.0, 25.0}
		rects.text_size_box = {cx + 38.0, row3_y, 68.0, 25.0}
		rects.text_size_inc = {cx + 109.0, row3_y, 25.0, 25.0}
		for i in 0 ..< 3 {
			rects.text_align_btns[i] = {cx + 148.0 + f32(i) * 57.0, row3_y, 52.0, 25.0}
		}
		rects.text_preview_box = {cx + 10.0, cy + 132.0, card_w - 20.0, 28.0}
		if popup.text_can_delete {
			rects.btn_apply = {cx + 10.0, cy + 168.0, 71.5, 26.0}
			rects.btn_reset = {cx + 87.5, cy + 168.0, 71.5, 26.0}
			rects.text_remove_btn = {cx + 165.0, cy + 168.0, 71.5, 26.0}
			rects.btn_cancel = {cx + 242.5, cy + 168.0, 71.5, 26.0}
		}
		else {
			rects.btn_apply = {cx + 10.0, cy + 168.0, 96.0, 26.0}
			rects.btn_reset = {cx + 114.0, cy + 168.0, 96.0, 26.0}
			rects.btn_cancel = {cx + 218.0, cy + 168.0, 96.0, 26.0}
		}
	}
	else if is_parts {
		vis_rows := popup.part_count > 1 ? min(popup.part_count, PARTS_VISIBLE_ROWS) : 1
		has_scroll := popup.part_count > PARTS_VISIBLE_ROWS
		scroll_pad: f32 = has_scroll ? 8.0 : 0.0
		list_y0: f32
		if popup.part_count > 1 {
			rects.part_full_btn = {cx + 10.0, cy + 48.0, card_w - 20.0, 26.0}
			list_y0 = cy + 78.0
			rem_w: f32 = 24.0
			row_w := card_w - 20.0 - scroll_pad - rem_w - 4.0
			for slot in 0 ..< vis_rows {
				ry := list_y0 + f32(slot) * 29.0
				rects.part_row_btns[slot] = {cx + 10.0, ry, row_w, 26.0}
				rects.part_rem_btns[slot] = {cx + 10.0 + row_w + 4.0, ry, rem_w, 26.0}
			}
			if has_scroll {
				rects.part_scroll_track = {
					cx + card_w - 14.0,
					list_y0,
					4.0,
					f32(vis_rows) * 29.0 - 3.0,
				}
			}
		}
		else {
			list_y0 = cy + 48.0
			rects.part_row_btns[0] = {cx + 10.0, list_y0, card_w - 20.0, 26.0}
		}
		list_bot := list_y0 + f32(vis_rows) * 29.0 - 3.0
		sep_y := list_bot + 8.0
		ctrl_y := sep_y + 8.0
		rects.parts_sep_y = sep_y
		rects.btn_add_part = {cx + 10.0, ctrl_y, card_w - 20.0, 26.0}

		if popup.add_dropdown_open {
			sub_w := POPUP_SUB_W_ADD_PART
			preset_vis := min(len(theory.Instrument_Preset), ADD_PRESET_VISIBLE_ROWS)
			sub_list_y0_rel: f32 = 34.0
			sub_row_h: f32 = 24.0
			sub_row_step: f32 = 26.0
			sub_list_h := f32(preset_vis) * sub_row_step - 2.0
			sub_h := sub_list_y0_rel + sub_list_h + 10.0

			sub_x := cx + card_w + 4.0
			if sub_x + sub_w > win_w - 8.0 {
				sub_x = cx - sub_w - 4.0
			}
			if sub_x < 8.0 {
				sub_x = clamp(cx + 16.0, 8.0, max(8.0, win_w - sub_w - 8.0))
			}
			sub_max_y := max(min_cy, win_h - layer.STATUS_H - sub_h - 6.0)
			sub_y := clamp(ctrl_y - sub_list_y0_rel, min_cy, sub_max_y)

			rects.add_sub_card = {sub_x, sub_y, sub_w, sub_h}
			for slot in 0 ..< preset_vis {
				rects.add_preset_btns[slot] = {
					sub_x + 8.0,
					sub_y + sub_list_y0_rel + f32(slot) * sub_row_step,
					sub_w - 24.0,
					sub_row_h,
				}
			}
			rects.add_scroll_track = {
				sub_x + sub_w - 12.0,
				sub_y + sub_list_y0_rel,
				4.0,
				sub_list_h,
			}
		}
	}
	else if is_dyn {
		cols :: 5
		btn_w: f32 = 48.0
		btn_h: f32 = 34.0
		gap_x: f32 = 4.0
		gap_y: f32 = 5.0
		grid_y0 := cy + 48.0
		for i in 0 ..< len(DYNAMIC_PICKER_KINDS) {
			col := i % cols
			row := i / cols
			rects.dyn_btns[i] = layer.Rect {
				x = cx + 10.0 + f32(col) * (btn_w + gap_x),
				y = grid_y0 + f32(row) * (btn_h + gap_y),
				w = btn_w,
				h = btn_h,
			}
		}
		if popup.has_sel_actions {
			rects.btn_apply = {cx + 10.0, cy + 168.0, 125.0, 26.0}
			rects.btn_reset = {cx + 141.0, cy + 168.0, 125.0, 26.0}
		}
	}
	else if is_artic {
		cols :: 6
		btn_w: f32 = 40.0
		btn_h: f32 = 36.0
		gap_x: f32 = 3.2
		gap_y: f32 = 5.0
		grid_y0 := cy + 48.0
		for i in 0 ..< len(ARTICULATION_PICKER_KINDS) {
			col := i % cols
			row := i / cols
			rects.artic_btns[i] = layer.Rect {
				x = cx + 10.0 + f32(col) * (btn_w + gap_x),
				y = grid_y0 + f32(row) * (btn_h + gap_y),
				w = btn_w,
				h = btn_h,
			}
		}
		if popup.has_sel_actions {
			rects.btn_apply = {cx + 10.0, cy + 132.0, 125.0, 26.0}
			rects.btn_reset = {cx + 141.0, cy + 132.0, 125.0, 26.0}
		}
		else {
			rects.btn_reset = {cx + 10.0, cy + 132.0, POPUP_CARD_W - 20.0, 26.0}
		}
	}
	else if is_phrase {
		btn_w: f32 = 60.5
		btn_h: f32 = 38.0
		gap_x: f32 = 4.5
		grid_y0 := cy + 48.0
		for i in 0 ..< len(PHRASE_PICKER_KINDS) {
			rects.phrase_btns[i] = layer.Rect {
				x = cx + 10.0 + f32(i) * (btn_w + gap_x),
				y = grid_y0,
				w = btn_w,
				h = btn_h,
			}
		}
		if popup.has_sel_actions {
			rects.btn_apply = {cx + 10.0, cy + 94.0, 125.0, 26.0}
			rects.btn_reset = {cx + 141.0, cy + 94.0, 125.0, 26.0}
		}
		else {
			rects.btn_reset = {cx + 10.0, cy + 94.0, POPUP_CARD_W - 20.0, 26.0}
		}
	}
	else if is_reh {
		pill_w := (card_w - 20.0 - 8.0) / 3.0
		for i in 0 ..< 3 {
			rects.reh_mnum_btns[i] = {
				cx + 10.0 + f32(i) * (pill_w + 4.0),
				cy + 46.0,
				pill_w,
				25.0,
			}
		}
		kind_w := (card_w - 20.0 - 6.0) * 0.5
		for i in 0 ..< 2 {
			rects.reh_kind_btns[i] = {
				cx + 10.0 + f32(i) * (kind_w + 6.0),
				cy + 96.0,
				kind_w,
				46.0,
			}
		}
		apply_w: f32 = 76.0
		rects.input = {cx + 10.0, cy + 150.0, card_w - 20.0 - apply_w - 6.0, 26.0}
		rects.reh_custom_apply_btn = {cx + card_w - 10.0 - apply_w, cy + 150.0, apply_w, 26.0}
		if popup.has_sel_actions {
			half_w := (card_w - 20.0 - 6.0) * 0.5
			rects.btn_apply = {cx + 10.0, cy + 190.0, half_w, 26.0}
			rects.btn_reset = {cx + 10.0 + half_w + 6.0, cy + 190.0, half_w, 26.0}
		}
		else {
			rects.btn_reset = {cx + 10.0, cy + 190.0, card_w - 20.0, 26.0}
		}
	}
	else if is_tr {
		rects.tr_dir_btns[0] = {cx + 10.0, cy + 32.0, 66.0, 25.0}
		rects.tr_dir_btns[1] = {cx + 80.0, cy + 32.0, 66.0, 25.0}
		rects.tr_mode_btns[0] = {cx + 158.0, cy + 32.0, 72.0, 25.0}
		rects.tr_mode_btns[1] = {cx + 234.0, cy + 32.0, 72.0, 25.0}

		cols :: 7
		gap_x: f32 = 4.0
		btn_w := (card_w - 20.0 - f32(cols - 1) * gap_x) / f32(cols)
		if popup.transpose_diatonic {
			for i in 0 ..< 7 {
				rects.tr_interval_btns[i] = {
					cx + 10.0 + f32(i) * (btn_w + gap_x),
					cy + 84.0,
					btn_w,
					48.0,
				}
			}
		}
		else {
			btn_h: f32 = 28.0
			gap_y: f32 = 5.0
			for i in 0 ..< len(theory.Transpose_Interval) {
				col := i % cols
				row := i / cols
				rects.tr_interval_btns[i] = {
					cx + 10.0 + f32(col) * (btn_w + gap_x),
					cy + 78.0 + f32(row) * (btn_h + gap_y),
					btn_w,
					btn_h,
				}
			}
		}

		oct_rel_x0: f32 = 70.0
		oct_w := (card_w - 10.0 - oct_rel_x0 - 8.0) / 3.0
		for i in 0 ..< 3 {
			rects.tr_oct_btns[i] = {
				cx + oct_rel_x0 + f32(i) * (oct_w + 4.0),
				cy + 147.0,
				oct_w,
				23.0,
			}
		}
		rects.btn_apply = {cx + 10.0, cy + 202.0, 184.0, 25.0}
		rects.btn_cancel = {cx + 200.0, cy + 202.0, 106.0, 25.0}
	}
	else if is_sig {
		preset_cnt :: len(theory.TIME_SIG_PRESETS)
		gap_x: f32 = 4.0
		pw := (card_w - 20.0 - f32(preset_cnt - 1) * gap_x) / f32(preset_cnt)
		for i in 0 ..< preset_cnt {
			rects.sig_ts_presets[i] = {
				cx + 10.0 + f32(i) * (pw + gap_x),
				cy + 32.0,
				pw,
				24.0,
			}
		}
		rects.sig_num_dec = {cx + 58.0, cy + 62.0, 24.0, 24.0}
		rects.sig_num_box = {cx + 85.0, cy + 62.0, 38.0, 24.0}
		rects.sig_num_inc = {cx + 126.0, cy + 62.0, 24.0, 24.0}

		rects.sig_den_dec = {cx + 212.0, cy + 62.0, 24.0, 24.0}
		rects.sig_den_box = {cx + 239.0, cy + 62.0, 42.0, 24.0}
		rects.sig_den_inc = {cx + 284.0, cy + 62.0, 24.0, 24.0}

		rects.sig_key_modes[0] = {cx + 190.0, cy + 94.0, 64.0, 22.0}
		rects.sig_key_modes[1] = {cx + 258.0, cy + 94.0, 64.0, 22.0}

		rects.sig_key_flat = {cx + 10.0, cy + 121.0, 68.0, 25.0}
		rects.sig_key_box = {cx + 83.0, cy + 121.0, 166.0, 25.0}
		rects.sig_key_sharp = {cx + 254.0, cy + 121.0, 68.0, 25.0}

		rects.sig_preview_box = {cx + 10.0, cy + 153.0, card_w - 20.0, 58.0}

		rects.btn_apply = {cx + 10.0, cy + 220.0, 108.0, 26.0}
		rects.btn_reset = {cx + 124.0, cy + 220.0, 104.0, 26.0}
		rects.btn_cancel = {cx + 234.0, cy + 220.0, 88.0, 26.0}
	}
	else if is_export {
		row_y0 := cy + 48.0
		for i in 0 ..< len(Export_Format) {
			rects.export_btns[i] = layer.Rect {
				x = cx + 10.0,
				y = row_y0 + f32(i) * 29.5,
				w = card_w - 20.0,
				h = 26.0,
			}
		}
	}
	else if popup.has_styles {
		cols :: 5
		btn_w: f32 = 48.0
		btn_h: f32 = popup.style_only ? 34.0 : 30.0
		gap_x: f32 = 4.0
		gap_y: f32 = popup.style_only ? 6.0 : 4.0
		grid_y0 := popup.style_only ? (cy + 48.0) : (cy + 98.0)
		for i in 0 ..< len(theory.Barline_Style) {
			col := i % cols
			row := i / cols
			rects.style_btns[i] = layer.Rect {
				x = cx + 10.0 + f32(col) * (btn_w + gap_x),
				y = grid_y0 + f32(row) * (btn_h + gap_y),
				w = btn_w,
				h = btn_h,
			}
		}
	}
	return rects
}

sel_range_bounds :: proc(sel_anchor, caret, text_len: int) -> (lo, hi: int, has_sel: bool) {
	a := clamp(sel_anchor, 0, text_len)
	b := clamp(caret, 0, text_len)
	if a == b {
		return a, b, false
	}
	return min(a, b), max(a, b), true
}

popup_set_field_str :: proc(popup: ^Layout_Popup, is_y: bool, val: f32) {
	buf: [32]u8
	s := format_popup_val(buf[:], val)
	if is_y {
		layer.text_buf_set(&popup.input_y, s)
		popup.sel_anchor_y = 0
		popup.caret_y = popup.input_y.len
	}
	else {
		layer.text_buf_set(&popup.input, s)
		popup.sel_anchor = 0
		popup.caret = popup.input.len
	}
}

popup_active_sel_range :: proc(popup: ^Layout_Popup) -> (lo, hi: int, has_sel: bool) {
	if popup.has_y && popup.focus_y {
		return sel_range_bounds(popup.sel_anchor_y, popup.caret_y, popup.input_y.len)
	}
	return sel_range_bounds(popup.sel_anchor, popup.caret, popup.input.len)
}

popup_clamp_parts_scroll :: proc(popup: ^Layout_Popup) {
	max_scroll := max(0, popup.part_count - PARTS_VISIBLE_ROWS)
	popup.part_scroll = clamp(popup.part_scroll, 0, max_scroll)
}

popup_scroll_parts_to_row :: proc(popup: ^Layout_Popup, row: int) {
	if row < 0 || row >= popup.part_count || popup.part_count <= PARTS_VISIBLE_ROWS {
		popup_clamp_parts_scroll(popup)
		return
	}
	if row < popup.part_scroll {
		popup.part_scroll = row
	}
	else if row >= popup.part_scroll + PARTS_VISIBLE_ROWS {
		popup.part_scroll = row - PARTS_VISIBLE_ROWS + 1
	}
	popup_clamp_parts_scroll(popup)
}

popup_clamp_add_scroll :: proc(popup: ^Layout_Popup) {
	max_scroll := max(0, len(theory.Instrument_Preset) - ADD_PRESET_VISIBLE_ROWS)
	popup.add_scroll = clamp(popup.add_scroll, 0, max_scroll)
}

popup_scroll_add_to_preset :: proc(popup: ^Layout_Popup, idx: int) {
	if idx < 0 || idx >= len(theory.Instrument_Preset) {
		popup_clamp_add_scroll(popup)
		return
	}
	if idx < popup.add_scroll {
		popup.add_scroll = idx
	}
	else if idx >= popup.add_scroll + ADD_PRESET_VISIBLE_ROWS {
		popup.add_scroll = idx - ADD_PRESET_VISIBLE_ROWS + 1
	}
	popup_clamp_add_scroll(popup)
}

popup_open_add_submenu :: proc(popup: ^Layout_Popup) {
	if popup.part_count >= PARTS_POPUP_MAX {
		return
	}
	popup.add_dropdown_open = true
	popup.hovered_add_preset = int(popup.add_preset)
	popup_scroll_add_to_preset(popup, popup.hovered_add_preset)
}

preset_family_label :: proc(preset: theory.Instrument_Preset) -> string {
	switch preset {
	case .Flute ..= .Tenor_Sax:
		return "Woodwinds"
	case .Trumpet_Bb ..= .Tuba:
		return "Brass"
	case .Violin ..= .Pizzicato_Strings:
		return "Strings"
	case .Piano ..= .Marimba:
		return "Keys & Plucked"
	case .Soprano ..= .Bass:
		return "Voices"
	}
	return ""
}

preset_short_tag :: proc(preset: theory.Instrument_Preset) -> string {
	spec := theory.instrument_preset_spec(preset)
	if spec.is_grand {
		return "Grand"
	}
	tr_tag := theory.TRANSPOSITION_TAGS[spec.transpose]
	if len(tr_tag) > 0 {
		return tr_tag
	}
	switch spec.clef {
	case .Treble:
		return "Treble"
	case .Treble_8vb:
		return "8vb"
	case .Alto:
		return "Alto"
	case .Tenor:
		return "Tenor"
	case .Bass:
		return "Bass"
	case .Percussion:
		return "Perc."
	}
	return ""
}

popup_parse_field_value :: proc(popup: ^Layout_Popup, is_y: bool) -> (f32, bool) {
	raw := is_y ? layer.text_buf_str(&popup.input_y) : layer.text_buf_str(&popup.input)
	trimmed := strings.trim_space(raw)
	return strconv.parse_f32(trimmed)
}

popup_parse_values :: proc(popup: ^Layout_Popup) -> (val_x, val_y: f32, ok: bool) {
	vx, ok_x := popup_parse_field_value(popup, false)
	if !ok_x {
		return 0.0, 0.0, false
	}
	if popup.has_y {
		vy, ok_y := popup_parse_field_value(popup, true)
		if !ok_y {
			return 0.0, 0.0, false
		}
		return vx, vy, true
	}
	return vx, 0.0, true
}

popup_step_field_value :: proc(popup: ^Layout_Popup, is_y: bool, delta: f32) {
	base, ok := popup_parse_field_value(popup, is_y)
	if !ok {
		base = is_y ? popup.cur_val_y : popup.cur_val
	}
	lo := is_y ? popup.min_val_y : popup.min_val
	hi := is_y ? popup.max_val_y : popup.max_val
	next := clamp(base + delta, lo, hi)
	popup_set_field_str(popup, is_y, next)
}

popup_insert_numeric_bytes :: proc(popup: ^Layout_Popup, src: []u8) -> bool {
	filtered: [layer.TEXT_BUF_MAX]u8
	n := 0
	for b in src {
		if n >= len(filtered) {
			break
		}
		if (b >= '0' && b <= '9') || b == '.' || b == '-' || b == '+' {
			filtered[n] = b
			n += 1
		}
	}
	if n == 0 {
		return false
	}
	is_y := popup.has_y && popup.focus_y
	tbuf := is_y ? &popup.input_y : &popup.input
	caret_ptr := is_y ? &popup.caret_y : &popup.caret
	anchor_ptr := is_y ? &popup.sel_anchor_y : &popup.sel_anchor
	changed := false
	if lo, hi, has_sel := popup_active_sel_range(popup); has_sel {
		changed = layer.text_buf_delete_range(tbuf, lo, hi)
		caret_ptr^ = lo
		anchor_ptr^ = lo
	}
	if layer.text_buf_insert_ascii(tbuf, caret_ptr, filtered[:n]) {
		anchor_ptr^ = caret_ptr^
		changed = true
	}
	return changed
}

popup_copy_to_clipboard :: proc(popup: ^Layout_Popup) {
	is_y := popup.has_y && popup.focus_y
	tbuf := is_y ? &popup.input_y : &popup.input
	if lo, hi, has_sel := popup_active_sel_range(popup); has_sel {
		win.set_clipboard_text(string(tbuf.buf[lo:hi]))
	}
	else if tbuf.len > 0 {
		win.set_clipboard_text(layer.text_buf_str(tbuf))
	}
}

popup_cut_to_clipboard :: proc(popup: ^Layout_Popup) -> bool {
	is_y := popup.has_y && popup.focus_y
	tbuf := is_y ? &popup.input_y : &popup.input
	caret_ptr := is_y ? &popup.caret_y : &popup.caret
	anchor_ptr := is_y ? &popup.sel_anchor_y : &popup.sel_anchor
	if lo, hi, has_sel := popup_active_sel_range(popup); has_sel {
		win.set_clipboard_text(string(tbuf.buf[lo:hi]))
		layer.text_buf_delete_range(tbuf, lo, hi)
		caret_ptr^ = lo
		anchor_ptr^ = lo
		return true
	}
	if tbuf.len > 0 {
		win.set_clipboard_text(layer.text_buf_str(tbuf))
		tbuf.len = 0
		caret_ptr^ = 0
		anchor_ptr^ = 0
		return true
	}
	return false
}

popup_insert_ascii_bytes :: proc(popup: ^Layout_Popup, src: []u8) -> bool {
	if len(src) == 0 {
		return false
	}
	tbuf := &popup.input
	caret_ptr := &popup.caret
	anchor_ptr := &popup.sel_anchor
	changed := false
	if lo, hi, has_sel := sel_range_bounds(anchor_ptr^, caret_ptr^, tbuf.len); has_sel {
		changed = layer.text_buf_delete_range(tbuf, lo, hi)
		caret_ptr^ = lo
		anchor_ptr^ = lo
	}
	if layer.text_buf_insert_ascii(tbuf, caret_ptr, src) {
		anchor_ptr^ = caret_ptr^
		changed = true
	}
	return changed
}

popup_paste_from_clipboard :: proc(popup: ^Layout_Popup) -> bool {
	clip_buf: [layer.TEXT_BUF_MAX]u8
	n := win.get_clipboard_text(clip_buf[:])
	if n <= 0 {
		return false
	}
	if popup.mode == .Text_Editor {
		return popup_insert_ascii_bytes(popup, clip_buf[:n])
	}
	return popup_insert_numeric_bytes(popup, clip_buf[:n])
}

preview_part_at_order :: proc(order_pos, src, dst: int) -> int {
	if order_pos == dst {
		return src
	}
	if src < dst {
		if order_pos >= src && order_pos < dst {
			return order_pos + 1
		}
		return order_pos
	}
	if order_pos > dst && order_pos <= src {
		return order_pos - 1
	}
	return order_pos
}

popup_close :: proc(popup: ^Layout_Popup) {
	popup^ = {}
}

@(private = "package")
draw_popup_input_box :: proc(
	l: ^layer.Layer,
	text_atlas: ^layer.Glyph_Atlas,
	ir: layer.Rect,
	val_str: string,
	caret, sel_anchor: int,
	focused: bool,
) {
	layer.draw_rect(l, ir, {0.09, 0.10, 0.13, 1.0})
	border := focused ? [4]f32{0.28, 0.56, 0.95, 1.0} : [4]f32{0.27, 0.30, 0.36, 1.0}
	layer.draw_rect_outline(l, ir, focused ? 1.4 : 1.0, border)

	max_x := ir.x + ir.w - POPUP_PAD_X
	if focused {
		if lo, hi, has_sel := sel_range_bounds(sel_anchor, caret, len(val_str)); has_sel {
			x0 := min(
				max_x,
				ir.x + POPUP_PAD_X + layer.measure_text(text_atlas, val_str[:lo], POPUP_INPUT_EM),
			)
			x1 := min(
				max_x,
				ir.x + POPUP_PAD_X + layer.measure_text(text_atlas, val_str[:hi], POPUP_INPUT_EM),
			)
			if x1 > x0 {
				layer.draw_rect(l, x0, ir.y + 4.0, x1 - x0, ir.h - 8.0, {0.22, 0.46, 0.82, 0.65})
			}
		}
	}
	baseline_y := layer.text_baseline_in_rect(text_atlas, ir, POPUP_INPUT_EM)
	layer.draw_text_clipped(
		l,
		text_atlas,
		val_str,
		ir.x + POPUP_PAD_X,
		baseline_y,
		ir.w - POPUP_PAD_X * 2.0,
		POPUP_INPUT_EM,
		focused ? [4]f32{0.96, 0.97, 0.99, 1.0} : [4]f32{0.80, 0.84, 0.90, 1.0},
	)
	if focused {
		cur := clamp(caret, 0, len(val_str))
		prefix_w := layer.measure_text(text_atlas, val_str[:cur], POPUP_INPUT_EM)
		caret_x := min(max_x, ir.x + POPUP_PAD_X + prefix_w)
		layer.draw_rect(l, caret_x, ir.y + 5.0, 1.5, ir.h - 10.0, {0.42, 0.72, 1.0, 0.95})
	}
}

@(private = "package")
draw_popup_btn :: proc(
	l: ^layer.Layer,
	text_atlas: ^layer.Glyph_Atlas,
	label: string,
	r: layer.Rect,
	primary: bool,
) {
	bg := primary ? [4]f32{0.22, 0.46, 0.82, 1.0} : [4]f32{0.21, 0.23, 0.27, 1.0}
	border := primary ? [4]f32{0.38, 0.62, 0.96, 1.0} : [4]f32{0.30, 0.33, 0.38, 1.0}
	fg := primary ? [4]f32{0.99, 0.99, 1.0, 1.0} : [4]f32{0.88, 0.90, 0.94, 1.0}
	layer.draw_rect(l, r, bg)
	layer.draw_rect_outline(l, r, 1.0, border)
	layer.draw_text_centered(l, text_atlas, label, r, 11.5, fg)
}

@(private = "package")
draw_popup_pill :: proc(
	l: ^layer.Layer,
	atlas: ^layer.Glyph_Atlas,
	label: string,
	r: layer.Rect,
	selected, hovered: bool,
	em: f32 = 10.6,
) {
	bg :=
		selected ? [4]f32{0.22, 0.46, 0.82, 1.0} : (hovered ? [4]f32{0.26, 0.30, 0.36, 1.0} : [4]f32{0.19, 0.21, 0.25, 1.0})
	border :=
		hovered ? [4]f32{0.96, 0.74, 0.24, 1.0} : (selected ? [4]f32{0.44, 0.70, 1.0, 1.0} : [4]f32{0.29, 0.32, 0.37, 1.0})
	fg := (selected || hovered) ? [4]f32{0.99, 0.99, 1.0, 1.0} : [4]f32{0.86, 0.89, 0.94, 1.0}
	layer.draw_rect(l, r, bg)
	layer.draw_rect_outline(l, r, hovered ? 1.4 : 1.0, border)
	layer.draw_text_centered(l, atlas, label, r, em, fg)
}
