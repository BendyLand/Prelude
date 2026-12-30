package visuals

import "layer"
import "score"
import "theory"
import win "window"

@(private = "file")
handle_active_lyric_cursor_key_down :: proc(
	e: win.Event_Key_Down,
	s: ^score.Score,
	fonts: ^layer.Fonts,
	cam: ^layer.Camera,
	tool: ^score.Editor_Tool,
	win_w, win_h: f32,
	skip_history: ^bool,
) -> (
	res: Editor_Event_Result,
	handled: bool,
) {
	if e.ctrl {
		#partial switch e.key {
		case .A:
			skip_history^ = true
			syl_txt, _, _ := score.lyric_cursor_active_text(s, tool.lyric_cur)
			tool.lyric_cur.sel_anchor = 0
			tool.lyric_cur.caret = len(syl_txt)
			return {redraw = true}, true
		case .C, .Insert:
			skip_history^ = true
			syl_txt, _, _ := score.lyric_cursor_active_text(s, tool.lyric_cur)
			if len(syl_txt) > 0 {
				lo := clamp(min(tool.lyric_cur.caret, tool.lyric_cur.sel_anchor), 0, len(syl_txt))
				hi := clamp(max(tool.lyric_cur.caret, tool.lyric_cur.sel_anchor), lo, len(syl_txt))
				win.set_clipboard_text(hi > lo ? syl_txt[lo:hi] : syl_txt)
			}
			return {}, true
		case .X:
			syl_txt, _, _ := score.lyric_cursor_active_text(s, tool.lyric_cur)
			if len(syl_txt) == 0 {
				skip_history^ = true
				return {}, true
			}
			lo := clamp(min(tool.lyric_cur.caret, tool.lyric_cur.sel_anchor), 0, len(syl_txt))
			hi := clamp(max(tool.lyric_cur.caret, tool.lyric_cur.sel_anchor), lo, len(syl_txt))
			if hi <= lo {
				tool.lyric_cur.sel_anchor = 0
				tool.lyric_cur.caret = len(syl_txt)
				win.set_clipboard_text(syl_txt)
			}
			else {
				win.set_clipboard_text(syl_txt[lo:hi])
			}
			mut := score.lyric_cursor_delete(s, &tool.lyric_cur)
			if !mut {
				skip_history^ = true
			}
			return {score_dirty = mut, redraw = mut}, true
		case .V:
			clip_buf: [2048]u8
			n := win.get_clipboard_text(clip_buf[:])
			if n <= 0 {
				skip_history^ = true
				return {}, true
			}
			mut := score.lyric_cursor_paste(s, &tool.lyric_cur, string(clip_buf[:n]))
			if !mut {
				skip_history^ = true
			}
			else {
				layout := score.compute_score_layout(s, &fonts.music)
				ensure_lyric_cursor_visible(cam, s, &layout, fonts, tool.lyric_cur, win_w, win_h)
			}
			return {score_dirty = mut, redraw = mut}, true
		case .Left:
			skip_history^ = true
			if score.lyric_cursor_step_note(s, &tool.lyric_cur, -1) {
				layout := score.compute_score_layout(s, &fonts.music)
				ensure_lyric_cursor_visible(cam, s, &layout, fonts, tool.lyric_cur, win_w, win_h)
				return {redraw = true}, true
			}
			return {}, true
		case .Right:
			skip_history^ = true
			if score.lyric_cursor_step_note(s, &tool.lyric_cur, 1) {
				layout := score.compute_score_layout(s, &fonts.music)
				ensure_lyric_cursor_visible(cam, s, &layout, fonts, tool.lyric_cur, win_w, win_h)
				return {redraw = true}, true
			}
			return {}, true
		}
		return {}, false
	}

	#partial switch e.key {
	case .Escape, .Enter:
		skip_history^ = true
		tool.lyric_cur.active = false
		tool.lyric_cur.caret = 0
		tool.lyric_cur.sel_anchor = 0
		return {redraw = true}, true
	case .Tab:
		skip_history^ = true
		if score.lyric_cursor_step_note(s, &tool.lyric_cur, e.shift ? -1 : 1) {
			layout := score.compute_score_layout(s, &fonts.music)
			ensure_lyric_cursor_visible(cam, s, &layout, fonts, tool.lyric_cur, win_w, win_h)
			return {redraw = true}, true
		}
		return {}, true
	case .Up:
		skip_history^ = true
		if score.lyric_cursor_step_verse(s, &tool.lyric_cur, -1) {
			layout := score.compute_score_layout(s, &fonts.music)
			ensure_lyric_cursor_visible(cam, s, &layout, fonts, tool.lyric_cur, win_w, win_h)
			return {redraw = true}, true
		}
		return {}, true
	case .Down:
		skip_history^ = true
		if score.lyric_cursor_step_verse(s, &tool.lyric_cur, 1) {
			layout := score.compute_score_layout(s, &fonts.music)
			ensure_lyric_cursor_visible(cam, s, &layout, fonts, tool.lyric_cur, win_w, win_h)
			return {redraw = true}, true
		}
		return {}, true
	case .Left:
		skip_history^ = true
		syl_txt, _, _ := score.lyric_cursor_active_text(s, tool.lyric_cur)
		c := clamp(tool.lyric_cur.caret, 0, len(syl_txt))
		a := clamp(tool.lyric_cur.sel_anchor, 0, len(syl_txt))
		if e.shift {
			if c > 0 {
				tool.lyric_cur.caret = c - 1
				return {redraw = true}, true
			}
			return {}, true
		}
		if c != a {
			lo := min(c, a)
			tool.lyric_cur.caret = lo
			tool.lyric_cur.sel_anchor = lo
			return {redraw = true}, true
		}
		if c > 0 {
			tool.lyric_cur.caret = c - 1
			tool.lyric_cur.sel_anchor = c - 1
			return {redraw = true}, true
		}
		if score.lyric_cursor_step_note(s, &tool.lyric_cur, -1) {
			layout := score.compute_score_layout(s, &fonts.music)
			ensure_lyric_cursor_visible(cam, s, &layout, fonts, tool.lyric_cur, win_w, win_h)
			return {redraw = true}, true
		}
		return {}, true
	case .Right:
		skip_history^ = true
		syl_txt, _, _ := score.lyric_cursor_active_text(s, tool.lyric_cur)
		c := clamp(tool.lyric_cur.caret, 0, len(syl_txt))
		a := clamp(tool.lyric_cur.sel_anchor, 0, len(syl_txt))
		if e.shift {
			if c < len(syl_txt) {
				tool.lyric_cur.caret = c + 1
				return {redraw = true}, true
			}
			return {}, true
		}
		if c != a {
			hi := max(c, a)
			tool.lyric_cur.caret = hi
			tool.lyric_cur.sel_anchor = hi
			return {redraw = true}, true
		}
		if c < len(syl_txt) {
			tool.lyric_cur.caret = c + 1
			tool.lyric_cur.sel_anchor = c + 1
			return {redraw = true}, true
		}
		if score.lyric_cursor_step_note(s, &tool.lyric_cur, 1) {
			layout := score.compute_score_layout(s, &fonts.music)
			ensure_lyric_cursor_visible(cam, s, &layout, fonts, tool.lyric_cur, win_w, win_h)
			return {redraw = true}, true
		}
		return {}, true
	case .Home:
		skip_history^ = true
		tool.lyric_cur.caret = 0
		if !e.shift {
			tool.lyric_cur.sel_anchor = 0
		}
		return {redraw = true}, true
	case .End:
		skip_history^ = true
		syl_txt, _, _ := score.lyric_cursor_active_text(s, tool.lyric_cur)
		tool.lyric_cur.caret = len(syl_txt)
		if !e.shift {
			tool.lyric_cur.sel_anchor = len(syl_txt)
		}
		return {redraw = true}, true
	case .Backspace:
		mut, moved := score.lyric_cursor_backspace(s, &tool.lyric_cur)
		if !mut {
			skip_history^ = true
		}
		if moved {
			layout := score.compute_score_layout(s, &fonts.music)
			ensure_lyric_cursor_visible(cam, s, &layout, fonts, tool.lyric_cur, win_w, win_h)
		}
		return {score_dirty = mut, redraw = mut || moved}, true
	case .Delete:
		mut := score.lyric_cursor_delete(s, &tool.lyric_cur)
		if !mut {
			skip_history^ = true
		}
		return {score_dirty = mut, redraw = mut}, true
	}

	// Swallow printable keys while actively typing lyrics into the score (delivered via Event_Text_Input)
	skip_history^ = true
	return {}, true
}

