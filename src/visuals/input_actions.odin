package visuals

import "layer"
import "score"
import "theory"
import win "window"

reset_editor_interaction :: proc(s: ^score.Score, drag: ^Drag_State) {
	score.cancel_layout_drag(s, &drag.layout)
	score.cancel_dynamic_drag(&drag.dyn_drag)
	score.cancel_phrase_drag(&drag.phrase_drag)
	popup_close(&drag.popup)
	drag.popup_target = {}
	drag.popup_text_target = {}
	drag.popup_style_target = .None
	drag.text_click_pending = false
	drag.text_click_target = {}
	drag.selecting_lyric = false
	drag.left_down = false
	drag.marquee = false
	drag.erasing = false
	drag.scroll_drag = .None
	drag.scroll_grab_off = 0.0
}

drag_destroy :: proc(drag: ^Drag_State) {
	if drag != nil {
		score.clipboard_destroy(&drag.clipboard)
	}
}

reset_drag_preserving_clipboard :: proc(drag: ^Drag_State) {
	if drag == nil {
		return
	}
	saved_clip := drag.clipboard
	drag^ = {}
	drag.clipboard = saved_clip
}

@(private)
switch_score_view_mode :: proc(
	s: ^score.Score,
	fonts: ^layer.Fonts,
	cam: ^layer.Camera,
	sel: ^score.Selection,
	tool: ^score.Editor_Tool,
	drag: ^Drag_State,
	next_view: score.View_Mode,
	win_w, win_h: f32,
) -> bool {
	if s.view_mode == next_view {
		return false
	}
	old_layout := score.compute_score_layout(s, &fonts.music)
	old_cam := cam^
	reset_editor_interaction(s, drag)
	score.set_view_mode(s, next_view)
	new_layout := score.compute_score_layout(s, &fonts.music)
	cam^ = refit_camera_for_view_switch(
		s,
		&old_layout,
		&new_layout,
		old_cam,
		sel^,
		tool^,
		win_w,
		win_h,
	)
	return true
}

@(private)
populate_selected_note_preview :: proc(
	s: ^score.Score,
	sn: score.Selected_Note,
	res: ^Editor_Event_Result,
) {
	if cp, _, _, dur, beat, ok := score.selected_note_info(s, sn); ok {
		is_g, _ := score.selected_note_grace_state(s, sn)
		res.preview_note = true
		res.preview_pitch = cp
		res.preview_dur = is_g ? theory.rational_reduce({dur.num, dur.den * 3}) : dur
		res.preview_part_idx = sn.part_idx
		res.preview_staff = sn.staff_idx
		res.preview_measure = sn.measure_idx
		res.preview_beat = beat
		res.preview_artic = score.selected_note_articulation(s, sn)
	}
}

set_editor_mode :: proc(
	s: ^score.Score,
	tool: ^score.Editor_Tool,
	sel: ^score.Selection,
	drag: ^Drag_State,
	next_mode: score.Edit_Mode,
) {
	reset_editor_interaction(s, drag)
	tool.mode = next_mode
	if next_mode != .Note_Select {
		tool.sel_note = {}
	}
	if next_mode != .Lyrics {
		tool.lyric_cur.active = false
		tool.lyric_cur.caret = 0
		tool.lyric_cur.sel_anchor = 0
	}
	if next_mode != .Select {
		sel^ = {}
	}
}

@(private)
enter_lyrics_mode :: proc(
	s: ^score.Score,
	fonts: ^layer.Fonts,
	cam: ^layer.Camera,
	tool: ^score.Editor_Tool,
	sel: ^score.Selection,
	drag: ^Drag_State,
	win_w, win_h: f32,
) {
	prev_mode := tool.mode
	prev_sn := tool.sel_note
	prev_sel := sel^
	keep_verse := clamp(tool.lyric_cur.verse, 0, theory.MAX_LYRIC_VERSES - 1)
	set_editor_mode(s, tool, sel, drag, .Lyrics)
	tool.lyric_cur.verse = keep_verse

	if prev_mode == .Note_Select && prev_sn.active {
		if next_cur, ok := score.lyric_cursor_for_note(
			s,
			prev_sn.part_idx,
			prev_sn.staff_idx,
			prev_sn.measure_idx,
			prev_sn.voice_idx,
			prev_sn.entry_idx,
			keep_verse,
		); ok {
			tool.lyric_cur = next_cur
		}
	}
	else if prev_sel.active {
		if next_cur, ok := score.first_lyric_cursor_in_selection(s, prev_sel, keep_verse); ok {
			tool.lyric_cur = next_cur
		}
	}

	if tool.lyric_cur.active && fonts != nil && cam != nil {
		layout := score.compute_score_layout(s, &fonts.music)
		ensure_lyric_cursor_visible(cam, s, &layout, fonts, tool.lyric_cur, win_w, win_h)
	}
}

