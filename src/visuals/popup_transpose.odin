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

@(private = "file")
draw_transpose_pill :: proc(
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

@(private)
draw_transpose_picker :: proc(
	l: ^layer.Layer,
	fonts: ^layer.Fonts,
	popup: ^Layout_Popup,
	rects: ^Popup_Rects,
) {
	text_atlas := &fonts.text
	bold_atlas := layer.resolve_text_atlas(fonts, .Sans, true, false)
	c := rects.card

	draw_transpose_pill(
		l,
		text_atlas,
		"Up (+)",
		rects.tr_dir_btns[0],
		popup.transpose_up,
		popup.hovered_style == 0,
	)
	draw_transpose_pill(
		l,
		text_atlas,
		"Down (-)",
		rects.tr_dir_btns[1],
		!popup.transpose_up,
		popup.hovered_style == 1,
	)
	draw_transpose_pill(
		l,
		text_atlas,
		"Interval",
		rects.tr_mode_btns[0],
		!popup.transpose_diatonic,
		popup.hovered_style == 2,
	)
	draw_transpose_pill(
		l,
		text_atlas,
		"In-Key",
		rects.tr_mode_btns[1],
		popup.transpose_diatonic,
		popup.hovered_style == 3,
	)

	sec_lbl :=
		popup.transpose_diatonic ? "Diatonic Scale Step (follows key sig):" : "Musical Interval (Dbl-click or Enter):"
	layer.draw_text_clipped(
		l,
		text_atlas,
		sec_lbl,
		c.x + 10.0,
		c.y + 71.5,
		c.w - 20.0,
		10.2,
		{0.68, 0.74, 0.82, 1.0},
	)

	sign_ch := popup.transpose_up ? "+" : "-"
	if popup.transpose_diatonic {
		cur_step := clamp(popup.transpose_diatonic_step, 1, 7)
		for i in 0 ..< 7 {
			r := rects.tr_interval_btns[i]
			selected := cur_step == i + 1
			hovered := popup.hovered_style == 10 + i
			bg :=
				selected ? [4]f32{0.22, 0.46, 0.82, 1.0} : (hovered ? [4]f32{0.26, 0.30, 0.36, 1.0} : [4]f32{0.19, 0.21, 0.25, 1.0})
			border :=
				hovered ? [4]f32{0.96, 0.74, 0.24, 1.0} : (selected ? [4]f32{0.44, 0.70, 1.0, 1.0} : [4]f32{0.29, 0.32, 0.37, 1.0})
			fg :=
				(selected || hovered) ? [4]f32{0.99, 0.99, 1.0, 1.0} : [4]f32{0.90, 0.93, 0.98, 1.0}
			sub_fg :=
				(selected || hovered) ? [4]f32{0.84, 0.92, 1.0, 0.95} : [4]f32{0.58, 0.65, 0.74, 1.0}
			layer.draw_rect(l, r, bg)
			layer.draw_rect_outline(l, r, hovered ? 1.4 : 1.0, border)
			top_r := layer.Rect{r.x, r.y + 3.0, r.w, 22.0}
			bot_r := layer.Rect{r.x, r.y + 24.0, r.w, 19.0}
			layer.draw_text_centered(
				l,
				bold_atlas,
				theory.DIATONIC_INTERVAL_CODES[i],
				top_r,
				11.2,
				fg,
			)
			step_buf: [16]u8
			step_str := fmt.bprintf(
				step_buf[:],
				"%s%d",
				sign_ch,
				(i + 1) + clamp(popup.transpose_octaves, 0, 2) * 7,
			)
			layer.draw_text_centered(l, text_atlas, step_str, bot_r, 9.4, sub_fg)
		}
	}
	else {
		for iv_idx in 0 ..< len(theory.Transpose_Interval) {
			iv := theory.Transpose_Interval(iv_idx)
			r := rects.tr_interval_btns[iv_idx]
			selected := popup.transpose_interval == iv
			hovered := popup.hovered_style == 10 + iv_idx
			bg :=
				selected ? [4]f32{0.22, 0.46, 0.82, 1.0} : (hovered ? [4]f32{0.26, 0.30, 0.36, 1.0} : [4]f32{0.19, 0.21, 0.25, 1.0})
			border :=
				hovered ? [4]f32{0.96, 0.74, 0.24, 1.0} : (selected ? [4]f32{0.44, 0.70, 1.0, 1.0} : [4]f32{0.29, 0.32, 0.37, 1.0})
			fg :=
				(selected || hovered) ? [4]f32{0.99, 0.99, 1.0, 1.0} : [4]f32{0.90, 0.93, 0.98, 1.0}
			layer.draw_rect(l, r, bg)
			layer.draw_rect_outline(l, r, hovered ? 1.4 : 1.0, border)
			layer.draw_text_centered(
				l,
				bold_atlas,
				theory.TRANSPOSE_INTERVAL_CODES[iv],
				r,
				10.8,
				fg,
			)
		}
	}

	oct_lbl_rect := layer.Rect{c.x + 10.0, c.y + 147.0, 60.0, 23.0}
	layer.draw_text(
		l,
		text_atlas,
		"Octaves:",
		c.x + 10.0,
		layer.text_baseline_in_rect(text_atlas, oct_lbl_rect, 10.4),
		10.4,
		{0.68, 0.74, 0.82, 1.0},
	)
	oct_labels := [3]string{"+0 Oct", "+1 Oct", "+2 Oct"}
	for i in 0 ..< 3 {
		draw_transpose_pill(
			l,
			text_atlas,
			oct_labels[i],
			rects.tr_oct_btns[i],
			popup.transpose_octaves == i,
			popup.hovered_style == 30 + i,
			10.2,
		)
	}

	// Live interval summary & sample pitch shift preview
	shown_oct := clamp(popup.transpose_octaves, 0, 2)
	if popup.hovered_style >= 30 && popup.hovered_style <= 32 {
		shown_oct = popup.hovered_style - 30
	}
	shown_up := popup.transpose_up
	if popup.hovered_style == 0 {
		shown_up = true
	}
	else if popup.hovered_style == 1 {
		shown_up = false
	}

	src_p :=
		popup.transpose_has_sample ? popup.transpose_sample_pitch : theory.Pitch{step = .C, octave = 4, alter = 0}
	src_key := popup.transpose_has_sample ? popup.transpose_sample_key : i8(0)
	dir_word := shown_up ? "Up" : "Down"

	src_buf: [16]u8
	dst_buf: [16]u8
	src_name := theory.format_pitch_name(src_buf[:], src_p)
	summary_buf: [128]u8
	summary_str: string

	if popup.transpose_diatonic {
		shown_step := clamp(popup.transpose_diatonic_step, 1, 7)
		if popup.hovered_style >= 10 && popup.hovered_style < 17 {
			shown_step = popup.hovered_style - 10 + 1
		}
		total_steps := (shown_step + shown_oct * 7) * (shown_up ? 1 : -1)
		dst_p := theory.transpose_pitch_diatonic_in_key(src_p, total_steps, src_key)
		dst_name := theory.format_pitch_name(dst_buf[:], dst_p)
		oct_tag_buf: [16]u8
		oct_tag := shown_oct > 0 ? fmt.bprintf(oct_tag_buf[:], " +%d8ve", shown_oct) : ""
		summary_str = fmt.bprintf(
			summary_buf[:],
			"%s %s%s (%+d steps) | %s -> %s",
			dir_word,
			theory.DIATONIC_INTERVAL_NAMES[shown_step - 1],
			oct_tag,
			total_steps,
			src_name,
			dst_name,
		)
	}
	else {
		shown_iv := popup.transpose_interval
		if popup.hovered_style >= 10 &&
		   popup.hovered_style < 10 + len(theory.Transpose_Interval) {
			shown_iv = theory.Transpose_Interval(popup.hovered_style - 10)
		}
		d_delta, c_delta := theory.transpose_interval_deltas(shown_iv, shown_up, shown_oct)
		dst_p := theory.transpose_pitch(src_p, d_delta, c_delta)
		dst_name := theory.format_pitch_name(dst_buf[:], dst_p)
		oct_tag_buf: [16]u8
		oct_tag := shown_oct > 0 ? fmt.bprintf(oct_tag_buf[:], " +%d8ve", shown_oct) : ""
		summary_str = fmt.bprintf(
			summary_buf[:],
			"%s %s%s (%+d st) | %s -> %s",
			dir_word,
			theory.TRANSPOSE_INTERVAL_NAMES[shown_iv],
			oct_tag,
			c_delta,
			src_name,
			dst_name,
		)
	}

	preview_col :=
		(popup.hovered_style >= 10 && popup.hovered_style < 33) ? [4]f32{0.98, 0.80, 0.34, 1.0} : [4]f32{0.78, 0.86, 0.98, 1.0}
	layer.draw_text_clipped(
		l,
		text_atlas,
		summary_str,
		c.x + 10.0,
		c.y + 188.0,
		c.w - 20.0,
		9.6,
		preview_col,
	)

	layer.draw_rect(l, c.x + 10.0, c.y + 195.0, c.w - 20.0, 1.0, {0.25, 0.28, 0.33, 0.9})

	apply_hov := popup.hovered_style == 40
	apply_bg := apply_hov ? [4]f32{0.26, 0.54, 0.94, 1.0} : [4]f32{0.20, 0.45, 0.82, 1.0}
	apply_border := apply_hov ? [4]f32{0.96, 0.74, 0.24, 1.0} : [4]f32{0.34, 0.62, 0.98, 1.0}
	layer.draw_rect(l, rects.btn_apply, apply_bg)
	layer.draw_rect_outline(l, rects.btn_apply, apply_hov ? 1.4 : 1.0, apply_border)
	layer.draw_text_centered(
		l,
		bold_atlas,
		"Transpose",
		rects.btn_apply,
		11.4,
		{0.98, 0.99, 1.0, 1.0},
	)

	cancel_hov := popup.hovered_style == 41
	cancel_bg := cancel_hov ? [4]f32{0.26, 0.30, 0.36, 1.0} : [4]f32{0.21, 0.23, 0.27, 1.0}
	cancel_border := cancel_hov ? [4]f32{0.96, 0.74, 0.24, 1.0} : [4]f32{0.31, 0.34, 0.40, 1.0}
	layer.draw_rect(l, rects.btn_cancel, cancel_bg)
	layer.draw_rect_outline(l, rects.btn_cancel, cancel_hov ? 1.4 : 1.0, cancel_border)
	layer.draw_text_centered(
		l,
		text_atlas,
		"Cancel",
		rects.btn_cancel,
		11.2,
		{0.93, 0.95, 0.99, 1.0},
	)
}
