package visuals

import "layer"
import "score"
import "theory"
import win "window"
import "wizard"

draw_scene_with_layout :: proc(
	scene: ^win.Scene,
	s: ^score.Score,
	layout: ^score.Score_Layout,
	fonts: ^layer.Fonts,
	cam: layer.Camera,
	sel: score.Selection,
	tool: score.Editor_Tool,
	wiz: ^wizard.Wizard_State,
	drag: Drag_State,
	is_playing: bool,
	playhead: score.Playhead = {},
	can_undo: bool = false,
	can_redo: bool = false,
) {
	win.scene_begin(scene, {0.22, 0.23, 0.25, 1.0})
	win_w := f32(scene.window.win_w)
	win_h := f32(scene.window.win_h)
	mouse := win.mouse_pos()
	wiz_open := wiz != nil && wiz.active

	sb := compute_canvas_scrollbars(layout, cam, win_w, win_h)
	hov_sb_axis := Scrollbar_Axis.None
	if !wiz_open && !drag.popup.active && !drag.panning {
		hov_sb_axis, _ = hit_test_canvas_scrollbar(sb, mouse.x, mouse.y)
	}
	on_scrollbar := drag.scroll_drag != .None || hov_sb_axis != .None

	layer.draw_pages(
		win.scene_layer(scene, layer.LAYER_PAGE),
		layout.sheet_w,
		layout.sheet_h,
		layout.page_step_x,
		layout.page_step_y,
		layout.page_count,
	)
	score.draw_score(win.scene_layer(scene, layer.LAYER_SCORE), s, layout, fonts)

	overlay := win.scene_layer(scene, layer.LAYER_OVERLAY)
	score.draw_overlay(overlay, s, layout, sel, &fonts.music, fonts)
	score.draw_playhead(overlay, s, layout, &fonts.music, playhead)
	if !wiz_open && tool.mode == .Layout {
		hovered := score.Layout_Target{}
		world_mouse := [2]f32{-1e9, -1e9}
		if !drag.panning &&
		   !on_scrollbar &&
		   !drag.layout.active &&
		   !drag.popup.active &&
		   mouse.y > layer.TOOLBAR_H &&
		   mouse.y < win_h - layer.STATUS_H {
			world_mouse = layer.screen_to_world(cam, win_w, win_h, mouse)
			hovered = score.resolve_layout_target(s, layout, &fonts.music, world_mouse, &fonts.text)
		}
		popup_target := drag.popup.active ? drag.popup_target : score.Layout_Target{}
		sync_mod := win.shift_held() || win.ctrl_held()
		score.draw_layout_overlay(
			overlay,
			s,
			layout,
			&fonts.music,
			drag.layout,
			hovered,
			popup_target,
			&fonts.text,
			sync_mod,
			world_mouse,
		)
	}
	else if !wiz_open && tool.mode == .Text {
		has_mouse :=
			!drag.panning &&
			!on_scrollbar &&
			mouse.y > layer.TOOLBAR_H &&
			mouse.y < win_h - layer.STATUS_H
		world_mouse := has_mouse ? layer.screen_to_world(cam, win_w, win_h, mouse) : [2]f32{}
		hov_text := score.Text_Edit_Target{}
		hov_rem := score.Text_Edit_Target{}
		if has_mouse && !drag.popup.active && !drag.layout.active {
			hov_rem = score.resolve_text_remove_badge(s, layout, fonts, world_mouse)
			if hov_rem.kind == .None {
				hov_text, _ = score.resolve_text_edit_target(
					s,
					layout,
					fonts,
					world_mouse,
					false,
					true,
				)
			}
		}
		else if drag.popup.active && drag.popup.mode == .Text_Editor {
			hov_text = drag.popup_text_target
		}
		score.draw_text_tool_overlay(
			overlay,
			s,
			layout,
			fonts,
			tool,
			hov_text,
			drag.layout,
			drag.popup.active,
			has_mouse,
			world_mouse,
			hov_rem,
		)
	}
	else if !wiz_open && tool.mode == .Lyrics {
		hov_cur := score.Lyric_Cursor{}
		has_hov := false
		if !drag.panning &&
		   !on_scrollbar &&
		   !drag.popup.active &&
		   !drag.selecting_lyric &&
		   mouse.y > layer.TOOLBAR_H &&
		   mouse.y < win_h - layer.STATUS_H {
			world_mouse := layer.screen_to_world(cam, win_w, win_h, mouse)
			hov_cur, _, has_hov = score.resolve_lyric_click_target(
				s,
				layout,
				fonts,
				world_mouse,
				tool.lyric_cur.verse,
			)
		}
		score.draw_lyrics_tool_overlay(overlay, s, layout, fonts, tool, hov_cur, has_hov)
	}
	else if !wiz_open && tool.mode == .Note_Select && tool.sel_note.active {
		score.draw_selected_note_overlay(overlay, s, layout, &fonts.music, tool.sel_note)
	}
	else if !wiz_open &&
	   tool.mode == .Erase &&
	   !drag.panning &&
	   !on_scrollbar &&
	   !drag.popup.active {
		if mouse.y > layer.TOOLBAR_H && mouse.y < win_h - layer.STATUS_H {
			world_mouse := layer.screen_to_world(cam, win_w, win_h, mouse)
			etarget := score.resolve_erase_target(s, layout, &fonts.music, world_mouse)
			score.draw_erase_cursor(overlay, s, layout, &fonts.music, etarget)
		}
	}
	else if !wiz_open && tool.mode == .Note_Entry && !drag.panning && !on_scrollbar {
		if mouse.y > layer.TOOLBAR_H && mouse.y < win_h - layer.STATUS_H {
			world_mouse := layer.screen_to_world(cam, win_w, win_h, mouse)
			eff_grace_free := tool.grace_free != win.shift_held()
			target := score.resolve_note_target(
				s,
				layout,
				&fonts.music,
				tool.duration,
				tool.is_dotted,
				tool.is_rest,
				tool.accidental,
				world_mouse,
				tool.is_grace,
				eff_grace_free,
			)
			score.draw_note_cursor(overlay, layout, &fonts.music, tool, target, world_mouse)
		}
	}
	else if !wiz_open &&
	   tool.mode == .Dynamics &&
	   !drag.panning &&
	   !on_scrollbar &&
	   !drag.popup.active {
		if mouse.y > layer.TOOLBAR_H && mouse.y < win_h - layer.STATUS_H {
			world_mouse := layer.screen_to_world(cam, win_w, win_h, mouse)
			act_dyn := tool.dyn_kind != .None ? tool.dyn_kind : .MF
			target := score.resolve_dynamic_target(
				s,
				layout,
				&fonts.music,
				world_mouse,
				drag.dyn_drag.active && theory.dynamic_is_spanner(act_dyn),
			)
			score.draw_dynamic_cursor(
				overlay,
				s,
				layout,
				fonts,
				act_dyn,
				target,
				drag.dyn_drag,
				world_mouse,
			)
		}
	}
	else if !wiz_open &&
	   tool.mode == .Articulation &&
	   !drag.panning &&
	   !on_scrollbar &&
	   !drag.popup.active {
		if mouse.y > layer.TOOLBAR_H && mouse.y < win_h - layer.STATUS_H {
			world_mouse := layer.screen_to_world(cam, win_w, win_h, mouse)
			act_art := tool.artic_kind != .None ? tool.artic_kind : .Accent
			target := score.resolve_articulation_target(s, layout, &fonts.music, world_mouse)
			score.draw_articulation_cursor(
				overlay,
				layout,
				&fonts.music,
				act_art,
				target,
				world_mouse,
			)
		}
	}
	else if !wiz_open &&
	   tool.mode == .Phrase &&
	   !drag.panning &&
	   !on_scrollbar &&
	   !drag.popup.active {
		if mouse.y > layer.TOOLBAR_H && mouse.y < win_h - layer.STATUS_H {
			world_mouse := layer.screen_to_world(cam, win_w, win_h, mouse)
			act_phr := tool.phrase_kind != .None ? tool.phrase_kind : .Slur
			target := score.resolve_phrase_target(s, layout, &fonts.music, world_mouse)
			score.draw_phrase_cursor(
				overlay,
				s,
				layout,
				fonts,
				act_phr,
				target,
				drag.phrase_drag,
				world_mouse,
			)
		}
	}
	else if !wiz_open &&
	   tool.mode == .Rehearsal &&
	   !drag.panning &&
	   !on_scrollbar &&
	   !drag.popup.active {
		if mouse.y > layer.TOOLBAR_H && mouse.y < win_h - layer.STATUS_H {
			world_mouse := layer.screen_to_world(cam, win_w, win_h, mouse)
			act_reh := tool.rehearsal_kind != .None ? tool.rehearsal_kind : .Measure_Number
			tool_copy := tool
			custom_str := score.editor_tool_rehearsal_custom_str(&tool_copy)
			target := score.resolve_rehearsal_target(s, layout, fonts, world_mouse)
			score.draw_rehearsal_cursor(
				overlay,
				s,
				layout,
				fonts,
				act_reh,
				custom_str,
				target,
				world_mouse,
			)
		}
	}

	ui_layer := win.scene_layer(scene, layer.LAYER_UI)
	if !wiz_open {
		draw_canvas_scrollbars(ui_layer, sb, drag.scroll_drag, hov_sb_axis)
	}
	if !wiz_open && drag.marquee {
		draw_marquee(
			ui_layer,
			f32(drag.press_pos.x),
			f32(drag.press_pos.y),
			f32(drag.cur_pos.x),
			f32(drag.cur_pos.y),
		)
	}
	barline_picker_open :=
		!wiz_open &&
		drag.popup.active &&
		drag.popup.mode == .Barline_Picker &&
		drag.popup.anchor_in_screen
	dynamics_picker_open :=
		!wiz_open &&
		drag.popup.active &&
		drag.popup.mode == .Dynamic_Picker &&
		drag.popup.anchor_in_screen
	artic_picker_open :=
		!wiz_open &&
		drag.popup.active &&
		drag.popup.mode == .Articulation_Picker &&
		drag.popup.anchor_in_screen
	parts_picker_open :=
		!wiz_open &&
		drag.popup.active &&
		drag.popup.mode == .Parts_Picker &&
		drag.popup.anchor_in_screen
	phrase_picker_open :=
		!wiz_open &&
		drag.popup.active &&
		drag.popup.mode == .Phrase_Picker &&
		drag.popup.anchor_in_screen
	tempo_popup_open :=
		!wiz_open &&
		drag.popup.active &&
		drag.popup.mode == .Tempo_Value &&
		drag.popup.anchor_in_screen
	export_picker_open :=
		!wiz_open &&
		drag.popup.active &&
		drag.popup.mode == .Export_Picker &&
		drag.popup.anchor_in_screen
	rehearsal_picker_open :=
		!wiz_open &&
		drag.popup.active &&
		drag.popup.mode == .Rehearsal_Picker &&
		drag.popup.anchor_in_screen
	transpose_picker_open :=
		!wiz_open &&
		drag.popup.active &&
		drag.popup.mode == .Transpose_Picker &&
		drag.popup.anchor_in_screen
	sig_picker_open :=
		!wiz_open &&
		drag.popup.active &&
		drag.popup.mode == .Signature_Picker &&
		drag.popup.anchor_in_screen
	draw_toolbar(
		ui_layer,
		s,
		layout,
		fonts,
		tool,
		sel,
		is_playing,
		win_w,
		barline_picker_open,
		dynamics_picker_open,
		artic_picker_open,
		can_undo,
		can_redo,
		parts_picker_open,
		phrase_picker_open,
		tempo_popup_open,
		export_picker_open,
		rehearsal_picker_open,
		transpose_picker_open,
		sig_picker_open,
	)
	draw_status_bar(ui_layer, s, layout, fonts, tool, sel, is_playing, playhead, win_w, win_h)

	pushed_popup := false
	if !wiz_open && drag.popup.active {
		popup_copy := drag.popup
		anchor_screen :=
			popup_copy.anchor_in_screen ? popup_copy.anchor_pos : layer.world_to_screen(cam, win_w, win_h, popup_copy.anchor_pos)
		win.scene_push(scene, .Screen)
		draw_layout_popup(win.scene_peek(scene), &popup_copy, fonts, anchor_screen, win_w, win_h)
		pushed_popup = true
	}

	pushed_wizard := false
	if wiz_open {
		win.scene_push(scene, .Screen)
		wizard.draw_wizard(win.scene_peek(scene), wiz, fonts, win_w, win_h)
		pushed_wizard = true
	}

	pushed_tooltip := false
	if !wiz_open && win.ctrl_held() && mouse.y >= 0.0 && mouse.y <= layer.TOOLBAR_H {
		thit, btn_rect := toolbar_hit_test(mouse.x, mouse.y)
		if label := toolbar_hit_label(thit, is_playing); len(label) > 0 {
			win.scene_push(scene, .Screen)
			draw_toolbar_tooltip(win.scene_peek(scene), &fonts.text, label, btn_rect, win_w, win_h)
			pushed_tooltip = true
		}
	}

	win.scene_end(scene, cam)

	if pushed_tooltip {
		win.scene_pop(scene)
	}
	if pushed_wizard {
		win.scene_pop(scene)
	}
	if pushed_popup {
		win.scene_pop(scene)
	}
}