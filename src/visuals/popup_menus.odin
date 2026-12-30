package visuals

import "core:fmt"
import "layer"
import "score"
import "theory"
import win "window"

open_target_popup :: proc(
	drag: ^Drag_State,
	s: ^score.Score,
	layout: ^score.Score_Layout,
	atlas: ^layer.Glyph_Atlas,
	target: score.Layout_Target,
	text_atlas: ^layer.Glyph_Atlas = nil,
) -> bool {
	metrics, ok := score.layout_target_metrics(s, layout, atlas, target, text_atlas)
	if !ok {
		return false
	}
	title_buf: [64]u8
	title_str: string
	is_dyn := score.is_dynamic_layout_kind(target.kind)
	is_phr := score.is_phrase_layout_kind(target.kind)
	is_txt := score.is_text_layout_kind(target.kind)
	is_peak := score.is_curve_peak_layout_kind(target.kind)
	is_margin := score.is_page_margin_layout_kind(target.kind)
	is_staff_pos := score.is_staff_position_layout_kind(target.kind)
	is_note_mark := score.is_note_mark_layout_kind(target.kind)
	unit_lbl := ""
	if is_margin {
		unit_lbl = "Margin"
		#partial switch target.kind {
		case .Margin_Left:
			title_str = "Left Page Margin"
		case .Margin_Right:
			title_str = "Right Page Margin"
		case .Margin_Top:
			title_str = "Top Page Margin"
		case .Margin_Bottom:
			title_str = "Bottom Page Margin"
		}
	}
	else if target.kind == .System_Pos {
		unit_lbl = "Y Offset (+down)"
		title_str = fmt.bprintf(title_buf[:], "System %d Vertical Position", target.sys_idx + 1)
	}
	else if target.kind == .Staff_Spacing {
		unit_lbl = "Gap Offset (+wider)"
		title_str = fmt.bprintf(title_buf[:], "Staff %d Vertical Spacing", target.flat_staff + 1)
	}
	else if target.kind == .Accidental {
		p_buf: [16]u8
		pname := "Note"
		if _, note_ptr, n_ok := score.lookup_note(
			s,
			target.part_idx,
			target.staff_idx,
			target.measure_idx,
			target.voice_idx,
			target.entry_idx,
			target.note_idx,
		); n_ok {
			part := &s.parts[target.part_idx]
			sm := &part.staves[target.staff_idx].measures[target.measure_idx]
			d_to_w, c_to_w, _ := theory.effective_transposition(
				part.transpose,
				sm.meta.key_sig,
				!s.concert_pitch,
			)
			pname = theory.format_pitch_name(
				p_buf[:],
				theory.transpose_pitch(note_ptr.pitch, d_to_w, c_to_w),
			)
		}
		title_str = fmt.bprintf(
			title_buf[:],
			"Accidental Offset (%s, Bar %d)",
			pname,
			target.measure_idx + 1,
		)
	}
	else if target.kind == .Articulation_Mark {
		alabel := "Articulation"
		if entry_ptr, e_ok := score.lookup_entry(
			s,
			target.part_idx,
			target.staff_idx,
			target.measure_idx,
			target.voice_idx,
			target.entry_idx,
		); e_ok && entry_ptr.articulation != .None {
			alabel = theory.articulation_label(entry_ptr.articulation)
		}
		title_str = fmt.bprintf(
			title_buf[:],
			"%s Offset (Bar %d)",
			alabel,
			target.measure_idx + 1,
		)
	}
	else if target.kind == .Tie_Peak {
		title_str = fmt.bprintf(title_buf[:], "Tie Arch (Bar %d)", target.measure_idx + 1)
	}
	else if is_txt {
		#partial switch target.kind {
		case .Title_Text:
			title_str = "Title Offset"
		case .Subtitle_Text:
			title_str = "Subtitle Offset"
		case .Composer_Text:
			title_str = "Composer Offset"
		case .Part_Header_Text:
			title_str = "Part Header Offset"
		case .Part_Label_Text:
			abbr_buf: [24]u8
			pname := "Part"
			if target.part_idx >= 0 &&
			   target.part_idx < len(s.parts) &&
			   len(s.parts[target.part_idx].name) > 0 {
				pname = theory.abbreviate_part_name(s.parts[target.part_idx].name, abbr_buf[:])
			}
			title_str = fmt.bprintf(
				title_buf[:],
				"%s Label (Sys %d)",
				pname,
				target.sys_idx + 1,
			)
		case .Tempo_Mark:
			title_str = fmt.bprintf(
				title_buf[:],
				"Tempo Mark (Bar %d)",
				target.measure_idx + 1,
			)
		case .Staff_Text_Mark:
			title_str = fmt.bprintf(
				title_buf[:],
				"Staff Text Offset (Bar %d)",
				target.measure_idx + 1,
			)
		case .Page_Text_Mark:
			title_str = fmt.bprintf(
				title_buf[:],
				"Page Text Offset (Page %d)",
				target.page_idx + 1,
			)
		case .Lyric_Mark:
			title_str = fmt.bprintf(
				title_buf[:],
				"Lyric Offset (V%d, Bar %d)",
				target.verse_idx + 1,
				target.measure_idx + 1,
			)
		case .Measure_Number:
			title_str = fmt.bprintf(
				title_buf[:],
				"Measure Number Offset (Sys %d, Bar %d)",
				target.sys_idx + 1,
				target.measure_idx + 1,
			)
		case .Rehearsal_Mark:
			title_str = fmt.bprintf(
				title_buf[:],
				"Rehearsal Box Offset (Bar %d)",
				target.measure_idx + 1,
			)
		}
	}
	else if is_phr {
		plabel := "Slur"
		if pm_ptr, pm_ok := score.lookup_phrase(
			s,
			target.part_idx,
			target.staff_idx,
			target.phrase_idx,
		); pm_ok {
			plabel = theory.phrase_label(pm_ptr.kind)
		}
		#partial switch target.kind {
		case .Phrase_Start:
			title_str = fmt.bprintf(
				title_buf[:],
				"%s Start (Bar %d)",
				plabel,
				target.measure_idx + 1,
			)
		case .Phrase_End:
			title_str = fmt.bprintf(
				title_buf[:],
				"%s End (Bar %d)",
				plabel,
				target.measure_idx + 1,
			)
		case .Phrase_Peak:
			title_str = fmt.bprintf(
				title_buf[:],
				"%s Arch (Bar %d)",
				plabel,
				target.measure_idx + 1,
			)
		case:
			title_str = fmt.bprintf(
				title_buf[:],
				"%s Offset (Bar %d)",
				plabel,
				target.measure_idx + 1,
			)
		}
	}
	else if is_dyn {
		dlabel := "Dynamic"
		if dm_ptr, dm_ok := score.lookup_dynamic(
			s,
			target.part_idx,
			target.staff_idx,
			target.dynamic_idx,
		); dm_ok {
			dlabel = theory.dynamic_label(dm_ptr.kind)
		}
		#partial switch target.kind {
		case .Dynamic_Start:
			title_str = fmt.bprintf(
				title_buf[:],
				"%s Start (Bar %d)",
				dlabel,
				target.measure_idx + 1,
			)
		case .Dynamic_End:
			title_str = fmt.bprintf(
				title_buf[:],
				"%s End (Bar %d)",
				dlabel,
				target.measure_idx + 1,
			)
		case:
			title_str = fmt.bprintf(
				title_buf[:],
				"%s Offset (Bar %d)",
				dlabel,
				target.measure_idx + 1,
			)
		}
	}
	else if target.kind == .Note_Handle {
		is_rest := false
		if entry_ptr, e_ok := score.lookup_entry(
			s,
			target.part_idx,
			target.staff_idx,
			target.measure_idx,
			target.voice_idx,
			target.entry_idx,
		); e_ok && len(entry_ptr.notes) == 0 {
			is_rest = true
		}
		title_str = fmt.bprintf(
			title_buf[:],
			"%s Position (Bar %d, #%d)",
			is_rest ? "Rest" : "Note",
			target.measure_idx + 1,
			target.entry_idx + 1,
		)
	}
	else {
		title_str = fmt.bprintf(title_buf[:], "Bar %d Barline / Width", target.measure_idx + 1)
	}
	drag.popup_target = target
	is_barline := target.kind == .Barline
	drag.popup_style_target = is_barline ? .Layout_Barline : .None
	cur_style := is_barline ? score.barline_style_at(s, target.measure_idx) : .Single_Thin
	if is_barline && target.measure_idx == -1 {
		popup_open_style_picker(
			&drag.popup,
			"Opening Barline (Bar 1)",
			cur_style,
			metrics.world_pos,
			false,
		)
		return true
	}
	popup_open(
		&drag.popup,
		title_str,
		metrics.cur_val,
		metrics.default_val,
		metrics.min_val,
		metrics.max_val,
		metrics.world_pos,
		is_barline,
		cur_style,
		metrics.has_y,
		metrics.cur_val_y,
		metrics.default_val_y,
		metrics.min_val_y,
		metrics.max_val_y,
		is_dyn || is_phr || is_txt || is_peak || is_staff_pos || is_note_mark,
		unit_lbl,
	)
	return true
}

