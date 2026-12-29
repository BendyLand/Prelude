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
test_rhythm_locked_lyrics_mode_and_serialization :: proc(t: ^testing.T) {
	s := score.make_demo()
	defer score.destroy(&s)

	font_bytes, font_err := os.read_entire_file("Bravura.otf", context.allocator)
	testing.expect(t, font_err == nil, "Bravura.otf should be readable")
	defer delete(font_bytes)
	fonts := layer.Fonts{}
	fonts.music.font_bytes = font_bytes
	defer {
		fonts.music.font_bytes = nil
	}

	// Build a 2-measure vocal-style line on Staff 0 Voice 0 containing:
	// Bar 0: [0] anchored 16th grace note C5, [1] Quarter E4, [2] Quarter Rest, [3] Quarter F4 (tie_start), [4] Quarter F4 (tie_end)
	// Bar 1: [0] Quarter G4, [1] Quarter A4, [2] Quarter B4, [3] Quarter C5
	st0 := &s.parts[0].staves[0]
	for m_i in 0 ..< 2 {
		if len(st0.measures[m_i].voices) == 0 {
			append(&st0.measures[m_i].voices, theory.Voice{})
		}
		v := &st0.measures[m_i].voices[0]
		for &e in v.entries {
			theory.destroy_entry(&e)
		}
		clear(&v.entries)
	}
	c5 := theory.Pitch{step = .C, octave = 5, alter = 0}
	e4 := theory.Pitch{step = .E, octave = 4, alter = 0}
	f4 := theory.Pitch{step = .F, octave = 4, alter = 0}
	g4 := theory.Pitch{step = .G, octave = 4, alter = 0}
	a4 := theory.Pitch{step = .A, octave = 4, alter = 0}
	b4 := theory.Pitch{step = .B, octave = 4, alter = 0}

	v_bar0 := &st0.measures[0].voices[0]
	g_notes := make([dynamic]theory.Note, 1)
	g_notes[0] = theory.Note{pitch = c5}
	append(
		&v_bar0.entries,
		theory.Entry{duration = {1, 16}, notes = g_notes, is_grace = true, grace_anchor = .Next},
	)
	n_e4 := make([dynamic]theory.Note, 1)
	n_e4[0] = theory.Note{pitch = e4}
	append(&v_bar0.entries, theory.Entry{duration = {1, 4}, notes = n_e4})
	append(&v_bar0.entries, theory.Entry{duration = {1, 4}}) // Quarter rest
	n_f4_a := make([dynamic]theory.Note, 1)
	n_f4_a[0] = theory.Note{pitch = f4, tie_start = true}
	append(&v_bar0.entries, theory.Entry{duration = {1, 4}, notes = n_f4_a})
	n_f4_b := make([dynamic]theory.Note, 1)
	n_f4_b[0] = theory.Note{pitch = f4, tie_end = true}
	append(&v_bar0.entries, theory.Entry{duration = {1, 4}, notes = n_f4_b})

	v_bar1 := &st0.measures[1].voices[0]
	for p in ([4]theory.Pitch{g4, a4, b4, c5}) {
		np := make([dynamic]theory.Note, 1)
		np[0] = theory.Note{pitch = p}
		append(&v_bar1.entries, theory.Entry{duration = {1, 4}, notes = np})
	}

	hist: score.History
	defer score.history_destroy(&hist)
	win_w: f32 = 1000.0
	win_h: f32 = 1100.0
	layout := score.compute_score_layout(&s, &fonts.music)
	cam := score.fit_score_camera(&s, &layout, win_w, win_h)
	sel := score.Selection{}
	tool := score.Editor_Tool{mode = .Select, duration = .Quarter}
	drag := visuals.Drag_State{}

	send_text :: proc(
		str: string,
		s: ^score.Score,
		fonts: ^layer.Fonts,
		cam: ^layer.Camera,
		sel: ^score.Selection,
		tool: ^score.Editor_Tool,
		drag: ^visuals.Drag_State,
		win_w, win_h: f32,
		hist: ^score.History,
	) {
		ev := win.Event_Text_Input{}
		for i in 0 ..< len(str) {
			ev.text[0] = str[i]
			ev.len = 1
			visuals.handle_editor_event(
				ev,
				s,
				fonts,
				cam,
				sel,
				tool,
				drag,
				false,
				win_w,
				win_h,
				hist,
			)
		}
	}

	// 1. Toggle Lyrics Mode via toolbar button (`BTN_LYRICS_X`) and click Beat-1 E4 on Staff 0
	lyr_btn_x := i32(visuals.BTN_LYRICS_X + visuals.BTN_SIZE * 0.5)
	lyr_btn_y := i32(visuals.BTN_ROW1_Y + visuals.BTN_SIZE * 0.5)
	visuals.handle_editor_event(
		win.Event_Mouse_Down{button = .Left, x = lyr_btn_x, y = lyr_btn_y, clicks = 1},
		&s,
		&fonts,
		&cam,
		&sel,
		&tool,
		&drag,
		false,
		win_w,
		win_h,
		&hist,
	)
	visuals.handle_editor_event(
		win.Event_Mouse_Up{button = .Left, x = lyr_btn_x, y = lyr_btn_y},
		&s,
		&fonts,
		&cam,
		&sel,
		&tool,
		&drag,
		false,
		win_w,
		win_h,
		&hist,
	)
	testing.expect(t, tool.mode == .Lyrics, "Clicking Lyrics toolbar button must enter Lyrics mode")

	mf0 := score.compute_staff_measure_frame(&s, &layout, &fonts.music, 0, 0, 0, 0)
	spans0: [score.MAX_VOICE_ENTRIES]score.Entry_Span
	score.compute_voice_entry_spans(
		v_bar0.entries[:],
		mf0.notes_x0,
		mf0.usable_w,
		layout.space,
		mf0.cap,
		st0.clef,
		mf0.written_key,
		mf0.d_to_written,
		mf0.c_to_written,
		&fonts.music,
		spans0[:],
	)
	top_cy := layout.systems[0].y + layout.line_thick * 0.5
	e4_y := top_cy + f32(theory.pitch_to_staff_step(e4, .Treble)) * (layout.space * 0.5)
	e4_scr := layer.world_to_screen(cam, win_w, win_h, {spans0[1].cx, e4_y})
	visuals.handle_editor_event(
		win.Event_Mouse_Down{
			button = .Left,
			x      = i32(e4_scr.x + 0.5),
			y      = i32(e4_scr.y + 0.5),
			clicks = 1,
		},
		&s,
		&fonts,
		&cam,
		&sel,
		&tool,
		&drag,
		false,
		win_w,
		win_h,
		&hist,
	)
	visuals.handle_editor_event(
		win.Event_Mouse_Up{button = .Left, x = i32(e4_scr.x + 0.5), y = i32(e4_scr.y + 0.5)},
		&s,
		&fonts,
		&cam,
		&sel,
		&tool,
		&drag,
		false,
		win_w,
		win_h,
		&hist,
	)
	testing.expect(
		t,
		tool.lyric_cur.active &&
		tool.lyric_cur.measure_idx == 0 &&
		tool.lyric_cur.entry_idx == 1 &&
		tool.lyric_cur.verse == 0,
		"Clicking Beat-1 E4 must lock lyric cursor onto Bar 0 Entry 1 Verse 1 (skipping grace Entry 0)",
	)

	// 2. Type Finale-style rhythm-locked lyrics: "Hal-le-lu_ _ jah"
	//    - "Hal-" -> Bar 0 Entry 1 ("Hal", .Hyphen), skips rest [2], lands on Bar 0 Entry 3 (tied F4 start)
	//    - "le-"  -> Bar 0 Entry 3 ("le", .Hyphen), skips tied continuation [4], crosses barline to Bar 1 Entry 0 (G4)
	//    - "lu_"  -> Bar 1 Entry 0 ("lu", .Extender), advances to Bar 1 Entry 1 (A4)
	//    - "_"    -> Bar 1 Entry 1 ("", .Melisma), advances to Bar 1 Entry 2 (B4)
	//    - " "    -> finishes melisma on A4 and advances from empty B4? Wait: let's type "lu__" so A4 gets .Melisma and cursor lands on B4, then type "jah "!
	send_text("Hal-le-lu__jah ", &s, &fonts, &cam, &sel, &tool, &drag, win_w, win_h, &hist)

	syl_hal, ok_hal := theory.entry_lyric_for_verse(&v_bar0.entries[1], 0)
	_, has_grace_lyr := theory.entry_lyric_for_verse(&v_bar0.entries[0], 0)
	_, has_rest_lyr := theory.entry_lyric_for_verse(&v_bar0.entries[2], 0)
	syl_le, ok_le := theory.entry_lyric_for_verse(&v_bar0.entries[3], 0)
	_, has_tie_lyr := theory.entry_lyric_for_verse(&v_bar0.entries[4], 0)
	syl_lu, ok_lu := theory.entry_lyric_for_verse(&v_bar1.entries[0], 0)
	syl_mel, ok_mel := theory.entry_lyric_for_verse(&v_bar1.entries[1], 0)
	syl_jah, ok_jah := theory.entry_lyric_for_verse(&v_bar1.entries[2], 0)

	testing.expect(
		t,
		!has_grace_lyr &&
		!has_rest_lyr &&
		!has_tie_lyr &&
		ok_hal &&
		syl_hal.text == "Hal" &&
		syl_hal.link == .Hyphen &&
		ok_le &&
		syl_le.text == "le" &&
		syl_le.link == .Hyphen &&
		ok_lu &&
		syl_lu.text == "lu" &&
		syl_lu.link == .Extender &&
		ok_mel &&
		len(syl_mel.text) == 0 &&
		syl_mel.link == .Melisma &&
		ok_jah &&
		syl_jah.text == "jah" &&
		syl_jah.link == .None &&
		tool.lyric_cur.measure_idx == 1 &&
		tool.lyric_cur.entry_idx == 3,
		"Hyphen, melisma underscore, and space must advance strictly across singable notes while skipping grace notes, rests, and tied continuations",
	)

	// Verify Finale-style Backspace from empty Bar 1 Entry 3 steps back into "jah" on Bar 1 Entry 2
	visuals.handle_editor_event(
		win.Event_Key_Down{key = .Backspace},
		&s,
		&fonts,
		&cam,
		&sel,
		&tool,
		&drag,
		false,
		win_w,
		win_h,
		&hist,
	)
	testing.expect(
		t,
		tool.lyric_cur.measure_idx == 1 &&
		tool.lyric_cur.entry_idx == 2 &&
		tool.lyric_cur.caret == 3,
		"Pressing Backspace on an empty note must step back to the end of the previous singable note's syllable",
	)

	// Verify centered hyphens & melisma extender spans are generated on System 0
	layout = score.compute_score_layout(&s, &fonts.music)
	span_segs: [score.MAX_SYSTEM_LYRIC_SPANS]score.Lyric_Span_Seg
	span_cnt := score.collect_staff_system_lyric_spans(
		&s,
		&layout,
		&fonts.music,
		&fonts.text,
		0,
		0,
		0,
		&fonts,
		span_segs[:],
	)
	hyph_cnt := 0
	ext_cnt := 0
	for i in 0 ..< span_cnt {
		if span_segs[i].kind == .Hyphen {
			hyph_cnt += 1
		}
		else if span_segs[i].kind == .Extender {
			ext_cnt += 1
		}
	}
	testing.expect(
		t,
		hyph_cnt >= 2 && ext_cnt == 1,
		"Lyric span collector must emit centered hyphens between 'Hal-le-lu' and a melisma extender rule from 'lu' through A4",
	)

	// 3. Multi-verse switching (Down arrow -> Verse 2) + smart multi-syllable paste
	visuals.handle_editor_event(
		win.Event_Key_Down{key = .Down},
		&s,
		&fonts,
		&cam,
		&sel,
		&tool,
		&drag,
		false,
		win_w,
		win_h,
		&hist,
	)
	testing.expect(t, tool.lyric_cur.verse == 1, "Down arrow must switch lyric cursor to Verse 2")
	v2_cur, v2_ok := score.lyric_cursor_for_note(&s, 0, 0, 0, 0, 1, 1)
	testing.expect(t, v2_ok, "Locking Verse 2 cursor to Bar 0 Entry 1 should succeed")
	tool.lyric_cur = v2_cur
	pasted_mut := score.lyric_cursor_paste(&s, &tool.lyric_cur, "A-men praise")
	v2_a, ok_v2a := theory.entry_lyric_for_verse(&v_bar0.entries[1], 1)
	v2_men, ok_v2m := theory.entry_lyric_for_verse(&v_bar0.entries[3], 1)
	v2_pr, ok_v2p := theory.entry_lyric_for_verse(&v_bar1.entries[0], 1)
	testing.expect(
		t,
		pasted_mut &&
		ok_v2a &&
		v2_a.text == "A" &&
		v2_a.link == .Hyphen &&
		ok_v2m &&
		v2_men.text == "men" &&
		v2_men.link == .None &&
		ok_v2p &&
		v2_pr.text == "praise",
		"Multi-syllable lyric paste must flow syllables and hyphens automatically across consecutive singable notes",
	)

	// 4. Verify dynamic rhythm-locking when note X position moves in Reposition Mode
	layout = score.compute_score_layout(&s, &fonts.music)
	mf0 = score.compute_staff_measure_frame(&s, &layout, &fonts.music, 0, 0, 0, 0)
	score.compute_voice_entry_spans(
		v_bar0.entries[:],
		mf0.notes_x0,
		mf0.usable_w,
		layout.space,
		mf0.cap,
		st0.clef,
		mf0.written_key,
		mf0.d_to_written,
		mf0.c_to_written,
		&fonts.music,
		spans0[:],
	)
	note_cx_before := spans0[1].cx
	tg_hal_before := score.compute_lyric_syllable_geometry(
		&s,
		&layout,
		&fonts.music,
		&fonts.text,
		0,
		0,
		0,
		0,
		0,
		1,
		0,
		&fonts,
	)
	testing.expect(
		t,
		score.set_entry_world_x(&s, &layout, &fonts.music, 0, 0, 0, 0, 1, note_cx_before + 14.0),
		"Moving Beat-1 E4 laterally by +14 pt must succeed",
	)
	score.compute_voice_entry_spans(
		v_bar0.entries[:],
		mf0.notes_x0,
		mf0.usable_w,
		layout.space,
		mf0.cap,
		st0.clef,
		mf0.written_key,
		mf0.d_to_written,
		mf0.c_to_written,
		&fonts.music,
		spans0[:],
	)
	note_dx := spans0[1].cx - note_cx_before
	tg_hal_after := score.compute_lyric_syllable_geometry(
		&s,
		&layout,
		&fonts.music,
		&fonts.text,
		0,
		0,
		0,
		0,
		0,
		1,
		0,
		&fonts,
	)
	testing.expect(
		t,
		note_dx > 5.0 && abs((tg_hal_after.draw_x - tg_hal_before.draw_x) - note_dx) < 0.05,
		"Rhythm-locked lyric syllable must move horizontally in exact lockstep with its notehead",
	)
	v_bar0.entries[1].x_offset = 0.0

	// 5. Reposition Mode (.Lyric_Mark) 2D fine-tuning, Staff Lyric Style edit, Undo/Redo, PDF, TOML, & MusicXML round-trip
	tg_hal := score.compute_lyric_syllable_geometry(
		&s,
		&layout,
		&fonts.music,
		&fonts.text,
		0,
		0,
		0,
		0,
		0,
		1,
		0,
		&fonts,
	)
	ly_hit := score.hit_test_layout_box(
		&s,
		&layout,
		&fonts.music,
		{tg_hal.handle_x, tg_hal.handle_y},
		&fonts.text,
	)
	testing.expect(
		t,
		ly_hit.kind == .Lyric_Mark && ly_hit.entry_idx == 1 && ly_hit.verse_idx == 0,
		"Lyric syllable handle must hit-test as .Lyric_Mark in Reposition mode",
	)
	ld := score.begin_layout_drag(&s, ly_hit)
	score.update_layout_drag(
		&s,
		&layout,
		&fonts.music,
		&ld,
		{ly_hit.x + 6.0, ly_hit.y + 3.0},
	)
	testing.expect(
		t,
		score.finish_layout_drag(&s, &layout, &ld),
		"Dragging .Lyric_Mark offset in Reposition mode should commit",
	)

	et_ly, _ := score.resolve_text_edit_target(
		&s,
		&layout,
		&fonts,
		{tg_hal.box.x + tg_hal.box.w * 0.5 + 6.0, tg_hal.box.y + tg_hal.box.h * 0.5 + 3.0},
		false,
		false,
	)
	testing.expect(t, et_ly.kind == .Lyric, "Right-click text target on a lyric must resolve .Lyric")
	testing.expect(
		t,
		score.apply_text_edit_target(
			&s,
			et_ly,
			"Hal",
			theory.Text_Style{font = .Serif, italic = true, align = .Center, size = 11.0},
		),
		"Updating staff lyric typography style via .Lyric text target should succeed",
	)

	// Undo / Redo verification for typed lyrics
	pre_snap := score.history_capture(&s, sel, tool.mode, tool.sel_note, tool.lyric_cur)
	score.history_record_pre(&hist, pre_snap)
	send_text("now", &s, &fonts, &cam, &sel, &tool, &drag, win_w, win_h, &hist)
	testing.expect(t, score.history_undo(&hist, &s, &sel, &tool), "Undoing lyric typing must succeed")
	testing.expect(t, score.history_redo(&hist, &s, &sel, &tool), "Redoing lyric typing must succeed")
	testing.expect(t, score.history_undo(&hist, &s, &sel, &tool), "Undoing back to pre-snap state must succeed")

	// PDF export with lyrics, hyphens, and extenders
	pdf_path := "/tmp/prelude_test_lyrics.pdf"
	defer os.remove(pdf_path)
	testing.expect(
		t,
		score.export_pdf(&s, &fonts, pdf_path),
		"Exporting vector PDF with rhythm-locked lyrics, hyphens, and melisma extenders must succeed",
	)

	// TOML save & reload round-trip
	toml_path := "/tmp/prelude_test_lyrics.toml"
	defer os.remove(toml_path)
	testing.expect(t, score.save(&s, toml_path), "Saving score with multi-verse lyrics to TOML must succeed")
	toml_loaded, toml_ok := score.load(toml_path)
	testing.expect(t, toml_ok, "Loading score with multi-verse lyrics from TOML must succeed")
	defer score.destroy(&toml_loaded)

	ld_st0 := &toml_loaded.parts[0].staves[0]
	ld_hal, ld_hal_ok := theory.entry_lyric_for_verse(&ld_st0.measures[0].voices[0].entries[1], 0)
	ld_lu, ld_lu_ok := theory.entry_lyric_for_verse(&ld_st0.measures[1].voices[0].entries[0], 0)
	ld_mel, ld_mel_ok := theory.entry_lyric_for_verse(&ld_st0.measures[1].voices[0].entries[1], 0)
	ld_v2m, ld_v2m_ok := theory.entry_lyric_for_verse(&ld_st0.measures[0].voices[0].entries[3], 1)
	testing.expect(
		t,
		ld_st0.lyric_style.italic &&
		abs(ld_st0.lyric_style.size - 11.0) < 0.05 &&
		ld_hal_ok &&
		ld_hal.text == "Hal" &&
		ld_hal.link == .Hyphen &&
		score.has_vec2_offset(ld_hal.offset) &&
		ld_lu_ok &&
		ld_lu.text == "lu" &&
		ld_lu.link == .Extender &&
		ld_mel_ok &&
		ld_mel.link == .Melisma &&
		ld_v2m_ok &&
		ld_v2m.text == "men",
		"Multi-verse lyrics, hyphen/extender/melisma links, custom offsets, and lyric_style must round-trip losslessly via TOML",
	)

	// MusicXML export & import round-trip
	xml_path := "/tmp/prelude_test_lyrics.musicxml"
	defer os.remove(xml_path)
	testing.expect(
		t,
		score.export_musicxml(&toml_loaded, xml_path),
		"Exporting score with multi-verse lyrics to MusicXML must succeed",
	)
	xml_loaded, xml_ok := score.load(xml_path)
	testing.expect(t, xml_ok, "Importing MusicXML with multi-verse <lyric> elements must succeed")
	defer score.destroy(&xml_loaded)

	xm_st0 := &xml_loaded.parts[0].staves[0]
	xm_hal, xm_hal_ok := theory.entry_lyric_for_verse(&xm_st0.measures[0].voices[0].entries[1], 0)
	xm_le, xm_le_ok := theory.entry_lyric_for_verse(&xm_st0.measures[0].voices[0].entries[3], 0)
	xm_lu, xm_lu_ok := theory.entry_lyric_for_verse(&xm_st0.measures[1].voices[0].entries[0], 0)
	xm_mel, xm_mel_ok := theory.entry_lyric_for_verse(&xm_st0.measures[1].voices[0].entries[1], 0)
	xm_v2a, xm_v2a_ok := theory.entry_lyric_for_verse(&xm_st0.measures[0].voices[0].entries[1], 1)
	testing.expect(
		t,
		xm_hal_ok &&
		xm_hal.text == "Hal" &&
		xm_hal.link == .Hyphen &&
		xm_le_ok &&
		xm_le.text == "le" &&
		xm_le.link == .Hyphen &&
		xm_lu_ok &&
		xm_lu.text == "lu" &&
		xm_lu.link == .Extender &&
		xm_mel_ok &&
		xm_mel.link == .Melisma &&
		xm_v2a_ok &&
		xm_v2a.text == "A" &&
		xm_v2a.link == .Hyphen,
		"MusicXML <lyric> (<syllabic>begin/middle/end/single</syllabic> and <extend>) must round-trip cleanly",
	)

	// Clearing all lyrics & resetting lyric_style omits `lyrics` and `lyric_style` from sparse TOML
	for &part in toml_loaded.parts {
		for &st in part.staves {
			st.lyric_style = {}
			for &sm in st.measures {
				for &v in sm.voices {
					for &e in v.entries {
						theory.destroy_entry_lyrics(&e)
					}
				}
			}
		}
	}
	testing.expect(t, score.save(&toml_loaded, toml_path), "Saving cleared TOML should succeed")
	sparse_bytes, sp_err := os.read_entire_file(toml_path, context.allocator)
	testing.expect(t, sp_err == nil, "Cleared TOML should be readable")
	defer delete(sparse_bytes)
	sparse_str := string(sparse_bytes)
	testing.expect(
		t,
		!strings.contains(sparse_str, "lyrics =") &&
		!strings.contains(sparse_str, "lyric_style ="),
		"Staves without lyrics or custom lyric_style must omit lyrics keys completely in sparse TOML",
	)
}

