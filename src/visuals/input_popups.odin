package visuals

import "layer"
import "score"
import win "window"

@(private)
apply_popup_event_result :: proc(
	pres: Popup_Event_Result,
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
	res := Editor_Event_Result{}
	switch pres.action {
	case .None:
	case .Redraw:
		res.redraw = true
	case .Select_Style:
		if drag.popup_style_target == .Selection {
			if score.apply_selection_barline(s, sel^, pres.selected_style) {
				res.score_dirty = true
			}
			if !drag.popup.active {
				drag.popup_style_target = .None
			}
		}
		else if drag.popup_style_target == .Layout_Barline &&
		   drag.popup_target.kind == .Barline {
			if score.set_measure_barline(s, drag.popup_target.measure_idx, pres.selected_style) {
				if drag.popup.active {
					layout := score.compute_score_layout(s, &fonts.music)
					if metrics, ok := score.layout_target_metrics(
						s,
						&layout,
						&fonts.music,
						drag.popup_target,
					); ok {
						drag.popup.min_val = metrics.min_val
						drag.popup.max_val = metrics.max_val
					}
				}
				res.score_dirty = true
			}
			if !drag.popup.active {
				drag.popup_target = {}
				drag.popup_style_target = .None
			}
		}
		res.redraw = true
	case .Select_Dynamic:
		tool.dyn_kind = pres.selected_dynamic
		if sel.active && tool.mode == .Select {
			if score.apply_selection_dynamic(s, sel^, pres.selected_dynamic) {
				res.score_dirty = true
			}
		}
		else {
			set_editor_mode(s, tool, sel, drag, .Dynamics)
		}
		res.redraw = true
	case .Clear_Dynamics:
		if sel.active && score.clear_selection_dynamics(s, sel^) {
			res.score_dirty = true
		}
		res.redraw = true
	case .Arm_Dynamic_Tool:
		tool.dyn_kind = pres.selected_dynamic != .None ? pres.selected_dynamic : .MF
		set_editor_mode(s, tool, sel, drag, .Dynamics)
		res.redraw = true
	case .Select_Articulation:
		chosen := pres.selected_articulation
		if tool.mode == .Note_Select && tool.sel_note.active {
			if score.apply_selected_note_articulation(s, tool.sel_note, chosen) {
				populate_selected_note_preview(s, tool.sel_note, &res)
				res.score_dirty = true
			}
		}
		else if tool.mode == .Note_Entry {
			tool.articulation = tool.articulation == chosen ? .None : chosen
			if tool.articulation != .None {
				tool.is_rest = false
			}
		}
		else if sel.active && tool.mode == .Select {
			tool.artic_kind = chosen
			if score.apply_selection_articulation(s, sel^, chosen) {
				res.score_dirty = true
			}
		}
		else {
			tool.artic_kind = chosen
			set_editor_mode(s, tool, sel, drag, .Articulation)
		}
		res.redraw = true
	case .Clear_Articulation:
		if tool.mode == .Note_Select && tool.sel_note.active {
			if score.apply_selected_note_articulation(s, tool.sel_note, .None) {
				res.score_dirty = true
			}
		}
		else if tool.mode == .Note_Entry {
			tool.articulation = .None
		}
		else if sel.active && tool.mode == .Select {
			if score.clear_selection_articulations(s, sel^) {
				res.score_dirty = true
			}
		}
		else if tool.mode == .Articulation {
			set_editor_mode(s, tool, sel, drag, .Select)
		}
		else {
			tool.articulation = .None
		}
		res.redraw = true
	case .Arm_Articulation_Tool:
		tool.artic_kind =
			pres.selected_articulation != .None ? pres.selected_articulation : .Accent
		set_editor_mode(s, tool, sel, drag, .Articulation)
		res.redraw = true
	case .Select_Phrase:
		tool.phrase_kind = pres.selected_phrase
		if sel.active && tool.mode == .Select {
			if score.apply_selection_phrase(s, sel^, pres.selected_phrase) {
				res.score_dirty = true
			}
		}
		else {
			set_editor_mode(s, tool, sel, drag, .Phrase)
		}
		res.redraw = true
	case .Clear_Phrases:
		if sel.active && score.clear_selection_phrases(s, sel^) {
			res.score_dirty = true
		}
		else if tool.mode == .Phrase {
			set_editor_mode(s, tool, sel, drag, .Select)
		}
		res.redraw = true
	case .Arm_Phrase_Tool:
		tool.phrase_kind = pres.selected_phrase != .None ? pres.selected_phrase : .Slur
		set_editor_mode(s, tool, sel, drag, .Phrase)
		res.redraw = true
	case .Set_Measure_Number_Mode:
		if score.set_measure_number_mode(s, pres.selected_mnum_mode) {
			res.score_dirty = true
		}
		res.redraw = true
	case .Select_Rehearsal_Mark:
		chosen := pres.selected_rehearsal != .None ? pres.selected_rehearsal : .Measure_Number
		tool.rehearsal_kind = chosen
		tbuf := pres.text_buf
		custom_str := layer.text_buf_str(&tbuf)
		if chosen == .Custom {
			score.set_editor_tool_rehearsal_custom(tool, custom_str)
			custom_str = score.editor_tool_rehearsal_custom_str(tool)
		}
		if sel.active && tool.mode == .Select {
			if score.apply_selection_rehearsal_mark(s, sel^, chosen, custom_str) {
				res.score_dirty = true
			}
		}
		else {
			set_editor_mode(s, tool, sel, drag, .Rehearsal)
		}
		res.redraw = true
	case .Arm_Rehearsal_Tool:
		chosen := pres.selected_rehearsal != .None ? pres.selected_rehearsal : .Measure_Number
		tool.rehearsal_kind = chosen
		tbuf := pres.text_buf
		custom_str := layer.text_buf_str(&tbuf)
		if len(custom_str) > 0 {
			score.set_editor_tool_rehearsal_custom(tool, custom_str)
		}
		set_editor_mode(s, tool, sel, drag, .Rehearsal)
		res.redraw = true
	case .Clear_Rehearsal_Marks:
		if sel.active && score.clear_selection_rehearsal_marks(s, sel^) {
			res.score_dirty = true
		}
		else if tool.mode == .Rehearsal {
			set_editor_mode(s, tool, sel, drag, .Select)
		}
		res.redraw = true
	case .Apply_Signature:
		drag.last_sig_is_minor = pres.sig_is_minor
		if score.apply_selection_signatures(s, sel^, pres.sig_time, pres.sig_key, true, true) {
			res.score_dirty = true
			if is_playing {
				res.stop_playback = true
			}
		}
		res.redraw = true
	case .Reset_Signature:
		if score.reset_selection_signatures(s, sel^) {
			res.score_dirty = true
			if is_playing {
				res.stop_playback = true
			}
		}
		res.redraw = true
	case .Apply_Transpose:
		drag.transpose_prefs_init = true
		drag.last_transpose_up = pres.transpose_up
		drag.last_transpose_diatonic = pres.transpose_diatonic
		drag.last_transpose_interval = pres.transpose_interval
		drag.last_transpose_diatonic_step = clamp(pres.transpose_diatonic_step, 1, 7)
		drag.last_transpose_octaves = clamp(pres.transpose_octaves, 0, 2)

		diatonic_steps :=
			(drag.last_transpose_diatonic_step + drag.last_transpose_octaves * 7) *
			(pres.transpose_up ? 1 : -1)
		mutated := false
		if tool.mode == .Note_Select && tool.sel_note.active {
			if pres.transpose_diatonic {
				mutated = score.transpose_selected_note_diatonic(s, &tool.sel_note, diatonic_steps)
			}
			else {
				mutated = score.transpose_selected_note_interval(
					s,
					&tool.sel_note,
					pres.transpose_interval,
					pres.transpose_up,
					drag.last_transpose_octaves,
				)
			}
			if mutated {
				populate_selected_note_preview(s, tool.sel_note, &res)
			}
		}
		else if sel.active {
			if pres.transpose_diatonic {
				mutated = score.transpose_selection_diatonic(s, sel^, diatonic_steps)
			}
			else {
				mutated = score.transpose_selection_interval(
					s,
					sel^,
					pres.transpose_interval,
					pres.transpose_up,
					drag.last_transpose_octaves,
				)
			}
		}
		if mutated {
			res.score_dirty = true
			if is_playing {
				res.stop_playback = true
			}
		}
		res.redraw = true
	case .Apply_Tempo:
		if score.apply_score_tempo(s, sel^, pres.value) {
			res.score_dirty = true
			if is_playing {
				res.stop_playback = true
			}
		}
		res.redraw = true
	case .Reset_Tempo:
		if score.reset_score_tempo(s, sel^) {
			res.score_dirty = true
			if is_playing {
				res.stop_playback = true
			}
		}
		res.redraw = true
	case .Apply_Text_Edit:
		txt_target := drag.popup_text_target
		drag.popup_text_target = {}
		tbuf := pres.text_buf
		raw_str := layer.text_buf_str(&tbuf)
		if txt_target.kind == .Staff_Text || txt_target.kind == .Page_Text {
			tool.text_style = pres.text_style
		}
		if score.apply_text_edit_target(s, txt_target, raw_str, pres.text_style) {
			res.score_dirty = true
		}
		if tool.mode == .Lyrics && tool.lyric_cur.active {
			score.lyric_cursor_validate(s, &tool.lyric_cur)
		}
		res.redraw = true
	case .Reset_Text_Style:
		txt_target := drag.popup_text_target
		drag.popup_text_target = {}
		if score.reset_text_edit_target_style(s, txt_target) {
			res.score_dirty = true
		}
		if tool.mode == .Lyrics && tool.lyric_cur.active {
			score.lyric_cursor_validate(s, &tool.lyric_cur)
		}
		res.redraw = true
	case .Remove_Text:
		txt_target := drag.popup_text_target
		drag.popup_text_target = {}
		if score.remove_text_edit_target(s, txt_target) {
			res.score_dirty = true
		}
		if tool.mode == .Lyrics && tool.lyric_cur.active {
			score.lyric_cursor_validate(s, &tool.lyric_cur)
		}
		res.redraw = true
	case .Select_Part_View:
		skip_history^ = true
		if score.set_active_part_view(s, pres.selected_part_view) {
			score.cancel_layout_drag(s, &drag.layout)
			score.cancel_dynamic_drag(&drag.dyn_drag)
			score.cancel_phrase_drag(&drag.phrase_drag)
			sel^ = {}
			if tool.mode == .Note_Select {
				tool.sel_note = {}
				tool.mode = .Note_Entry
			}
			else if tool.mode == .Lyrics && tool.lyric_cur.active {
				p_lo, p_hi := score.visible_part_range(s)
				if tool.lyric_cur.part_idx < p_lo ||
				   tool.lyric_cur.part_idx >= p_hi ||
				   !score.lyric_cursor_validate(s, &tool.lyric_cur) {
					tool.lyric_cur.active = false
				}
			}
			part_layout := score.compute_score_layout(s, &fonts.music)
			cam^ = score.fit_score_camera(s, &part_layout, win_w, win_h)
			if is_playing {
				res.stop_playback = true
			}
		}
		res.redraw = true
	case .Add_Part:
		drag.last_add_preset = pres.add_part_preset
		if new_idx, ok := score.add_part_from_preset(s, pres.add_part_preset); ok {
			res.score_dirty = true
			if is_playing {
				res.stop_playback = true
			}
			if drag.popup.active && drag.popup.mode == .Parts_Picker {
				sync_parts_popup(&drag.popup, s)
				popup_scroll_parts_to_row(&drag.popup, new_idx)
			}
		}
		res.redraw = true
	case .Remove_Part:
		_, was_iso := score.isolated_part_index(s)
		if score.remove_part(s, pres.remove_part_idx) {
			res.score_dirty = true
			sel^ = {}
			if tool.mode == .Note_Select {
				tool.sel_note = {}
				tool.mode = .Note_Entry
			}
			else if tool.mode == .Lyrics && tool.lyric_cur.active {
				tool.lyric_cur.active = false
			}
			_, now_iso := score.isolated_part_index(s)
			if was_iso != now_iso {
				part_layout := score.compute_score_layout(s, &fonts.music)
				cam^ = score.fit_score_camera(s, &part_layout, win_w, win_h)
			}
			if is_playing {
				res.stop_playback = true
			}
			if drag.popup.active && drag.popup.mode == .Parts_Picker {
				sync_parts_popup(&drag.popup, s)
			}
		}
		res.redraw = true
	case .Move_Part:
		if score.move_part(s, pres.move_part_src, pres.move_part_dst) {
			res.score_dirty = true
			if _, is_iso := score.isolated_part_index(s); !is_iso {
				sel^ = {}
			}
			if tool.sel_note.active {
				tool.sel_note.part_idx = score.remap_moved_part_index(
					tool.sel_note.part_idx,
					pres.move_part_src,
					pres.move_part_dst,
				)
			}
			if is_playing {
				res.stop_playback = true
			}
			if drag.popup.active && drag.popup.mode == .Parts_Picker {
				sync_parts_popup(&drag.popup, s)
				drag.popup.hovered_part_row = pres.move_part_dst
				popup_scroll_parts_to_row(&drag.popup, pres.move_part_dst)
			}
		}
		res.redraw = true
	case .Select_Export_Format:
		skip_history^ = true
		switch pres.selected_export {
		case .TOML:
			res.score_dirty = true
		case .MusicXML:
			res.export_musicxml = true
		case .MIDI:
			res.export_midi = true
		case .PDF:
			res.export_pdf = true
		}
		res.redraw = true
	case .Cancel:
		drag.popup_target = {}
		drag.popup_text_target = {}
		drag.popup_style_target = .None
		res.redraw = true
	case .Apply:
		layout := score.compute_score_layout(s, &fonts.music)
		sync_mod := win.shift_held() || win.ctrl_held()
		if score.apply_layout_target_value(
			s,
			&layout,
			&fonts.music,
			drag.popup_target,
			pres.value,
			pres.value_y,
			&fonts.text,
			sync_mod,
		) {
			res.score_dirty = true
		}
		drag.popup_target = {}
		drag.popup_text_target = {}
		drag.popup_style_target = .None
		res.redraw = true
	case .Reset:
		layout := score.compute_score_layout(s, &fonts.music)
		sync_mod := win.shift_held() || win.ctrl_held()
		if score.reset_layout_target(s, &layout, drag.popup_target, sync_mod) {
			res.score_dirty = true
		}
		drag.popup_target = {}
		drag.popup_text_target = {}
		drag.popup_style_target = .None
		res.redraw = true
	case .Outside_Right_Click:
		drag.popup_target = {}
		drag.popup_text_target = {}
		drag.popup_style_target = .None
		if pres.click_pos.y > layer.TOOLBAR_H && pres.click_pos.y < win_h - layer.STATUS_H {
			layout := score.compute_score_layout(s, &fonts.music)
			world := layer.screen_to_world(cam^, win_w, win_h, pres.click_pos)
			opened := false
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
				   box_target.kind != .Page_Text_Mark {
					opened = open_target_popup(
						drag,
						s,
						&layout,
						&fonts.music,
						box_target,
						&fonts.text,
					)
				}
			}
			if !opened {
				et, _ := score.resolve_text_edit_target(
					s,
					&layout,
					fonts,
					world,
					false,
					tool.mode == .Text,
				)
				if et.kind != .None {
					skip_history^ = true
					open_text_editor_popup(drag, s, tool, et)
				}
			}
		}
		res.redraw = true
	}
	return res
}