open_text_editor_popup :: proc(
	drag: ^Drag_State,
	s: ^score.Score,
	tool: ^score.Editor_Tool,
	target: score.Text_Edit_Target,
) -> bool {
	cur_text, eff_style, def_style, can_del, ok := score.inspect_text_edit_target(
		s,
		target,
		tool.text_style,
	)
	if !ok {
		return false
	}
	score.cancel_layout_drag(s, &drag.layout)
	drag.text_click_pending = false
	drag.popup_target = {}
	drag.popup_style_target = .None
	drag.popup_text_target = target

	title_buf: [64]u8
	title_str: string
	switch target.kind {
	case .None:
		return false
	case .Title:
		title_str = "Edit Title & Style"
	case .Subtitle:
		title_str = "Edit Subtitle & Style"
	case .Composer:
		title_str = "Edit Composer & Style"
	case .Part_Header, .Part_Label:
		title_str = fmt.bprintf(title_buf[:], "Edit Part %d Name & Style", target.part_idx + 1)
	case .Staff_Text:
		title_str = fmt.bprintf(
			title_buf[:],
			target.is_new ? "Add Staff Text (Bar %d)" : "Edit Staff Text (Bar %d)",
			target.measure_idx + 1,
		)
	case .Page_Text:
		title_str = fmt.bprintf(
			title_buf[:],
			target.is_new ? "Add Page Text (Page %d)" : "Edit Page Text (Page %d)",
			target.page_idx + 1,
		)
	case .Lyric:
		title_str = fmt.bprintf(
			title_buf[:],
			"Edit Lyric & Staff Font (V%d, Bar %d)",
			target.verse_idx + 1,
			target.measure_idx + 1,
		)
	}
	popup_open_text_editor(
		&drag.popup,
		title_str,
		cur_text,
		eff_style,
		def_style,
		can_del,
		target.world_pos,
	)
	return true
}