@(test)
test_actor_prelude_orchestral_mxl_import :: proc(t: ^testing.T) {
	// Self-contained 22-part / 23-staff orchestral MusicXML fixture exercising >16 parts,
	// <part-group> sub-part naming, <part-abbreviation>, <scaling> <3.5pt, <staff-distance>,
	// <print new-page="yes">, percussion clef, bowings, diamond harmonics, tremolos, and <rehearsal>
	zb := strings.builder_make()
	defer strings.builder_destroy(&zb)
	strings.write_string(
		&zb,
		"<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<score-partwise version=\"4.0\">\n" +
		"  <movement-title>Orchestral Fixture</movement-title>\n" +
		"  <defaults><scaling><millimeters>3.9956</millimeters><tenths>40</tenths></scaling>" +
		"<page-layout><page-height>3560</page-height><page-width>2797</page-width></page-layout>" +
		"<staff-layout><staff-distance>93</staff-distance></staff-layout></defaults>\n  <part-list>\n",
	)
	for i in 1 ..= 22 {
		if i == 8 {
			strings.write_string(
				&zb,
				"    <part-group number=\"1\" type=\"start\"><group-name>Horns in F</group-name><group-abbreviation>Hn.</group-abbreviation></part-group>\n",
			)
		}
		pname := "Inst"
		pabbr := "In."
		if i == 8 {
			pname = "1 2"
			pabbr = "1 2"
		}
		else if i == 9 {
			pname = "3 4"
			pabbr = "3 4"
		}
		else if i == 15 {
			pname = "Percussion 1"
			pabbr = "Perc. 1"
		}
		else if i == 17 {
			pname = "Harp"
			pabbr = "Hp."
		}
		else if i == 18 {
			pname = "Violin I"
			pabbr = "Vln. I"
		}
		else if i == 22 {
			pname = "Contrabass"
			pabbr = "Cb."
		}
		strings.write_string(&zb, "    <score-part id=\"P")
		strings.write_int(&zb, i)
		strings.write_string(&zb, "\"><part-name>")
		strings.write_string(&zb, pname)
		strings.write_string(&zb, "</part-name><part-abbreviation>")
		strings.write_string(&zb, pabbr)
		strings.write_string(&zb, "</part-abbreviation></score-part>\n")
		if i == 9 {
			strings.write_string(&zb, "    <part-group number=\"1\" type=\"stop\"/>\n")
		}
	}
	strings.write_string(&zb, "  </part-list>\n")
	for i in 1 ..= 22 {
		strings.write_string(&zb, "  <part id=\"P")
		strings.write_int(&zb, i)
		strings.write_string(&zb, "\">\n")
		for m in 1 ..= 8 {
			strings.write_string(&zb, "    <measure number=\"")
			strings.write_int(&zb, m)
			strings.write_string(&zb, "\">\n")
			if i == 1 && m == 7 {
				strings.write_string(&zb, "      <print new-page=\"yes\"/>\n")
			}
			if m == 1 {
				if i == 15 {
					strings.write_string(
						&zb,
						"      <attributes><divisions>4</divisions><time><beats>4</beats><beat-type>4</beat-type></time><clef><sign>percussion</sign></clef></attributes>\n" +
						"      <note><unpitched><display-step>E</display-step><display-octave>5</display-octave></unpitched><duration>16</duration><voice>1</voice><type>whole</type><notations><ornaments><tremolo type=\"single\">3</tremolo></ornaments></notations></note>\n",
					)
				}
				else if i == 17 {
					strings.write_string(
						&zb,
						"      <attributes><divisions>4</divisions><staves>2</staves><time><beats>4</beats><beat-type>4</beat-type></time><clef number=\"1\"><sign>G</sign><line>2</line></clef><clef number=\"2\"><sign>F</sign><line>4</line></clef></attributes>\n" +
						"      <note><rest measure=\"yes\"/><duration>16</duration><voice>1</voice><staff>1</staff></note>\n" +
						"      <backup><duration>16</duration></backup>\n" +
						"      <note><rest measure=\"yes\"/><duration>16</duration><voice>2</voice><staff>2</staff></note>\n",
					)
				}
				else if i == 18 {
					strings.write_string(
						&zb,
						"      <attributes><divisions>4</divisions><time><beats>4</beats><beat-type>4</beat-type></time><clef><sign>G</sign><line>2</line></clef></attributes>\n" +
						"      <direction placement=\"above\"><direction-type><rehearsal>A</rehearsal></direction-type></direction>\n" +
						"      <note><pitch><step>E</step><octave>5</octave></pitch><duration>16</duration><voice>1</voice><type>whole</type><notations><technical><up-bow/></technical></notations></note>\n" +
						"      <note><chord/><pitch><step>B</step><octave>5</octave></pitch><duration>16</duration><voice>1</voice><type>whole</type><notehead filled=\"no\">diamond</notehead></note>\n",
					)
				}
				else {
					strings.write_string(
						&zb,
						"      <attributes><divisions>4</divisions><time><beats>4</beats><beat-type>4</beat-type></time><clef><sign>G</sign><line>2</line></clef></attributes>\n" +
						"      <note><rest measure=\"yes\"/><duration>16</duration><voice>1</voice></note>\n",
					)
				}
			}
			else {
				strings.write_string(
					&zb,
					"      <note><rest measure=\"yes\"/><duration>16</duration><voice>1</voice></note>\n",
				)
			}
			strings.write_string(&zb, "    </measure>\n")
		}
		strings.write_string(&zb, "  </part>\n")
	}
	strings.write_string(&zb, "</score-partwise>\n")

	fix_xml_path := "/tmp/prelude_test_orch_22.musicxml"
	defer os.remove(fix_xml_path)
	testing.expect(
		t,
		os.write_entire_file(fix_xml_path, transmute([]u8)strings.to_string(zb)) == nil,
		"Writing 22-part orchestral MusicXML fixture should succeed",
	)
	fs, f_ok := score.load(fix_xml_path)
	testing.expect(t, f_ok, "Loading 22-part orchestral MusicXML fixture must succeed")
	if f_ok {
		defer score.destroy(&fs)
		testing.expect(
			t,
			len(fs.parts) == 22 &&
			score.total_staff_count(&fs) == 23 &&
			fs.parts[7].name == "Horns in F 1 2" &&
			fs.parts[7].abbr == "Hn. 1 2" &&
			fs.parts[14].staves[0].clef == .Percussion &&
			fs.parts[14].staves[0].measures[0].voices[0].entries[0].tremolo == 3 &&
			fs.parts[17].staves[0].measures[0].voices[0].entries[0].articulation == .Up_Bow &&
			fs.parts[17].staves[0].measures[0].voices[0].entries[0].notes[1].harmonic &&
			fs.parts[21].name == "Contrabass",
			"22-part MusicXML fixture must preserve all parts, grouped names, percussion clef, tremolo, bowing, and harmonics",
		)
	}

	if !os.exists("tests/mxl/ActorPreludeSample.mxl") {
		return
	}
	s, ok := score.load("tests/mxl/ActorPreludeSample.mxl")
	testing.expect(t, ok, "Loading tests/mxl/ActorPreludeSample.mxl must succeed")
	if !ok {
		return
	}
	defer score.destroy(&s)

	// 1. All 22 orchestral parts and 23 staves (including Harp & all 5 String parts at the bottom)
	testing.expect(
		t,
		len(s.parts) == 22 && score.total_staff_count(&s) == 23 && score.measure_count(&s) == 41,
		"ActorPreludeSample.mxl must import all 22 parts, 23 staves, and 41 measures without truncation",
	)
	if len(s.parts) < 22 {
		return
	}

	testing.expect(
		t,
		s.title == "Prelude to a Tragedy" &&
		s.composer == "Lee Actor (2003)" &&
		len(s.page_texts) >= 1 &&
		strings.contains(s.page_texts[0].text, "Polygames"),
		"Title, full composer credit, and copyright footer must import cleanly",
	)

	// Verify grouped sub-part names (<part-group>), abbreviations, clefs, and transpositions
	testing.expect(
		t,
		s.parts[0].name == "Piccolo" &&
		s.parts[0].transpose == theory.Transposition{7, 12} &&
		s.parts[7].name == "Horns in F 1 2" &&
		s.parts[7].abbr == "Hn. 1 2" &&
		s.parts[8].name == "Horns in F 3 4" &&
		s.parts[10].name == "Trombones 1 2" &&
		s.parts[11].name == "Trombones 3" &&
		s.parts[14].name == "Percussion 1" &&
		s.parts[14].staves[0].clef == .Percussion &&
		s.parts[15].name == "Percussion 2" &&
		s.parts[15].staves[0].clef == .Percussion &&
		s.parts[16].name == "Harp" &&
		len(s.parts[16].staves) == 2 &&
		s.parts[17].name == "Violin I" &&
		s.parts[17].abbr == "Vln. I" &&
		s.parts[18].name == "Violin II" &&
		s.parts[19].name == "Viola" &&
		s.parts[19].staves[0].clef == .Alto &&
		s.parts[20].name == "Violoncello" &&
		s.parts[20].staves[0].clef == .Bass &&
		s.parts[21].name == "Contrabass" &&
		s.parts[21].transpose == theory.Transposition{-7, -12},
		"Grouped brass/percussion names, abbreviations, percussion/alto/bass clefs, Harp grand staff, and all 5 String parts must match",
	)

	// 2. Verify special orchestral notations: Harp B5+B6 chord, Percussion 1 tremolo roll, Violin I open-diamond harmonic, Viola up-bow, Rehearsal [A]
	harp_m0 := &s.parts[16].staves[0].measures[0].voices[0]
	perc1_m32 := &s.parts[14].staves[0].measures[32].voices[0]
	vln1_m0 := &s.parts[17].staves[0].measures[0].voices[0]
	vla_m0 := &s.parts[19].staves[0].measures[0].voices[0]
	testing.expect(
		t,
		len(harp_m0.entries) >= 1 &&
		len(harp_m0.entries[0].notes) == 2 &&
		len(perc1_m32.entries) >= 1 &&
		perc1_m32.entries[0].tremolo == 3 &&
		len(vln1_m0.entries) >= 1 &&
		len(vln1_m0.entries[0].notes) == 2 &&
		vln1_m0.entries[0].notes[1].harmonic &&
		len(vla_m0.entries) == 12 &&
		vla_m0.entries[0].articulation == .Up_Bow,
		"Harp B5+B6 chord, Percussion stem tremolo, Violin I open-diamond harmonic chord, and Viola up-bow articulation must import",
	)

	found_reh_a := false
	for tx in s.parts[17].staves[0].texts {
		if tx.measure == 18 && tx.text == "[A]" && tx.style.bold {
			found_reh_a = true
			break
		}
	}
	testing.expect(t, found_reh_a, "Rehearsal mark [A] at measure 19 (0-based 18) must import")

	// 3. Verify full-score page scaling, 5 explicit systems (1-8, 9-17, 18-25, 26-33, 34-41), and vertical page fit
	font_bytes, font_err := os.read_entire_file("Bravura.otf", context.allocator)
	testing.expect(t, font_err == nil, "Bravura.otf should be readable")
	defer delete(font_bytes)
	fonts := layer.Fonts{}
	fonts.music.font_bytes = font_bytes
	defer {
		fonts.music.font_bytes = nil
	}

	layout := score.compute_score_layout(&s, &fonts.music)
	testing.expect(
		t,
		s.page.staff_space_pt < 3.0 &&
		layout.system_count == 5 &&
		layout.systems[0].start_measure == 0 &&
		layout.systems[0].end_measure == 8 &&
		layout.systems[1].start_measure == 8 &&
		layout.systems[1].end_measure == 17 &&
		layout.systems[4].start_measure == 33 &&
		layout.systems[4].end_measure == 41,
		"Orchestral staff scaling (~2.83 pt) and all 5 MusicXML <print> system breaks must be preserved",
	)
	bot_staff_y := score.staff_y_in_system(&layout, 0, 22) + layout.staff_h
	testing.expect(
		t,
		bot_staff_y <= s.page.height_pt - s.page.margin_bottom + 1.0,
		"Bottom Contrabass staff (staff 23) must fit cleanly inside the page height",
	)

	// 4. Verify TOML round-trip & vector PDF export of the 22-part orchestral score
	toml_path := "/tmp/prelude_test_actor_prelude.toml"
	defer os.remove(toml_path)
	testing.expect(t, score.save(&s, toml_path), "Saving 22-part orchestral score to TOML must succeed")
	reloaded, rl_ok := score.load(toml_path)
	testing.expect(t, rl_ok, "Reloading 22-part orchestral score from TOML must succeed")
	defer score.destroy(&reloaded)
	testing.expect(
		t,
		len(reloaded.parts) == 22 &&
		reloaded.parts[14].staves[0].clef == .Percussion &&
		reloaded.parts[17].abbr == "Vln. I" &&
		reloaded.parts[14].staves[0].measures[32].voices[0].entries[0].tremolo == 3 &&
		reloaded.parts[17].staves[0].measures[0].voices[0].entries[0].notes[1].harmonic &&
		reloaded.parts[19].staves[0].measures[0].voices[0].entries[0].articulation == .Up_Bow,
		"TOML round-trip must preserve all 22 parts, percussion clefs, abbreviations, tremolos, harmonics, and bowings",
	)

	pdf_path := "/tmp/prelude_test_actor_prelude.pdf"
	defer os.remove(pdf_path)
	testing.expect(
		t,
		score.export_pdf(&reloaded, &fonts, pdf_path),
		"Exporting 22-part orchestral PDF must succeed",
	)
}
