package visuals

import "core:fmt"
import "layer"
import "score"
import "theory"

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
		draw_popup_pill(
			l,
			text_atlas,
			score.measure_number_mode_label(mode),
			rects.reh_mnum_btns[i],
			popup.cur_mnum_mode == mode,
			popup.hovered_style == i,
			10.4,
		)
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

	draw_popup_pill(
		l,
		text_atlas,
		"Up (+)",
		rects.tr_dir_btns[0],
		popup.transpose_up,
		popup.hovered_style == 0,
	)
	draw_popup_pill(
		l,
		text_atlas,
		"Down (-)",
		rects.tr_dir_btns[1],
		!popup.transpose_up,
		popup.hovered_style == 1,
	)
	draw_popup_pill(
		l,
		text_atlas,
		"Interval",
		rects.tr_mode_btns[0],
		!popup.transpose_diatonic,
		popup.hovered_style == 2,
	)
	draw_popup_pill(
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
			draw_popup_pill(
				l,
				bold_atlas,
				theory.TRANSPOSE_INTERVAL_CODES[iv],
				rects.tr_interval_btns[iv_idx],
				popup.transpose_interval == iv,
				popup.hovered_style == 10 + iv_idx,
				10.8,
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
		draw_popup_pill(
			l,
			text_atlas,
			oct_labels[i],
			rects.tr_oct_btns[i],
			popup.transpose_octaves == i,
			popup.hovered_style == 30 + i,
			10.2,
		)
	}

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

	draw_popup_pill(
		l,
		text_atlas,
		"Cancel",
		rects.btn_cancel,
		false,
		popup.hovered_style == 41,
		11.2,
	)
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
		draw_popup_pill(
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
	draw_popup_pill(l, text_atlas, "-", rects.sig_num_dec, false, popup.hovered_style == 10, 11.5)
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
	draw_popup_pill(l, text_atlas, "+", rects.sig_num_inc, false, popup.hovered_style == 11, 11.5)

	den_by := layer.text_baseline_in_rect(text_atlas, rects.sig_den_dec, 10.6)
	layer.draw_text(l, text_atlas, "Unit:", c.x + 168.0, den_by, 10.6, {0.72, 0.78, 0.86, 1.0})
	draw_popup_pill(l, text_atlas, "-", rects.sig_den_dec, false, popup.hovered_style == 12, 11.5)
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
	draw_popup_pill(l, text_atlas, "+", rects.sig_den_inc, false, popup.hovered_style == 13, 11.5)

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
	draw_popup_pill(
		l,
		text_atlas,
		"Major",
		rects.sig_key_modes[0],
		!popup.sig_is_minor,
		popup.hovered_style == 20,
		10.2,
	)
	draw_popup_pill(
		l,
		text_atlas,
		"Minor",
		rects.sig_key_modes[1],
		popup.sig_is_minor,
		popup.hovered_style == 21,
		10.2,
	)

	draw_popup_pill(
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
	draw_popup_pill(
		l,
		text_atlas,
		"Sharp (+)",
		rects.sig_key_sharp,
		false,
		popup.hovered_style == 23,
		10.4,
	)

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
	draw_popup_pill(l, text_atlas, reset_lbl, rects.btn_reset, false, popup.hovered_style == 31, 10.6)
	draw_popup_pill(l, text_atlas, "Cancel", rects.btn_cancel, false, popup.hovered_style == 32, 11.0)
}