@(private)
open_barline_picker_menu :: proc(
	drag: ^Drag_State,
	s: ^score.Score,
	atlas: ^layer.Glyph_Atlas,
	cam: layer.Camera,
	sel: ^score.Selection,
	tool: ^score.Editor_Tool,
	from_toolbar: bool,
	win_w, win_h: f32,
) -> bool {
	if !from_toolbar && tool.mode == .Layout {
		mouse := win.mouse_pos()
		if mouse.y > layer.TOOLBAR_H && mouse.y < win_h - layer.STATUS_H {
			layout := score.compute_score_layout(s, atlas)
			world := layer.screen_to_world(cam, win_w, win_h, mouse)
			target := score.resolve_layout_target(s, &layout, atlas, world)
			if target.kind == .Barline {
				score.cancel_layout_drag(s, &drag.layout)
				if metrics, ok := score.layout_target_metrics(s, &layout, atlas, target); ok {
					title_buf: [64]u8
					title_str :=
						target.measure_idx == -1 ? "Opening Barline (Bar 1)" : fmt.bprintf(title_buf[:], "Select Barline (Bar %d)", target.measure_idx + 1)
					drag.popup_target = target
					drag.popup_style_target = .Layout_Barline
					popup_open_style_picker(
						&drag.popup,
						title_str,
						score.barline_style_at(s, target.measure_idx),
						metrics.world_pos,
						false,
					)
					return true
				}
			}
			if sys_i, _, _, _, m_idx, _, ok := score.locate_measure_at_world(
				s,
				&layout,
				world,
				layout.space * 3.0,
			); ok {
				score.cancel_layout_drag(s, &drag.layout)
				bx, bw := score.measure_x_and_w(&layout, m_idx)
				bhy := score.barline_handle_y(layout.systems[sys_i].y, layout.space)
				bar_target := score.Layout_Target {
					kind        = .Barline,
					sys_idx     = sys_i,
					measure_idx = m_idx,
					x           = bx + bw,
					y           = bhy,
				}
				title_buf: [64]u8
				title_str := fmt.bprintf(title_buf[:], "Select Barline (Bar %d)", m_idx + 1)
				drag.popup_target = bar_target
				drag.popup_style_target = .Layout_Barline
				popup_open_style_picker(
					&drag.popup,
					title_str,
					score.barline_style_at(s, m_idx),
					{bx + bw, bhy},
					false,
				)
				return true
			}
		}
	}

	total_bars := score.measure_count(s)
	if total_bars <= 0 {
		return false
	}
	if !sel.active {
		if tool.mode != .Select {
			set_editor_mode(s, tool, sel, drag, .Select)
		}
		staves := max(1, score.total_staff_count(s))
		sel^ = score.Selection {
			active        = true,
			start_staff   = 0,
			end_staff     = staves - 1,
			start_measure = 0,
			end_measure   = 0,
		}
	}
	else {
		reset_editor_interaction(s, drag)
	}

	title_buf: [64]u8
	title_str: string
	if sel.start_measure == sel.end_measure {
		title_str = fmt.bprintf(title_buf[:], "Select Barline (Bar %d)", sel.start_measure + 1)
	}
	else {
		title_str = fmt.bprintf(
			title_buf[:],
			"Select Barline (Bars %d-%d)",
			sel.start_measure + 1,
			sel.end_measure + 1,
		)
	}
	drag.popup_target = {}
	drag.popup_style_target = .Selection
	popup_open_style_picker(
		&drag.popup,
		title_str,
		score.selection_barline_preview(s, sel^),
		{BTN_BARLINE_X + BTN_SIZE * 0.5, BTN_ROW2_Y + BTN_SIZE + 4.0},
		true,
	)
	return true
}

