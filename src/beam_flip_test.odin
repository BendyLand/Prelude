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
test_beam_flip_model_layout_clearance_and_io :: proc(t: ^testing.T) {
	s := score.Score {
		version  = score.FORMAT_VERSION,
		title    = strings.clone("Beam Flip Test"),
		subtitle = strings.clone(""),
		composer = strings.clone(""),
		page     = layer.default_page_setup(),
	}
	defer score.destroy(&s)

	part := score.Part {
		name  = strings.clone("Violin"),
		sound = .Strings,
	}
	staff := score.Staff{clef = .Treble}
	score.ensure_staff_measure(&staff, 0, 4, 4, 0, 120.0)

	// Bar 0 Voice 0:
	// Group 0 (Beats 1-2): high notes C5 D5 E5 F5 (16ths + 8ths -> auto stem DOWN)
	// Group 1 (Beats 3-4): low notes D4 E4 F4 G4 (four 8ths -> auto stem UP)
	v := theory.Voice{}
	pitches_g0 := [4]theory.Step{.C, .D, .E, .F}
	durs_g0 := [4]theory.Rational{{1, 16}, {1, 16}, {1, 8}, {1, 4}}
	// Use four 8ths so Group 0 spans Beats 1-2 cleanly, plus a 16th pair inside Beat 1:
	_ = durs_g0
	for st in pitches_g0 {
		e := theory.Entry{duration = {1, 8}}
		append(&e.notes, theory.Note{pitch = {step = st, octave = 5}})
		append(&v.entries, e)
	}
	pitches_g1 := [4]theory.Step{.D, .E, .F, .G}
	for st in pitches_g1 {
		e := theory.Entry{duration = {1, 8}}
		append(&e.notes, theory.Note{pitch = {step = st, octave = 4}})
		append(&v.entries, e)
	}
	append(&staff.measures[0].voices, v)

	// Attach an auto slur over Group 0 (beats 0 .. 3/8) and a point dynamic below Bar 0
	append(
		&staff.phrases,
		theory.Phrase_Mark {
			kind          = .Slur,
			start_measure = 0,
			start_beat    = {0, 1},
			end_measure   = 0,
			end_beat      = {3, 8},
		},
		theory.Phrase_Mark {
			kind          = .None,
		},
	)
	pop(&staff.phrases)
	append(
		&staff.dynamics,
		theory.Dynamic_Mark {
			kind          = .MF,
			start_measure = 0,
			start_beat    = {1, 2},
			end_measure   = 0,
			end_beat      = {1, 2},
		},
	)

	append(&part.staves, staff)
	append(&s.parts, part)

	fonts := layer.Fonts{}
	layout := score.compute_score_layout(&s, &fonts.music)
	staff_y := score.staff_y_in_system(&layout, 0, 0)
	top_center_y := staff_y + layout.line_thick * 0.5
	mf := score.compute_staff_measure_frame(&s, &layout, &fonts.music, 0, 0, 0, 0)

	// 1. Check initial automatic directions: Group 0 -> Down, Group 1 -> Up
	beamed0, up0, ov0 := score.selected_note_beam_state(
		&s,
		score.Selected_Note{active = true, entry_idx = 0},
	)
	beamed1, up1, ov1 := score.selected_note_beam_state(
		&s,
		score.Selected_Note{active = true, entry_idx = 4},
	)
	testing.expect(
		t,
		beamed0 && !up0 && !ov0 && beamed1 && up1 && !ov1,
		"Initial beam directions must be automatic (Group 0 down, Group 1 up)",
	)

	pg_before := score.compute_phrase_system_geometry(
		&s,
		&layout,
		&fonts.music,
		0,
		0,
		0,
		staff_y,
		s.parts[0].staves[0].phrases[0],
	)
	dyn_y_before := score.staff_dynamic_y(
		&s.parts[0].staves[0],
		0,
		0,
		staff_y,
		layout.staff_h,
		layout.line_thick,
		layout.space,
		0,
		0,
		true,
	)

	// 2. Flip Group 0 (entries 0..3) from Down -> Up via single selected note
	testing.expect(
		t,
		score.flip_selected_note_beam(
			&s,
			score.Selected_Note{active = true, entry_idx = 2},
		),
		"Flipping a note inside Group 0 must flip the entire beam group",
	)
	_, up0_after, ov0_after := score.selected_note_beam_state(
		&s,
		score.Selected_Note{active = true, entry_idx = 0},
	)
	testing.expect(
		t,
		up0_after && ov0_after,
		"Group 0 must now be stem-up and marked overridden",
	)
	for i in 0 ..< 4 {
		testing.expect(
			t,
			s.parts[0].staves[0].measures[0].voices[0].entries[i].stem_dir == .Up,
			"Every entry in Group 0 must carry stem_dir == .Up",
		)
	}

	// Verify auto slur flipped from above (stem-down) to below (stem-up) to stay clear of the flipped beam
	pg_after := score.compute_phrase_system_geometry(
		&s,
		&layout,
		&fonts.music,
		0,
		0,
		0,
		staff_y,
		s.parts[0].staves[0].phrases[0],
	)
	testing.expect(
		t,
		pg_before.above && !pg_after.above,
		"Auto slur must move opposite the newly flipped beam direction",
	)

	// 3. Flip Group 1 (Beats 3-4, entries 4..7) via sub-measure beat-range selection [1/2, 1/1)
	sub_sel := score.Selection {
		active        = true,
		start_staff   = 0,
		end_staff     = 0,
		start_measure = 0,
		end_measure   = 0,
		start_beat    = {1, 2},
		end_beat      = {1, 1},
	}
	testing.expect(
		t,
		score.flip_selection_beams(&s, sub_sel),
		"Sub-measure selection [1/2, 1/1) must flip Group 1",
	)
	_, up0_unchanged, _ := score.selected_note_beam_state(
		&s,
		score.Selected_Note{active = true, entry_idx = 0},
	)
	_, up1_after, ov1_after := score.selected_note_beam_state(
		&s,
		score.Selected_Note{active = true, entry_idx = 5},
	)
	testing.expect(
		t,
		up0_unchanged && !up1_after && ov1_after,
		"Sub-measure flip must flip Group 1 down while leaving Group 0 up",
	)

	// Verify downward-flipped low beam pushes dynamic Y clearance downward
	dyn_y_after := score.staff_dynamic_y(
		&s.parts[0].staves[0],
		0,
		0,
		staff_y,
		layout.staff_h,
		layout.line_thick,
		layout.space,
		0,
		0,
		true,
	)
	testing.expect(
		t,
		dyn_y_after > dyn_y_before + layout.space * 0.5,
		"Downward-flipped low beam must push below-staff dynamic clearance downward",
	)

	// Verify computed Beam_Segment geometry reflects custom overrides & directions
	spans: [score.MAX_VOICE_ENTRIES]score.Entry_Span
	stems: [score.MAX_VOICE_ENTRIES]score.Entry_Beam_Stem
	segs: [score.MAX_BEAM_SEGMENTS]score.Beam_Segment
	entries := s.parts[0].staves[0].measures[0].voices[0].entries[:]
	span_n := score.compute_voice_entry_spans(
		entries,
		mf.notes_x0,
		mf.usable_w,
		layout.space,
		mf.cap,
		.Treble,
		0,
		0,
		0,
		&fonts.music,
		spans[:],
	)
	seg_n := score.compute_voice_beams(
		entries[:span_n],
		spans[:span_n],
		{4, 4},
		.Treble,
		top_center_y,
		layout.space,
		0,
		0,
		&fonts.music,
		stems[:span_n],
		segs[:],
	)
	testing.expect(
		t,
		seg_n == 2 &&
			segs[0].is_primary &&
			segs[0].is_custom &&
			segs[0].stem_up &&
			segs[0].y0 < top_center_y &&
			segs[1].is_primary &&
			segs[1].is_custom &&
			!segs[1].stem_up &&
			segs[1].y0 > top_center_y + layout.staff_h,
		"Rendered beam segments must reflect flipped upward Group 0 and downward Group 1",
	)

	// 4. TOML and MusicXML round-trips
	tmp_toml :: "/tmp/prelude_beam_flip_test.toml"
	tmp_mxml :: "/tmp/prelude_beam_flip_test.musicxml"
	defer {
		os.remove(tmp_toml)
		os.remove(tmp_mxml)
	}

	testing.expect(t, score.save(&s, tmp_toml), "TOML save with &up / &down must succeed")
	toml_bytes, t_err := os.read_entire_file(tmp_toml, context.allocator)
	defer delete(toml_bytes)
	testing.expect(
		t,
		t_err == nil &&
			strings.contains(string(toml_bytes), "&up") &&
			strings.contains(string(toml_bytes), "&down"),
		"Saved TOML must contain &up and &down tokens",
	)

	rt_toml, ok_toml := score.load(tmp_toml)
	testing.expect(t, ok_toml, "TOML reload must succeed")
	defer score.destroy(&rt_toml)
	_, rt_up0, rt_ov0 := score.selected_note_beam_state(
		&rt_toml,
		score.Selected_Note{active = true, entry_idx = 0},
	)
	_, rt_up1, rt_ov1 := score.selected_note_beam_state(
		&rt_toml,
		score.Selected_Note{active = true, entry_idx = 4},
	)
	testing.expect(
		t,
		rt_up0 && rt_ov0 && !rt_up1 && rt_ov1,
		"TOML reload must preserve flipped beam directions",
	)

	testing.expect(t, score.export_musicxml(&s, tmp_mxml), "MusicXML export must succeed")
	rt_mxml, ok_mxml := score.load(tmp_mxml)
	testing.expect(t, ok_mxml, "MusicXML reload must succeed")
	defer score.destroy(&rt_mxml)
	_, mx_up0, mx_ov0 := score.selected_note_beam_state(
		&rt_mxml,
		score.Selected_Note{active = true, entry_idx = 0},
	)
	_, mx_up1, mx_ov1 := score.selected_note_beam_state(
		&rt_mxml,
		score.Selected_Note{active = true, entry_idx = 4},
	)
	testing.expect(
		t,
		mx_up0 && mx_ov0 && !mx_up1 && mx_ov1,
		"MusicXML round-trip must preserve flipped beam directions",
	)

	// 5. Flipping back returns cleanly to .Auto (no redundant &up/&down tokens on save)
	full_sel := score.Selection {
		active        = true,
		start_staff   = 0,
		end_staff     = 0,
		start_measure = 0,
		end_measure   = 0,
	}
	testing.expect(t, score.flip_selection_beams(&s, full_sel), "Flipping full bar back must succeed")
	for &e in s.parts[0].staves[0].measures[0].voices[0].entries {
		testing.expect(t, e.stem_dir == .Auto, "Flipping back to natural direction must clear override to .Auto")
	}
}