@(private)
execute_tie_action :: proc(
	s: ^score.Score,
	sel: ^score.Selection,
	tool: ^score.Editor_Tool,
	drag: ^Drag_State,
	res: ^Editor_Event_Result,
) {
	reset_editor_interaction(s, drag)
	if tool.mode == .Note_Select && tool.sel_note.active {
		if score.toggle_selected_note_tie(s, tool.sel_note) {
			populate_selected_note_preview(s, tool.sel_note, res)
			res.score_dirty = true
		}
		res.redraw = true
		return
	}
	if tool.mode == .Select && sel.active {
		if score.apply_selection_ties(s, sel^) {
			res.score_dirty = true
		}
		res.redraw = true
		return
	}
	score.toggle_tie(tool)
	set_editor_mode(s, tool, sel, drag, tool.mode)
	res.redraw = true
}

@(private)
execute_grace_action :: proc(
	s: ^score.Score,
	sel: ^score.Selection,
	tool: ^score.Editor_Tool,
	drag: ^Drag_State,
	shift_mod: bool,
	res: ^Editor_Event_Result,
) {
	reset_editor_interaction(s, drag)
	if shift_mod && tool.mode == .Note_Select && tool.sel_note.active {
		if score.toggle_selected_note_grace_anchor(s, tool.sel_note) {
			res.score_dirty = true
		}
		res.redraw = true
		return
	}
	score.toggle_grace(tool, shift_mod)
	set_editor_mode(s, tool, sel, drag, tool.mode)
	res.redraw = true
}

@(private)
execute_flip_beam_action :: proc(
	s: ^score.Score,
	fonts: ^layer.Fonts,
	cam: ^layer.Camera,
	sel: ^score.Selection,
	tool: ^score.Editor_Tool,
	drag: ^Drag_State,
	reset_auto: bool,
	win_w, win_h: f32,
	res: ^Editor_Event_Result,
) {
	reset_editor_interaction(s, drag)
	if tool.mode == .Note_Select && tool.sel_note.active {
		if score.flip_selected_note_beam(s, tool.sel_note, reset_auto) {
			res.score_dirty = true
			res.redraw = true
		}
		return
	}
	if tool.mode == .Select && sel.active {
		if score.flip_selection_beams(s, sel^, reset_auto) {
			res.score_dirty = true
			res.redraw = true
		}
		return
	}
	if fonts != nil && cam != nil {
		mouse := win.mouse_pos()
		if mouse.y > layer.TOOLBAR_H && mouse.y < win_h - layer.STATUS_H {
			layout := score.compute_score_layout(s, &fonts.music)
			world := layer.screen_to_world(cam^, win_w, win_h, mouse)
			if p_i, st_i, m_i, v_i, e_i, ok := score.hit_test_beam_at_world(
				s,
				&layout,
				&fonts.music,
				world,
				tool.mode == .Layout,
			); ok && score.flip_beam_group_at(s, p_i, st_i, m_i, v_i, e_i, reset_auto) {
				res.score_dirty = true
				res.redraw = true
			}
		}
	}
}

@(private)
apply_system_layout_op :: proc(
	s: ^score.Score,
	atlas: ^layer.Glyph_Atlas,
	m_idx: int,
	op: proc(_: ^score.Score, _: ^score.Score_Layout, _: int) -> bool,
) -> bool {
	layout := score.compute_score_layout(s, atlas)
	return op(s, &layout, m_idx)
}

@(private)
execute_undo_or_redo :: proc(
	is_redo: bool,
	hist: ^score.History,
	s: ^score.Score,
	sel: ^score.Selection,
	tool: ^score.Editor_Tool,
	drag: ^Drag_State,
) -> Editor_Event_Result {
	res := Editor_Event_Result{}
	if drag.layout.active {
		score.cancel_layout_drag(s, &drag.layout)
		score.history_discard_pending(hist)
		res.redraw = true
	}
	else if hist != nil && hist.stroke_active {
		score.history_end_stroke(hist)
	}
	reset_editor_interaction(s, drag)
	applied :=
		is_redo ? score.history_redo(hist, s, sel, tool) : score.history_undo(hist, s, sel, tool)
	if applied {
		if tool.mode == .Note_Select && tool.sel_note.active {
			populate_selected_note_preview(s, tool.sel_note, &res)
		}
		res.score_dirty = true
		res.redraw = true
	}
	return res
}
