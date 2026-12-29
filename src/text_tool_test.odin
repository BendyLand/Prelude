package main

import "core:os"
import "core:strings"
import "core:testing"
import "visuals"
import "visuals/layer"
import "visuals/score"
import "visuals/theory"
import win "visuals/window"

@(test)
test_text_tool_annotations_formatting_and_header_edits :: proc(t: ^testing.T) {
	s := score.make_demo()
	defer score.destroy(&s)

	music_bytes, m_err := os.read_entire_file("Bravura.otf", context.allocator)
	mono_bytes, t_err := os.read_entire_file(layer.TEXT_FONT_PATH, context.allocator)
	serif_it_bytes, i_err := os.read_entire_file(layer.ITALIC_FONT_PATH, context.allocator)
	serif_bold_bytes, sb_err := os.read_entire_file(layer.SERIF_BOLD_FONT_PATH, context.allocator)
	testing.expect(
		t,
		m_err == nil && t_err == nil && i_err == nil && sb_err == nil,
		"Bundled music and Liberation fonts should be readable",
	)
	defer {
		delete(music_bytes)
		delete(mono_bytes)
		delete(serif_it_bytes)
		delete(serif_bold_bytes)
	}
	fonts := layer.Fonts{}
	fonts.music.font_bytes = music_bytes
	fonts.text.font_bytes = mono_bytes
	fonts.italic.font_bytes = serif_it_bytes
	fonts.serif_bold.font_bytes = serif_bold_bytes
	defer {
		fonts.music.font_bytes = nil
		fonts.text.font_bytes = nil
		fonts.italic.font_bytes = nil
		fonts.serif_bold.font_bytes = nil
	}

	layout := score.compute_score_layout(&s, &fonts.music)

	// 1. Hit-test existing Title & Composer, and empty [Add Subtitle] placeholder
	tg_title := score.compute_title_geometry(&s, &layout, &fonts.text, &fonts)
	testing.expect(t, tg_title.visible, "Demo title should be visible")
	et_title, _ := score.resolve_text_edit_target(
		&s,
		&layout,
		&fonts,
		{tg_title.box.x + tg_title.box.w * 0.5, tg_title.box.y + tg_title.box.h * 0.5},
		false,
		true,
	)
	testing.expect(t, et_title.kind == .Title && !et_title.is_new, "Clicking title must resolve .Title")
	testing.expect(
		t,
		score.apply_text_edit_target(
			&s,
			et_title,
			"Nocturne in D",
			theory.Text_Style{font = .Serif, bold = true, align = .Center, size = 24.0},
		),
		"Updating title text and style should succeed",
	)

	// Empty subtitle must NOT expose any placeholder box; when a subtitle exists, it is editable & fully deletable
	empty_sub_hit, _ := score.resolve_text_edit_target(
		&s,
		&layout,
		&fonts,
		{s.page.width_pt * 0.5, s.page.margin_top * 0.65 + 16.0},
		false,
		true,
	)
	testing.expect(
		t,
		empty_sub_hit.kind == .None,
		"Empty subtitle must not leave a placeholder box in Text mode",
	)
	delete(s.subtitle)
	s.subtitle = strings.clone("Initial Subtitle")
	tg_sub := score.compute_subtitle_geometry(&s, &layout, &fonts.text, &fonts)
	et_sub, _ := score.resolve_text_edit_target(
		&s,
		&layout,
		&fonts,
		{tg_sub.box.x + tg_sub.box.w * 0.5, tg_sub.box.y + tg_sub.box.h * 0.5},
		false,
		true,
	)
	testing.expect(t, et_sub.kind == .Subtitle, "Clicking existing subtitle must resolve .Subtitle")
	testing.expect(
		t,
		score.apply_text_edit_target(
			&s,
			et_sub,
			"Op. 12, No. 1",
			theory.Text_Style{font = .Serif, italic = true, align = .Center, size = 12.5},
		),
		"Editing existing subtitle text and style should succeed",
	)

	tg_comp := score.compute_composer_geometry(&s, &layout, &fonts.text, &fonts)
	et_comp, _ := score.resolve_text_edit_target(
		&s,
		&layout,
		&fonts,
		{tg_comp.box.x + tg_comp.box.w * 0.5, tg_comp.box.y + tg_comp.box.h * 0.5},
		false,
		false,
	)
	testing.expect(t, et_comp.kind == .Composer, "Clicking composer credit must resolve .Composer")
	testing.expect(
		t,
		score.apply_text_edit_target(
			&s,
			et_comp,
			"C. Schumann",
			theory.Text_Style{font = .Sans, italic = true, align = .Right, size = 11.0},
		),
		"Updating composer text and style should succeed",
	)

	// 2. Place new Staff-Anchored Text near Bar 1 Beat 2, and Page-Anchored Text in footer
	layout = score.compute_score_layout(&s, &fonts.music)
	bx1, bw1 := score.measure_x_and_w(&layout, 1)
	staff_click := [2]f32{bx1 + bw1 * 0.4, layout.systems[0].y - layout.space * 2.4}
	et_new_staff, _ := score.resolve_text_edit_target(&s, &layout, &fonts, staff_click, true, true)
	testing.expect(
		t,
		et_new_staff.kind == .Staff_Text && et_new_staff.is_new && et_new_staff.measure_idx == 1,
		"Clicking above Bar 2 staff must create a new Staff_Text target on measure 1",
	)
	testing.expect(
		t,
		score.apply_text_edit_target(
			&s,
			et_new_staff,
			"dolce espress.",
			theory.Text_Style{font = .Serif, italic = true, align = .Left, size = 11.5},
		),
		"Adding Staff_Text annotation should succeed",
	)
	stg0 := score.compute_staff_text_geometry(
		&s,
		&layout,
		&fonts.music,
		&fonts.text,
		0,
		0,
		0,
		0,
		&fonts,
	)
	testing.expect(
		t,
		stg0.visible &&
		abs(stg0.draw_x - staff_click.x) < 0.25 &&
		abs(stg0.draw_y - staff_click.y) < 0.25,
		"Newly placed Staff_Text must render at the exact clicked world position",
	)

	// Verify measure insert & remove shift Staff_Text measure anchor cleanly
	testing.expect(t, score.insert_measure(&s, 0), "Inserting measure at bar 0 should succeed")
	testing.expect(
		t,
		s.parts[0].staves[0].texts[0].measure == 2,
		"Inserting measure before Staff_Text must shift its measure index from 1 to 2",
	)
	testing.expect(t, score.remove_measure(&s, 0), "Removing inserted measure at bar 0 should succeed")
	testing.expect(
		t,
		s.parts[0].staves[0].texts[0].measure == 1,
		"Removing measure before Staff_Text must shift its measure index back to 1",
	)

	footer_click := [2]f32{s.page.width_pt * 0.5, s.page.height_pt - 36.0}
	et_new_page, _ := score.resolve_text_edit_target(&s, &layout, &fonts, footer_click, true, true)
	testing.expect(
		t,
		et_new_page.kind == .Page_Text && et_new_page.is_new && et_new_page.page_idx == 0,
		"Clicking bottom page footer away from staves must create a new Page_Text target",
	)
	testing.expect(
		t,
		score.apply_text_edit_target(
			&s,
			et_new_page,
			"Copyright 2026 Prelude",
			theory.Text_Style{font = .Sans, bold = false, italic = false, align = .Center, size = 9.5},
		),
		"Adding Page_Text footer annotation should succeed",
	)

	// 3. Reposition mode (.Layout) dragging on Page_Text, Undo/Redo clone, PDF export, and TOML round-trip
	ptg0 := score.compute_page_text_geometry(&s, &layout, &fonts.text, 0, &fonts)
	testing.expect(t, ptg0.visible, "Placed Page_Text should be visible")
	pt_lay_hit := score.hit_test_layout_box(
		&s,
		&layout,
		&fonts.music,
		{ptg0.handle_x, ptg0.handle_y},
		&fonts.text,
	)
	testing.expect(
		t,
		pt_lay_hit.kind == .Page_Text_Mark && pt_lay_hit.text_idx == 0,
		"Page_Text handle box must hit-test in Reposition mode",
	)
	ld := score.begin_layout_drag(&s, pt_lay_hit)
	score.update_layout_drag(
		&s,
		&layout,
		&fonts.music,
		&ld,
		{pt_lay_hit.x + 12.0, pt_lay_hit.y - 6.0},
	)
	testing.expect(
		t,
		score.finish_layout_drag(&s, &layout, &ld),
		"Dragging Page_Text in Reposition mode should commit",
	)

	cloned := score.clone_score(&s)
	defer score.destroy(&cloned)
	testing.expect(
		t,
		len(cloned.page_texts) == 1 &&
		cloned.page_texts[0].text == "Copyright 2026 Prelude" &&
		len(cloned.parts[0].staves[0].texts) == 1 &&
		cloned.parts[0].staves[0].texts[0].text == "dolce espress.",
		"clone_score must deep-clone custom Page_Text and Staff_Text strings and styles",
	)

	pdf_path := "/tmp/prelude_test_text_tool.pdf"
	defer os.remove(pdf_path)
	testing.expect(
		t,
		score.export_pdf(&s, &fonts, pdf_path),
		"Exporting PDF with multi-font styled headers and custom text must succeed",
	)

	tmp_path := "/tmp/prelude_test_text_tool.toml"
	defer os.remove(tmp_path)
	testing.expect(t, score.save(&s, tmp_path), "Saving score with styled & custom texts must succeed")
	loaded, l_ok := score.load(tmp_path)
	testing.expect(t, l_ok, "Reloading score with styled & custom texts must succeed")
	defer score.destroy(&loaded)

	testing.expect(
		t,
		loaded.title == "Nocturne in D" &&
		loaded.title_style.font == .Serif &&
		loaded.title_style.bold &&
		abs(loaded.title_style.size - 24.0) < 0.05 &&
		loaded.subtitle == "Op. 12, No. 1" &&
		loaded.composer == "C. Schumann" &&
		loaded.composer_style.font == .Sans &&
		loaded.composer_style.italic,
		"Edited & formatted Title, Subtitle, and Composer must round-trip via TOML",
	)
	testing.expect(
		t,
		len(loaded.parts[0].staves[0].texts) == 1 &&
		loaded.parts[0].staves[0].texts[0].text == "dolce espress." &&
		loaded.parts[0].staves[0].texts[0].style.italic &&
		len(loaded.page_texts) == 1 &&
		loaded.page_texts[0].text == "Copyright 2026 Prelude" &&
		loaded.page_texts[0].style.align == .Center &&
		score.has_vec2_offset(loaded.page_texts[0].offset),
		"Custom Staff_Text and Page_Text annotations, styles, and offsets must round-trip via TOML",
	)

	// 4. Right-clicking placed text (even from Note_Entry mode) exposes Remove button in popup
	loaded_layout := score.compute_score_layout(&loaded, &fonts.music)
	cam := score.fit_score_camera(&loaded, &loaded_layout, 1000.0, 1100.0)
	sel := score.Selection{}
	tool := score.Editor_Tool{
		mode     = .Note_Entry,
		duration = .Quarter,
	}
	drag := visuals.Drag_State{}
	hist := score.History{}
	defer score.history_destroy(&hist)

	stg_loaded := score.compute_staff_text_geometry(
		&loaded,
		&loaded_layout,
		&fonts.music,
		&fonts.text,
		0,
		0,
		0,
		0,
		&fonts,
	)
	st_screen := layer.world_to_screen(
		cam,
		1000.0,
		1100.0,
		{stg_loaded.box.x + stg_loaded.box.w * 0.5, stg_loaded.box.y + stg_loaded.box.h * 0.5},
	)
	visuals.handle_editor_event(
		win.Event_Mouse_Down{
			button = .Right,
			x      = i32(st_screen.x),
			y      = i32(st_screen.y),
			clicks = 1,
		},
		&loaded,
		&fonts,
		&cam,
		&sel,
		&tool,
		&drag,
		false,
		1000.0,
		1100.0,
		&hist,
	)
	visuals.handle_editor_event(
		win.Event_Mouse_Up{button = .Right, x = i32(st_screen.x), y = i32(st_screen.y)},
		&loaded,
		&fonts,
		&cam,
		&sel,
		&tool,
		&drag,
		false,
		1000.0,
		1100.0,
		&hist,
	)
	testing.expect(
		t,
		drag.popup.active && drag.popup.mode == .Text_Editor && drag.popup.text_can_delete,
		"Right-clicking placed Staff_Text must open Text_Editor popup with Remove enabled",
	)
	anchor_scr := layer.world_to_screen(cam, 1000.0, 1100.0, drag.popup.anchor_pos)
	prects := visuals.compute_popup_rects(anchor_scr, 1000.0, 1100.0, &drag.popup)
	testing.expect(
		t,
		prects.text_remove_btn.w > 0.0,
		"Text_Editor popup for placed text must include a Remove button rect",
	)
	rem_res := visuals.handle_editor_event(
		win.Event_Mouse_Down{
			button = .Left,
			x      = i32(prects.text_remove_btn.x + prects.text_remove_btn.w * 0.5),
			y      = i32(prects.text_remove_btn.y + prects.text_remove_btn.h * 0.5),
			clicks = 1,
		},
		&loaded,
		&fonts,
		&cam,
		&sel,
		&tool,
		&drag,
		false,
		1000.0,
		1100.0,
		&hist,
	)
	testing.expect(
		t,
		rem_res.score_dirty && len(loaded.parts[0].staves[0].texts) == 0,
		"Clicking Remove in the right-click menu must delete placed Staff_Text",
	)

	// Right-click placed Subtitle header box and click Remove -> clears subtitle back to empty
	sub_loaded := score.compute_subtitle_geometry(&loaded, &loaded_layout, &fonts.text, &fonts)
	sub_screen := layer.world_to_screen(
		cam,
		1000.0,
		1100.0,
		{sub_loaded.box.x + sub_loaded.box.w * 0.5, sub_loaded.box.y + sub_loaded.box.h * 0.5},
	)
	visuals.handle_editor_event(
		win.Event_Mouse_Down{
			button = .Right,
			x      = i32(sub_screen.x),
			y      = i32(sub_screen.y),
			clicks = 1,
		},
		&loaded,
		&fonts,
		&cam,
		&sel,
		&tool,
		&drag,
		false,
		1000.0,
		1100.0,
		&hist,
	)
	testing.expect(
		t,
		drag.popup.active && drag.popup.text_can_delete,
		"Right-clicking non-empty Subtitle must also expose Remove in the popup",
	)
	sub_anchor_scr := layer.world_to_screen(cam, 1000.0, 1100.0, drag.popup.anchor_pos)
	sub_rects := visuals.compute_popup_rects(sub_anchor_scr, 1000.0, 1100.0, &drag.popup)
	sub_rem_res := visuals.handle_editor_event(
		win.Event_Mouse_Down{
			button = .Left,
			x      = i32(sub_rects.text_remove_btn.x + sub_rects.text_remove_btn.w * 0.5),
			y      = i32(sub_rects.text_remove_btn.y + sub_rects.text_remove_btn.h * 0.5),
			clicks = 1,
		},
		&loaded,
		&fonts,
		&cam,
		&sel,
		&tool,
		&drag,
		false,
		1000.0,
		1100.0,
		&hist,
	)
	testing.expect(
		t,
		sub_rem_res.score_dirty && len(loaded.subtitle) == 0 && loaded.subtitle_style == {},
		"Clicking Remove on Subtitle must clear the subtitle text and style",
	)

	// 5. In Text Tool mode: clicking the 'x' badge on placed Page_Text removes it in one click,
	//    and deleting all characters + pressing Enter removes even Part_Label ("Piano") cleanly.
	tool.mode = .Text
	ptg_loaded := score.compute_page_text_geometry(&loaded, &loaded_layout, &fonts.text, 0, &fonts)
	pt_badge := score.text_box_remove_badge_rect(ptg_loaded.box, loaded_layout.space)
	pt_badge_scr := layer.world_to_screen(
		cam,
		1000.0,
		1100.0,
		{pt_badge.x + pt_badge.w * 0.5, pt_badge.y + pt_badge.h * 0.5},
	)
	badge_res := visuals.handle_editor_event(
		win.Event_Mouse_Down{
			button = .Left,
			x      = i32(pt_badge_scr.x),
			y      = i32(pt_badge_scr.y),
			clicks = 1,
		},
		&loaded,
		&fonts,
		&cam,
		&sel,
		&tool,
		&drag,
		false,
		1000.0,
		1100.0,
		&hist,
	)
	testing.expect(
		t,
		badge_res.score_dirty && len(loaded.page_texts) == 0 && !drag.popup.active,
		"Clicking the 'x' badge on a placed text box frame in Text Tool mode must remove it directly",
	)

	lbl_loaded := score.compute_part_label_geometry(
		&loaded,
		&loaded_layout,
		&fonts.text,
		0,
		0,
		&fonts,
	)
	lbl_scr := layer.world_to_screen(
		cam,
		1000.0,
		1100.0,
		{lbl_loaded.box.x + lbl_loaded.box.w * 0.5, lbl_loaded.box.y + lbl_loaded.box.h * 0.5},
	)
	visuals.handle_editor_event(
		win.Event_Mouse_Down{
			button = .Left,
			x      = i32(lbl_scr.x),
			y      = i32(lbl_scr.y),
			clicks = 1,
		},
		&loaded,
		&fonts,
		&cam,
		&sel,
		&tool,
		&drag,
		false,
		1000.0,
		1100.0,
		&hist,
	)
	visuals.handle_editor_event(
		win.Event_Mouse_Up{button = .Left, x = i32(lbl_scr.x), y = i32(lbl_scr.y)},
		&loaded,
		&fonts,
		&cam,
		&sel,
		&tool,
		&drag,
		false,
		1000.0,
		1100.0,
		&hist,
	)
	testing.expect(t, drag.popup.active, "Clicking Part_Label in Text Tool mode must open editor")
	visuals.handle_editor_event(
		win.Event_Key_Down{key = .Backspace},
		&loaded,
		&fonts,
		&cam,
		&sel,
		&tool,
		&drag,
		false,
		1000.0,
		1100.0,
		&hist,
	)
	enter_res := visuals.handle_editor_event(
		win.Event_Key_Down{key = .Enter},
		&loaded,
		&fonts,
		&cam,
		&sel,
		&tool,
		&drag,
		false,
		1000.0,
		1100.0,
		&hist,
	)
	testing.expect(
		t,
		enter_res.score_dirty && len(loaded.parts[0].name) == 0,
		"Deleting all characters in the text field and pressing Enter must remove Part Name too",
	)

	// Resetting Title & Composer styles restores sparse TOML output
	testing.expect(
		t,
		score.reset_text_edit_target_style(&loaded, score.Text_Edit_Target{kind = .Title}) &&
		score.reset_text_edit_target_style(&loaded, score.Text_Edit_Target{kind = .Composer}),
		"Resetting Title & Composer styles must succeed",
	)
	testing.expect(t, score.save(&loaded, tmp_path), "Saving cleaned score should succeed")
	saved_bytes, r_err := os.read_entire_file(tmp_path, context.allocator)
	testing.expect(t, r_err == nil, "Saved TOML should be readable")
	defer delete(saved_bytes)
	saved_str := string(saved_bytes)
	testing.expect(
		t,
		!strings.contains(saved_str, "[[texts]]") &&
		!strings.contains(saved_str, "texts = [") &&
		!strings.contains(saved_str, "_style ="),
		"Deleted custom texts and reset header styles must be omitted on save (sparse defaults)",
	)
}
