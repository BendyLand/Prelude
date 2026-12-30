package main

import "core:os"
import "core:strings"
import "core:testing"
import "visuals/layer"
import "visuals/score"

@(private = "file")
count_pdf_font_glyphs :: proc(cmds: []layer.Pdf_Cmd, font_bytes: []u8) -> int {
	if len(font_bytes) == 0 {
		return 0
	}
	target_ptr := raw_data(font_bytes)
	cnt := 0
	for cmd in cmds {
		if g, is_g := cmd.(layer.Pdf_Glyph);
		   is_g && len(g.font_bytes) > 0 && raw_data(g.font_bytes) == target_ptr {
			cnt += 1
		}
	}
	return cnt
}

@(test)
test_system_measure_numbers_pdf_visibility_modes :: proc(t: ^testing.T) {
	s := score.make_demo()
	defer score.destroy(&s)

	// Expand demo score from 4 measures to 40 measures so it spans multiple systems AND multiple pages
	for score.measure_count(&s) < 40 {
		testing.expect(
			t,
			score.insert_measure(&s, score.measure_count(&s)),
			"Appending measure should succeed",
		)
	}

	music_bytes, m_err := os.read_entire_file("Bravura.otf", context.allocator)
	italic_bytes, i_err := os.read_entire_file(
		"liberation/LiberationSerif-Italic.ttf",
		context.allocator,
	)
	bold_bytes, b_err := os.read_entire_file(
		"liberation/LiberationSans-Bold.ttf",
		context.allocator,
	)
	mono_bytes, t_err := os.read_entire_file(
		"liberation/LiberationMono-Regular.ttf",
		context.allocator,
	)
	testing.expect(
		t,
		m_err == nil && i_err == nil && b_err == nil && t_err == nil,
		"Test font files must be readable",
	)
	defer {
		delete(music_bytes)
		delete(italic_bytes)
		delete(bold_bytes)
		delete(mono_bytes)
	}

	fonts := layer.Fonts{}
	fonts.music.font_bytes = music_bytes
	fonts.italic.font_bytes = italic_bytes
	fonts.sans_bold.font_bytes = bold_bytes
	fonts.text.font_bytes = mono_bytes
	defer {
		fonts.music.font_bytes = nil
		fonts.italic.font_bytes = nil
		fonts.sans_bold.font_bytes = nil
		fonts.text.font_bytes = nil
	}

	layout := score.compute_score_layout(&s, &fonts.music)
	testing.expect(
		t,
		layout.system_count == 10 && layout.page_count >= 2,
		"40-bar score should produce 10 systems across at least 2 pages",
	)

	// System 0 (Bar 1) must NOT show a small break measure number; systems 1..9 (including page 2 break) MUST
	tg_sys0 := score.compute_system_measure_number_geometry(&s, &layout, &fonts.text, 0, &fonts)
	testing.expect(t, !tg_sys0.visible, "System 0 (Bar 1) must omit small break measure number")
	found_page2_break_num := false
	for sys_idx in 1 ..< layout.system_count {
		tg := score.compute_system_measure_number_geometry(
			&s,
			&layout,
			&fonts.text,
			sys_idx,
			&fonts,
		)
		testing.expectf(
			t,
			tg.visible,
			"System %d (Bar %d) must display small break measure number in .Print mode",
			sys_idx,
			layout.systems[sys_idx].start_measure + 1,
		)
		if layout.systems[sys_idx].page_idx >= 1 {
			found_page2_break_num = true
		}
	}
	testing.expect(
		t,
		found_page2_break_num,
		"Page 2+ opening system must display small page-break measure number",
	)

	// 1. Default `.Print` mode: small break measure numbers emit italic glyphs into PDF, none on overlay
	{
		pdf_cmds: [dynamic]layer.Pdf_Cmd
		defer delete(pdf_cmds)
		pdf_layer := layer.Layer{space = .World, visible = true, pdf_cmds = &pdf_cmds}
		score.draw_score(&pdf_layer, &s, &layout, &fonts)
		print_italic_glyphs := count_pdf_font_glyphs(pdf_cmds[:], italic_bytes)
		// Systems 1..9 start at bars 5, 9, 13, 17, 21, 25, 29, 33, 37 -> 1 + 1 + 2*7 = 16 digit glyphs
		testing.expect(
			t,
			print_italic_glyphs == 16,
			"Expected 16 italic measure-number digit glyphs in PDF when measure_numbers == .Print",
		)

		ov_cmds: [dynamic]layer.Pdf_Cmd
		defer delete(ov_cmds)
		ov_layer := layer.Layer{space = .World, visible = true, pdf_cmds = &ov_cmds}
		score.draw_overlay(&ov_layer, &s, &layout, {}, &fonts.music, &fonts)
		testing.expect(
			t,
			count_pdf_font_glyphs(ov_cmds[:], italic_bytes) == 0,
			"Overlay must not duplicate measure numbers when .Print mode already draws them on score",
		)
	}

	// 2. `.Editor_Only` ("hide_pdf"): omitted from final PDF (`draw_score`), shown on editor `draw_overlay`
	testing.expect(
		t,
		score.set_measure_number_mode(&s, .Editor_Only),
		"Switching to .Editor_Only should mutate score",
	)
	{
		pdf_cmds: [dynamic]layer.Pdf_Cmd
		defer delete(pdf_cmds)
		pdf_layer := layer.Layer{space = .World, visible = true, pdf_cmds = &pdf_cmds}
		score.draw_score(&pdf_layer, &s, &layout, &fonts)
		testing.expect(
			t,
			count_pdf_font_glyphs(pdf_cmds[:], italic_bytes) == 0,
			"Small break measure numbers must be hidden in PDF when measure_numbers == .Editor_Only",
		)

		ov_cmds: [dynamic]layer.Pdf_Cmd
		defer delete(ov_cmds)
		ov_layer := layer.Layer{space = .World, visible = true, pdf_cmds = &ov_cmds}
		score.draw_overlay(&ov_layer, &s, &layout, {}, &fonts.music, &fonts)
		testing.expect(
			t,
			count_pdf_font_glyphs(ov_cmds[:], italic_bytes) == 16,
			"Editor overlay must still display all 16 measure-number digits when hidden from PDF",
		)
	}

	// 3. `.Off`: hidden in both score/PDF and editor overlay
	testing.expect(t, score.set_measure_number_mode(&s, .Off), "Switching to .Off should mutate")
	{
		pdf_cmds: [dynamic]layer.Pdf_Cmd
		defer delete(pdf_cmds)
		pdf_layer := layer.Layer{space = .World, visible = true, pdf_cmds = &pdf_cmds}
		score.draw_score(&pdf_layer, &s, &layout, &fonts)

		ov_cmds: [dynamic]layer.Pdf_Cmd
		defer delete(ov_cmds)
		ov_layer := layer.Layer{space = .World, visible = true, pdf_cmds = &ov_cmds}
		score.draw_overlay(&ov_layer, &s, &layout, {}, &fonts.music, &fonts)

		testing.expect(
			t,
			count_pdf_font_glyphs(pdf_cmds[:], italic_bytes) == 0 &&
			count_pdf_font_glyphs(ov_cmds[:], italic_bytes) == 0,
			"Both score/PDF and overlay must omit small measure numbers when measure_numbers == .Off",
		)
	}
}

