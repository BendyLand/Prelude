package visuals

import "core:fmt"
import "layer"
import "score"
import "theory"

draw_toolbar :: proc(
	l: ^layer.Layer,
	s: ^score.Score,
	layout: ^score.Score_Layout,
	fonts: ^layer.Fonts,
	tool: score.Editor_Tool,
	sel: score.Selection,
	is_playing: bool,
	win_w: f32,
	barline_picker_open: bool = false,
	dynamics_picker_open: bool = false,
	artic_picker_open: bool = false,
	can_undo: bool = false,
	can_redo: bool = false,
	parts_picker_open: bool = false,
	phrase_picker_open: bool = false,
	tempo_popup_open: bool = false,
	export_picker_open: bool = false,
	rehearsal_picker_open: bool = false,
	transpose_picker_open: bool = false,
	sig_picker_open: bool = false,
) {
	atlas := &fonts.music
	text_atlas := &fonts.text

	layer.draw_rect(l, 0, 0, win_w, layer.TOOLBAR_H, {0.14, 0.15, 0.17, 0.96})
	layer.draw_rect(l, 0, layer.TOOLBAR_ROW_H, win_w, 1.0, {0.20, 0.22, 0.25, 0.85})
	layer.draw_rect(l, 0, layer.TOOLBAR_H, win_w, 1.0, {0.08, 0.08, 0.10, 1.0})

	bg_idle := [4]f32{0.20, 0.22, 0.25, 1.0}
	bg_active := [4]f32{0.22, 0.46, 0.82, 1.0}
	bg_armed := [4]f32{0.25, 0.32, 0.42, 1.0}
	fg_idle := [4]f32{0.82, 0.84, 0.88, 1.0}
	fg_dim := [4]f32{0.44, 0.46, 0.50, 1.0}
	fg_active := [4]f32{0.98, 0.99, 1.0, 1.0}
	divider_col := [4]f32{0.28, 0.30, 0.34, 1.0}

	// -----------------------------------------------------------------------
	// Row 1: Document, Playback, Edit Tools, Measures, Layout, View & Export
	// -----------------------------------------------------------------------

	// New Score / Setup Wizard button
	layer.draw_rect(l, BTN_NEW_X, BTN_ROW1_Y, BTN_SIZE, BTN_SIZE, bg_idle)
	npx := BTN_NEW_X + 8.0
	npy := BTN_ROW1_Y + 6.0
	layer.draw_rect_outline(l, npx, npy, 12.0, 16.0, 1.5, fg_idle)
	layer.draw_rect(l, npx + 3.5, npy + 7.25, 5.0, 1.5, fg_idle)
	layer.draw_rect(l, npx + 5.25, npy + 5.5, 1.5, 5.0, fg_idle)
	layer.draw_rect(
		l,
		BTN_NEW_X + BTN_SIZE + BTN_DIVIDER_DX,
		BTN_ROW1_Y + 4.0,
		1.0,
		BTN_SIZE - 8.0,
		divider_col,
	)

	// Undo / Redo buttons
	undo_col := can_undo ? fg_idle : fg_dim
	layer.draw_rect(l, BTN_UNDO_X, BTN_ROW1_Y, BTN_SIZE, BTN_SIZE, bg_idle)
	ux := BTN_UNDO_X
	uy := BTN_ROW1_Y
	layer.draw_rect(l, ux + 8.0, uy + 10.0, 10.5, 1.6, undo_col)
	layer.draw_line(l, ux + 18.0, uy + 10.8, ux + 20.4, uy + 13.0, 1.6, undo_col)
	layer.draw_rect(l, ux + 19.6, uy + 12.8, 1.6, 4.4, undo_col)
	layer.draw_line(l, ux + 20.4, uy + 17.0, ux + 18.0, uy + 19.2, 1.6, undo_col)
	layer.draw_rect(l, ux + 11.5, uy + 18.4, 7.0, 1.6, undo_col)
	layer.draw_line(l, ux + 7.4, uy + 10.8, ux + 11.4, uy + 7.0, 1.6, undo_col)
	layer.draw_line(l, ux + 7.4, uy + 10.8, ux + 11.4, uy + 14.6, 1.6, undo_col)

	redo_col := can_redo ? fg_idle : fg_dim
	layer.draw_rect(l, BTN_REDO_X, BTN_ROW1_Y, BTN_SIZE, BTN_SIZE, bg_idle)
	rx_b := BTN_REDO_X
	ry_b := BTN_ROW1_Y
	layer.draw_rect(l, rx_b + 9.5, ry_b + 10.0, 10.5, 1.6, redo_col)
	layer.draw_line(l, rx_b + 10.0, ry_b + 10.8, rx_b + 7.6, ry_b + 13.0, 1.6, redo_col)
	layer.draw_rect(l, rx_b + 6.8, ry_b + 12.8, 1.6, 4.4, redo_col)
	layer.draw_line(l, rx_b + 7.6, ry_b + 17.0, rx_b + 10.0, ry_b + 19.2, 1.6, redo_col)
	layer.draw_rect(l, rx_b + 9.5, ry_b + 18.4, 7.0, 1.6, redo_col)
	layer.draw_line(l, rx_b + 20.6, ry_b + 10.8, rx_b + 16.6, ry_b + 7.0, 1.6, redo_col)
	layer.draw_line(l, rx_b + 20.6, ry_b + 10.8, rx_b + 16.6, ry_b + 14.6, 1.6, redo_col)
	layer.draw_rect(
		l,
		BTN_REDO_X + BTN_SIZE + BTN_DIVIDER_DX,
		BTN_ROW1_Y + 4.0,
		1.0,
		BTN_SIZE - 8.0,
		divider_col,
	)

	// Play / Stop button
	layer.draw_rect(
		l,
		BTN_PLAY_X,
		BTN_ROW1_Y,
		BTN_SIZE,
		BTN_SIZE,
		is_playing ? bg_active : bg_idle,
	)
	if is_playing {
		layer.draw_rect(l, BTN_PLAY_X + 9.0, BTN_ROW1_Y + 9.0, 10.0, 10.0, fg_active)
	}
	else {
		for col in 0 ..< 6 {
			half_h := f32(6 - col) * 1.0
			layer.draw_rect(
				l,
				BTN_PLAY_X + 10.0 + f32(col) * 1.6,
				BTN_ROW1_Y + 14.0 - half_h,
				1.7,
				half_h * 2.0,
				fg_idle,
			)
		}
	}
	// Tempo (BPM) button
	cur_bpm, has_explicit_bpm := score.selection_tempo_bpm(s, sel)
	tempo_bg := tempo_popup_open ? bg_active : (has_explicit_bpm ? bg_armed : bg_idle)
	tempo_col := (tempo_popup_open || has_explicit_bpm) ? fg_active : fg_idle
	layer.draw_rect(l, BTN_TEMPO_X, BTN_ROW1_Y, BTN_TEMPO_W, BTN_SIZE, tempo_bg)
	layer.draw_note_symbol(
		l,
		atlas,
		.Quarter,
		true,
		BTN_TEMPO_X + 10.5,
		BTN_ROW1_Y + 19.2,
		2.55,
		tempo_col,
	)
	bpm_buf: [16]u8
	bpm_str := fmt.bprintf(bpm_buf[:], "=%d", int(cur_bpm + 0.5))
	layer.draw_text_clipped(
		l,
		text_atlas,
		bpm_str,
		BTN_TEMPO_X + 17.5,
		layer.text_baseline_in_rect(text_atlas, BTN_ROW1_Y, BTN_SIZE, 10.5),
		BTN_TEMPO_W - 20.5,
		10.5,
		tempo_col,
	)
	layer.draw_rect(
		l,
		BTN_TEMPO_X + BTN_TEMPO_W + BTN_DIVIDER_DX,
		BTN_ROW1_Y + 4.0,
		1.0,
		BTN_SIZE - 8.0,
		divider_col,
	)

	// Select Mode button
	sel_active := tool.mode == .Select
	layer.draw_rect(
		l,
		BTN_SELECT_X,
		BTN_ROW1_Y,
		BTN_SIZE,
		BTN_SIZE,
		sel_active ? bg_active : bg_idle,
	)
	ret_col := sel_active ? fg_active : fg_idle
	rx0 := BTN_SELECT_X + 7.0
	ry0 := BTN_ROW1_Y + 7.0
	rx1 := BTN_SELECT_X + BTN_SIZE - 7.0
	ry1 := BTN_ROW1_Y + BTN_SIZE - 7.0
	arm: f32 = 4.0
	th: f32 = 1.5
	layer.draw_rect(l, rx0, ry0, arm, th, ret_col)
	layer.draw_rect(l, rx0, ry0, th, arm, ret_col)
	layer.draw_rect(l, rx1 - arm, ry0, arm, th, ret_col)
	layer.draw_rect(l, rx1 - th, ry0, th, arm, ret_col)
	layer.draw_rect(l, rx0, ry1 - th, arm, th, ret_col)
	layer.draw_rect(l, rx0, ry1 - arm, th, arm, ret_col)
	layer.draw_rect(l, rx1 - arm, ry1 - th, arm, th, ret_col)
	layer.draw_rect(l, rx1 - th, ry1 - arm, th, arm, ret_col)

	// Reposition Mode button (barline + handle + lateral arrows)
	lay_active := tool.mode == .Layout
	layer.draw_rect(
		l,
		BTN_LAYOUT_X,
		BTN_ROW1_Y,
		BTN_SIZE,
		BTN_SIZE,
		lay_active ? bg_active : bg_idle,
	)
	lay_col := lay_active ? fg_active : fg_idle
	lcx := BTN_LAYOUT_X + BTN_SIZE * 0.5
	layer.draw_rect(l, lcx - 0.75, BTN_ROW1_Y + 8.5, 1.5, 14.0, lay_col)
	layer.draw_rect_outline(l, lcx - 2.5, BTN_ROW1_Y + 4.5, 5.0, 5.0, 1.3, lay_col)
	ay := BTN_ROW1_Y + 15.5
	layer.draw_rect(l, BTN_LAYOUT_X + 5.0, ay - 0.75, 5.5, 1.5, lay_col)
	layer.draw_rect(l, BTN_LAYOUT_X + 5.0, ay - 2.0, 1.5, 4.0, lay_col)
	layer.draw_rect(l, BTN_LAYOUT_X + 6.5, ay - 3.0, 1.5, 6.0, lay_col)
	layer.draw_rect(l, BTN_LAYOUT_X + BTN_SIZE - 10.5, ay - 0.75, 5.5, 1.5, lay_col)
	layer.draw_rect(l, BTN_LAYOUT_X + BTN_SIZE - 6.5, ay - 2.0, 1.5, 4.0, lay_col)
	layer.draw_rect(l, BTN_LAYOUT_X + BTN_SIZE - 8.0, ay - 3.0, 1.5, 6.0, lay_col)

	// Text Tool Mode button (serif 'T' icon)
	txt_active := tool.mode == .Text
	layer.draw_rect(
		l,
		BTN_TEXT_X,
		BTN_ROW1_Y,
		BTN_SIZE,
		BTN_SIZE,
		txt_active ? bg_active : bg_idle,
	)
	txt_col := txt_active ? fg_active : fg_idle
	tcx := BTN_TEXT_X + BTN_SIZE * 0.5
	layer.draw_rect(l, tcx - 6.5, BTN_ROW1_Y + 7.0, 13.0, 1.8, txt_col)
	layer.draw_rect(l, tcx - 6.5, BTN_ROW1_Y + 7.0, 1.6, 3.8, txt_col)
	layer.draw_rect(l, tcx + 4.9, BTN_ROW1_Y + 7.0, 1.6, 3.8, txt_col)
	layer.draw_rect(l, tcx - 1.0, BTN_ROW1_Y + 7.5, 2.0, 13.5, txt_col)
	layer.draw_rect(l, tcx - 3.6, BTN_ROW1_Y + 19.6, 7.2, 1.6, txt_col)

	// Lyrics Tool Mode button (sung notehead + rhythm-locked syllable & hyphen bars)
	lyr_active := tool.mode == .Lyrics
	layer.draw_rect(
		l,
		BTN_LYRICS_X,
		BTN_ROW1_Y,
		BTN_SIZE,
		BTN_SIZE,
		lyr_active ? bg_active : bg_idle,
	)
	lyr_col := lyr_active ? fg_active : fg_idle
	layer.draw_note_symbol(
		l,
		atlas,
		.Eighth,
		true,
		BTN_LYRICS_X + 12.2,
		BTN_ROW1_Y + 15.2,
		2.25,
		lyr_col,
	)
	layer.draw_rect(l, BTN_LYRICS_X + 5.5, BTN_ROW1_Y + 20.2, 8.2, 1.7, lyr_col)
	layer.draw_rect(l, BTN_LYRICS_X + 15.2, BTN_ROW1_Y + 20.4, 2.4, 1.3, lyr_col)
	layer.draw_rect(l, BTN_LYRICS_X + 19.1, BTN_ROW1_Y + 20.2, 3.8, 1.7, lyr_col)

	// Eraser Mode button (angled block eraser + wipe baseline)
	erase_active := tool.mode == .Erase
	bg_eraser := [4]f32{0.78, 0.26, 0.24, 1.0}
	layer.draw_rect(
		l,
		BTN_ERASER_X,
		BTN_ROW1_Y,
		BTN_SIZE,
		BTN_SIZE,
		erase_active ? bg_eraser : bg_idle,
	)
	er_col := erase_active ? fg_active : fg_idle
	ex := BTN_ERASER_X
	ey := BTN_ROW1_Y
	layer.draw_line(l, ex + 14.5, ey + 6.5, ex + 21.5, ey + 13.5, 1.5, er_col)
	layer.draw_line(l, ex + 21.5, ey + 13.5, ex + 13.0, ey + 21.5, 1.5, er_col)
	layer.draw_line(l, ex + 13.0, ey + 21.5, ex + 6.0, ey + 14.5, 1.5, er_col)
	layer.draw_line(l, ex + 6.0, ey + 14.5, ex + 14.5, ey + 6.5, 1.5, er_col)
	layer.draw_line(l, ex + 10.0, ey + 10.8, ex + 17.0, ey + 17.8, 1.4, er_col)
	layer.draw_line(l, ex + 12.2, ey + 8.8, ex + 19.2, ey + 15.8, 2.6, er_col)
	layer.draw_rect(l, ex + 13.5, ey + 20.5, 9.0, 1.5, er_col)
	layer.draw_rect(
		l,
		BTN_ERASER_X + BTN_SIZE + BTN_DIVIDER_DX,
		BTN_ROW1_Y + 4.0,
		1.0,
		BTN_SIZE - 8.0,
		divider_col,
	)

	// Add / Remove Measure buttons
	total_bars := score.measure_count(s)
	add_col := total_bars < score.MAX_MEASURES ? fg_idle : fg_dim
	layer.draw_rect(l, BTN_ADD_BAR_X, BTN_ROW1_Y, BTN_SIZE, BTN_SIZE, bg_idle)
	layer.draw_rect(l, BTN_ADD_BAR_X + 6.0, BTN_ROW1_Y + 7.0, 1.5, 14.0, add_col)
	layer.draw_rect(l, BTN_ADD_BAR_X + 20.5, BTN_ROW1_Y + 7.0, 1.5, 14.0, add_col)
	layer.draw_rect(l, BTN_ADD_BAR_X + 10.5, BTN_ROW1_Y + 13.25, 7.0, 1.5, add_col)
	layer.draw_rect(l, BTN_ADD_BAR_X + 13.25, BTN_ROW1_Y + 10.5, 1.5, 7.0, add_col)

	rem_col := total_bars > 1 ? fg_idle : fg_dim
	layer.draw_rect(l, BTN_REM_BAR_X, BTN_ROW1_Y, BTN_SIZE, BTN_SIZE, bg_idle)
	layer.draw_rect(l, BTN_REM_BAR_X + 6.0, BTN_ROW1_Y + 7.0, 1.5, 14.0, rem_col)
	layer.draw_rect(l, BTN_REM_BAR_X + 20.5, BTN_ROW1_Y + 7.0, 1.5, 14.0, rem_col)
	layer.draw_rect(l, BTN_REM_BAR_X + 10.5, BTN_ROW1_Y + 13.25, 7.0, 1.5, rem_col)
	layer.draw_rect(
		l,
		BTN_REM_BAR_X + BTN_SIZE + BTN_DIVIDER_DX,
		BTN_ROW1_Y + 4.0,
		1.0,
		BTN_SIZE - 8.0,
		divider_col,
	)

	// Layout Management buttons: Push Down, Pull Up, Lock/Unlock System
	can_push := false
	can_pull := false
	sys_locked := false
	paged_view := s.view_mode != .Scroll
	if sel.active && paged_view {
		if sys_idx, ok := score.find_system_index_for_measure(layout, sel.start_measure); ok {
			sys := layout.systems[sys_idx]
			can_push = sel.start_measure > sys.start_measure
			can_pull = sel.start_measure > 0 && sel.start_measure == sys.start_measure
			sys_locked = score.is_system_range_locked(
				score.active_breaks(s),
				sys.start_measure,
				sys.end_measure,
				layout.total_measures,
			)
		}
	}

	layer.draw_rect(l, BTN_PUSH_DOWN_X, BTN_ROW1_Y, BTN_SIZE, BTN_SIZE, bg_idle)
	pd_col := can_push ? fg_idle : fg_dim
	pd_cx := BTN_PUSH_DOWN_X + 14.0
	layer.draw_rect(l, pd_cx - 1.0, BTN_ROW1_Y + 7.0, 2.0, 10.0, pd_col)
	layer.draw_rect(l, pd_cx - 4.0, BTN_ROW1_Y + 14.0, 8.0, 1.5, pd_col)
	layer.draw_rect(l, pd_cx - 2.5, BTN_ROW1_Y + 15.5, 5.0, 1.5, pd_col)
	layer.draw_rect(l, pd_cx - 1.0, BTN_ROW1_Y + 17.0, 2.0, 1.5, pd_col)
	layer.draw_rect(l, BTN_PUSH_DOWN_X + 7.0, BTN_ROW1_Y + 20.5, 14.0, 1.5, pd_col)

	layer.draw_rect(l, BTN_PULL_UP_X, BTN_ROW1_Y, BTN_SIZE, BTN_SIZE, bg_idle)
	pu_col := can_pull ? fg_idle : fg_dim
	pu_cx := BTN_PULL_UP_X + 14.0
	layer.draw_rect(l, BTN_PULL_UP_X + 7.0, BTN_ROW1_Y + 6.0, 14.0, 1.5, pu_col)
	layer.draw_rect(l, pu_cx - 1.0, BTN_ROW1_Y + 11.0, 2.0, 10.0, pu_col)
	layer.draw_rect(l, pu_cx - 4.0, BTN_ROW1_Y + 12.5, 8.0, 1.5, pu_col)
	layer.draw_rect(l, pu_cx - 2.5, BTN_ROW1_Y + 11.0, 5.0, 1.5, pu_col)
	layer.draw_rect(l, pu_cx - 1.0, BTN_ROW1_Y + 9.5, 2.0, 1.5, pu_col)

	lock_bg := (sel.active && paged_view && sys_locked) ? bg_active : bg_idle
	lock_col := (!sel.active || !paged_view) ? fg_dim : (sys_locked ? fg_active : fg_idle)
	layer.draw_rect(l, BTN_LOCK_SYS_X, BTN_ROW1_Y, BTN_SIZE, BTN_SIZE, lock_bg)
	layer.draw_rect_outline(l, BTN_LOCK_SYS_X + 10.0, BTN_ROW1_Y + 7.0, 8.0, 6.5, 1.5, lock_col)
	layer.draw_rect(l, BTN_LOCK_SYS_X + 8.0, BTN_ROW1_Y + 12.5, 12.0, 8.5, lock_col)
	layer.draw_rect(
		l,
		BTN_LOCK_SYS_X + BTN_SIZE + BTN_DIVIDER_DX,
		BTN_ROW1_Y + 4.0,
		1.0,
		BTN_SIZE - 8.0,
		divider_col,
	)

	// Parts View / Manage Parts dropdown button
	iso_idx, is_iso := score.isolated_part_index(s)
	parts_active := is_iso || parts_picker_open
	parts_bg := parts_active ? bg_active : bg_idle
	parts_col := parts_active ? fg_active : fg_idle
	layer.draw_rect(l, BTN_PARTS_X, BTN_ROW1_Y, BTN_PARTS_W, BTN_SIZE, parts_bg)
	if is_iso {
		layer.draw_rect_outline(
			l,
			BTN_PARTS_X,
			BTN_ROW1_Y,
			BTN_PARTS_W,
			BTN_SIZE,
			1.0,
			{0.44, 0.72, 1.0, 0.92},
		)
	}
	part_abbr_buf: [32]u8
	parts_lbl: string
	if is_iso {
		p_name := s.parts[iso_idx].name
		parts_lbl =
			len(p_name) > 0 ? theory.abbreviate_part_name(p_name, part_abbr_buf[:]) : "Part"
	}
	else if len(s.parts) > 1 {
		parts_lbl = "Score"
	}
	else {
		parts_lbl = "+ Part"
	}
	layer.draw_text_clipped(
		l,
		text_atlas,
		parts_lbl,
		BTN_PARTS_X + 7.0,
		layer.text_baseline_in_rect(text_atlas, BTN_ROW1_Y, BTN_SIZE, 10.5),
		BTN_PARTS_W - 19.0,
		10.5,
		parts_col,
	)
	ptri_x := BTN_PARTS_X + BTN_PARTS_W - 8.5
	ptri_y := BTN_ROW1_Y + 12.5
	layer.draw_rect(l, ptri_x - 1.5, ptri_y, 5.0, 1.2, parts_col)
	layer.draw_rect(l, ptri_x - 0.5, ptri_y + 1.2, 3.0, 1.2, parts_col)
	layer.draw_rect(l, ptri_x + 0.5, ptri_y + 2.4, 1.0, 1.2, parts_col)
	layer.draw_rect(
		l,
		BTN_PARTS_X + BTN_PARTS_W + BTN_DIVIDER_DX,
		BTN_ROW1_Y + 4.0,
		1.0,
		BTN_SIZE - 8.0,
		divider_col,
	)

	// Score View Mode buttons: Vertical Pages, Horizontal Pages, Continuous Scroll View
	pv_active := s.view_mode == .Page_Vertical
	pv_col := pv_active ? fg_active : fg_idle
	layer.draw_rect(
		l,
		BTN_VIEW_PAGE_V_X,
		BTN_ROW1_Y,
		BTN_SIZE,
		BTN_SIZE,
		pv_active ? bg_active : bg_idle,
	)
	pv_x := BTN_VIEW_PAGE_V_X + 7.5
	layer.draw_rect_outline(l, pv_x, BTN_ROW1_Y + 4.5, 13.0, 8.5, 1.3, pv_col)
	layer.draw_rect(
		l,
		pv_x + 2.5,
		BTN_ROW1_Y + 8.1,
		8.0,
		1.1,
		{pv_col.r, pv_col.g, pv_col.b, pv_col.a * 0.55},
	)
	layer.draw_rect_outline(l, pv_x, BTN_ROW1_Y + 15.0, 13.0, 8.5, 1.3, pv_col)
	layer.draw_rect(
		l,
		pv_x + 2.5,
		BTN_ROW1_Y + 18.6,
		8.0,
		1.1,
		{pv_col.r, pv_col.g, pv_col.b, pv_col.a * 0.55},
	)

	ph_active := s.view_mode == .Page_Horizontal
	ph_col := ph_active ? fg_active : fg_idle
	layer.draw_rect(
		l,
		BTN_VIEW_PAGE_H_X,
		BTN_ROW1_Y,
		BTN_SIZE,
		BTN_SIZE,
		ph_active ? bg_active : bg_idle,
	)
	ph_y := BTN_ROW1_Y + 7.0
	layer.draw_rect_outline(l, BTN_VIEW_PAGE_H_X + 4.0, ph_y, 9.0, 14.0, 1.3, ph_col)
	layer.draw_rect(
		l,
		BTN_VIEW_PAGE_H_X + 6.0,
		ph_y + 4.8,
		5.0,
		1.1,
		{ph_col.r, ph_col.g, ph_col.b, ph_col.a * 0.55},
	)
	layer.draw_rect(
		l,
		BTN_VIEW_PAGE_H_X + 6.0,
		ph_y + 8.0,
		5.0,
		1.1,
		{ph_col.r, ph_col.g, ph_col.b, ph_col.a * 0.55},
	)
	layer.draw_rect_outline(l, BTN_VIEW_PAGE_H_X + 15.0, ph_y, 9.0, 14.0, 1.3, ph_col)
	layer.draw_rect(
		l,
		BTN_VIEW_PAGE_H_X + 17.0,
		ph_y + 4.8,
		5.0,
		1.1,
		{ph_col.r, ph_col.g, ph_col.b, ph_col.a * 0.55},
	)
	layer.draw_rect(
		l,
		BTN_VIEW_PAGE_H_X + 17.0,
		ph_y + 8.0,
		5.0,
		1.1,
		{ph_col.r, ph_col.g, ph_col.b, ph_col.a * 0.55},
	)

	sc_active := s.view_mode == .Scroll
	sc_col := sc_active ? fg_active : fg_idle
	layer.draw_rect(
		l,
		BTN_VIEW_SCROLL_X,
		BTN_ROW1_Y,
		BTN_SIZE,
		BTN_SIZE,
		sc_active ? bg_active : bg_idle,
	)
	sx0 := BTN_VIEW_SCROLL_X + 4.5
	sy0 := BTN_ROW1_Y + 7.5
	sw_i: f32 = 19.0
	for st_l in 0 ..< 3 {
		layer.draw_rect(l, sx0, sy0 + f32(st_l) * 3.5, sw_i, 1.1, sc_col)
	}
	layer.draw_rect(l, sx0, sy0, 1.2, 8.1, sc_col)
	layer.draw_rect(l, sx0 + 9.0, sy0, 1.1, 8.1, {sc_col.r, sc_col.g, sc_col.b, sc_col.a * 0.72})
	layer.draw_rect(l, sx0 + sw_i - 1.2, sy0, 1.2, 8.1, sc_col)
	// Scrollbar cue under ribbon icon
	layer.draw_rect(
		l,
		sx0,
		BTN_ROW1_Y + 19.5,
		sw_i,
		2.0,
		{sc_col.r, sc_col.g, sc_col.b, sc_col.a * 0.30},
	)
	layer.draw_rect(l, sx0 + 3.0, BTN_ROW1_Y + 19.5, 8.5, 2.0, sc_col)
	layer.draw_rect(
		l,
		BTN_VIEW_SCROLL_X + BTN_SIZE + BTN_DIVIDER_DX,
		BTN_ROW1_Y + 4.0,
		1.0,
		BTN_SIZE - 8.0,
		divider_col,
	)

	// Save / Export Format button
	exp_col := export_picker_open ? fg_active : fg_idle
	layer.draw_rect(
		l,
		BTN_EXPORT_X,
		BTN_ROW1_Y,
		BTN_SIZE,
		BTN_SIZE,
		export_picker_open ? bg_active : bg_idle,
	)
	px := BTN_EXPORT_X + 8.0
	py := BTN_ROW1_Y + 6.0
	layer.draw_rect(l, px, py, 12.0, 1.5, exp_col)
	layer.draw_rect(l, px, py + 14.5, 12.0, 1.5, exp_col)
	layer.draw_rect(l, px, py, 1.5, 16.0, exp_col)
	layer.draw_rect(l, px + 10.5, py, 1.5, 16.0, exp_col)
	cx := BTN_EXPORT_X + 14.0
	layer.draw_rect(l, cx - 1.0, py + 3.5, 2.0, 6.0, exp_col)
	layer.draw_rect(l, cx - 3.0, py + 8.0, 6.0, 1.5, exp_col)
	layer.draw_rect(l, cx - 2.0, py + 9.5, 4.0, 1.5, exp_col)
	layer.draw_rect(l, cx - 1.0, py + 11.0, 2.0, 1.5, exp_col)

	draw_toolbar_row2(
		l,
		s,
		fonts,
		tool,
		sel,
		barline_picker_open,
		dynamics_picker_open,
		artic_picker_open,
		phrase_picker_open,
		rehearsal_picker_open,
		transpose_picker_open,
		sig_picker_open,
	)
}

