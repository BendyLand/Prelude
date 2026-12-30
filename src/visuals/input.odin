package visuals

import "layer"
import "score"
import win "window"

@(private = "file")
handle_editor_event_core :: proc(
	event: win.Event,
	s: ^score.Score,
	fonts: ^layer.Fonts,
	cam: ^layer.Camera,
	sel: ^score.Selection,
	tool: ^score.Editor_Tool,
	drag: ^Drag_State,
	is_playing: bool,
	win_w, win_h: f32,
	hist: ^score.History,
	skip_history: ^bool,
) -> Editor_Event_Result {
	if kd, is_kd := event.(win.Event_Key_Down); is_kd && kd.ctrl {
		if kd.key == .Z && !kd.shift {
			skip_history^ = true
			return execute_undo_or_redo(false, hist, s, sel, tool, drag)
		}
		if (kd.key == .Z && kd.shift) || (kd.key == .Y && !kd.shift) {
			skip_history^ = true
			return execute_undo_or_redo(true, hist, s, sel, tool, drag)
		}
	}
	if drag.popup.active {
		anchor_screen :=
			drag.popup.anchor_in_screen ? drag.popup.anchor_pos : layer.world_to_screen(cam^, win_w, win_h, drag.popup.anchor_pos)
		pres := popup_handle_event(&drag.popup, event, &fonts.text, anchor_screen, win_w, win_h)
		if pres.handled {
			return apply_popup_event_result(
				pres,
				s,
				fonts,
				cam,
				sel,
				tool,
				drag,
				is_playing,
				win_w,
				win_h,
				skip_history,
			)
		}
	}

	switch e in event {
	case win.Event_Quit:
		return {quit = true}
	case win.Event_Redraw:
		if drag.layout.active &&
		   drag.layout.moved &&
		   (tool.mode == .Layout || tool.mode == .Text) {
			sync_mod := win.shift_held() || win.ctrl_held()
			if sync_mod != drag.layout.sync_all {
				layout := score.compute_score_layout(s, &fonts.music)
				score.update_layout_drag(
					s,
					&layout,
					&fonts.music,
					&drag.layout,
					drag.layout.last_world_pos,
					sync_mod,
				)
			}
		}
		return {redraw = true}
	case win.Event_Text_Input:
		if tool.mode == .Lyrics && tool.lyric_cur.active && !win.ctrl_held() {
			text := e.text
			mut, moved := score.lyric_cursor_insert_text(
				s,
				&tool.lyric_cur,
				text[:e.len],
				win.shift_held(),
			)
			if !mut {
				skip_history^ = true
			}
			if moved {
				layout := score.compute_score_layout(s, &fonts.music)
				ensure_lyric_cursor_visible(cam, s, &layout, fonts, tool.lyric_cur, win_w, win_h)
			}
			return {score_dirty = mut, redraw = mut || moved}
		}
		skip_history^ = true
		return {}
	case win.Event_Key_Down:
		return handle_editor_key_down(
			e,
			s,
			fonts,
			cam,
			sel,
			tool,
			drag,
			is_playing,
			win_w,
			win_h,
			skip_history,
		)
	case win.Event_Mouse_Down:
		mx := f32(e.x)
		my := f32(e.y)
		if e.button == .Right {
			if my > layer.TOOLBAR_H && my < win_h - layer.STATUS_H {
				layout := score.compute_score_layout(s, &fonts.music)
				world := layer.screen_to_world(cam^, win_w, win_h, {mx, my})
				if tool.mode == .Layout {
					box_target := score.hit_test_layout_box(
						s,
						&layout,
						&fonts.music,
						world,
						&fonts.text,
					)
					if box_target.kind != .None &&
					   box_target.kind != .Staff_Text_Mark &&
					   box_target.kind != .Page_Text_Mark &&
					   box_target.kind != .Lyric_Mark {
						score.cancel_layout_drag(s, &drag.layout)
						skip_history^ = true
						if open_target_popup(
							drag,
							s,
							&layout,
							&fonts.music,
							box_target,
							&fonts.text,
						) {
							return {redraw = true}
						}
					}
				}
				if !drag.dyn_drag.active && !drag.phrase_drag.active && !drag.erasing {
					if tool.mode != .Layout {
						if rm_idx, _, rm_box, rm_hit := score.hit_test_rehearsal_mark_at_world(
							s,
							&layout,
							fonts,
							world,
						); rm_hit {
							rm_m := s.rehearsal_marks[rm_idx].measure
							staves := max(1, score.total_staff_count(s))
							set_editor_mode(s, tool, sel, drag, .Select)
							sel^ = score.Selection {
								active        = true,
								start_staff   = 0,
								end_staff     = staves - 1,
								start_measure = rm_m,
								end_measure   = rm_m,
							}
							skip_history^ = true
							if open_rehearsal_picker_menu(
								drag,
								s,
								sel,
								tool,
								{rm_box.x + rm_box.w * 0.5, rm_box.y + rm_box.h},
								false,
							) {
								return {redraw = true}
							}
						}
						if sig_m, _, sig_anc, sig_hit := score.hit_test_signature_at_world(
							s,
							&layout,
							&fonts.music,
							world,
						); sig_hit {
							staves := max(1, score.total_staff_count(s))
							set_editor_mode(s, tool, sel, drag, .Select)
							sel^ = score.Selection {
								active        = true,
								start_staff   = 0,
								end_staff     = staves - 1,
								start_measure = sig_m,
								end_measure   = sig_m,
							}
							skip_history^ = true
							if open_signature_picker_menu(drag, s, sel, tool, sig_anc, false) {
								return {redraw = true}
							}
						}
					}
					et, _ := score.resolve_text_edit_target(
						s,
						&layout,
						fonts,
						world,
						false,
						tool.mode == .Text,
					)
					if et.kind != .None {
						score.cancel_layout_drag(s, &drag.layout)
						drag.text_click_pending = false
						skip_history^ = true
						if open_text_editor_popup(drag, s, tool, et) {
							return {redraw = true}
						}
					}
				}
			}
			drag.panning = true
			return {redraw = true}
		}
		if e.button == .Left {
			if my <= layer.TOOLBAR_H {
				return handle_toolbar_click(
					mx,
					my,
					s,
					fonts,
					cam,
					sel,
					tool,
					drag,
					win_w,
					win_h,
					hist,
					skip_history,
				)
			}
			if my < win_h - layer.STATUS_H {
				return handle_canvas_mouse_down(
					e,
					mx,
					my,
					s,
					fonts,
					cam,
					sel,
					tool,
					drag,
					win_w,
					win_h,
					skip_history,
				)
			}
		}
	case win.Event_Mouse_Up:
		return handle_editor_mouse_up(e, s, fonts, tool, drag)
	case win.Event_Mouse_Move:
		return handle_editor_mouse_move(e, s, fonts, cam, sel, tool, drag, win_w, win_h)
	case win.Event_Mouse_Wheel:
		return handle_editor_mouse_wheel(e, s, fonts, cam, win_w, win_h)
	}

	return {}
}