@(private)
open_dynamics_picker_menu :: proc(
	drag: ^Drag_State,
	s: ^score.Score,
	sel: ^score.Selection,
	tool: ^score.Editor_Tool,
) -> bool {
	if score.measure_count(s) <= 0 {
		return false
	}
	score.cancel_layout_drag(s, &drag.layout)
	score.cancel_dynamic_drag(&drag.dyn_drag)
	drag.popup_target = {}
	drag.popup_style_target = .None

	has_sel := sel.active && tool.mode == .Select
	cur_dyn: theory.Dynamic_Kind = tool.dyn_kind != .None ? tool.dyn_kind : .MF
	title_buf: [64]u8
	title_str: string
	if has_sel {
		sel_dyn := score.selection_dynamic_preview(s, sel^)
		if sel_dyn != .None {
			cur_dyn = sel_dyn
		}
		if sel.start_measure == sel.end_measure {
			if score.selection_is_submeasure(s, sel^) {
				b_buf: [32]u8
				sb, eb := score.selection_beat_bounds(s, sel^)
				meta := score.measure_meta_at(s, sel.start_measure)
				btag := theory.format_beat_range(b_buf[:], sb, eb, meta.time_sig)
				title_str = fmt.bprintf(
					title_buf[:],
					"Dynamics (Bar %d, %s)",
					sel.start_measure + 1,
					btag,
				)
			}
			else {
				title_str = fmt.bprintf(title_buf[:], "Dynamics (Bar %d)", sel.start_measure + 1)
			}
		}
		else {
			title_str = fmt.bprintf(
				title_buf[:],
				"Dynamics (Bars %d-%d)",
				sel.start_measure + 1,
				sel.end_measure + 1,
			)
		}
	}
	else {
		title_str = "Select Dynamic / Marking"
	}

	popup_open_dynamic_picker(
		&drag.popup,
		title_str,
		cur_dyn,
		{BTN_DYNAMICS_X + BTN_SIZE * 0.5, BTN_ROW2_Y + BTN_SIZE + 4.0},
		true,
		has_sel,
	)
	return true
}

