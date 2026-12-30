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

@(private = "file")
draw_sig_pill :: proc(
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
draw_signature_picker :: proc(
	l: ^layer.Layer,
	fonts: ^layer.Fonts,
	popup: ^Layout_Popup,
	rects: ^Popup_Rects,
) {
	text_atlas := &fonts.text
	music_atlas := &fonts.music
	bold_atlas := layer.resolve_text_atlas(fonts, .Sans, true, false)
	c := rects.card

	for ts, i in theory.TIME_SIG_PRESETS {
		draw_sig_pill(
			l,
			bold_atlas,
			theory.TIME_SIG_PRESET_LABELS[i],
			rects.sig_ts_presets[i],
			popup.sig_time == ts,
			popup.hovered_style == i,
			10.6,
		)
	}

	num_by := layer.text_baseline_in_rect(text_atlas, rects.sig_num_dec, 10.6)
	layer.draw_text(l, text_atlas, "Beats:", c.x + 10.0, num_by, 10.6, {0.72, 0.78, 0.86, 1.0})
	draw_sig_pill(l, text_atlas, "-", rects.sig_num_dec, false, popup.hovered_style == 10, 11.5)
	layer.draw_rect(l, rects.sig_num_box, {0.10, 0.11, 0.14, 1.0})
	layer.draw_rect_outline(l, rects.sig_num_box, 1.0, {0.27, 0.30, 0.36, 1.0})
	num_buf: [16]u8
	layer.draw_text_centered(
		l,
		bold_atlas,
		fmt.bprintf(num_buf[:], "%d", popup.sig_time.num),
		rects.sig_num_box,
		11.5,
		{0.96, 0.98, 1.0, 1.0},
	)
	draw_sig_pill(l, text_atlas, "+", rects.sig_num_inc, false, popup.hovered_style == 11, 11.5)

	den_by := layer.text_baseline_in_rect(text_atlas, rects.sig_den_dec, 10.6)
	layer.draw_text(l, text_atlas, "Unit:", c.x + 168.0, den_by, 10.6, {0.72, 0.78, 0.86, 1.0})
	draw_sig_pill(l, text_atlas, "-", rects.sig_den_dec, false, popup.hovered_style == 12, 11.5)
	layer.draw_rect(l, rects.sig_den_box, {0.10, 0.11, 0.14, 1.0})
	layer.draw_rect_outline(l, rects.sig_den_box, 1.0, {0.27, 0.30, 0.36, 1.0})
	den_buf: [16]u8
	layer.draw_text_centered(
		l,
		bold_atlas,
		fmt.bprintf(den_buf[:], "%d", popup.sig_time.den),
		rects.sig_den_box,
		11.5,
		{0.96, 0.98, 1.0, 1.0},
	)
	draw_sig_pill(l, text_atlas, "+", rects.sig_den_inc, false, popup.hovered_style == 13, 11.5)

	key_hdr_by := layer.text_baseline_in_rect(text_atlas, rects.sig_key_modes[0], 10.4)
	layer.draw_text(
		l,
		text_atlas,
		"Concert Key Signature:",
		c.x + 10.0,
		key_hdr_by,
		10.4,
		{0.72, 0.78, 0.86, 1.0},
	)
	draw_sig_pill(
		l,
		text_atlas,
		"Major",
		rects.sig_key_modes[0],
		!popup.sig_is_minor,
		popup.hovered_style == 20,
		10.2,
	)
	draw_sig_pill(
		l,
		text_atlas,
		"Minor",
		rects.sig_key_modes[1],
		popup.sig_is_minor,
		popup.hovered_style == 21,
		10.2,
	)

	draw_sig_pill(
		l,
		text_atlas,
		"Flat (-)",
		rects.sig_key_flat,
		false,
		popup.hovered_style == 22,
		10.4,
	)
	layer.draw_rect(l, rects.sig_key_box, {0.10, 0.11, 0.14, 1.0})
	layer.draw_rect_outline(l, rects.sig_key_box, 1.0, {0.27, 0.30, 0.36, 1.0})
	kname := theory.key_sig_name(popup.sig_key, popup.sig_is_minor)
	kbox_buf: [40]u8
	kbox_str: string
	if popup.sig_key > 0 {
		kbox_str = fmt.bprintf(kbox_buf[:], "%s (%d#)", kname, int(popup.sig_key))
	}
	else if popup.sig_key < 0 {
		kbox_str = fmt.bprintf(kbox_buf[:], "%s (%db)", kname, int(-popup.sig_key))
	}
	else {
		kbox_str = kname
	}
	layer.draw_text_centered(
		l,
		bold_atlas,
		kbox_str,
		rects.sig_key_box,
		11.0,
		{0.96, 0.98, 1.0, 1.0},
	)
	draw_sig_pill(
		l,
		text_atlas,
		"Sharp (+)",
		rects.sig_key_sharp,
		false,
		popup.hovered_style == 23,
		10.4,
	)

	// Live engraved parchment staff preview (showing clef, cancellation naturals, written/concert key & time)
	pv := rects.sig_preview_box
	layer.draw_rect(l, pv, {0.97, 0.96, 0.93, 1.0})
	layer.draw_rect_outline(l, pv, 1.0, {0.32, 0.36, 0.42, 1.0})

	p_space: f32 = 6.4
	p_em := p_space * 4.0
	p_staff_y := pv.y + (pv.h - 4.0 * p_space) * 0.5
	p_ink := [4]f32{0.08, 0.08, 0.10, 1.0}
	for si in 0 ..< 5 {
		layer.draw_rect(l, pv.x + 12.0, p_staff_y + f32(si) * p_space, pv.w - 24.0, 1.0, p_ink)
	}

	_, _, disp_cur_key := theory.effective_transposition(
		popup.sig_part_tr,
		popup.sig_key,
		popup.sig_disp_transposed,
	)
	_, _, disp_prev_key := theory.effective_transposition(
		popup.sig_part_tr,
		popup.sig_prev_key,
		popup.sig_disp_transposed,
	)

	cur_x := pv.x + 18.0
	layer.draw_clef(l, music_atlas, popup.sig_clef, cur_x, p_staff_y + 0.5, p_space, p_em, p_ink)
	cur_x +=
		layer.glyph_advance(music_atlas, theory.clef_glyph(popup.sig_clef), p_em) + p_space * 0.9

	if popup.sig_target_measure > 0 && disp_cur_key != disp_prev_key {
		next_x := layer.draw_key_sig_change(
			l,
			music_atlas,
			popup.sig_clef,
			disp_prev_key,
			disp_cur_key,
			cur_x,
			p_staff_y + 0.5,
			p_space,
			p_em,
			p_ink,
		)
		if next_x > cur_x {
			cur_x = next_x + p_space * 0.6
		}
	}
	else if disp_cur_key != 0 {
		cur_x = layer.draw_key_sig(
			l,
			music_atlas,
			popup.sig_clef,
			disp_cur_key,
			cur_x,
			p_staff_y + 0.5,
			p_space,
			p_em,
			p_ink,
		)
		cur_x += p_space * 0.6
	}

	layer.draw_time_sig(
		l,
		music_atlas,
		popup.sig_time,
		cur_x,
		p_staff_y + 0.5,
		p_space,
		p_em,
		p_ink,
	)

	if popup.sig_disp_transposed &&
	   (popup.sig_part_tr.diatonic != 0 || popup.sig_part_tr.chromatic != 0) {
		w_buf: [40]u8
		w_str := fmt.bprintf(
			w_buf[:],
			"Part: %s",
			theory.key_sig_name(disp_cur_key, popup.sig_is_minor),
		)
		tw := layer.measure_text(text_atlas, w_str, 9.2)
		layer.draw_text(
			l,
			text_atlas,
			w_str,
			max(cur_x + 28.0, pv.x + pv.w - tw - 10.0),
			pv.y + pv.h - 6.0,
			9.2,
			{0.34, 0.36, 0.42, 1.0},
		)
	}

	apply_hov := popup.hovered_style == 30
	apply_bg := apply_hov ? [4]f32{0.26, 0.54, 0.94, 1.0} : [4]f32{0.20, 0.45, 0.82, 1.0}
	apply_border := apply_hov ? [4]f32{0.96, 0.74, 0.24, 1.0} : [4]f32{0.34, 0.62, 0.98, 1.0}
	layer.draw_rect(l, rects.btn_apply, apply_bg)
	layer.draw_rect_outline(l, rects.btn_apply, apply_hov ? 1.4 : 1.0, apply_border)
	layer.draw_text_centered(
		l,
		bold_atlas,
		"Apply",
		rects.btn_apply,
		11.4,
		{0.98, 0.99, 1.0, 1.0},
	)

	reset_lbl := popup.sig_target_measure > 0 ? "Inherit Prev" : "Reset 4/4 C"
	draw_sig_pill(l, text_atlas, reset_lbl, rects.btn_reset, false, popup.hovered_style == 31, 10.6)
	draw_sig_pill(l, text_atlas, "Cancel", rects.btn_cancel, false, popup.hovered_style == 32, 11.0)
}