@(test)
test_boxed_measure_numbers_and_rehearsal_letters_roundtrip :: proc(t: ^testing.T) {
	s := score.make_demo()
	defer score.destroy(&s)
	for score.measure_count(&s) < 16 {
		score.insert_measure(&s, score.measure_count(&s))
	}

	music_bytes, _ := os.read_entire_file("Bravura.otf", context.allocator)
	italic_bytes, _ := os.read_entire_file(
		"liberation/LiberationSerif-Italic.ttf",
		context.allocator,
	)
	bold_bytes, _ := os.read_entire_file(
		"liberation/LiberationSans-Bold.ttf",
		context.allocator,
	)
	mono_bytes, _ := os.read_entire_file(
		"liberation/LiberationMono-Regular.ttf",
		context.allocator,
	)
	defer {
		delete(music_bytes)
		delete(italic_bytes)
		delete(bold_bytes)
		delete(mono_bytes)
	}

	fonts := layer.Fonts{}
	fonts.music.font_bytes = music_bytes
	fonts.italic.font_bytes = italic_bytes
	fonts.sans_bold.font_bytes = bold_bytes
	fonts.text.font_bytes = mono_bytes
	defer {
		fonts.music.font_bytes = nil
		fonts.italic.font_bytes = nil
		fonts.sans_bold.font_bytes = nil
		fonts.text.font_bytes = nil
	}

	// 1. Important boxed measure number at Bar 5 (0-based 4, start of System 1) & rehearsal letters at Bar 9 and Bar 15
	testing.expect(
		t,
		score.set_rehearsal_mark(&s, 4, .Measure_Number),
		"Placing boxed measure number on Bar 5 should succeed",
	)
	testing.expect(
		t,
		score.set_rehearsal_mark(&s, 8, .Letter) && score.set_rehearsal_mark(&s, 14, .Letter),
		"Placing auto-sequenced rehearsal letters on Bars 9 and 15 should succeed",
	)
	testing.expect(
		t,
		score.set_rehearsal_mark(&s, 15, .Custom, "Coda (II)"),
		"Placing custom boxed mark with space and parentheses should succeed",
	)

	buf0, buf1, buf2, buf3: [32]u8
	testing.expect(
		t,
		len(s.rehearsal_marks) == 4 &&
		score.format_rehearsal_mark_text(&s, 0, buf0[:]) == "5" &&
		score.format_rehearsal_mark_text(&s, 1, buf1[:]) == "A" &&
		score.format_rehearsal_mark_text(&s, 2, buf2[:]) == "B" &&
		score.format_rehearsal_mark_text(&s, 3, buf3[:]) == "Coda (II)",
		"Expected boxed [5], [A], [B], and [Coda (II)] in measure order",
	)

	// Inserting a new Rehearsal Letter at Bar 11 (0-based 10) must automatically re-sequence A, B, C!
	testing.expect(
		t,
		score.set_rehearsal_mark(&s, 10, .Letter),
		"Inserting rehearsal letter between A and B should succeed",
	)
	testing.expect(
		t,
		score.format_rehearsal_mark_text(&s, 1, buf1[:]) == "A" &&
		score.format_rehearsal_mark_text(&s, 2, buf2[:]) == "B" &&
		score.format_rehearsal_mark_text(&s, 3, buf3[:]) == "C",
		"Auto rehearsal letters must dynamically re-sequence to A, B, C",
	)

	// Verify post-Z rehearsal letter formatting (0 -> A, 25 -> Z, 26 -> AA, 27 -> BB)
	z_buf, aa_buf, bb_buf: [8]u8
	testing.expect(
		t,
		score.format_auto_rehearsal_letter(z_buf[:], 25) == "Z" &&
		score.format_auto_rehearsal_letter(aa_buf[:], 26) == "AA" &&
		score.format_auto_rehearsal_letter(bb_buf[:], 27) == "BB",
		"Rehearsal letters past Z should format as Z, AA, BB",
	)

	// Verify geometric square enclosure for single letters / 1-2 digit numbers and suppression of duplicate small '5'
	layout := score.compute_score_layout(&s, &fonts.music)
	rg_num := score.compute_rehearsal_mark_geometry(&s, &layout, &fonts.text, 1, 0, &fonts)
	rg_let := score.compute_rehearsal_mark_geometry(&s, &layout, &fonts.text, 2, 1, &fonts)
	testing.expect(
		t,
		rg_num.visible &&
		abs(rg_num.box.w - rg_num.box.h) < 0.01 &&
		rg_let.visible &&
		abs(rg_let.box.w - rg_let.box.h) < 0.01,
		"Important measure numbers and rehearsal letters must be enclosed in an exact square box",
	)
	sys1_small := score.compute_system_measure_number_geometry(&s, &layout, &fonts.text, 1, &fonts)
	sys2_small := score.compute_system_measure_number_geometry(&s, &layout, &fonts.text, 2, &fonts)
	testing.expect(
		t,
		!sys1_small.visible && sys2_small.visible,
		"System 1 (Bar 5) has boxed [5] so small '5' is suppressed, whereas System 2 (Bar 9) has [A] so small '9' remains visible beneath [A]",
	)
	testing.expect(
		t,
		rg_let.box.y + rg_let.box.h < sys2_small.box.y,
		"Rehearsal box [A] at system start must stack cleanly above small measure number '9' without overlap",
	)

	// Verify Tempo Mark horizontal clearance when sharing a measure with a rehearsal box
	s.parts[0].staves[0].measures[4].meta.tempo_bpm = 132.0
	tg_tempo := score.compute_tempo_mark_geometry(&s, &layout, &fonts.music, &fonts.text, 1, 4)
	testing.expect(
		t,
		tg_tempo.visible && tg_tempo.box.x >= rg_num.box.x + rg_num.box.w + layout.space * 0.5,
		"Tempo mark on the same measure as a boxed rehearsal mark must clear the rehearsal box to the right",
	)

	// 2. Inserting an empty measure at Bar 2 (0-based 1) must dynamically update boxed [5] -> [6]!
	testing.expect(t, score.insert_measure(&s, 1), "Inserting measure at index 1 should succeed")
	testing.expect(
		t,
		s.rehearsal_marks[0].measure == 5 &&
		score.format_rehearsal_mark_text(&s, 0, buf0[:]) == "6",
		"Inserting a measure earlier in the score must dynamically update boxed measure number [5] -> [6]",
	)
	testing.expect(t, score.remove_measure(&s, 1), "Removing inserted measure should succeed")
	testing.expect(
		t,
		s.rehearsal_marks[0].measure == 4 &&
		score.format_rehearsal_mark_text(&s, 0, buf0[:]) == "5",
		"Removing earlier measure must restore boxed measure number [6] -> [5]",
	)

	// 3. Reposition dragging, isolated-part independent offsets, Undo/Redo, TOML & MusicXML & PDF round-trips
	hist := score.History{}
	defer score.history_destroy(&hist)
	pre := score.history_capture(&s, {}, .Layout, {})
	score.history_record_pre(&hist, pre)

	// Add a second part so isolated-part mode can be exercised
	_, added_p2 := score.add_part_from_preset(&s, .Violin)
	testing.expect(t, added_p2, "Adding Violin part should succeed")
	layout = score.compute_score_layout(&s, &fonts.music)
	rg_num = score.compute_rehearsal_mark_geometry(&s, &layout, &fonts.text, 1, 0, &fonts)

	reh_hit := score.resolve_layout_target(
		&s,
		&layout,
		&fonts.music,
		{rg_num.box.x + rg_num.box.w * 0.5, rg_num.box.y + rg_num.box.h * 0.5},
		&fonts.text,
	)
	testing.expect(
		t,
		reh_hit.kind == .Rehearsal_Mark && reh_hit.text_idx == 0,
		"Boxed measure number must hit-test as .Rehearsal_Mark in Reposition mode",
	)
	ld := score.begin_layout_drag(&s, reh_hit)
	score.update_layout_drag(
		&s,
		&layout,
		&fonts.music,
		&ld,
		{reh_hit.x + 12.0, reh_hit.y - 6.0},
	)
	testing.expect(
		t,
		score.finish_layout_drag(&s, &layout, &ld) && score.has_vec2_offset(s.rehearsal_marks[0].offset),
		"Dragging rehearsal box in full-score view should store full-score offset",
	)
	full_off := s.rehearsal_marks[0].offset

	// Switch to Violin isolated part and nudge the same rehearsal mark independently
	testing.expect(t, score.set_active_part_view(&s, 1), "Isolating Violin part should succeed")
	iso_layout := score.compute_score_layout(&s, &fonts.music)
	iso_rg := score.compute_rehearsal_mark_geometry(&s, &iso_layout, &fonts.text, 1, 0, &fonts)
	iso_hit := score.resolve_layout_target(
		&s,
		&iso_layout,
		&fonts.music,
		{iso_rg.box.x + iso_rg.box.w * 0.5, iso_rg.box.y + iso_rg.box.h * 0.5},
		&fonts.text,
	)
	testing.expect(t, iso_hit.kind == .Rehearsal_Mark, "Isolated-part rehearsal box must hit-test")
	iso_ld := score.begin_layout_drag(&s, iso_hit)
	score.update_layout_drag(
		&s,
		&iso_layout,
		&fonts.music,
		&iso_ld,
		{iso_hit.x + 18.0, iso_hit.y - 9.0},
	)
	testing.expect(
		t,
		score.finish_layout_drag(&s, &iso_layout, &iso_ld) &&
		s.rehearsal_marks[0].offset == full_off &&
		len(s.parts[1].rehearsal_offsets) > 4 &&
		score.has_vec2_offset(s.parts[1].rehearsal_offsets[4]),
		"Dragging rehearsal box in isolated-part view must keep full-score offset intact",
	)
	score.set_active_part_view(&s, -1)

	// Set measure_numbers to .Editor_Only and verify TOML round-trip preserves everything
	score.set_measure_number_mode(&s, .Editor_Only)
	toml_path := "/tmp/prelude_test_rehearsal_mnums.toml"
	xml_path := "/tmp/prelude_test_rehearsal_mnums.musicxml"
	pdf_path := "/tmp/prelude_test_rehearsal_mnums.pdf"
	defer {
		os.remove(toml_path)
		os.remove(xml_path)
		os.remove(pdf_path)
	}

	testing.expect(t, score.save(&s, toml_path), "TOML save with measure_numbers and rehearsals must succeed")
	reloaded, rl_ok := score.load(toml_path)
	testing.expect(t, rl_ok, "TOML reload must succeed")
	defer score.destroy(&reloaded)
	testing.expect(
		t,
		reloaded.measure_numbers == .Editor_Only &&
		len(reloaded.rehearsal_marks) == 5 &&
		reloaded.rehearsal_marks[0].kind == .Measure_Number &&
		reloaded.rehearsal_marks[0].measure == 4 &&
		abs(reloaded.rehearsal_marks[0].offset.x - full_off.x) < 0.002 &&
		reloaded.rehearsal_marks[1].kind == .Letter &&
		reloaded.rehearsal_marks[2].kind == .Letter &&
		reloaded.rehearsal_marks[3].kind == .Letter &&
		reloaded.rehearsal_marks[4].kind == .Custom &&
		reloaded.rehearsal_marks[4].label == "Coda (II)" &&
		len(reloaded.parts[1].rehearsal_offsets) > 4 &&
		score.has_vec2_offset(reloaded.parts[1].rehearsal_offsets[4]),
		"TOML round-trip must preserve measure_numbers mode, all rehearsal mark kinds, custom labels, and full/part offsets",
	)

	// Even with measure_numbers == .Editor_Only, boxed bold measure numbers & rehearsal letters MUST render in PDF!
	{
		rl_layout := score.compute_score_layout(&reloaded, &fonts.music)
		pdf_cmds: [dynamic]layer.Pdf_Cmd
		defer delete(pdf_cmds)
		pdf_layer := layer.Layer{space = .World, visible = true, pdf_cmds = &pdf_cmds}
		score.draw_score(&pdf_layer, &reloaded, &rl_layout, &fonts)
		testing.expect(
			t,
			count_pdf_font_glyphs(pdf_cmds[:], italic_bytes) == 0 &&
			count_pdf_font_glyphs(pdf_cmds[:], bold_bytes) >= 11,
			"Hidden-in-PDF break numbers must stay hidden while bold boxed measure numbers & rehearsal letters render in PDF",
		)
		testing.expect(t, score.export_pdf(&reloaded, &fonts, pdf_path), "PDF export must succeed")
	}

	// MusicXML export & re-import round-trip of boxed measure numbers & rehearsal letters
	testing.expect(t, score.export_musicxml(&reloaded, xml_path), "MusicXML export must succeed")
	xml_bytes, x_err := os.read_entire_file(xml_path, context.allocator)
	defer delete(xml_bytes)
	testing.expect(
		t,
		x_err == nil &&
		strings.contains(
			string(xml_bytes),
			"<rehearsal enclosure=\"square\" font-weight=\"bold\">5</rehearsal>",
		) &&
		strings.contains(
			string(xml_bytes),
			"<rehearsal enclosure=\"square\" font-weight=\"bold\">A</rehearsal>",
		),
		"Exported MusicXML must emit square bold <rehearsal> elements",
	)
	mxml_loaded, mx_ok := score.load(xml_path)
	testing.expect(t, mx_ok, "Re-importing exported MusicXML must succeed")
	defer score.destroy(&mxml_loaded)
	testing.expect(
		t,
		len(mxml_loaded.rehearsal_marks) == 5 &&
		mxml_loaded.rehearsal_marks[0].kind == .Measure_Number &&
		mxml_loaded.rehearsal_marks[0].measure == 4,
		"MusicXML re-import must restore top-system <rehearsal> marks into Score.rehearsal_marks",
	)

	// Verify Undo restores pre-drag / pre-part-addition state cleanly without leaks
	sel_state := score.Selection{}
	tool_state := score.Editor_Tool{mode = .Layout}
	testing.expect(
		t,
		score.history_undo(&hist, &s, &sel_state, &tool_state) &&
		len(s.parts) == 1 &&
		!score.has_vec2_offset(s.rehearsal_marks[0].offset),
		"History undo must restore rehearsal mark state cleanly",
	)
}