@(private)
open_articulation_picker_menu :: proc(
	drag: ^Drag_State,
	s: ^score.Score,
	sel: ^score.Selection,
	tool: ^score.Editor_Tool,
) -> bool {
	if score.measure_count(s) <= 0 {
		return false
	}
	score.cancel_layout_drag(s, &drag.layout)
	score.cancel_dynamic_drag(&drag.dyn_drag)
	drag.popup_target = {}
	drag.popup_style_target = .None

	has_sel := sel.active && tool.mode == .Select
	cur_art: theory.Articulation_Kind = .None
	title_buf: [64]u8
	title_str: string

	if tool.mode == .Note_Select && tool.sel_note.active {
		cur_art = score.selected_note_articulation(s, tool.sel_note)
		title_str = fmt.bprintf(
			title_buf[:],
			"Note Articulation (Bar %d)",
			tool.sel_note.measure_idx + 1,
		)
	}
	else if tool.mode == .Note_Entry {
		cur_art = tool.articulation
		title_str = "Note Entry Articulation"
	}
	else if has_sel {
		cur_art = score.selection_articulation_preview(s, sel^)
		if sel.start_measure == sel.end_measure {
			if score.selection_is_submeasure(s, sel^) {
				b_buf: [32]u8
				sb, eb := score.selection_beat_bounds(s, sel^)
				meta := score.measure_meta_at(s, sel.start_measure)
				btag := theory.format_beat_range(b_buf[:], sb, eb, meta.time_sig)
				title_str = fmt.bprintf(
					title_buf[:],
					"Articulations (Bar %d, %s)",
					sel.start_measure + 1,
					btag,
				)
			}
			else {
				title_str = fmt.bprintf(
					title_buf[:],
					"Articulations (Bar %d)",
					sel.start_measure + 1,
				)
			}
		}
		else {
			title_str = fmt.bprintf(
				title_buf[:],
				"Articulations (Bars %d-%d)",
				sel.start_measure + 1,
				sel.end_measure + 1,
			)
		}
	}
	else {
		cur_art = tool.artic_kind != .None ? tool.artic_kind : .Accent
		title_str = "Select Articulation Symbol"
	}

	popup_open_articulation_picker(
		&drag.popup,
		title_str,
		cur_art,
		{BTN_ARTIC_X + BTN_SIZE * 0.5, BTN_ROW2_Y + BTN_SIZE + 4.0},
		true,
		has_sel,
	)
	return true
}

@(private)
open_phrase_picker_menu :: proc(
	drag: ^Drag_State,
	s: ^score.Score,
	sel: ^score.Selection,
	tool: ^score.Editor_Tool,
) -> bool {
	if score.measure_count(s) <= 0 {
		return false
	}
	score.cancel_layout_drag(s, &drag.layout)
	score.cancel_dynamic_drag(&drag.dyn_drag)
	score.cancel_phrase_drag(&drag.phrase_drag)
	drag.popup_target = {}
	drag.popup_style_target = .None

	has_sel := sel.active && tool.mode == .Select
	cur_phr: theory.Phrase_Kind = tool.phrase_kind != .None ? tool.phrase_kind : .Slur
	title_buf: [64]u8
	title_str: string
	if has_sel {
		sel_phr := score.selection_phrase_preview(s, sel^)
		if sel_phr != .None {
			cur_phr = sel_phr
		}
		if sel.start_measure == sel.end_measure {
			title_str = fmt.bprintf(title_buf[:], "Slur / Phrase (Bar %d)", sel.start_measure + 1)
		}
		else {
			title_str = fmt.bprintf(
				title_buf[:],
				"Slur / Phrase (Bars %d-%d)",
				sel.start_measure + 1,
				sel.end_measure + 1,
			)
		}
	}
	else {
		title_str = "Select Slur / Portamento"
	}

	popup_open_phrase_picker(
		&drag.popup,
		title_str,
		cur_phr,
		{BTN_PHRASE_X + BTN_SIZE * 0.5, BTN_ROW2_Y + BTN_SIZE + 4.0},
		true,
		has_sel,
	)
	return true
}

