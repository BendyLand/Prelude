package visuals

import "layer"
import "score"
import "theory"

@(private = "package")
draw_toolbar_row2 :: proc(
	l: ^layer.Layer,
	s: ^score.Score,
	fonts: ^layer.Fonts,
	tool: score.Editor_Tool,
	sel: score.Selection,
	barline_picker_open: bool,
	dynamics_picker_open: bool,
	artic_picker_open: bool,
	phrase_picker_open: bool,
	rehearsal_picker_open: bool = false,
	transpose_picker_open: bool = false,
	sig_picker_open: bool = false,
) {
	atlas := &fonts.music
	text_atlas := &fonts.text

	bg_idle := [4]f32{0.20, 0.22, 0.25, 1.0}
	bg_active := [4]f32{0.22, 0.46, 0.82, 1.0}
	bg_armed := [4]f32{0.25, 0.32, 0.42, 1.0}
	fg_idle := [4]f32{0.82, 0.84, 0.88, 1.0}
	fg_active := [4]f32{0.98, 0.99, 1.0, 1.0}
	divider_col := [4]f32{0.28, 0.30, 0.34, 1.0}
	icon_space: f32 = 3.4

	_, sel_wp, sel_act_alter, sel_dur, _, has_sel_note := score.selected_note_info(
		s,
		tool.sel_note,
	)
	note_sel_active := tool.mode == .Note_Select && has_sel_note
	sel_dur_kind: theory.Note_Kind = .Quarter
	sel_dur_dots := 0
	if note_sel_active {
		sel_dur_kind, sel_dur_dots = theory.classify_duration(sel_dur)
	}

	// 6 Note Duration buttons
	for i in 0 ..< 6 {
		kind := theory.Note_Kind(i)
		bx := BTN_NOTES_X0 + f32(i) * BTN_STEP_X
		active := tool.mode == .Note_Entry && tool.duration == kind
		armed := note_sel_active && sel_dur_kind == kind
		layer.draw_rect(
			l,
			bx,
			BTN_ROW2_Y,
			BTN_SIZE,
			BTN_SIZE,
			active ? bg_active : (armed ? bg_armed : bg_idle),
		)
		fg := (active || armed) ? fg_active : fg_idle
		ncx := bx + BTN_SIZE * 0.5
		ncy := kind == .Whole ? (BTN_ROW2_Y + BTN_SIZE * 0.5) : (BTN_ROW2_Y + 19.5)
		layer.draw_note_symbol(l, atlas, kind, true, ncx, ncy, icon_space, fg)
	}

	// Rest Toggle button
	rest_active := tool.mode == .Note_Entry && tool.is_rest
	rest_armed := tool.mode != .Note_Entry && tool.mode != .Note_Select && tool.is_rest
	rest_bg := rest_active ? bg_active : (rest_armed ? bg_armed : bg_idle)
	layer.draw_rect(l, BTN_REST_X, BTN_ROW2_Y, BTN_SIZE, BTN_SIZE, rest_bg)
	rest_em := icon_space * 4.2
	rw := layer.glyph_advance(atlas, theory.SMUFL_REST_QUARTER, rest_em)
	layer.draw_glyph(
		l,
		atlas,
		theory.SMUFL_REST_QUARTER,
		BTN_REST_X + (BTN_SIZE - rw) * 0.5,
		BTN_ROW2_Y + BTN_SIZE * 0.5,
		rest_em,
		rest_active ? fg_active : fg_idle,
	)

	// Augmentation Dot Toggle button
	dot_active := tool.mode == .Note_Entry && tool.is_dotted
	dot_armed :=
		(note_sel_active && sel_dur_dots > 0) ||
		(tool.mode != .Note_Entry && tool.mode != .Note_Select && tool.is_dotted)
	dot_bg := dot_active ? bg_active : (dot_armed ? bg_armed : bg_idle)
	layer.draw_rect(l, BTN_DOT_X, BTN_ROW2_Y, BTN_SIZE, BTN_SIZE, dot_bg)
	layer.draw_glyph_centered(
		l,
		atlas,
		theory.SMUFL_AUGMENTATION_DOT,
		BTN_DOT_X + BTN_SIZE * 0.5,
		BTN_ROW2_Y + BTN_SIZE * 0.5,
		54.0,
		(dot_active || (note_sel_active && sel_dur_dots > 0)) ? fg_active : fg_idle,
	)

	// Tie Toggle button
	sel_tie_start, sel_tie_end := score.selected_note_tie_state(s, tool.sel_note)
	sel_range_tied := score.selection_tie_preview(s, sel)
	tie_active :=
		(note_sel_active && (sel_tie_start || sel_tie_end)) ||
		(tool.mode == .Note_Entry && tool.is_tied && !tool.is_rest)
	tie_armed := !tie_active && (sel_range_tied || (tool.mode != .Note_Select && tool.is_tied))
	tie_bg := tie_active ? bg_active : (tie_armed ? bg_armed : bg_idle)
	tie_col := (tie_active || tie_armed) ? fg_active : fg_idle
	layer.draw_rect(l, BTN_TIE_X, BTN_ROW2_Y, BTN_SIZE, BTN_SIZE, tie_bg)
	layer.draw_tie_icon(l, atlas, {BTN_TIE_X, BTN_ROW2_Y, BTN_SIZE, BTN_SIZE}, tie_col)

	// Grace Note Mode Toggle button
	sel_is_grace, sel_grace_anchor := score.selected_note_grace_state(s, tool.sel_note)
	grace_active := tool.mode == .Note_Entry && tool.is_grace && !tool.is_rest
	grace_armed :=
		!grace_active &&
		((note_sel_active && sel_is_grace) || (tool.mode != .Note_Select && tool.is_grace))
	grace_bg := grace_active ? bg_active : (grace_armed ? bg_armed : bg_idle)
	grace_col := (grace_active || grace_armed) ? fg_active : fg_idle
	show_grace_anchor :=
		(note_sel_active && sel_is_grace) ? (sel_grace_anchor != .None) : (!tool.grace_free)
	layer.draw_rect(l, BTN_GRACE_X, BTN_ROW2_Y, BTN_SIZE, BTN_SIZE, grace_bg)
	layer.draw_grace_icon(
		l,
		atlas,
		{BTN_GRACE_X, BTN_ROW2_Y, BTN_SIZE, BTN_SIZE},
		grace_col,
		show_grace_anchor,
	)

	// Flip Beam Direction button
	sn_beamed, sn_beam_up, sn_beam_ov := score.selected_note_beam_state(s, tool.sel_note)
	sel_has_beam, sel_beam_up, sel_beam_ov := score.selection_beam_state(s, sel)
	beam_active := note_sel_active && sn_beamed && sn_beam_ov
	beam_armed :=
		!beam_active &&
		((note_sel_active && sn_beamed) || (tool.mode == .Select && sel.active && sel_beam_ov))
	shown_beam_up :=
		(note_sel_active && sn_beamed) ? sn_beam_up : ((tool.mode == .Select && sel_has_beam) ? sel_beam_up : true)
	beam_bg := beam_active ? bg_active : (beam_armed ? bg_armed : bg_idle)
	beam_col := (beam_active || beam_armed) ? fg_active : fg_idle
	layer.draw_rect(l, BTN_FLIP_BEAM_X, BTN_ROW2_Y, BTN_SIZE, BTN_SIZE, beam_bg)
	layer.draw_flip_beam_icon(
		l,
		atlas,
		{BTN_FLIP_BEAM_X, BTN_ROW2_Y, BTN_SIZE, BTN_SIZE},
		beam_col,
		shown_beam_up,
	)
	layer.draw_rect(
		l,
		BTN_FLIP_BEAM_X + BTN_SIZE + BTN_DIVIDER_DX,
		BTN_ROW2_Y + 4.0,
		1.0,
		BTN_SIZE - 8.0,
		divider_col,
	)

	// 3 Accidental Override buttons
	acc_modes := [3]theory.Accidental_Override{.Flat, .Natural, .Sharp}
	acc_glyphs := [3]rune {
		theory.SMUFL_ACCIDENTAL_FLAT,
		theory.SMUFL_ACCIDENTAL_NATURAL,
		theory.SMUFL_ACCIDENTAL_SHARP,
	}
	acc_y_offs := [3]f32{2.0, 0.0, 0.0}
	acc_em := icon_space * 4.4
	for mode, i in acc_modes {
		bx := BTN_ACC_X0 + f32(i) * BTN_STEP_X
		sel_note_acc_match := false
		if note_sel_active {
			switch mode {
			case .None:
			case .Flat:
				sel_note_acc_match = sel_wp.alter < 0
			case .Natural:
				sel_note_acc_match = sel_wp.alter == 0 && sel_act_alter != 0
			case .Sharp:
				sel_note_acc_match = sel_wp.alter > 0
			}
		}
		active :=
			sel_note_acc_match ||
			(tool.mode == .Note_Entry && tool.accidental == mode && !tool.is_rest)
		armed := !note_sel_active && tool.accidental == mode && !active
		layer.draw_rect(
			l,
			bx,
			BTN_ROW2_Y,
			BTN_SIZE,
			BTN_SIZE,
			active ? bg_active : (armed ? bg_armed : bg_idle),
		)
		cp := acc_glyphs[i]
		aw := layer.glyph_advance(atlas, cp, acc_em)
		layer.draw_glyph(
			l,
			atlas,
			cp,
			bx + (BTN_SIZE - aw) * 0.5,
			BTN_ROW2_Y + BTN_SIZE * 0.5 + acc_y_offs[i],
			acc_em,
			active ? fg_active : fg_idle,
		)
	}
	layer.draw_rect(
		l,
		BTN_ACC_X0 + 2.0 * BTN_STEP_X + BTN_SIZE + BTN_DIVIDER_DX,
		BTN_ROW2_Y + 4.0,
		1.0,
		BTN_SIZE - 8.0,
		divider_col,
	)

	// Articulation Graphical Picker / Symbol Tool button
	sel_note_artic := note_sel_active ? score.selected_note_articulation(s, tool.sel_note) : .None
	sel_range_artic := score.selection_articulation_preview(s, sel)
	artic_mode_active :=
		tool.mode == .Articulation ||
		artic_picker_open ||
		(tool.mode == .Note_Entry && tool.articulation != .None && !tool.is_rest)
	shown_artic: theory.Articulation_Kind = .Accent
	if tool.mode == .Articulation && tool.artic_kind != .None {
		shown_artic = tool.artic_kind
	}
	else if note_sel_active && sel_note_artic != .None {
		shown_artic = sel_note_artic
	}
	else if tool.mode == .Note_Entry && tool.articulation != .None {
		shown_artic = tool.articulation
	}
	else if sel_range_artic != .None {
		shown_artic = sel_range_artic
	}
	else if tool.artic_kind != .None {
		shown_artic = tool.artic_kind
	}
	artic_armed :=
		!artic_mode_active &&
		((note_sel_active && sel_note_artic != .None) ||
				sel_range_artic != .None ||
				tool.articulation != .None)
	artic_bg := artic_mode_active ? bg_active : (artic_armed ? bg_armed : bg_idle)
	artic_col := (artic_mode_active || artic_armed) ? fg_active : fg_idle
	layer.draw_rect(l, BTN_ARTIC_X, BTN_ROW2_Y, BTN_SIZE, BTN_SIZE, artic_bg)
	layer.draw_articulation_icon(
		l,
		atlas,
		shown_artic,
		{BTN_ARTIC_X, BTN_ROW2_Y, BTN_SIZE, BTN_SIZE},
		artic_col,
		true,
	)
	atri_x := BTN_ARTIC_X + BTN_SIZE - 6.5
	atri_y := BTN_ROW2_Y + BTN_SIZE - 5.5
	layer.draw_rect(l, atri_x - 1.5, atri_y, 5.0, 1.2, artic_col)
	layer.draw_rect(l, atri_x - 0.5, atri_y + 1.2, 3.0, 1.2, artic_col)
	layer.draw_rect(l, atri_x + 0.5, atri_y + 2.4, 1.0, 1.2, artic_col)

	// Slur & Portamento Graphical Picker / Tool button
	phrase_mode_active := tool.mode == .Phrase || phrase_picker_open
	sel_phrase := score.selection_phrase_preview(s, sel)
	shown_phrase: theory.Phrase_Kind = .Slur
	if tool.mode == .Phrase && tool.phrase_kind != .None {
		shown_phrase = tool.phrase_kind
	}
	else if sel_phrase != .None {
		shown_phrase = sel_phrase
	}
	else if tool.phrase_kind != .None {
		shown_phrase = tool.phrase_kind
	}
	phrase_armed := !phrase_mode_active && sel_phrase != .None
	phrase_bg := phrase_mode_active ? bg_active : (phrase_armed ? bg_armed : bg_idle)
	phrase_col := (phrase_mode_active || phrase_armed) ? fg_active : fg_idle
	layer.draw_rect(l, BTN_PHRASE_X, BTN_ROW2_Y, BTN_SIZE, BTN_SIZE, phrase_bg)
	layer.draw_phrase_icon(
		l,
		atlas,
		&fonts.italic,
		shown_phrase,
		{BTN_PHRASE_X, BTN_ROW2_Y, BTN_SIZE, BTN_SIZE},
		phrase_col,
		true,
	)
	shtri_x := BTN_PHRASE_X + BTN_SIZE - 6.5
	shtri_y := BTN_ROW2_Y + BTN_SIZE - 5.5
	layer.draw_rect(l, shtri_x - 1.5, shtri_y, 5.0, 1.2, phrase_col)
	layer.draw_rect(l, shtri_x - 0.5, shtri_y + 1.2, 3.0, 1.2, phrase_col)
	layer.draw_rect(l, shtri_x + 0.5, shtri_y + 2.4, 1.0, 1.2, phrase_col)

	// Dynamics Graphical Picker / Symbol Tool button
	dyn_mode_active := tool.mode == .Dynamics || dynamics_picker_open
	sel_dyn := score.selection_dynamic_preview(s, sel)
	shown_dyn: theory.Dynamic_Kind = .F
	if tool.mode == .Dynamics && tool.dyn_kind != .None {
		shown_dyn = tool.dyn_kind
	}
	else if sel_dyn != .None {
		shown_dyn = sel_dyn
	}
	else if tool.dyn_kind != .None {
		shown_dyn = tool.dyn_kind
	}
	dyn_armed := !dyn_mode_active && sel_dyn != .None
	dyn_bg := dyn_mode_active ? bg_active : (dyn_armed ? bg_armed : bg_idle)
	dyn_col := (dyn_mode_active || dyn_armed) ? fg_active : fg_idle
	layer.draw_rect(l, BTN_DYNAMICS_X, BTN_ROW2_Y, BTN_SIZE, BTN_SIZE, dyn_bg)
	if theory.dynamic_is_hairpin(shown_dyn) {
		layer.draw_hairpin(
			l,
			shown_dyn == .Hairpin_Dim,
			BTN_DYNAMICS_X + 5.0,
			BTN_DYNAMICS_X + BTN_SIZE - 8.0,
			BTN_ROW2_Y + BTN_SIZE * 0.5,
			0.0,
			4.2,
			1.4,
			dyn_col,
		)
	}
	else {
		dyn_cp, has_dcp := theory.dynamic_glyph(shown_dyn)
		if !has_dcp {
			dyn_cp = theory.SMUFL_DYNAMIC_FORTE
		}
		layer.draw_glyph_centered(
			l,
			atlas,
			dyn_cp,
			BTN_DYNAMICS_X + BTN_SIZE * 0.5 - 1.5,
			BTN_ROW2_Y + BTN_SIZE * 0.5,
			(shown_dyn == .PPP || shown_dyn == .FFF) ? 18.0 : 23.0,
			dyn_col,
		)
	}
	dtri_x := BTN_DYNAMICS_X + BTN_SIZE - 6.5
	dtri_y := BTN_ROW2_Y + BTN_SIZE - 5.5
	layer.draw_rect(l, dtri_x - 1.5, dtri_y, 5.0, 1.2, dyn_col)
	layer.draw_rect(l, dtri_x - 0.5, dtri_y + 1.2, 3.0, 1.2, dyn_col)
	layer.draw_rect(l, dtri_x + 0.5, dtri_y + 2.4, 1.0, 1.2, dyn_col)

	// Barline Style Graphical Picker button
	cur_bar_style := score.selection_barline_preview(s, sel)
	bar_styled := sel.active && cur_bar_style != .Single_Thin
	bar_bg := barline_picker_open ? bg_active : (bar_styled ? bg_armed : bg_idle)
	bar_col := (barline_picker_open || bar_styled) ? fg_active : fg_idle
	layer.draw_rect(l, BTN_BARLINE_X, BTN_ROW2_Y, BTN_SIZE, BTN_SIZE, bar_bg)
	for line_i in 0 ..< 3 {
		ly := BTN_ROW2_Y + 8.0 + f32(line_i) * 4.5
		layer.draw_rect(
			l,
			BTN_BARLINE_X + 4.5,
			ly,
			BTN_SIZE - 11.0,
			1.0,
			{bar_col.r, bar_col.g, bar_col.b, bar_col.a * 0.28},
		)
	}
	layer.draw_barline_icon(
		l,
		cur_bar_style,
		BTN_BARLINE_X + BTN_SIZE * 0.5 - 1.5,
		BTN_ROW2_Y + 6.0,
		BTN_SIZE - 14.0,
		bar_col,
	)
	tri_x := BTN_BARLINE_X + BTN_SIZE - 6.5
	tri_y := BTN_ROW2_Y + BTN_SIZE - 5.5
	layer.draw_rect(l, tri_x - 1.5, tri_y, 5.0, 1.2, bar_col)
	layer.draw_rect(l, tri_x - 0.5, tri_y + 1.2, 3.0, 1.2, bar_col)
	layer.draw_rect(l, tri_x + 0.5, tri_y + 2.4, 1.0, 1.2, bar_col)

	// Measure Numbers & Boxed Rehearsal Marks Picker / Tool button
	reh_mode_active := tool.mode == .Rehearsal || rehearsal_picker_open
	sel_reh_idx := -1
	if sel.active {
		if found_idx, found_ok := score.find_rehearsal_mark_at_measure(s, sel.start_measure);
		   found_ok {
			sel_reh_idx = found_idx
		}
	}
	reh_armed := !reh_mode_active && (sel_reh_idx >= 0 || s.measure_numbers != .Print)
	reh_bg := reh_mode_active ? bg_active : (reh_armed ? bg_armed : bg_idle)
	reh_col := (reh_mode_active || reh_armed) ? fg_active : fg_idle
	layer.draw_rect(l, BTN_REHEARSAL_X, BTN_ROW2_Y, BTN_SIZE, BTN_SIZE, reh_bg)

	reh_box := layer.Rect{BTN_REHEARSAL_X + 5.0, BTN_ROW2_Y + 5.0, 15.5, 15.5}
	layer.draw_rect_outline(l, reh_box, 1.4, reh_col)
	reh_lbl_buf: [8]u8
	reh_icon_lbl := "A"
	if sel_reh_idx >= 0 {
		full_buf: [32]u8
		ftxt := score.format_rehearsal_mark_text(s, sel_reh_idx, full_buf[:])
		if len(ftxt) > 0 {
			n_ch := min(len(ftxt), 2)
			copy(reh_lbl_buf[:n_ch], ftxt[:n_ch])
			reh_icon_lbl = string(reh_lbl_buf[:n_ch])
		}
	}
	else if tool.rehearsal_kind == .Measure_Number ||
	   (tool.rehearsal_kind == .None && s.measure_numbers != .Off) {
		reh_icon_lbl = tool.mode == .Rehearsal && tool.rehearsal_kind == .Letter ? "A" : "1"
		if tool.rehearsal_kind == .Letter {
			reh_icon_lbl = "A"
		}
	}
	reh_bold := layer.resolve_text_atlas(fonts, .Sans, true, false)
	reh_em: f32 = len(reh_icon_lbl) > 1 ? 8.8 : 10.6
	layer.draw_text_centered(l, reh_bold, reh_icon_lbl, reh_box, reh_em, reh_col)

	rtri_x := BTN_REHEARSAL_X + BTN_SIZE - 6.0
	rtri_y := BTN_ROW2_Y + BTN_SIZE - 5.5
	layer.draw_rect(l, rtri_x - 1.5, rtri_y, 5.0, 1.2, reh_col)
	layer.draw_rect(l, rtri_x - 0.5, rtri_y + 1.2, 3.0, 1.2, reh_col)
	layer.draw_rect(l, rtri_x + 0.5, rtri_y + 2.4, 1.0, 1.2, reh_col)

	// Time & Key Signature Picker button
	sig_m := sel.active ? clamp(sel.start_measure, 0, max(0, score.measure_count(s) - 1)) : 0
	sig_meta := score.measure_meta_at(s, sig_m)
	sig_has_change := sel.active && score.measure_has_signature_change(s, sig_m)
	sig_bg := sig_picker_open ? bg_active : (sig_has_change ? bg_armed : bg_idle)
	sig_col := (sig_picker_open || sig_has_change) ? fg_active : fg_idle
	layer.draw_rect(l, BTN_TIME_KEY_X, BTN_ROW2_Y, BTN_SIZE, BTN_SIZE, sig_bg)

	eff_ts := (sig_meta.time_sig.num > 0 && sig_meta.time_sig.den > 0) ? sig_meta.time_sig : theory.Rational{4, 4}
	layer.draw_time_num(l, atlas, eff_ts.num, BTN_TIME_KEY_X + 8.5, BTN_ROW2_Y + 9.2, 17.5, sig_col)
	layer.draw_time_num(l, atlas, eff_ts.den, BTN_TIME_KEY_X + 8.5, BTN_ROW2_Y + 18.8, 17.5, sig_col)
	key_acc_cp := sig_meta.key_sig < 0 ? theory.SMUFL_ACCIDENTAL_FLAT : theory.SMUFL_ACCIDENTAL_SHARP
	layer.draw_glyph_centered(
		l,
		atlas,
		key_acc_cp,
		BTN_TIME_KEY_X + 19.2,
		BTN_ROW2_Y + 11.8,
		15.5,
		sig_col,
	)
	ktri_x := BTN_TIME_KEY_X + BTN_SIZE - 6.0
	ktri_y := BTN_ROW2_Y + BTN_SIZE - 5.5
	layer.draw_rect(l, ktri_x - 1.5, ktri_y, 5.0, 1.2, sig_col)
	layer.draw_rect(l, ktri_x - 0.5, ktri_y + 1.2, 3.0, 1.2, sig_col)
	layer.draw_rect(l, ktri_x + 0.5, ktri_y + 2.4, 1.0, 1.2, sig_col)
	layer.draw_rect(
		l,
		BTN_TIME_KEY_X + BTN_SIZE + BTN_DIVIDER_DX,
		BTN_ROW2_Y + 4.0,
		1.0,
		BTN_SIZE - 8.0,
		divider_col,
	)

	// Concert Pitch / Transposed View toggle button
	transposed_view := !s.concert_pitch
	layer.draw_rect(
		l,
		BTN_TRANSPOSE_X,
		BTN_ROW2_Y,
		BTN_SIZE,
		BTN_SIZE,
		transposed_view ? bg_active : bg_idle,
	)
	if transposed_view {
		b_em: f32 = 13.5
		flat_em := icon_space * 3.8
		bw := layer.measure_text(text_atlas, "B", b_em)
		fw := layer.glyph_advance(atlas, theory.SMUFL_ACCIDENTAL_FLAT, flat_em)
		total_w := bw + 0.5 + fw
		tx := BTN_TRANSPOSE_X + (BTN_SIZE - total_w) * 0.5
		ty := layer.text_baseline_in_rect(text_atlas, BTN_ROW2_Y, BTN_SIZE, b_em)
		layer.draw_text(l, text_atlas, "B", tx, ty, b_em, fg_active)
		layer.draw_glyph(
			l,
			atlas,
			theory.SMUFL_ACCIDENTAL_FLAT,
			tx + bw + 0.5,
			ty - 2.5,
			flat_em,
			fg_active,
		)
	}
	else {
		layer.draw_text_centered(
			l,
			text_atlas,
			"C",
			{BTN_TRANSPOSE_X, BTN_ROW2_Y, BTN_SIZE, BTN_SIZE},
			13.5,
			fg_idle,
		)
	}

	// Range / Interval Transpose Picker button
	tr_has_target := (sel.active && tool.mode == .Select) || note_sel_active
	tr_bg := transpose_picker_open ? bg_active : (tr_has_target ? bg_armed : bg_idle)
	tr_col := (transpose_picker_open || tr_has_target) ? fg_active : fg_idle
	layer.draw_rect(l, BTN_RANGE_TRANSPOSE_X, BTN_ROW2_Y, BTN_SIZE, BTN_SIZE, tr_bg)
	layer.draw_note_symbol(
		l,
		atlas,
		.Quarter,
		true,
		BTN_RANGE_TRANSPOSE_X + 8.5,
		BTN_ROW2_Y + 18.8,
		2.30,
		tr_col,
	)
	ax := BTN_RANGE_TRANSPOSE_X + 17.5
	layer.draw_rect(l, ax - 0.7, BTN_ROW2_Y + 7.2, 1.4, 12.2, tr_col)
	layer.draw_line(l, ax, BTN_ROW2_Y + 6.4, ax - 3.0, BTN_ROW2_Y + 9.6, 1.4, tr_col)
	layer.draw_line(l, ax, BTN_ROW2_Y + 6.4, ax + 3.0, BTN_ROW2_Y + 9.6, 1.4, tr_col)
	layer.draw_line(l, ax, BTN_ROW2_Y + 20.2, ax - 3.0, BTN_ROW2_Y + 17.0, 1.4, tr_col)
	layer.draw_line(l, ax, BTN_ROW2_Y + 20.2, ax + 3.0, BTN_ROW2_Y + 17.0, 1.4, tr_col)

	ttri_x := BTN_RANGE_TRANSPOSE_X + BTN_SIZE - 5.5
	ttri_y := BTN_ROW2_Y + BTN_SIZE - 5.5
	layer.draw_rect(l, ttri_x - 1.5, ttri_y, 5.0, 1.2, tr_col)
	layer.draw_rect(l, ttri_x - 0.5, ttri_y + 1.2, 3.0, 1.2, tr_col)
	layer.draw_rect(l, ttri_x + 0.5, ttri_y + 2.4, 1.0, 1.2, tr_col)
}
