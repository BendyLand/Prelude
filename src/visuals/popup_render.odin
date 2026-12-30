package visuals

import "core:fmt"
import "layer"
import "theory"

draw_layout_popup :: proc(
	l: ^layer.Layer,
	popup: ^Layout_Popup,
	fonts: ^layer.Fonts,
	anchor_screen: [2]f32,
	win_w, win_h: f32,
) {
	if !popup.active {
		return
	}
	text_atlas := &fonts.text
	rects := compute_popup_rects(anchor_screen, win_w, win_h, popup)
	c := rects.card

	layer.draw_rect(l, c.x + 3.0, c.y + 4.0, c.w, c.h, {0.0, 0.0, 0.0, 0.44})
	layer.draw_rect(l, c, {0.14, 0.15, 0.18, 0.98})
	layer.draw_rect_outline(l, c, 1.2, {0.30, 0.58, 0.96, 0.95})

	title_str := string(popup.title_buf[:popup.title_len])
	layer.draw_text(l, text_atlas, title_str, c.x + 10.0, c.y + 20.0, 12.0, {0.95, 0.97, 1.0, 1.0})

	if popup.mode == .Parts_Picker {
		draw_parts_picker(l, text_atlas, popup, &rects)
		return
	}

	if popup.mode == .Rehearsal_Picker {
		draw_rehearsal_picker(l, fonts, popup, &rects)
		return
	}

	if popup.mode == .Transpose_Picker {
		draw_transpose_picker(l, fonts, popup, &rects)
		return
	}

	if popup.mode == .Signature_Picker {
		draw_signature_picker(l, fonts, popup, &rects)
		return
	}

	if popup.mode == .Text_Editor {
		draw_popup_input_box(
			l,
			text_atlas,
			rects.input,
			layer.text_buf_str(&popup.input),
			popup.caret,
			popup.sel_anchor,
			true,
		)

		draw_toggle_pill :: proc(
			l: ^layer.Layer,
			atlas: ^layer.Glyph_Atlas,
			label: string,
			r: layer.Rect,
			selected, hovered: bool,
			em: f32 = 11.0,
		) {
			bg :=
				selected ? [4]f32{0.22, 0.46, 0.82, 1.0} : (hovered ? [4]f32{0.26, 0.30, 0.36, 1.0} : [4]f32{0.19, 0.21, 0.25, 1.0})
			border :=
				hovered ? [4]f32{0.96, 0.74, 0.24, 1.0} : (selected ? [4]f32{0.44, 0.70, 1.0, 1.0} : [4]f32{0.29, 0.32, 0.37, 1.0})
			fg :=
				(selected || hovered) ? [4]f32{0.99, 0.99, 1.0, 1.0} : [4]f32{0.86, 0.89, 0.94, 1.0}
			layer.draw_rect(l, r, bg)
			layer.draw_rect_outline(l, r, hovered ? 1.4 : 1.0, border)
			layer.draw_text_centered(l, atlas, label, r, em, fg)
		}

		for fam, i in TEXT_EDITOR_FONTS {
			fam_atlas := layer.resolve_text_atlas(fonts, fam, false, false)
			draw_toggle_pill(
				l,
				fam_atlas,
				theory.text_font_family_label(fam),
				rects.text_font_btns[i],
				popup.text_style.font == fam,
				popup.hovered_text_ctrl == i,
				11.2,
			)
		}
		bold_atlas := layer.resolve_text_atlas(fonts, popup.text_style.font, true, false)
		italic_atlas := layer.resolve_text_atlas(fonts, popup.text_style.font, false, true)
		draw_toggle_pill(
			l,
			bold_atlas,
			"Bold",
			rects.text_bold_btn,
			popup.text_style.bold,
			popup.hovered_text_ctrl == 3,
			11.0,
		)
		draw_toggle_pill(
			l,
			italic_atlas,
			"Italic",
			rects.text_italic_btn,
			popup.text_style.italic,
			popup.hovered_text_ctrl == 4,
			11.2,
		)

		draw_popup_btn(l, text_atlas, "-", rects.text_size_dec, false)
		sz_box := rects.text_size_box
		layer.draw_rect(l, sz_box, {0.10, 0.11, 0.14, 1.0})
		layer.draw_rect_outline(l, sz_box, 1.0, {0.27, 0.30, 0.36, 1.0})
		sz_buf: [24]u8
		sz_val_buf: [16]u8
		sz_str := fmt.bprintf(
			sz_buf[:],
			"%s pt",
			format_popup_val(sz_val_buf[:], popup.text_style.size),
		)
		layer.draw_text_centered(l, text_atlas, sz_str, sz_box, 11.0, {0.93, 0.96, 1.0, 1.0})
		draw_popup_btn(l, text_atlas, "+", rects.text_size_inc, false)

		for al, i in TEXT_EDITOR_ALIGNS {
			draw_toggle_pill(
				l,
				text_atlas,
				theory.text_align_label(al),
				rects.text_align_btns[i],
				popup.text_style.align == al,
				popup.hovered_text_ctrl == 5 + i,
				10.5,
			)
		}

		// Live typeface & alignment preview strip
		pv := rects.text_preview_box
		layer.draw_rect(l, pv, {0.95, 0.95, 0.93, 1.0})
		layer.draw_rect_outline(l, pv, 1.0, {0.32, 0.36, 0.42, 1.0})
		pv_atlas := layer.resolve_style_atlas(fonts, popup.text_style)
		raw_preview := layer.text_buf_str(&popup.input)
		sample := len(raw_preview) > 0 ? raw_preview : "Sample Text"
		pv_em := clamp(popup.text_style.size, 8.5, 17.5)
		avail_w := max(10.0, pv.w - 12.0)
		tw := min(avail_w, layer.measure_text(pv_atlas, sample, pv_em))
		px := pv.x + 6.0
		if popup.text_style.align == .Center {
			px = pv.x + (pv.w - tw) * 0.5
		}
		else if popup.text_style.align == .Right {
			px = pv.x + pv.w - 6.0 - tw
		}
		pv_col :=
			len(raw_preview) > 0 ? [4]f32{0.08, 0.08, 0.10, 1.0} : [4]f32{0.46, 0.48, 0.52, 1.0}
		layer.draw_text_clipped(
			l,
			pv_atlas,
			sample,
			px,
			layer.text_baseline_in_rect(pv_atlas, pv, pv_em),
			avail_w,
			pv_em,
			pv_col,
		)

		draw_popup_btn(l, text_atlas, "Apply", rects.btn_apply, true)
		draw_popup_btn(l, text_atlas, "Reset", rects.btn_reset, false)
		if popup.text_can_delete {
			rem_r := rects.text_remove_btn
			rem_hov := popup.hovered_text_ctrl == 8
			rem_bg := rem_hov ? [4]f32{0.76, 0.22, 0.22, 1.0} : [4]f32{0.54, 0.17, 0.18, 1.0}
			rem_border := rem_hov ? [4]f32{0.98, 0.52, 0.48, 1.0} : [4]f32{0.82, 0.34, 0.34, 1.0}
			rem_fg := [4]f32{1.0, 0.98, 0.98, 1.0}
			layer.draw_rect(l, rem_r, rem_bg)
			layer.draw_rect_outline(l, rem_r, rem_hov ? 1.4 : 1.0, rem_border)
			layer.draw_text_centered(l, text_atlas, "Remove", rem_r, 11.5, rem_fg)
		}
		draw_popup_btn(l, text_atlas, "Cancel", rects.btn_cancel, false)
		return
	}

	if popup.mode == .Export_Picker {
		layer.draw_text(
			l,
			text_atlas,
			"Default project format is TOML (.toml)",
			c.x + 10.0,
			c.y + 39.0,
			10.5,
			{0.68, 0.74, 0.82, 1.0},
		)
		@(static, rodata)
		exp_labels := [Export_Format]string {
			.TOML     = "Save Project (.toml)",
			.MusicXML = "Export MusicXML (.musicxml)",
			.MIDI     = "Export MIDI (.mid)",
			.PDF      = "Export PDF (.pdf)",
		}
		@(static, rodata)
		exp_tags := [Export_Format]string {
			.TOML     = "Default / Ctrl+S",
			.MusicXML = "Notation XML",
			.MIDI     = "Standard MIDI",
			.PDF      = "Engraved / Ctrl+P",
		}
		for i in 0 ..< len(Export_Format) {
			ef := Export_Format(i)
			er := rects.export_btns[i]
			selected := ef == .TOML && popup.hovered_style < 0
			hovered := popup.hovered_style == i
			bg :=
				hovered ? [4]f32{0.22, 0.46, 0.82, 1.0} : (selected ? [4]f32{0.20, 0.28, 0.38, 1.0} : [4]f32{0.19, 0.21, 0.25, 1.0})
			border :=
				hovered ? [4]f32{0.96, 0.74, 0.24, 1.0} : (selected ? [4]f32{0.38, 0.60, 0.90, 1.0} : [4]f32{0.29, 0.32, 0.37, 1.0})
			fg :=
				(hovered || selected) ? [4]f32{0.99, 0.99, 1.0, 1.0} : [4]f32{0.88, 0.91, 0.96, 1.0}
			tag_fg :=
				hovered ? [4]f32{0.88, 0.94, 1.0, 0.96} : [4]f32{0.60, 0.66, 0.74, 1.0}
			layer.draw_rect(l, er, bg)
			layer.draw_rect_outline(l, er, hovered ? 1.4 : 1.0, border)
			layer.draw_text(
				l,
				text_atlas,
				exp_labels[ef],
				er.x + 8.0,
				layer.text_baseline_in_rect(text_atlas, er, 11.2),
				11.2,
				fg,
			)
			tw := layer.measure_text(text_atlas, exp_tags[ef], 9.8)
			layer.draw_text(
				l,
				text_atlas,
				exp_tags[ef],
				er.x + er.w - tw - 8.0,
				layer.text_baseline_in_rect(text_atlas, er, 9.8),
				9.8,
				tag_fg,
			)
		}
		return
	}

	if popup.mode == .Phrase_Picker {
		shown_phr := popup.cur_phrase != .None ? popup.cur_phrase : .Slur
		if popup.hovered_style >= 0 && popup.hovered_style < len(PHRASE_PICKER_KINDS) {
			shown_phr = PHRASE_PICKER_KINDS[popup.hovered_style]
		}
		layer.draw_text(
			l,
			text_atlas,
			theory.phrase_label(shown_phr),
			c.x + 10.0,
			c.y + 39.0,
			11.0,
			popup.hovered_style >= 0 ? [4]f32{0.98, 0.80, 0.34, 1.0} : [4]f32{0.68, 0.74, 0.82, 1.0},
		)
		for i in 0 ..< len(PHRASE_PICKER_KINDS) {
			pk := PHRASE_PICKER_KINDS[i]
			pr := rects.phrase_btns[i]
			selected := popup.cur_phrase == pk
			hovered := popup.hovered_style == i
			bg :=
				selected ? [4]f32{0.22, 0.46, 0.82, 1.0} : (hovered ? [4]f32{0.26, 0.30, 0.36, 1.0} : [4]f32{0.19, 0.21, 0.25, 1.0})
			border :=
				hovered ? [4]f32{0.96, 0.74, 0.24, 1.0} : (selected ? [4]f32{0.44, 0.70, 1.0, 1.0} : [4]f32{0.29, 0.32, 0.37, 1.0})
			fg :=
				(selected || hovered) ? [4]f32{0.99, 0.99, 1.0, 1.0} : [4]f32{0.88, 0.91, 0.96, 1.0}
			layer.draw_rect(l, pr, bg)
			layer.draw_rect_outline(l, pr, hovered ? 1.4 : 1.0, border)
			layer.draw_phrase_icon(l, &fonts.music, &fonts.italic, pk, pr, fg, false)
		}
		if popup.has_sel_actions {
			draw_popup_btn(l, text_atlas, "Draw on Staff", rects.btn_apply, false)
			draw_popup_btn(l, text_atlas, "Clear Range", rects.btn_reset, false)
		}
		else {
			draw_popup_btn(l, text_atlas, "Exit Slur Tool", rects.btn_reset, false)
		}
		return
	}

	if popup.mode == .Articulation_Picker {
		shown_art := popup.cur_articulation != .None ? popup.cur_articulation : .Accent
		if popup.hovered_style >= 0 && popup.hovered_style < len(ARTICULATION_PICKER_KINDS) {
			shown_art = ARTICULATION_PICKER_KINDS[popup.hovered_style]
		}
		sub_label :=
			(popup.hovered_style < 0 && popup.cur_articulation == .None) ? "None (Click a symbol to select)" : theory.articulation_label(shown_art)
		layer.draw_text(
			l,
			text_atlas,
			sub_label,
			c.x + 10.0,
			c.y + 39.0,
			11.0,
			popup.hovered_style >= 0 ? [4]f32{0.98, 0.80, 0.34, 1.0} : [4]f32{0.68, 0.74, 0.82, 1.0},
		)
		for i in 0 ..< len(ARTICULATION_PICKER_KINDS) {
			ak := ARTICULATION_PICKER_KINDS[i]
			ar := rects.artic_btns[i]
			selected := popup.cur_articulation == ak
			hovered := popup.hovered_style == i
			bg :=
				selected ? [4]f32{0.22, 0.46, 0.82, 1.0} : (hovered ? [4]f32{0.26, 0.30, 0.36, 1.0} : [4]f32{0.19, 0.21, 0.25, 1.0})
			border :=
				hovered ? [4]f32{0.96, 0.74, 0.24, 1.0} : (selected ? [4]f32{0.44, 0.70, 1.0, 1.0} : [4]f32{0.29, 0.32, 0.37, 1.0})
			fg :=
				(selected || hovered) ? [4]f32{0.99, 0.99, 1.0, 1.0} : [4]f32{0.88, 0.91, 0.96, 1.0}
			layer.draw_rect(l, ar, bg)
			layer.draw_rect_outline(l, ar, hovered ? 1.4 : 1.0, border)
			layer.draw_articulation_icon(l, &fonts.music, ak, ar, fg, false)
		}
		if popup.has_sel_actions {
			draw_popup_btn(l, text_atlas, "Stamp on Notes", rects.btn_apply, false)
			draw_popup_btn(l, text_atlas, "Clear Range", rects.btn_reset, false)
		}
		else {
			draw_popup_btn(
				l,
				text_atlas,
				"None / Clear Articulation",
				rects.btn_reset,
				popup.cur_articulation == .None,
			)
		}
		return
	}

	if popup.mode == .Dynamic_Picker {
		shown_dyn := popup.cur_dynamic != .None ? popup.cur_dynamic : .MF
		if popup.hovered_style >= 0 && popup.hovered_style < len(DYNAMIC_PICKER_KINDS) {
			shown_dyn = DYNAMIC_PICKER_KINDS[popup.hovered_style]
		}
		layer.draw_text(
			l,
			text_atlas,
			theory.dynamic_label(shown_dyn),
			c.x + 10.0,
			c.y + 39.0,
			11.0,
			popup.hovered_style >= 0 ? [4]f32{0.98, 0.80, 0.34, 1.0} : [4]f32{0.68, 0.74, 0.82, 1.0},
		)
		for i in 0 ..< len(DYNAMIC_PICKER_KINDS) {
			dk := DYNAMIC_PICKER_KINDS[i]
			dr := rects.dyn_btns[i]
			selected := popup.cur_dynamic == dk
			hovered := popup.hovered_style == i
			bg :=
				selected ? [4]f32{0.22, 0.46, 0.82, 1.0} : (hovered ? [4]f32{0.26, 0.30, 0.36, 1.0} : [4]f32{0.19, 0.21, 0.25, 1.0})
			border :=
				hovered ? [4]f32{0.96, 0.74, 0.24, 1.0} : (selected ? [4]f32{0.44, 0.70, 1.0, 1.0} : [4]f32{0.29, 0.32, 0.37, 1.0})
			fg :=
				(selected || hovered) ? [4]f32{0.99, 0.99, 1.0, 1.0} : [4]f32{0.88, 0.91, 0.96, 1.0}
			layer.draw_rect(l, dr, bg)
			layer.draw_rect_outline(l, dr, hovered ? 1.4 : 1.0, border)
			layer.draw_dynamic_icon(l, &fonts.music, &fonts.italic, dk, dr, fg)
		}
		if popup.has_sel_actions {
			draw_popup_btn(l, text_atlas, "Place on Notes", rects.btn_apply, false)
			draw_popup_btn(l, text_atlas, "Clear Range", rects.btn_reset, false)
		}
		return
	}

	shown_style :=
		popup.hovered_style >= 0 && popup.hovered_style < len(theory.Barline_Style) ? theory.Barline_Style(popup.hovered_style) : popup.cur_style

	if popup.style_only {
		layer.draw_text(
			l,
			text_atlas,
			theory.barline_style_label(shown_style),
			c.x + 10.0,
			c.y + 39.0,
			11.0,
			popup.hovered_style >= 0 ? [4]f32{0.98, 0.80, 0.34, 1.0} : [4]f32{0.68, 0.74, 0.82, 1.0},
		)
		draw_style_picker_grid(l, popup, &rects)
		return
	}

	info_buf: [80]u8
	info_str: string
	if popup.mode == .Tempo_Value {
		info_str = fmt.bprintf(
			info_buf[:],
			"Quarter-Note BPM: %.0f | %.0f..%.0f BPM",
			popup.cur_val,
			popup.min_val,
			popup.max_val,
		)
	}
	else if popup.is_offset_xy {
		if len(popup.unit_label) > 0 && !popup.has_y {
			info_str = fmt.bprintf(
				info_buf[:],
				"%s: %+.1f pt | %.1f..%.1f pt",
				popup.unit_label,
				popup.cur_val,
				popup.min_val,
				popup.max_val,
			)
		}
		else {
			info_str = fmt.bprintf(
				info_buf[:],
				popup.has_y ? "X Offset: %+.1f pt | %.1f..%.1f pt" : "Arch Offset: %+.1f pt (+down) | %.1f..%.1f pt",
				popup.cur_val,
				popup.min_val,
				popup.max_val,
			)
		}
	}
	else {
		delta := popup.cur_val - popup.default_val
		lbl := len(popup.unit_label) > 0 ? popup.unit_label : "X"
		info_str = fmt.bprintf(
			info_buf[:],
			"%s: %.1f (%+.1f) | %.1f..%.1f pt",
			lbl,
			popup.cur_val,
			delta,
			popup.min_val,
			popup.max_val,
		)
	}
	layer.draw_text(l, text_atlas, info_str, c.x + 10.0, c.y + 39.0, 10.5, {0.68, 0.73, 0.80, 1.0})

	x_focused := !(popup.has_y && popup.focus_y)
	draw_popup_input_box(
		l,
		text_atlas,
		rects.input,
		layer.text_buf_str(&popup.input),
		popup.caret,
		popup.sel_anchor,
		x_focused,
	)
	draw_popup_btn(l, text_atlas, "-", rects.btn_dec, false)
	draw_popup_btn(l, text_atlas, "+", rects.btn_inc, false)

	if popup.has_y {
		info_y_buf: [80]u8
		info_y_str: string
		if popup.is_offset_xy {
			info_y_str = fmt.bprintf(
				info_y_buf[:],
				"Y Offset: %+.1f pt (+down) | %.1f..%.1f pt",
				popup.cur_val_y,
				popup.min_val_y,
				popup.max_val_y,
			)
		}
		else {
			delta_y := popup.cur_val_y - popup.default_val_y
			info_y_str = fmt.bprintf(
				info_y_buf[:],
				"Y: %.1f (%+.1f) | %.1f..%.1f pt",
				popup.cur_val_y,
				delta_y,
				popup.min_val_y,
				popup.max_val_y,
			)
		}
		layer.draw_text(
			l,
			text_atlas,
			info_y_str,
			c.x + 10.0,
			c.y + 89.0,
			10.5,
			{0.68, 0.73, 0.80, 1.0},
		)
		draw_popup_input_box(
			l,
			text_atlas,
			rects.input_y,
			layer.text_buf_str(&popup.input_y),
			popup.caret_y,
			popup.sel_anchor_y,
			popup.focus_y,
		)
		draw_popup_btn(l, text_atlas, "-", rects.btn_dec_y, false)
		draw_popup_btn(l, text_atlas, "+", rects.btn_inc_y, false)
	}
	if popup.has_styles {
		style_buf: [64]u8
		style_str := fmt.bprintf(
			style_buf[:],
			"Style: %s",
			theory.barline_style_label(shown_style),
		)
		layer.draw_text(
			l,
			text_atlas,
			style_str,
			c.x + 10.0,
			c.y + 92.0,
			10.5,
			popup.hovered_style >= 0 ? [4]f32{0.98, 0.80, 0.34, 1.0} : [4]f32{0.68, 0.73, 0.80, 1.0},
		)
		draw_style_picker_grid(l, popup, &rects)
	}
	draw_popup_btn(l, text_atlas, "Apply", rects.btn_apply, true)
	draw_popup_btn(l, text_atlas, "Reset", rects.btn_reset, false)
	draw_popup_btn(l, text_atlas, "Cancel", rects.btn_cancel, false)
}