@(private)
open_tempo_popup_menu :: proc(drag: ^Drag_State, s: ^score.Score, sel: score.Selection) -> bool {
	if score.measure_count(s) <= 0 {
		return false
	}
	score.cancel_layout_drag(s, &drag.layout)
	score.cancel_dynamic_drag(&drag.dyn_drag)
	score.cancel_phrase_drag(&drag.phrase_drag)
	drag.popup_target = {}
	drag.popup_style_target = .None

	cur_bpm, _ := score.selection_tempo_bpm(s, sel)
	title_buf: [64]u8
	title_str: string
	if sel.active {
		if sel.start_measure == sel.end_measure {
			title_str = fmt.bprintf(title_buf[:], "Tempo from Bar %d", sel.start_measure + 1)
		}
		else {
			title_str = fmt.bprintf(
				title_buf[:],
				"Tempo (Bars %d-%d)",
				sel.start_measure + 1,
				sel.end_measure + 1,
			)
		}
	}
	else {
		title_str = "Score Tempo (BPM)"
	}

	popup_open_tempo(
		&drag.popup,
		title_str,
		cur_bpm,
		{BTN_TEMPO_X + BTN_TEMPO_W * 0.5, BTN_ROW1_Y + BTN_SIZE + 4.0},
		true,
	)
	return true
}

@(private)
sync_parts_popup :: proc(popup: ^Layout_Popup, s: ^score.Score) {
	cnt := clamp(len(s.parts), 0, PARTS_POPUP_MAX)
	popup.part_count = cnt
	if iso_idx, is_iso := score.isolated_part_index(s); is_iso {
		popup.active_part_view = iso_idx
	}
	else {
		popup.active_part_view = -1
	}

	title := cnt > 1 ? "View & Manage Parts" : "Manage Score Parts"
	tlen := min(len(title), len(popup.title_buf))
	copy(popup.title_buf[:tlen], title[:tlen])
	popup.title_len = tlen

	for i in 0 ..< cnt {
		part := &s.parts[i]
		fallback_buf: [24]u8
		pname := len(part.name) > 0 ? part.name : fmt.bprintf(fallback_buf[:], "Part %d", i + 1)
		nlen := min(len(pname), len(popup.part_names[i]))
		copy(popup.part_names[i][:nlen], pname[:nlen])
		popup.part_name_lens[i] = u8(nlen)

		tr_tag := theory.transposition_tag(part.transpose)
		tag_buf: [24]u8
		ptag := ""
		if len(tr_tag) > 0 && len(part.staves) > 1 {
			ptag = fmt.bprintf(tag_buf[:], "%s, %d st.", tr_tag, len(part.staves))
		}
		else if len(tr_tag) > 0 {
			ptag = tr_tag
		}
		else if len(part.staves) > 1 {
			ptag = fmt.bprintf(tag_buf[:], "%d staves", len(part.staves))
		}
		else if len(part.staves) == 1 {
			switch part.staves[0].clef {
			case .Treble:
				ptag = "Treble"
			case .Treble_8vb:
				ptag = "Treble 8vb"
			case .Alto:
				ptag = "Alto"
			case .Tenor:
				ptag = "Tenor"
			case .Bass:
				ptag = "Bass"
			case .Percussion:
				ptag = "Perc."
			}
		}
		glen := min(len(ptag), len(popup.part_tags[i]))
		copy(popup.part_tags[i][:glen], ptag[:glen])
		popup.part_tag_lens[i] = u8(glen)
	}

	if cnt >= PARTS_POPUP_MAX {
		popup.add_dropdown_open = false
		popup.hovered_add_btn = false
	}
	if cnt <= 1 {
		popup.hovered_part_row = -2
		popup.hovered_remove_idx = -1
	}
	else {
		if popup.hovered_part_row > cnt {
			popup.hovered_part_row = cnt - 1
		}
		if popup.hovered_remove_idx >= cnt {
			popup.hovered_remove_idx = -1
		}
	}
	popup_clamp_parts_scroll(popup)
}