draw_toolbar_tooltip :: proc(
	l: ^layer.Layer,
	text_atlas: ^layer.Glyph_Atlas,
	label: string,
	btn_rect: layer.Rect,
	win_w, win_h: f32,
) {
	if len(label) == 0 {
		return
	}
	em_size: f32 = 11.5
	pad_x: f32 = 8.0
	box_h: f32 = 23.0
	tw := layer.measure_text(text_atlas, label, em_size)
	box_w := tw + pad_x * 2.0
	cx := btn_rect.x + btn_rect.w * 0.5
	bx := clamp(cx - box_w * 0.5, 6.0, max(6.0, win_w - box_w - 6.0))
	by := clamp(btn_rect.y + btn_rect.h + 5.0, 4.0, max(4.0, win_h - box_h - 4.0))

	layer.draw_rect_outline(l, btn_rect, 1.2, {0.46, 0.74, 1.0, 0.92})
	layer.draw_rect(l, bx + 2.0, by + 3.0, box_w, box_h, {0.0, 0.0, 0.0, 0.38})
	box := layer.Rect{bx, by, box_w, box_h}
	layer.draw_rect(l, box, {0.10, 0.11, 0.14, 0.97})
	layer.draw_rect_outline(l, box, 1.0, {0.36, 0.60, 0.96, 0.88})
	layer.draw_text(
		l,
		text_atlas,
		label,
		bx + pad_x,
		layer.text_baseline_in_rect(text_atlas, box, em_size),
		em_size,
		{0.94, 0.96, 0.99, 1.0},
	)
}