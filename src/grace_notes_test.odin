package main

import "audio"
import "core:os"
import "core:testing"
import "visuals"
import "visuals/layer"
import "visuals/score"
import "visuals/theory"
import win "visuals/window"

@(test)
test_grace_note_entry_anchoring_beaming_roundtrip_and_playback :: proc(t: ^testing.T) {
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

	hist: score.History
	defer score.history_destroy(&hist)

	win_w: f32 = 1000.0
	win_h: f32 = 1100.0
	layout := score.compute_score_layout(&s, &fonts.music)
	cam := score.fit_score_camera(&s, &layout, win_w, win_h)
	sel := score.Selection{}
	tool := score.Editor_Tool {
		mode     = .Select,
		duration = .Eighth,
	}
	drag := visuals.Drag_State{}

	// 1. Toggle Grace Note mode via toolbar button (and verify G key toggles as well)
	g_btn_x := i32(visuals.BTN_GRACE_X + visuals.BTN_SIZE * 0.5)
	g_btn_y := i32(visuals.BTN_ROW2_Y + visuals.BTN_SIZE * 0.5)
	visuals.handle_editor_event(
		win.Event_Mouse_Down{button = .Left, x = g_btn_x, y = g_btn_y, clicks = 1},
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
		win.Event_Mouse_Up{button = .Left, x = g_btn_x, y = g_btn_y},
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
		tool.mode == .Note_Entry && tool.is_grace && !tool.grace_free,
		"Clicking Grace toolbar button must enter Note_Entry in auto-anchoring Grace Note mode",
	)

	// Select Quarter duration (`3` key) while in Grace Note mode -> preserves `is_grace`
	visuals.handle_editor_event(
		win.Event_Key_Down{key = .Num_3},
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
		tool.mode == .Note_Entry && tool.is_grace && tool.duration == .Quarter,
		"Selecting existing note durations must keep Grace Note mode active",
	)

	// 2. Click a standalone (unanchored) Quarter grace note into the middle of empty Measure 0
	mf0 := score.compute_staff_measure_frame(&s, &layout, &fonts.music, 0, 0, 0, 0)
	top_cy := layout.systems[0].y + layout.line_thick * 0.5
	c5 := theory.Pitch{step = .C, octave = 5, alter = 0}
	c5_y := top_cy + f32(theory.pitch_to_staff_step(c5, .Treble)) * (layout.space * 0.5)
	mid_bar0_x := score.beat_to_x(mf0.notes_x0, mf0.usable_w, layout.space, {1, 2}, mf0.cap)
	mid_scr := layer.world_to_screen(cam, win_w, win_h, {mid_bar0_x, c5_y})

	free_click_res := visuals.handle_editor_event(
		win.Event_Mouse_Down{
			button = .Left,
			x      = i32(mid_scr.x + 0.5),
			y      = i32(mid_scr.y + 0.5),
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
		win.Event_Mouse_Up{button = .Left, x = i32(mid_scr.x + 0.5), y = i32(mid_scr.y + 0.5)},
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

	v0 := &s.parts[0].staves[0].measures[0].voices[0]
	testing.expect(
		t,
		free_click_res.score_dirty &&
		len(v0.entries) == 1 &&
		v0.entries[0].is_grace &&
		v0.entries[0].grace_anchor == .None &&
		theory.rational_cmp(v0.entries[0].duration, {1, 4}) == 0 &&
		v0.entries[0].notes[0].pitch == c5,
		"Clicking empty staff in Grace mode must place an unanchored grace note of the chosen duration at that spot",
	)
	testing.expect(
		t,
		theory.rational_cmp(theory.voice_duration_sum(v0.entries[:]), {0, 1}) == 0,
		"Grace notes must consume 0 metrical beats toward measure capacity",
	)

	// 3. Exit Grace mode (`G`), fill Measure 0 with 4 regular notes (2 eighths + 3 quarters = 4/4),
	//    and verify the standalone Beat-3 grace note stays sorted at Beat 3 (`1/2`) between regular notes!
	visuals.handle_editor_event(
		win.Event_Key_Down{key = .G},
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
	testing.expect(t, !tool.is_grace, "Pressing G again must exit Grace Note mode")

	e4 := theory.Pitch{step = .E, octave = 4, alter = 0}
	f4 := theory.Pitch{step = .F, octave = 4, alter = 0}
	g4 := theory.Pitch{step = .G, octave = 4, alter = 0}
	a4 := theory.Pitch{step = .A, octave = 4, alter = 0}
	b4 := theory.Pitch{step = .B, octave = 4, alter = 0}

	// Beat 1: two regular Eighth notes (E4, F4), Beat 2: Quarter G4, Beat 3: Quarter A4, Beat 4: Quarter B4
	score.apply_note_target(
		&s,
		score.Note_Target{kind = .Append_Entry, part_idx = 0, staff_idx = 0, measure_idx = 0, pitch = e4, effective_dur = {1, 8}},
		.Eighth,
		false,
		false,
		.None,
	)
	score.apply_note_target(
		&s,
		score.Note_Target{kind = .Append_Entry, part_idx = 0, staff_idx = 0, measure_idx = 0, pitch = f4, effective_dur = {1, 8}},
		.Eighth,
		false,
		false,
		.None,
	)
	for reg_p in ([3]theory.Pitch{g4, a4, b4}) {
		score.apply_note_target(
			&s,
			score.Note_Target{kind = .Append_Entry, part_idx = 0, staff_idx = 0, measure_idx = 0, pitch = reg_p, effective_dur = {1, 4}},
			.Quarter,
			false,
			false,
			.None,
		)
	}
	testing.expect(
		t,
		theory.rational_cmp(theory.voice_duration_sum(v0.entries[:]), {1, 1}) == 0 &&
		len(v0.entries) == 6 &&
		v0.entries[3].is_grace &&
		v0.entries[3].notes[0].pitch == c5,
		"Appending regular notes across an unanchored grace note must preserve left-to-right beat order and 4/4 capacity",
	)

	// 4. Re-enter Grace mode with 16th duration and click next to existing large notes in FULL Measure 0:
	//    - Place an anchored 16th grace note D5 between E4:1/8 and F4:1/8 (anchored `.Next` to F4)
	//    - Place two anchored 16th grace notes (A4, B4) immediately before Beat-1 E4:1/8
	layout = score.compute_score_layout(&s, &fonts.music)
	mf0 = score.compute_staff_measure_frame(&s, &layout, &fonts.music, 0, 0, 0, 0)
	spans: [score.MAX_VOICE_ENTRIES]score.Entry_Span
	span_n := score.compute_voice_entry_spans(
		v0.entries[:],
		mf0.notes_x0,
		mf0.usable_w,
		layout.space,
		mf0.cap,
		.Treble,
		mf0.written_key,
		mf0.d_to_written,
		mf0.c_to_written,
		&fonts.music,
		spans[:],
	)
	testing.expect(t, span_n == 6, "Expected 6 spans before anchored insertions")

	d5 := theory.Pitch{step = .D, octave = 5, alter = 0}
	d5_y := top_cy + f32(theory.pitch_to_staff_step(d5, .Treble)) * (layout.space * 0.5)
	// Hover slightly left of F4 (entry 1) -> must resolve as `.Next` anchored to F4
	t_anc_f4 := score.resolve_note_target(
		&s,
		&layout,
		&fonts.music,
		.Sixteenth,
		false,
		false,
		.None,
		{spans[1].cx - layout.space * 0.85, d5_y},
		true,
		false,
	)
	testing.expect(
		t,
		t_anc_f4.kind == .Insert_Grace_Entry &&
		t_anc_f4.is_grace &&
		t_anc_f4.grace_anchor == .Next &&
		t_anc_f4.anchor_entry_idx == 1,
		"Hovering left of F4 in Grace mode must anchor (.Next) to F4",
	)
	// Hovering in the same spot with `grace_free = true` (Shift / Free mode) BEFORE placing must resolve unanchored (.None)
	t_free_near := score.resolve_note_target(
		&s,
		&layout,
		&fonts.music,
		.Sixteenth,
		false,
		false,
		.None,
		{spans[1].cx - layout.space * 0.85, d5_y},
		true,
		true,
	)
	testing.expect(
		t,
		t_free_near.kind == .Insert_Grace_Entry && t_free_near.grace_anchor == .None,
		"Holding Shift / enabling Free mode next to a large note must place an unanchored grace note",
	)

	mut_anc1, _ := score.apply_note_target(&s, t_anc_f4, .Sixteenth, false, false, .None)
	testing.expect(t, mut_anc1, "Applying anchored grace note before F4 must succeed")

	// Hovering directly over the newly placed D5 grace note selects it on matching duration and resizes it on Eighth duration
	score.compute_voice_entry_spans(
		v0.entries[:],
		mf0.notes_x0,
		mf0.usable_w,
		layout.space,
		mf0.cap,
		.Treble,
		mf0.written_key,
		mf0.d_to_written,
		mf0.c_to_written,
		&fonts.music,
		spans[:],
	)
	t_hit_d5 := score.resolve_note_target(
		&s,
		&layout,
		&fonts.music,
		.Sixteenth,
		false,
		false,
		.None,
		{spans[1].cx, d5_y},
		true,
		false,
	)
	testing.expect(
		t,
		t_hit_d5.kind == .Existing_Entry && t_hit_d5.is_grace && t_hit_d5.will_select,
		"Hovering an existing grace note with matching duration must lock on for selection",
	)
	t_resize_d5 := score.resolve_note_target(
		&s,
		&layout,
		&fonts.music,
		.Eighth,
		false,
		false,
		.None,
		{spans[1].cx, d5_y},
		true,
		false,
	)
	mut_res_d5, _ := score.apply_note_target(&s, t_resize_d5, .Eighth, false, false, .None)
	testing.expect(
		t,
		mut_res_d5 && theory.rational_cmp(v0.entries[1].duration, {1, 8}) == 0,
		"Clicking an existing grace note with a new duration must update its duration in place",
	)

	// Place two 16th grace notes anchored before Beat-1 E4 (index 0) so they form a beamed 16th grace pair
	span_n = score.compute_voice_entry_spans(
		v0.entries[:],
		mf0.notes_x0,
		mf0.usable_w,
		layout.space,
		mf0.cap,
		.Treble,
		mf0.written_key,
		mf0.d_to_written,
		mf0.c_to_written,
		&fonts.music,
		spans[:],
	)
	a4_y := top_cy + f32(theory.pitch_to_staff_step(a4, .Treble)) * (layout.space * 0.5)
	b4_y := top_cy + f32(theory.pitch_to_staff_step(b4, .Treble)) * (layout.space * 0.5)
	t_g0 := score.resolve_note_target(
		&s,
		&layout,
		&fonts.music,
		.Sixteenth,
		false,
		false,
		.None,
		{spans[0].cx - layout.space * 0.8, a4_y},
		true,
		false,
	)
	score.apply_note_target(&s, t_g0, .Sixteenth, false, false, .None)

	span_n = score.compute_voice_entry_spans(
		v0.entries[:],
		mf0.notes_x0,
		mf0.usable_w,
		layout.space,
		mf0.cap,
		.Treble,
		mf0.written_key,
		mf0.d_to_written,
		mf0.c_to_written,
		&fonts.music,
		spans[:],
	)
	// E4 is now at index 1; click between index 0 (grace A4) and index 1 (E4) to append 2nd grace B4
	t_g1 := score.resolve_note_target(
		&s,
		&layout,
		&fonts.music,
		.Sixteenth,
		false,
		false,
		.None,
		{(spans[0].cx + spans[1].cx) * 0.5, b4_y},
		true,
		false,
	)
	score.apply_note_target(&s, t_g1, .Sixteenth, false, false, .None)

	// Verify beaming:
	// - Entries 0 & 1 (16th grace A4, B4) share a miniature grace beam group
	// - Entries 2 & 4 (regular 8ths E4, F4 separated by entry 3 grace D5) STILL share their regular beam group!
	group_ids: [score.MAX_VOICE_ENTRIES]int
	theory.compute_entry_beam_groups(v0.entries[:], mf0.cap, group_ids[:])
	testing.expect(
		t,
		group_ids[0] >= 0 && group_ids[0] == group_ids[1],
		"Consecutive 16th grace notes anchored to the same note must beam together",
	)
	testing.expect(
		t,
		group_ids[2] >= 0 &&
		group_ids[2] == group_ids[4] &&
		group_ids[2] != group_ids[0] &&
		group_ids[3] == -1,
		"Regular 8th notes must preserve their beam group across an intervening single grace note",
	)

	// 5. Measure 1: Test `.Prev` (post-note Nachschlag) anchoring, Reposition dragging, anchor toggle, and detach on erase
	score.apply_note_target(
		&s,
		score.Note_Target{kind = .Append_Entry, part_idx = 0, staff_idx = 0, measure_idx = 1, pitch = g4, effective_dur = {1, 2}},
		.Half,
		false,
		false,
		.None,
	)
	mf1 := score.compute_staff_measure_frame(&s, &layout, &fonts.music, 0, 0, 0, 1)
	v1 := &s.parts[0].staves[0].measures[1].voices[0]
	span1_n := score.compute_voice_entry_spans(
		v1.entries[:],
		mf1.notes_x0,
		mf1.usable_w,
		layout.space,
		mf1.cap,
		.Treble,
		mf1.written_key,
		mf1.d_to_written,
		mf1.c_to_written,
		&fonts.music,
		spans[:],
	)
	testing.expect(t, span1_n == 1, "Measure 1 should have 1 half note")
	// Hover slightly to the RIGHT of G4:1/2 -> anchors `.Prev` after G4
	f4_y := top_cy + f32(theory.pitch_to_staff_step(f4, .Treble)) * (layout.space * 0.5)
	t_prev := score.resolve_note_target(
		&s,
		&layout,
		&fonts.music,
		.Eighth,
		false,
		false,
		.Sharp,
		{spans[0].cx + layout.space * 0.95, f4_y},
		true,
		false,
	)
	testing.expect(
		t,
		t_prev.kind == .Insert_Grace_Entry && t_prev.grace_anchor == .Prev,
		"Hovering just right of a large note must anchor (.Prev) to that note",
	)
	score.apply_note_target(&s, t_prev, .Eighth, false, false, .Sharp)

	// Verify Reposition dragging of G4:1/2 moves its `.Prev`-anchored F#4 grace note rigidly along with it
	score.compute_voice_entry_spans(
		v1.entries[:],
		mf1.notes_x0,
		mf1.usable_w,
		layout.space,
		mf1.cap,
		.Treble,
		mf1.written_key,
		mf1.d_to_written,
		mf1.c_to_written,
		&fonts.music,
		spans[:],
	)
	orig_gap := spans[1].cx - spans[0].cx
	testing.expect(
		t,
		score.set_entry_world_x(&s, &layout, &fonts.music, 0, 0, 1, 0, 0, spans[0].cx + 18.0),
		"Dragging principal note in Reposition mode must succeed",
	)
	score.compute_voice_entry_spans(
		v1.entries[:],
		mf1.notes_x0,
		mf1.usable_w,
		layout.space,
		mf1.cap,
		.Treble,
		mf1.written_key,
		mf1.d_to_written,
		mf1.c_to_written,
		&fonts.music,
		spans[:],
	)
	new_gap := spans[1].cx - spans[0].cx
	testing.expect(
		t,
		abs(new_gap - orig_gap) < 0.25,
		"Anchored grace note must move horizontally along with its anchored large note",
	)

	// Test toggling anchor off and back on via `toggle_selected_note_grace_anchor`
	sn_g := score.Selected_Note {
		active      = true,
		part_idx    = 0,
		staff_idx   = 0,
		measure_idx = 1,
		voice_idx   = 0,
		entry_idx   = 1,
		note_idx    = 0,
	}
	testing.expect(
		t,
		score.toggle_selected_note_grace_anchor(&s, sn_g) && v1.entries[1].grace_anchor == .None,
		"Toggling anchor on an anchored grace note must detach it to Free (.None)",
	)
	testing.expect(
		t,
		score.toggle_selected_note_grace_anchor(&s, sn_g) && v1.entries[1].grace_anchor == .Prev,
		"Toggling anchor again must re-anchor it to the adjacent large note",
	)

	// 6. Round-trip TOML save/load idempotency, OpenGL & PDF drawing, and baked playback verification
	tmp_a := "/tmp/prelude_test_grace_a.toml"
	tmp_b := "/tmp/prelude_test_grace_b.toml"
	defer os.remove(tmp_a)
	defer os.remove(tmp_b)

	testing.expect(t, score.save(&s, tmp_a), "Saving score with grace notes must succeed")
	reloaded, ok_load := score.load(tmp_a)
	testing.expect(t, ok_load, "Loading score with grace notes must succeed")
	defer score.destroy(&reloaded)
	testing.expect(t, score.save(&reloaded, tmp_b), "Re-saving reloaded grace score must succeed")

	bytes_a, err_a := os.read_entire_file(tmp_a, context.allocator)
	bytes_b, err_b := os.read_entire_file(tmp_b, context.allocator)
	defer delete(bytes_a)
	defer delete(bytes_b)
	testing.expect(
		t,
		err_a == nil && err_b == nil && string(bytes_a) == string(bytes_b),
		"Grace note TOML v2 serialization must be 100% idempotent",
	)

	// Verify PDF & OpenGL rendering succeed without error
	cmds: [dynamic]layer.Pdf_Cmd
	defer delete(cmds)
	pdf_layer := layer.Layer{space = .World, visible = true, pdf_cmds = &cmds}
	score.draw_score(&pdf_layer, &reloaded, &layout, &fonts)
	testing.expect(t, len(cmds) > 0, "PDF rendering of grace notes must emit vector commands")

	evs, exs := bake_score_playback(&reloaded, 0, audio.SAMPLE_RATE)
	defer delete(evs)
	defer delete(exs)
	// Measure 0 has 9 notes (4 grace + 5 regular), Measure 1 has 2 notes (1 regular + 1 post-grace) = 11 events
	testing.expect(t, len(evs) == 11, "Expected all 11 grace + regular note events in baked playback")
	if len(evs) == 11 {
		// First two events are the 16th grace pair at frame 0 leading directly into E4
		testing.expect(
			t,
			evs[0].start_frame == 0 &&
			evs[1].start_frame >= evs[0].start_frame &&
			evs[2].start_frame > evs[1].start_frame,
			"Pre-anchored 16th grace pair must play sequentially right before principal E4",
		)
	}

	// 7. Erasing the principal note G4:1/2 in Measure 1 must detach its anchored grace note rather than deleting it
	testing.expect(
		t,
		score.remove_note_at(&reloaded, 0, 0, 1, 0, 0, 0),
		"Erasing principal G4 in Measure 1 must succeed",
	)
	rv1 := &reloaded.parts[0].staves[0].measures[1].voices[0]
	testing.expect(
		t,
		len(rv1.entries) == 1 && rv1.entries[0].is_grace && rv1.entries[0].grace_anchor == .None,
		"Erasing a principal note must cleanly detach its anchored grace note in place",
	)
}