@(private)
open_parts_picker_menu :: proc(drag: ^Drag_State, s: ^score.Score) -> bool {
	if len(s.parts) <= 0 {
		return false
	}
	score.cancel_layout_drag(s, &drag.layout)
	score.cancel_dynamic_drag(&drag.dyn_drag)
	drag.popup_target = {}
	drag.popup_style_target = .None

	popup_open_parts_picker(
		&drag.popup,
		{BTN_PARTS_X + BTN_PARTS_W * 0.5, BTN_ROW1_Y + BTN_SIZE + 4.0},
		true,
		drag.last_add_preset,
	)
	sync_parts_popup(&drag.popup, s)
	if drag.popup.active_part_view >= 0 {
		popup_scroll_parts_to_row(&drag.popup, drag.popup.active_part_view)
	}
	return true
}

@(private)
open_export_picker_menu :: proc(drag: ^Drag_State, s: ^score.Score) -> bool {
	if score.measure_count(s) <= 0 {
		return false
	}
	score.cancel_layout_drag(s, &drag.layout)
	score.cancel_dynamic_drag(&drag.dyn_drag)
	score.cancel_phrase_drag(&drag.phrase_drag)
	drag.popup_target = {}
	drag.popup_style_target = .None

	popup_open_export_picker(
		&drag.popup,
		"Save / Export Score",
		{BTN_EXPORT_X + BTN_SIZE * 0.5, BTN_ROW1_Y + BTN_SIZE + 4.0},
		true,
	)
	return true
}

@(private)
open_rehearsal_picker_menu :: proc(
	drag: ^Drag_State,
	s: ^score.Score,
	sel: ^score.Selection,
	tool: ^score.Editor_Tool,
	anchor_world: [2]f32 = {},
	from_toolbar: bool = true,
) -> bool {
	total_bars := score.measure_count(s)
	if total_bars <= 0 {
		return false
	}
	score.cancel_layout_drag(s, &drag.layout)
	score.cancel_dynamic_drag(&drag.dyn_drag)
	score.cancel_phrase_drag(&drag.phrase_drag)
	drag.popup_target = {}
	drag.popup_style_target = .None

	has_sel := sel.active && tool.mode == .Select
	target_m := has_sel ? clamp(sel.start_measure, 0, total_bars - 1) : 0
	cur_reh := tool.rehearsal_kind != .None ? tool.rehearsal_kind : .Measure_Number
	custom_str := score.editor_tool_rehearsal_custom_str(tool)

	title_buf: [64]u8
	title_str: string
	if has_sel {
		if rm_idx, found := score.find_rehearsal_mark_at_measure(s, target_m); found {
			rm := s.rehearsal_marks[rm_idx]
			cur_reh = rm.kind
			if rm.kind == .Custom {
				custom_str = rm.label
			}
		}
		if sel.start_measure == sel.end_measure {
			title_str = fmt.bprintf(
				title_buf[:],
				"Measure # & Rehearsal (Bar %d)",
				target_m + 1,
			)
		}
		else {
			title_str = fmt.bprintf(
				title_buf[:],
				"Measure # & Rehearsal (Bars %d-%d)",
				sel.start_measure + 1,
				sel.end_measure + 1,
			)
		}
	}
	else {
		title_str = "Measure Numbers & Rehearsal Marks"
	}

	let_buf: [8]u8
	let_preview := score.preview_rehearsal_text_at_measure(s, target_m, .Letter, "", let_buf[:])
	anc :=
		from_toolbar ? [2]f32{BTN_REHEARSAL_X + BTN_SIZE * 0.5, BTN_ROW2_Y + BTN_SIZE + 4.0} : anchor_world
	popup_open_rehearsal_picker(
		&drag.popup,
		title_str,
		s.measure_numbers,
		cur_reh,
		custom_str,
		target_m,
		let_preview,
		anc,
		from_toolbar,
		has_sel,
	)
	return true
}

@(private)
open_transpose_picker_menu :: proc(
	drag: ^Drag_State,
	s: ^score.Score,
	sel: ^score.Selection,
	tool: ^score.Editor_Tool,
) -> bool {
	if score.measure_count(s) <= 0 {
		return false
	}
	if !(tool.mode == .Note_Select && tool.sel_note.active) && tool.mode != .Select {
		set_editor_mode(s, tool, sel, drag, .Select)
	}
	else {
		reset_editor_interaction(s, drag)
	}
	if tool.mode == .Select && !sel.active {
		sel^ = score.select_all_measures(s)
	}
	return popup_open_transpose_for_score(drag, s, sel^, tool^)
}