@(private)
handle_editor_key_down :: proc(
	e: win.Event_Key_Down,
	s: ^score.Score,
	fonts: ^layer.Fonts,
	cam: ^layer.Camera,
	sel: ^score.Selection,
	tool: ^score.Editor_Tool,
	drag: ^Drag_State,
	is_playing: bool,
	win_w, win_h: f32,
	skip_history: ^bool,
) -> Editor_Event_Result {
	if tool.mode == .Lyrics && tool.lyric_cur.active {
		if lres, handled := handle_active_lyric_cursor_key_down(
			e,
			s,
			fonts,
			cam,
			tool,
			win_w,
			win_h,
			skip_history,
		); handled {
			return lres
		}
	}
	res := Editor_Event_Result{}
	if e.ctrl {
		#partial switch e.key {
		case .A:
			set_editor_mode(s, tool, sel, drag, .Select)
			sel^ = score.select_all_measures(s)
			res.redraw = true
		case .C, .Insert:
			skip_history^ = true
			if tool.mode == .Select && sel.active {
				if score.copy_selection(s, sel^, &drag.clipboard) {
					res.redraw = true
				}
			}
			else if tool.mode == .Note_Select && tool.sel_note.active {
				if nsel, ok := score.selection_for_selected_note(s, tool.sel_note);
				   ok && score.copy_selection(s, nsel, &drag.clipboard) {
					res.redraw = true
				}
			}
		case .X:
			if tool.mode == .Select && sel.active {
				reset_editor_interaction(s, drag)
				if score.cut_selection(s, sel^, &drag.clipboard) {
					res.score_dirty = true
					if is_playing {
						res.stop_playback = true
					}
					res.redraw = true
				}
				else {
					skip_history^ = true
					res.redraw = true
				}
			}
			else if tool.mode == .Note_Select && tool.sel_note.active {
				reset_editor_interaction(s, drag)
				if nsel, ok := score.selection_for_selected_note(s, tool.sel_note); ok {
					score.copy_selection(s, nsel, &drag.clipboard)
				}
				if score.delete_selected_note(s, &tool.sel_note) {
					res.score_dirty = true
					if is_playing {
						res.stop_playback = true
					}
				}
				else {
					skip_history^ = true
				}
				set_editor_mode(s, tool, sel, drag, .Note_Entry)
				res.redraw = true
			}
			else {
				skip_history^ = true
			}
		case .V:
			if score.clipboard_has_content(&drag.clipboard) {
				reset_editor_interaction(s, drag)
				pasted := false
				if tool.mode == .Note_Select && tool.sel_note.active {
					if nsel, ok := score.selection_for_selected_note(s, tool.sel_note); ok {
						set_editor_mode(s, tool, sel, drag, .Select)
						sel^ = nsel
						pasted = score.paste_selection(s, sel, &drag.clipboard)
					}
				}
				else if tool.mode == .Select && sel.active {
					pasted = score.paste_selection(s, sel, &drag.clipboard)
				}
				else {
					mouse := win.mouse_pos()
					if mouse.y > layer.TOOLBAR_H && mouse.y < win_h - layer.STATUS_H {
						layout := score.compute_score_layout(s, &fonts.music)
						world := layer.screen_to_world(cam^, win_w, win_h, mouse)
						dt := score.resolve_dynamic_target(s, &layout, &fonts.music, world, false)
						if dt.valid {
							set_editor_mode(s, tool, sel, drag, .Select)
							pasted = score.paste_selection_at(
								s,
								dt.flat_staff,
								dt.measure_idx,
								dt.beat,
								&drag.clipboard,
								sel,
							)
						}
					}
				}
				if pasted {
					res.score_dirty = true
					if is_playing {
						res.stop_playback = true
					}
					res.redraw = true
				}
				else {
					skip_history^ = true
				}
			}
			else {
				skip_history^ = true
			}
		case .Left:
			skip_history^ = true
			if tool.mode == .Select &&
			   sel.active &&
			   score.step_selection_beat_grid(s, sel, -1, e.shift) {
				res.redraw = true
			}
		case .Right:
			skip_history^ = true
			if tool.mode == .Select &&
			   sel.active &&
			   score.step_selection_beat_grid(s, sel, 1, e.shift) {
				res.redraw = true
			}
		case .N:
			reset_editor_interaction(s, drag)
			reset_drag_preserving_clipboard(drag)
			res.open_wizard = true
			res.redraw = true
		case .S:
			skip_history^ = true
			res.score_dirty = true
		case .T:
			skip_history^ = true
			if open_tempo_popup_menu(drag, s, sel^) {
				res.redraw = true
			}
		case .E:
			skip_history^ = true
			if open_export_picker_menu(drag, s) {
				res.redraw = true
			}
		case .P:
			skip_history^ = true
			res.export_pdf = true
		case .Equals:
			reset_editor_interaction(s, drag)
			if score.add_measure_at_selection(s, sel) {
				res.score_dirty = true
				res.redraw = true
			}
		case .Minus, .Backspace, .Delete:
			reset_editor_interaction(s, drag)
			if score.remove_measures_at_selection(s, sel) {
				res.score_dirty = true
				res.redraw = true
			}
		case .Up:
			if tool.mode == .Select && sel.active {
				reset_editor_interaction(s, drag)
				mut :=
					e.shift ? score.transpose_selection_interval(s, sel^, .Perfect_Octave, true) : score.transpose_selection_semitones(s, sel^, 1)
				if mut {
					res.score_dirty = true
					if is_playing {
						res.stop_playback = true
					}
					res.redraw = true
				}
			}
		case .Down:
			if tool.mode == .Select && sel.active {
				reset_editor_interaction(s, drag)
				mut :=
					e.shift ? score.transpose_selection_interval(s, sel^, .Perfect_Octave, false) : score.transpose_selection_semitones(s, sel^, -1)
				if mut {
					res.score_dirty = true
					if is_playing {
						res.stop_playback = true
					}
					res.redraw = true
				}
			}
		}
		return res
	}
	#partial switch e.key {
	case .Escape:
		drag.text_click_pending = false
		if score.cancel_layout_drag(s, &drag.layout) ||
		   score.cancel_dynamic_drag(&drag.dyn_drag) ||
		   score.cancel_phrase_drag(&drag.phrase_drag) {
			res.redraw = true
		}
		else if is_playing {
			res.stop_playback = true
			res.redraw = true
		}
		else if tool.mode == .Note_Select {
			set_editor_mode(s, tool, sel, drag, .Note_Entry)
			res.redraw = true
		}
		else if tool.mode == .Note_Entry ||
		   tool.mode == .Erase ||
		   tool.mode == .Layout ||
		   tool.mode == .Text ||
		   tool.mode == .Lyrics ||
		   tool.mode == .Dynamics ||
		   tool.mode == .Articulation ||
		   tool.mode == .Phrase ||
		   tool.mode == .Rehearsal {
			set_editor_mode(s, tool, sel, drag, .Select)
			res.redraw = true
		}
		else if sel.active {
			sel^ = {}
			res.redraw = true
		}
		else {
			res.quit = true
		}
	case .Space:
		if !e.repeat {
			res.toggle_playback = true
			res.redraw = true
		}
	case .P:
		res.trigger_a440 = true
	case .C:
		if score.toggle_concert_pitch(s) {
			skip_history^ = true
			res.score_dirty = true
			res.redraw = true
		}
	case .B:
		if !e.repeat &&
		   open_barline_picker_menu(drag, s, &fonts.music, cam^, sel, tool, false, win_w, win_h) {
			res.redraw = true
		}
	case .A:
		if !e.repeat && open_articulation_picker_menu(drag, s, sel, tool) {
			res.redraw = true
		}
	case .S:
		if !e.repeat && open_phrase_picker_menu(drag, s, sel, tool) {
			res.redraw = true
		}
	case .T:
		if !e.repeat {
			execute_tie_action(s, sel, tool, drag, &res)
		}
	case .G:
		if !e.repeat {
			execute_grace_action(s, sel, tool, drag, e.shift, &res)
		}
	case .F:
		if !e.repeat {
			execute_flip_beam_action(
				s,
				fonts,
				cam,
				sel,
				tool,
				drag,
				e.shift,
				win_w,
				win_h,
				&res,
			)
			if !res.score_dirty {
				skip_history^ = true
			}
		}
	case .D:
		if !e.repeat && open_dynamics_picker_menu(drag, s, sel, tool) {
			res.redraw = true
		}
	case .H:
		if !e.repeat {
			skip_history^ = true
			if open_rehearsal_picker_menu(drag, s, sel, tool) {
				res.redraw = true
			}
		}
	case .I:
		if !e.repeat {
			skip_history^ = true
			if open_transpose_picker_menu(drag, s, sel, tool) {
				res.redraw = true
			}
		}
	case .K:
		if !e.repeat {
			skip_history^ = true
			if open_signature_picker_menu(drag, s, sel, tool) {
				res.redraw = true
			}
		}
	case .V:
		if !e.repeat && open_parts_picker_menu(drag, s) {
			res.redraw = true
		}
	case .W:
		if !e.repeat {
			next_view: score.View_Mode
			switch s.view_mode {
			case .Page_Vertical:
				next_view = .Page_Horizontal
			case .Page_Horizontal:
				next_view = .Scroll
			case .Scroll:
				next_view = .Page_Vertical
			}
			if switch_score_view_mode(s, fonts, cam, sel, tool, drag, next_view, win_w, win_h) {
				skip_history^ = true
				res.score_dirty = true
				res.redraw = true
			}
		}
	case .Home:
		layout := score.compute_score_layout(s, &fonts.music)
		if jump_camera_to_score_edge(cam, &layout, false, win_w, win_h) {
			skip_history^ = true
			res.redraw = true
		}
	case .End:
		layout := score.compute_score_layout(s, &fonts.music)
		if jump_camera_to_score_edge(cam, &layout, true, win_w, win_h) {
			skip_history^ = true
			res.redraw = true
		}
	case .Enter:
		if tool.mode == .Note_Select {
			set_editor_mode(s, tool, sel, drag, .Note_Entry)
			res.redraw = true
		}
	case .E:
		if !e.repeat {
			next_mode: score.Edit_Mode = tool.mode == .Erase ? .Select : .Erase
			set_editor_mode(s, tool, sel, drag, next_mode)
			res.redraw = true
		}
	case .M:
		next_mode: score.Edit_Mode = tool.mode == .Layout ? .Select : .Layout
		set_editor_mode(s, tool, sel, drag, next_mode)
		res.redraw = true
	case .X:
		if !e.repeat {
			next_mode: score.Edit_Mode = tool.mode == .Text ? .Select : .Text
			set_editor_mode(s, tool, sel, drag, next_mode)
			res.redraw = true
		}
	case .Y:
		if !e.repeat {
			if tool.mode == .Lyrics {
				set_editor_mode(s, tool, sel, drag, .Select)
			}
			else {
				enter_lyrics_mode(s, fonts, cam, tool, sel, drag, win_w, win_h)
			}
			res.redraw = true
		}
	case .Tab:
		next_mode: score.Edit_Mode = .Select
		if e.shift {
			next_mode = tool.mode == .Layout ? .Select : .Layout
		}
		else if tool.mode == .Select {
			next_mode = .Note_Entry
		}
		set_editor_mode(s, tool, sel, drag, next_mode)
		res.redraw = true
	case .Left:
		if tool.mode == .Note_Select &&
		   tool.sel_note.active &&
		   score.step_selected_note_horizontal(s, &tool.sel_note, -1) {
			populate_selected_note_preview(s, tool.sel_note, &res)
			res.redraw = true
		}
		else if tool.mode == .Select &&
		   sel.active &&
		   score.step_selection_horizontal(s, sel, -1, e.shift) {
			res.redraw = true
		}
	case .Right:
		if tool.mode == .Note_Select &&
		   tool.sel_note.active &&
		   score.step_selected_note_horizontal(s, &tool.sel_note, 1) {
			populate_selected_note_preview(s, tool.sel_note, &res)
			res.redraw = true
		}
		else if tool.mode == .Select &&
		   sel.active &&
		   score.step_selection_horizontal(s, sel, 1, e.shift) {
			res.redraw = true
		}
	case .Down:
		if tool.mode == .Lyrics {
			skip_history^ = true
			next_v := clamp(tool.lyric_cur.verse + 1, 0, theory.MAX_LYRIC_VERSES - 1)
			if next_v != tool.lyric_cur.verse {
				tool.lyric_cur.verse = next_v
				res.redraw = true
			}
		}
		else if tool.mode == .Note_Select && tool.sel_note.active {
			delta := e.shift ? 7 : 1
			if score.step_selected_note_pitch(s, &tool.sel_note, delta) {
				populate_selected_note_preview(s, tool.sel_note, &res)
				res.score_dirty = true
				res.redraw = true
			}
		}
		else if tool.mode == .Select &&
		   sel.active &&
		   apply_system_layout_op(
			   s,
			   &fonts.music,
			   sel.start_measure,
			   score.push_measure_next_line,
		   ) {
			res.score_dirty = true
			res.redraw = true
		}
	case .Up:
		if tool.mode == .Lyrics {
			skip_history^ = true
			next_v := clamp(tool.lyric_cur.verse - 1, 0, theory.MAX_LYRIC_VERSES - 1)
			if next_v != tool.lyric_cur.verse {
				tool.lyric_cur.verse = next_v
				res.redraw = true
			}
		}
		else if tool.mode == .Note_Select && tool.sel_note.active {
			delta := e.shift ? -7 : -1
			if score.step_selected_note_pitch(s, &tool.sel_note, delta) {
				populate_selected_note_preview(s, tool.sel_note, &res)
				res.score_dirty = true
				res.redraw = true
			}
		}
		else if tool.mode == .Select &&
		   sel.active &&
		   apply_system_layout_op(
			   s,
			   &fonts.music,
			   sel.start_measure,
			   score.pull_measure_prev_line,
		   ) {
			res.score_dirty = true
			res.redraw = true
		}
	case .L:
		if tool.mode == .Note_Select &&
		   tool.sel_note.active &&
		   score.toggle_selected_note_grace_anchor(s, tool.sel_note) {
			res.score_dirty = true
			res.redraw = true
		}
		else if tool.mode == .Select &&
		   sel.active &&
		   apply_system_layout_op(s, &fonts.music, sel.start_measure, score.lock_system) {
			res.score_dirty = true
			res.redraw = true
		}
	case .U:
		if tool.mode == .Select &&
		   sel.active &&
		   apply_system_layout_op(s, &fonts.music, sel.start_measure, score.unlock_system) {
			res.score_dirty = true
			res.redraw = true
		}
	case .Backspace, .Delete:
		if tool.mode == .Select && sel.active {
			if score.clear_selection(s, sel^) {
				res.score_dirty = true
				res.redraw = true
			}
		}
		else if tool.mode == .Note_Select && tool.sel_note.active {
			if score.delete_selected_note(s, &tool.sel_note) {
				res.score_dirty = true
			}
			set_editor_mode(s, tool, sel, drag, .Note_Entry)
			res.redraw = true
		}
		else if tool.mode == .Erase {
			mouse := win.mouse_pos()
			if mouse.y > layer.TOOLBAR_H && mouse.y < win_h - layer.STATUS_H {
				layout := score.compute_score_layout(s, &fonts.music)
				world := layer.screen_to_world(cam^, win_w, win_h, mouse)
				etarget := score.resolve_erase_target(s, &layout, &fonts.music, world)
				if score.apply_erase_target(s, etarget) {
					res.score_dirty = true
					res.redraw = true
				}
			}
		}
		else if tool.mode == .Note_Entry {
			mouse := win.mouse_pos()
			if mouse.y > layer.TOOLBAR_H && mouse.y < win_h - layer.STATUS_H {
				layout := score.compute_score_layout(s, &fonts.music)
				world := layer.screen_to_world(cam^, win_w, win_h, mouse)
				_, p_idx, st_idx, _, m_idx, _, ok := score.locate_measure_at_world(
					s,
					&layout,
					world,
					layout.space * 3.0,
				)
				if ok && score.pop_measure_last_entry(s, p_idx, st_idx, m_idx) {
					res.score_dirty = true
					res.redraw = true
				}
			}
		}
		else if tool.mode == .Layout && !drag.layout.active {
			mouse := win.mouse_pos()
			if mouse.y > layer.TOOLBAR_H && mouse.y < win_h - layer.STATUS_H {
				layout := score.compute_score_layout(s, &fonts.music)
				world := layer.screen_to_world(cam^, win_w, win_h, mouse)
				ltarget := score.resolve_layout_target(
					s,
					&layout,
					&fonts.music,
					world,
					&fonts.text,
				)
				if score.reset_layout_target(s, &layout, ltarget, e.shift || e.ctrl) {
					res.score_dirty = true
					res.redraw = true
				}
				else if ltarget.kind == .None {
					if bp, bst, bm, bv, be, b_ok := score.hit_test_beam_at_world(
						s,
						&layout,
						&fonts.music,
						world,
						true,
					); b_ok && score.flip_beam_group_at(s, bp, bst, bm, bv, be, true) {
						res.score_dirty = true
						res.redraw = true
					}
				}
			}
		}
		else if tool.mode == .Text && !drag.layout.active {
			mouse := win.mouse_pos()
			if mouse.y > layer.TOOLBAR_H && mouse.y < win_h - layer.STATUS_H {
				layout := score.compute_score_layout(s, &fonts.music)
				world := layer.screen_to_world(cam^, win_w, win_h, mouse)
				et, _ := score.resolve_text_edit_target(s, &layout, fonts, world, false, false)
				if score.remove_text_edit_target(s, et) {
					res.score_dirty = true
					res.redraw = true
				}
			}
		}
		else if tool.mode == .Dynamics && !drag.dyn_drag.active {
			mouse := win.mouse_pos()
			if mouse.y > layer.TOOLBAR_H && mouse.y < win_h - layer.STATUS_H {
				layout := score.compute_score_layout(s, &fonts.music)
				world := layer.screen_to_world(cam^, win_w, win_h, mouse)
				p_idx, st_idx, dyn_idx, ok := score.resolve_dynamic_at_world(
					s,
					&layout,
					&fonts.music,
					world,
				)
				if ok && score.remove_dynamic_at(s, p_idx, st_idx, dyn_idx) {
					res.score_dirty = true
					res.redraw = true
				}
			}
		}
		else if tool.mode == .Articulation {
			mouse := win.mouse_pos()
			if mouse.y > layer.TOOLBAR_H && mouse.y < win_h - layer.STATUS_H {
				layout := score.compute_score_layout(s, &fonts.music)
				world := layer.screen_to_world(cam^, win_w, win_h, mouse)
				atarget := score.resolve_articulation_target(s, &layout, &fonts.music, world)
				if mut, _ := score.apply_articulation_target(s, atarget, .None); mut {
					res.score_dirty = true
					res.redraw = true
				}
			}
		}
		else if tool.mode == .Phrase && !drag.phrase_drag.active {
			mouse := win.mouse_pos()
			if mouse.y > layer.TOOLBAR_H && mouse.y < win_h - layer.STATUS_H {
				layout := score.compute_score_layout(s, &fonts.music)
				world := layer.screen_to_world(cam^, win_w, win_h, mouse)
				p_idx, st_idx, phr_idx, ok := score.resolve_phrase_at_world(
					s,
					&layout,
					&fonts.music,
					world,
				)
				if ok && score.remove_phrase_at(s, p_idx, st_idx, phr_idx) {
					res.score_dirty = true
					res.redraw = true
				}
			}
		}
		else if tool.mode == .Rehearsal {
			mouse := win.mouse_pos()
			if mouse.y > layer.TOOLBAR_H && mouse.y < win_h - layer.STATUS_H {
				layout := score.compute_score_layout(s, &fonts.music)
				world := layer.screen_to_world(cam^, win_w, win_h, mouse)
				rtarget := score.resolve_rehearsal_target(s, &layout, fonts, world)
				if rtarget.valid && score.remove_rehearsal_mark_at_measure(s, rtarget.measure_idx) {
					res.score_dirty = true
					res.redraw = true
				}
			}
		}
	case .Num_0:
		layout := score.compute_score_layout(s, &fonts.music)
		cam^ = score.fit_score_camera(s, &layout, win_w, win_h)
		res.redraw = true
	case .Num_1 ..= .Num_6:
		tool.duration = theory.Note_Kind(int(e.key) - int(win.Key.Num_1))
		set_editor_mode(s, tool, sel, drag, .Note_Entry)
		res.redraw = true
	case .R:
		if tool.mode != .Note_Entry {
			tool.is_rest = true
			tool.is_grace = false
			set_editor_mode(s, tool, sel, drag, .Note_Entry)
		}
		else {
			reset_editor_interaction(s, drag)
			tool.is_rest = !tool.is_rest
			if tool.is_rest {
				tool.is_grace = false
			}
		}
		res.redraw = true
	case .Period:
		reset_editor_interaction(s, drag)
		score.toggle_dot(tool)
		sel^ = {}
		res.redraw = true
	case .Minus:
		reset_editor_interaction(s, drag)
		if tool.mode == .Note_Select && tool.sel_note.active {
			if score.apply_selected_note_accidental(s, &tool.sel_note, .Flat) {
				populate_selected_note_preview(s, tool.sel_note, &res)
				res.score_dirty = true
			}
		}
		else {
			score.toggle_accidental(tool, .Flat)
			sel^ = {}
		}
		res.redraw = true
	case .N:
		reset_editor_interaction(s, drag)
		if tool.mode == .Note_Select && tool.sel_note.active {
			if score.apply_selected_note_accidental(s, &tool.sel_note, .Natural) {
				populate_selected_note_preview(s, tool.sel_note, &res)
				res.score_dirty = true
			}
		}
		else {
			score.toggle_accidental(tool, .Natural)
			sel^ = {}
		}
		res.redraw = true
	case .Equals:
		reset_editor_interaction(s, drag)
		if tool.mode == .Note_Select && tool.sel_note.active {
			if score.apply_selected_note_accidental(s, &tool.sel_note, .Sharp) {
				populate_selected_note_preview(s, tool.sel_note, &res)
				res.score_dirty = true
			}
		}
		else {
			score.toggle_accidental(tool, .Sharp)
			sel^ = {}
		}
		res.redraw = true
	}
	return res
}