@(test)
test_beam_flip_ui_shortcuts_toolbar_canvas_and_undo :: proc(t: ^testing.T) {
	s := score.make_demo()
	defer score.destroy(&s)
	hist: score.History
	defer score.history_destroy(&hist)
	drag := visuals.Drag_State{}
	defer visuals.drag_destroy(&drag)

	// Put four beamed 8ths (C5 D5 E5 F5 -> auto stem DOWN) into Bar 0 of Staff 0
	st0 := &s.parts[0].staves[0]
	for len(st0.measures[0].voices) == 0 {
		append(&st0.measures[0].voices, theory.Voice{})
	}
	for &old_e in st0.measures[0].voices[0].entries {
		theory.destroy_entry(&old_e)
	}
	clear(&st0.measures[0].voices[0].entries)
	for st in ([4]theory.Step{.C, .D, .E, .F}) {
		e := theory.Entry{duration = {1, 8}}
		append(&e.notes, theory.Note{pitch = {step = st, octave = 5}})
		append(&st0.measures[0].voices[0].entries, e)
	}
	er := theory.Entry{duration = {1, 2}}
	append(&st0.measures[0].voices[0].entries, er)

	fonts := layer.Fonts{}
	layout := score.compute_score_layout(&s, &fonts.music)
	cam := score.fit_score_camera(&s, &layout, 800.0, 600.0)
	tool := score.Editor_Tool {
		mode     = .Note_Select,
		duration = .Eighth,
		sel_note = {active = true, part_idx = 0, staff_idx = 0, measure_idx = 0, voice_idx = 0, entry_idx = 1, note_idx = 0},
	}
	sel := score.Selection{}

	// 1. Press 'F' in Note_Select mode -> flips beam from Down to Up
	r_f := visuals.handle_editor_event(
		win.Event_Key_Down{key = .F},
		&s,
		&fonts,
		&cam,
		&sel,
		&tool,
		&drag,
		false,
		800.0,
		600.0,
		&hist,
	)
	_, up_after_f, ov_after_f := score.selected_note_beam_state(&s, tool.sel_note)
	testing.expect(
		t,
		r_f.score_dirty && up_after_f && ov_after_f,
		"Key F in Note_Select mode must flip beam direction to Up",
	)

	// 2. Undo (Ctrl+Z) & Redo (Ctrl+Y)
	r_undo := visuals.handle_editor_event(
		win.Event_Key_Down{key = .Z, ctrl = true},
		&s,
		&fonts,
		&cam,
		&sel,
		&tool,
		&drag,
		false,
		800.0,
		600.0,
		&hist,
	)
	_, up_undo, ov_undo := score.selected_note_beam_state(&s, tool.sel_note)
	testing.expect(t, r_undo.score_dirty && !up_undo && !ov_undo, "Ctrl+Z must undo beam flip")

	r_redo := visuals.handle_editor_event(
		win.Event_Key_Down{key = .Y, ctrl = true},
		&s,
		&fonts,
		&cam,
		&sel,
		&tool,
		&drag,
		false,
		800.0,
		600.0,
		&hist,
	)
	_, up_redo, ov_redo := score.selected_note_beam_state(&s, tool.sel_note)
	testing.expect(t, r_redo.score_dirty && up_redo && ov_redo, "Ctrl+Y must redo beam flip")

	// 3. Shift+F resets beam override to Auto
	r_reset := visuals.handle_editor_event(
		win.Event_Key_Down{key = .F, shift = true},
		&s,
		&fonts,
		&cam,
		&sel,
		&tool,
		&drag,
		false,
		800.0,
		600.0,
		&hist,
	)
	_, up_reset, ov_reset := score.selected_note_beam_state(&s, tool.sel_note)
	testing.expect(t, r_reset.score_dirty && !up_reset && !ov_reset, "Shift+F must reset beam direction to Auto")

	// 4. Click Row 2 Flip Beam toolbar button -> flips beam to Up again
	r_tb := visuals.handle_editor_event(
		win.Event_Mouse_Down {
			button = .Left,
			x      = i32(visuals.BTN_FLIP_BEAM_X + visuals.BTN_SIZE * 0.5),
			y      = i32(visuals.BTN_ROW2_Y + visuals.BTN_SIZE * 0.5),
			clicks = 1,
		},
		&s,
		&fonts,
		&cam,
		&sel,
		&tool,
		&drag,
		false,
		800.0,
		600.0,
		&hist,
	)
	_, up_tb, ov_tb := score.selected_note_beam_state(&s, tool.sel_note)
	testing.expect(t, r_tb.score_dirty && up_tb && ov_tb, "Clicking Row 2 Flip Beam button must flip beam")

	// 5. Reposition mode click on primary beam handle flips beam back Down
	layout = score.compute_score_layout(&s, &fonts.music)
	staff_y := score.staff_y_in_system(&layout, 0, 0)
	mf := score.compute_staff_measure_frame(&s, &layout, &fonts.music, 0, 0, 0, 0)
	spans: [score.MAX_VOICE_ENTRIES]score.Entry_Span
	stems: [score.MAX_VOICE_ENTRIES]score.Entry_Beam_Stem
	segs: [score.MAX_BEAM_SEGMENTS]score.Beam_Segment
	entries := s.parts[0].staves[0].measures[0].voices[0].entries[:]
	sn := score.compute_voice_entry_spans(
		entries,
		mf.notes_x0,
		mf.usable_w,
		layout.space,
		mf.cap,
		.Treble,
		mf.written_key,
		mf.d_to_written,
		mf.c_to_written,
		&fonts.music,
		spans[:],
	)
	seg_cnt := score.compute_voice_beams(
		entries[:sn],
		spans[:sn],
		{4, 4},
		.Treble,
		staff_y + layout.line_thick * 0.5,
		layout.space,
		mf.d_to_written,
		mf.c_to_written,
		&fonts.music,
		stems[:sn],
		segs[:],
	)
	testing.expect(t, seg_cnt >= 1 && segs[0].is_primary, "Expected primary beam segment")
	hp := score.primary_beam_handle_pos(segs[0], layout.space)
	_, _, hm, _, he, h_ok := score.hit_test_beam_at_world(&s, &layout, &fonts.music, hp, true)
	testing.expect(t, h_ok && hm == 0 && he == 0, "Primary beam Reposition handle must hit-test")

	tool.mode = .Layout
	tool.sel_note = {}
	hp_scr := layer.world_to_screen(cam, 800.0, 600.0, hp)
	r_lay := visuals.handle_editor_event(
		win.Event_Mouse_Down {
			button = .Left,
			x      = i32(hp_scr.x + 0.5),
			y      = i32(hp_scr.y + 0.5),
			clicks = 1,
		},
		&s,
		&fonts,
		&cam,
		&sel,
		&tool,
		&drag,
		false,
		800.0,
		600.0,
		&hist,
	)
	_, up_lay, ov_lay := score.selected_note_beam_state(
		&s,
		score.Selected_Note{active = true, entry_idx = 0},
	)
	testing.expect(
		t,
		r_lay.score_dirty && !up_lay && !ov_lay,
		"Clicking primary beam handle in Reposition mode must flip beam direction",
	)
}