handle_editor_event :: proc(
	event: win.Event,
	s: ^score.Score,
	fonts: ^layer.Fonts,
	cam: ^layer.Camera,
	sel: ^score.Selection,
	tool: ^score.Editor_Tool,
	drag: ^Drag_State,
	is_playing: bool,
	win_w, win_h: f32,
	hist: ^score.History = nil,
) -> Editor_Event_Result {
	skip_history := false
	if hist == nil {
		return handle_editor_event_core(
			event,
			s,
			fonts,
			cam,
			sel,
			tool,
			drag,
			is_playing,
			win_w,
			win_h,
			nil,
			&skip_history,
		)
	}

	was_stroke := drag.layout.active || drag.erasing
	want_pre := false
	#partial switch _ in event {
	case win.Event_Key_Down, win.Event_Mouse_Down, win.Event_Mouse_Up, win.Event_Text_Input:
		want_pre = !hist.stroke_active
	}
	pre: score.History_Entry
	if want_pre {
		pre = score.history_capture(s, sel^, tool.mode, tool.sel_note, tool.lyric_cur)
	}

	res := handle_editor_event_core(
		event,
		s,
		fonts,
		cam,
		sel,
		tool,
		drag,
		is_playing,
		win_w,
		win_h,
		hist,
		&skip_history,
	)
	now_stroke := drag.layout.active || drag.erasing

	if skip_history {
		if want_pre {
			score.destroy_history_entry(&pre)
		}
		if !now_stroke && hist.stroke_active {
			score.history_end_stroke(hist)
		}
		return res
	}

	if !was_stroke && now_stroke {
		if want_pre {
			score.history_begin_stroke(hist, pre, res.score_dirty)
		}
	}
	else if hist.stroke_active {
		if want_pre {
			score.destroy_history_entry(&pre)
		}
		if res.score_dirty {
			hist.stroke_mutated = true
		}
		if !now_stroke {
			score.history_end_stroke(hist)
		}
	}
	else if want_pre {
		if res.score_dirty {
			score.history_record_pre(hist, pre)
		}
		else {
			score.destroy_history_entry(&pre)
		}
	}

	return res
}