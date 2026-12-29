package main

import "audio"
import "audio/dsp"
import "core:compress/deflate"
import "core:math"
import "core:os"
import "core:strings"
import "core:testing"
import "visuals"
import "visuals/layer"
import "visuals/score"
import "visuals/theory"
import win "visuals/window"

@(test)
test_all_sample_scores_roundtrip_and_tie_engraving :: proc(t: ^testing.T) {
	sample_paths := [?]string {
		"tests/baroque_trio.toml",
		"tests/brass.toml",
		"tests/choral.toml",
		"tests/guitar_harp_nocturne.toml",
		"tests/orchestral_fanfare.toml",
		"tests/single.toml",
		"tests/strings.toml",
		"tests/wind_serenade.toml",
		"tests/woodwinds.toml",
	}

	font_bytes, font_err := os.read_entire_file("Bravura.otf", context.allocator)
	testing.expect(t, font_err == nil, "Bravura.otf should be readable")
	defer delete(font_bytes)

	fonts := layer.Fonts{}
	fonts.music.font_bytes = font_bytes

	tmp_a := "/tmp/prelude_test_rt_a.toml"
	tmp_b := "/tmp/prelude_test_rt_b.toml"
	tmp_pdf := "/tmp/prelude_test_out.pdf"
	defer os.remove(tmp_a)
	defer os.remove(tmp_b)
	defer os.remove(tmp_pdf)

	// 1. Always test deterministic in-memory demo score sparse-default omission
	{
		demo := score.make_demo()
		defer score.destroy(&demo)
		testing.expect(t, score.save(&demo, tmp_a), "Failed to save make_demo()")
		demo_bytes, demo_err := os.read_entire_file(tmp_a, context.allocator)
		defer delete(demo_bytes)
		testing.expect(t, demo_err == nil, "Saved demo TOML should be readable")
		testing.expect(
			t,
			!strings.contains(string(demo_bytes), "tempo:") &&
			!strings.contains(string(demo_bytes), "slurs ="),
			"Default score must omit tempo: and slurs = on save",
		)
	}

	// 2. Round-trip any local sample scores present in `tests/`
	for path in sample_paths {
		orig_bytes, orig_err := os.read_entire_file(path, context.allocator)
		if orig_err != nil {
			continue
		}
		defer delete(orig_bytes)

		s1, ok1 := score.load(path)
		testing.expectf(t, ok1, "Failed to load %s", path)
		if !ok1 {
			continue
		}
		defer score.destroy(&s1)

		testing.expectf(t, score.save(&s1, tmp_a), "Failed first save for %s", path)
		s2, ok2 := score.load(tmp_a)
		testing.expectf(t, ok2, "Failed reload for %s", path)
		defer score.destroy(&s2)
		testing.expectf(t, score.save(&s2, tmp_b), "Failed second save for %s", path)

		bytes_a, err_a := os.read_entire_file(tmp_a, context.allocator)
		bytes_b, err_b := os.read_entire_file(tmp_b, context.allocator)
		defer delete(bytes_a)
		defer delete(bytes_b)
		testing.expect(t, err_a == nil && err_b == nil, "Temp round-trip files should be readable")
		testing.expectf(
			t,
			string(bytes_a) == string(bytes_b),
			"Round-trip TOML serialization not idempotent for %s",
			path,
		)
		orig_has_tempo :=
			strings.contains(string(orig_bytes), "tempo:") ||
			strings.contains(string(orig_bytes), "bpm")
		orig_has_slurs := strings.contains(string(orig_bytes), "slurs")
		testing.expectf(
			t,
			strings.contains(string(bytes_a), "tempo:") == orig_has_tempo &&
			strings.contains(string(bytes_a), "slurs =") == orig_has_slurs,
			"Sample %s should preserve sparse default omission for tempo and slurs",
			path,
		)

		layout := score.compute_score_layout(&s1, &fonts.music)
		cmds: [dynamic]layer.Pdf_Cmd
		defer delete(cmds)
		pdf_layer := layer.Layer {
			space    = .World,
			visible  = true,
			pdf_cmds = &cmds,
		}
		score.draw_score(&pdf_layer, &s1, &layout, &fonts)
		testing.expectf(t, len(cmds) > 0, "Expected PDF commands for %s", path)

		if path == "tests/guitar_harp_nocturne.toml" {
			curve_cnt := 0
			for cmd in cmds {
				if _, is_curve := cmd.(layer.Pdf_Curve); is_curve {
					curve_cnt += 1
				}
			}
			testing.expect(
				t,
				curve_cnt >= 1,
				"guitar_harp_nocturne.toml contains a tie (B3~ ~B3) and must emit a Pdf_Curve tie arc",
			)
			testing.expect(t, score.export_pdf(&s1, &fonts, tmp_pdf), "PDF export should succeed")
		}

		gl_layer := layer.Layer {
			space   = .World,
			visible = true,
		}
		defer delete(gl_layer.verts)
		score.draw_score(&gl_layer, &s1, &layout, &fonts)
		testing.expectf(t, len(gl_layer.verts) > 0, "Expected GL vertices for %s", path)

		evs, exs := bake_score_playback(&s1, 0, audio.SAMPLE_RATE)
		defer delete(evs)
		defer delete(exs)
		testing.expectf(t, len(evs) > 0, "Expected baked playback events for %s", path)
	}

	fonts.music.font_bytes = nil
}

@(test)
test_tie_toggling_and_edit_hygiene :: proc(t: ^testing.T) {
	s := score.make_demo()
	defer score.destroy(&s)

	c4 := theory.Pitch {
		step   = .C,
		octave = 4,
		alter  = 0,
	}

	// Append C4 quarter, then append another C4 quarter with `is_tied = true`
	mut1, _ := score.apply_note_target(
		&s,
		score.Note_Target {
			kind = .Append_Entry,
			part_idx = 0,
			staff_idx = 0,
			measure_idx = 0,
			pitch = c4,
			effective_dur = {1, 4},
		},
		.Quarter,
		false,
		false,
		.None,
		.None,
		false,
	)
	mut2, _ := score.apply_note_target(
		&s,
		score.Note_Target {
			kind = .Append_Entry,
			part_idx = 0,
			staff_idx = 0,
			measure_idx = 0,
			pitch = c4,
			effective_dur = {1, 4},
		},
		.Quarter,
		false,
		false,
		.None,
		.None,
		true,
	)
	// Append a quarter rest at entry 2
	mut3, _ := score.apply_note_target(
		&s,
		score.Note_Target {
			kind = .Append_Entry,
			part_idx = 0,
			staff_idx = 0,
			measure_idx = 0,
			effective_dur = {1, 4},
		},
		.Quarter,
		false,
		true,
		.None,
	)
	testing.expect(t, mut1 && mut2 && mut3, "Note entry should succeed")

	v := &s.parts[0].staves[0].measures[0].voices[0]
	testing.expect(t, v.entries[0].notes[0].tie_start, "First C4 should have tie_start set")
	testing.expect(t, v.entries[1].notes[0].tie_end, "Second C4 should have tie_end set")

	// Toggling tie on entry 1 (followed by a rest at entry 2) should populate entry 2 with tied C4
	sn1 := score.Selected_Note {
		active      = true,
		part_idx    = 0,
		staff_idx   = 0,
		measure_idx = 0,
		voice_idx   = 0,
		entry_idx   = 1,
		note_idx    = 0,
	}
	testing.expect(t, score.toggle_selected_note_tie(&s, sn1), "Tying into rest should succeed")
	testing.expect(t, v.entries[1].notes[0].tie_start, "Entry 1 should now tie forward")
	testing.expect(
		t,
		len(v.entries[2].notes) == 1 && v.entries[2].notes[0].tie_end,
		"Rest at entry 2 should become tied C4",
	)

	// Stepping entry 1's pitch up/down must cleanly unlink both entry 0's tie_start and entry 2's tie_end
	testing.expect(t, score.step_selected_note_pitch(&s, &sn1, -1), "Pitch step should succeed")
	testing.expect(
		t,
		!v.entries[0].notes[0].tie_start,
		"Orphaned tie_start on entry 0 should be cleaned",
	)
	testing.expect(
		t,
		!v.entries[1].notes[0].tie_start && !v.entries[1].notes[0].tie_end,
		"Stepped note ties should be cleared",
	)
	testing.expect(
		t,
		!v.entries[2].notes[0].tie_end,
		"Orphaned tie_end on entry 2 should be cleaned",
	)
}

@(test)
test_slurs_portamento_toml_and_legato_dsp_retargeting :: proc(t: ^testing.T) {
	s := score.make_demo()
	defer score.destroy(&s)
	s.parts[0].sound = .Flute

	pitches := [4]theory.Pitch {
		{step = .C, octave = 5, alter = 0},
		{step = .D, octave = 5, alter = 0},
		{step = .E, octave = 5, alter = 0},
		{step = .G, octave = 5, alter = 0},
	}
	for p in pitches {
		score.apply_note_target(
			&s,
			score.Note_Target {
				kind = .Append_Entry,
				part_idx = 0,
				staff_idx = 0,
				measure_idx = 0,
				pitch = p,
				effective_dur = {1, 4},
			},
			.Quarter,
			false,
			false,
			.None,
		)
	}

	// Slur beats 1-2 (C5 -> D5) and Portamento beats 3-4 (E5 -> G5)
	sel_slur := score.Selection {
		active        = true,
		start_staff   = 0,
		end_staff     = 0,
		start_measure = 0,
		end_measure   = 0,
		start_beat    = {0, 1},
		end_beat      = {1, 2},
	}
	sel_port := score.Selection {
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
		score.apply_selection_phrase(&s, sel_slur, .Slur),
		"Applying slur should succeed",
	)
	testing.expect(
		t,
		score.apply_selection_phrase(&s, sel_port, .Portamento),
		"Applying portamento should succeed",
	)
	s.parts[0].staves[0].phrases[0].dy = -0.35

	// Round-trip via TOML
	tmp_path := "/tmp/prelude_test_slurs.toml"
	defer os.remove(tmp_path)
	testing.expect(t, score.save(&s, tmp_path), "Saving score with slurs should succeed")
	loaded, l_ok := score.load(tmp_path)
	testing.expect(t, l_ok, "Loading score with slurs should succeed")
	defer score.destroy(&loaded)

	testing.expect(
		t,
		len(loaded.parts[0].staves[0].phrases) == 2,
		"Expected 2 phrase marks after reload",
	)
	testing.expect(
		t,
		loaded.parts[0].staves[0].phrases[0].kind == .Slur,
		"First mark should be Slur",
	)
	testing.expect(
		t,
		abs(loaded.parts[0].staves[0].phrases[0].dy - (-0.35)) < 0.001,
		"Custom slur dy offset should round-trip",
	)
	testing.expect(
		t,
		loaded.parts[0].staves[0].phrases[1].kind == .Portamento,
		"Second mark should be Portamento",
	)

	// Verify playback baking emits overlapping outgoing note + .Legato and .Portamento flags
	evs, exs := bake_score_playback(&loaded, 0, audio.SAMPLE_RATE)
	defer delete(evs)
	defer delete(exs)
	testing.expect(t, len(evs) == 4, "Expected 4 note events")
	if len(evs) == 4 {
		testing.expect(
			t,
			evs[0].start_frame + evs[0].dur_frames > evs[1].start_frame,
			"Slurred note 0 must overlap note 1 onset",
		)
		testing.expect(t, .Legato in evs[1].articulation, "Note 1 must carry .Legato")
		testing.expect(
			t,
			!(.Legato in evs[2].articulation),
			"Note 2 starts new phrase without .Legato",
		)
		testing.expect(
			t,
			evs[2].start_frame + evs[2].dur_frames > evs[3].start_frame,
			"Portamento note 2 must overlap note 3 onset",
		)
		testing.expect(t, .Portamento in evs[3].articulation, "Note 3 must carry .Portamento")

		// Headless DSP Mixer verification: ensure legato retargets the single active voice rather than spawning a 2nd voice
		m := new(audio.Mixer)
		defer free(m)
		m.sample_rate = f32(audio.SAMPLE_RATE)
		m.rng_state = dsp.RNG_SEED_DEFAULT
		dsp.reverb_init(&m.reverb, m.sample_rate)
		m.events = evs[:]
		m.expr_events = exs[:]
		m.playing = true

		target_check_frame := evs[1].start_frame + 16
		non_silent := false
		all_finite := true
		for m.frame_cursor <= target_check_frame {
			l, r := audio.mixer_step_frame(m)
			if math.is_nan(l) || math.is_inf(l, 0) || math.is_nan(r) || math.is_inf(r, 0) {
				all_finite = false
			}
			if abs(l) > 1e-5 || abs(r) > 1e-5 {
				non_silent = true
			}
		}
		active_cnt := 0
		gliding_cnt := 0
		for &v in m.voices {
			if v.stage != .Idle {
				active_cnt += 1
				if v.glide_mul > 0.0 {
					gliding_cnt += 1
				}
			}
		}
		testing.expect(t, all_finite && non_silent, "Mixer output must be finite and non-silent")
		testing.expect(
			t,
			active_cnt == 1 && gliding_cnt == 1,
			"Legato transition must retarget the existing single voice with pitch glide",
		)
	}
}

@(test)
test_tempo_and_repeat_unrolling_timeline :: proc(t: ^testing.T) {
	s := score.make_demo()
	defer score.destroy(&s)

	// Set initial tempo = 150 BPM on bars 0..3, then override bars 2..3 to 100 BPM
	testing.expect(t, score.apply_score_tempo(&s, {}, 150.0), "Setting score tempo should succeed")
	sel_tail := score.Selection {
		active        = true,
		start_staff   = 0,
		end_staff     = 0,
		start_measure = 2,
		end_measure   = 3,
	}
	testing.expect(
		t,
		score.apply_score_tempo(&s, sel_tail, 100.0),
		"Setting mid-score tempo should succeed",
	)

	// Forward repeat at bar 1 (right barline of bar 0 = Repeat_Start), end repeat at bar 2 (right barline of bar 2 = Repeat_End)
	score.set_measure_barline(&s, 0, .Repeat_Start)
	score.set_measure_barline(&s, 2, .Repeat_End)

	// Round-trip via TOML
	tmp_path := "/tmp/prelude_test_tempo_rep.toml"
	defer os.remove(tmp_path)
	testing.expect(t, score.save(&s, tmp_path), "Saving tempo/repeat score should succeed")
	loaded, ok := score.load(tmp_path)
	testing.expect(t, ok, "Reloading tempo/repeat score should succeed")
	defer score.destroy(&loaded)

	testing.expect(
		t,
		abs(score.measure_effective_bpm(&loaded, 0) - 150.0) < 0.05,
		"Bar 0 BPM should be 150",
	)
	testing.expect(
		t,
		abs(score.measure_effective_bpm(&loaded, 1) - 150.0) < 0.05,
		"Bar 1 BPM should be 150",
	)
	testing.expect(
		t,
		abs(score.measure_effective_bpm(&loaded, 2) - 100.0) < 0.05,
		"Bar 2 BPM should be 100",
	)
	testing.expect(
		t,
		abs(score.measure_effective_bpm(&loaded, 3) - 100.0) < 0.05,
		"Bar 3 BPM should be 100",
	)

	// Schedule must unroll [0, 1, 2, 1, 2, 3]
	sched := build_playback_schedule(&loaded, 0, 48000)
	defer delete(sched)
	expected_bars := [6]int{0, 1, 2, 1, 2, 3}
	testing.expect(t, len(sched) == len(expected_bars), "Repeat schedule should unroll to 6 bars")
	if len(sched) == len(expected_bars) {
		for exp_m, idx in expected_bars {
			testing.expectf(
				t,
				sched[idx].measure_idx == exp_m,
				"Sched[%d] expected bar %d, got %d",
				idx,
				exp_m,
				sched[idx].measure_idx,
			)
		}
		// At 48 kHz in 4/4: 150 BPM -> 4 * (60/150) * 48000 = 76800 frames; 100 BPM -> 4 * (60/100) * 48000 = 115200 frames
		testing.expect(t, sched[0].dur_frames == 76800, "150 BPM 4/4 bar should be 76800 frames")
		testing.expect(t, sched[2].dur_frames == 115200, "100 BPM 4/4 bar should be 115200 frames")
	}
}

@(test)
test_measure_limit_256_and_history_phrases :: proc(t: ^testing.T) {
	s := score.make_demo()
	defer score.destroy(&s)

	hist: score.History
	defer score.history_destroy(&hist)

	pre := score.history_capture(&s, {}, .Select, {})
	sel := score.select_all_measures(&s)
	score.apply_selection_phrase(&s, sel, .Slur_Above)
	score.apply_score_tempo(&s, {}, 136.0)
	score.history_record_pre(&hist, pre)

	testing.expect(t, len(s.parts[0].staves[0].phrases) == 1, "Phrase should exist before undo")
	tool := score.Editor_Tool {
		mode = .Select,
	}
	testing.expect(t, score.history_undo(&hist, &s, &sel, &tool), "Undo should succeed")
	testing.expect(
		t,
		len(s.parts[0].staves[0].phrases) == 0,
		"Phrase should be removed after undo",
	)
	testing.expect(
		t,
		abs(score.measure_effective_bpm(&s, 0) - 120.0) < 0.05,
		"Tempo should revert to 120 after undo",
	)
	testing.expect(t, score.history_redo(&hist, &s, &sel, &tool), "Redo should succeed")
	testing.expect(
		t,
		len(s.parts[0].staves[0].phrases) == 1,
		"Phrase should be restored after redo",
	)
	testing.expect(
		t,
		abs(score.measure_effective_bpm(&s, 0) - 136.0) < 0.05,
		"Tempo should restore to 136 after redo",
	)

	// Verify insert_measure scales beyond the old 64-bar ceiling
	for score.measure_count(&s) < 80 {
		ok := score.insert_measure(&s, score.measure_count(&s))
		testing.expect(t, ok, "insert_measure should succeed past 64 measures up to MAX_MEASURES")
		if !ok {
			break
		}
	}
	testing.expect(t, score.measure_count(&s) == 80, "Score should reach 80 measures")
}

@(test)
test_note_duration_update_and_selection :: proc(t: ^testing.T) {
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

	c4 := theory.Pitch {
		step   = .C,
		octave = 4,
		alter  = 0,
	}
	d4 := theory.Pitch {
		step   = .D,
		octave = 4,
		alter  = 0,
	}
	fs4 := theory.Pitch {
		step   = .F,
		octave = 4,
		alter  = 1,
	}

	// 1. Place a single quarter note C4 in an empty 4/4 measure (implicit trailing capacity = 3/4)
	mut0, sel0 := score.apply_note_target(
		&s,
		score.Note_Target {
			kind = .Append_Entry,
			part_idx = 0,
			staff_idx = 0,
			measure_idx = 0,
			pitch = c4,
			written_pitch = c4,
			effective_dur = {1, 4},
		},
		.Quarter,
		false,
		false,
		.None,
	)
	testing.expect(t, mut0 && !sel0.active, "Appending C4 quarter should mutate without selecting")

	existing_c4 := score.Note_Target {
		kind          = .Existing_Entry,
		part_idx      = 0,
		staff_idx     = 0,
		measure_idx   = 0,
		entry_idx     = 0,
		pitch         = c4,
		written_pitch = c4,
	}

	// 2. Clicking C4 with matching duration (Quarter, not dotted) selects it without mutating
	mut_same, sel_same := score.apply_note_target(&s, existing_c4, .Quarter, false, false, .None)
	testing.expect(
		t,
		!mut_same && sel_same.active && sel_same.entry_idx == 0 && sel_same.note_idx == 0,
		"Matching duration click must select note",
	)

	// 3. Adding a dot (Quarter + dotted -> 3/8) updates C4 into implicit trailing measure capacity without selecting
	mut_dot, sel_dot := score.apply_note_target(&s, existing_c4, .Quarter, true, false, .None)
	v0 := &s.parts[0].staves[0].measures[0].voices[0]
	testing.expect(t, mut_dot && !sel_dot.active, "Adding dot should mutate without selecting")
	testing.expect(
		t,
		len(v0.entries) == 1 && len(v0.entries[0].notes) == 1,
		"C4 must remain a single note entry",
	)
	testing.expect(
		t,
		theory.rational_cmp(v0.entries[0].duration, {3, 8}) == 0,
		"C4 duration should become 3/8",
	)

	// Clicking again with Dotted Quarter (now matching 3/8) selects it
	mut_dot_sel, sel_dot_sel := score.apply_note_target(
		&s,
		existing_c4,
		.Quarter,
		true,
		false,
		.None,
	)
	testing.expect(
		t,
		!mut_dot_sel && sel_dot_sel.active,
		"Matching dotted duration click must select note",
	)

	// 4. Removing the dot (Quarter, not dotted -> 1/4) shortens C4 and injects 1/8 remainder rest
	mut_undot, sel_undot := score.apply_note_target(&s, existing_c4, .Quarter, false, false, .None)
	testing.expect(
		t,
		mut_undot && !sel_undot.active,
		"Removing dot should mutate without selecting",
	)
	testing.expect(t, len(v0.entries) == 2, "Expected C4 (1/4) followed by 1/8 rest")
	testing.expect(
		t,
		theory.rational_cmp(v0.entries[0].duration, {1, 4}) == 0 &&
		len(v0.entries[1].notes) == 0 &&
		theory.rational_cmp(v0.entries[1].duration, {1, 8}) == 0,
		"Shortening 3/8 -> 1/4 should inject 1/8 rest",
	)

	// 5. Lengthening C4 to Half (1/2) consumes the 1/8 rest plus 1/8 implicit capacity
	mut_half, sel_half := score.apply_note_target(&s, existing_c4, .Half, false, false, .None)
	testing.expect(t, mut_half && !sel_half.active, "Lengthening to 1/2 should succeed")
	testing.expect(
		t,
		len(v0.entries) == 1 && theory.rational_cmp(v0.entries[0].duration, {1, 2}) == 0,
		"C4 should now be 1/2 with rest consumed",
	)

	// 6. Test explicit rest consumption, rest coalescing, and blocking by a subsequent note in measure 1
	// Populate measure 1 with: F#4 (1/4), r (1/4), D4 (1/2)
	score.apply_note_target(
		&s,
		score.Note_Target {
			kind = .Append_Entry,
			part_idx = 0,
			staff_idx = 0,
			measure_idx = 1,
			pitch = fs4,
			written_pitch = fs4,
			effective_dur = {1, 4},
		},
		.Quarter,
		false,
		false,
		.Sharp,
	)
	score.apply_note_target(
		&s,
		score.Note_Target {
			kind = .Append_Entry,
			part_idx = 0,
			staff_idx = 0,
			measure_idx = 1,
			effective_dur = {1, 4},
		},
		.Quarter,
		false,
		true,
		.None,
	)
	score.apply_note_target(
		&s,
		score.Note_Target {
			kind = .Append_Entry,
			part_idx = 0,
			staff_idx = 0,
			measure_idx = 1,
			pitch = d4,
			written_pitch = d4,
			effective_dur = {1, 2},
		},
		.Half,
		false,
		false,
		.None,
	)

	v1 := &s.parts[0].staves[0].measures[1].voices[0]
	existing_fs4 := score.Note_Target {
		kind = .Existing_Entry,
		part_idx = 0,
		staff_idx = 0,
		measure_idx = 1,
		entry_idx = 0,
		pitch = theory.Pitch{step = .F, octave = 4, alter = 0},
		written_pitch = theory.Pitch{step = .F, octave = 4, alter = 0},
	}

	// Dotted Half (3/4) on F#4 is blocked by D4 at beat 3 (only 1/2 available before D4)
	mut_blk, sel_blk := score.apply_note_target(&s, existing_fs4, .Half, true, false, .None)
	testing.expect(t, !mut_blk && !sel_blk.active, "Blocked duration update must be a no-op")
	testing.expect(
		t,
		len(v1.entries[0].notes) == 1 && theory.rational_cmp(v1.entries[0].duration, {1, 4}) == 0,
		"Blocked click must not duplicate note or alter duration",
	)

	// Dotted Quarter (3/8) on F#4 consumes 1/8 of the 1/4 rest, leaving 1/8 rest before D4 (1/2)
	mut_dq, _ := score.apply_note_target(&s, existing_fs4, .Quarter, true, false, .None)
	testing.expect(t, mut_dq, "Lengthening F#4 to 3/8 into 1/4 rest should succeed")
	testing.expect(
		t,
		len(v1.entries) == 3 &&
		theory.rational_cmp(v1.entries[0].duration, {3, 8}) == 0 &&
		v1.entries[0].notes[0].pitch == fs4 &&
		len(v1.entries[1].notes) == 0 &&
		theory.rational_cmp(v1.entries[1].duration, {1, 8}) == 0 &&
		theory.rational_cmp(v1.entries[2].duration, {1, 2}) == 0,
		"Measure 1 should be [F#4:3/8, r:1/8, D4:1/2]",
	)

	// Removing dot back to Quarter (1/4) coalesces freed 1/8 with following 1/8 rest into a single 1/4 rest
	mut_q, _ := score.apply_note_target(&s, existing_fs4, .Quarter, false, false, .None)
	testing.expect(t, mut_q, "Shortening F#4 back to 1/4 should succeed")
	testing.expect(
		t,
		len(v1.entries) == 3 &&
		theory.rational_cmp(v1.entries[0].duration, {1, 4}) == 0 &&
		len(v1.entries[1].notes) == 0 &&
		theory.rational_cmp(v1.entries[1].duration, {1, 4}) == 0 &&
		theory.rational_cmp(v1.entries[2].duration, {1, 2}) == 0,
		"Coalesced remainder rest should be a single 1/4 rest before D4:1/2",
	)

	// Verify resolve_note_target hover behavior on F#4:
	// - Quarter (matching): will_select = true, preserves F#4 pitch
	// - Half (fits into 1/4 rest): will_select = false, effective_dur = 1/2, preserves F#4 pitch
	// - Whole (blocked by D4): target.kind == .None
	layout := score.compute_score_layout(&s, &fonts.music)
	mf := score.compute_staff_measure_frame(&s, &layout, &fonts.music, 0, 0, 0, 1)
	spans: [score.MAX_VOICE_ENTRIES]score.Entry_Span
	score.compute_voice_entry_spans(
		v1.entries[:],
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
	fs4_step := theory.pitch_to_staff_step(fs4, .Treble)
	top_cy := layout.systems[0].y + layout.line_thick * 0.5
	fs4_world := [2]f32{spans[0].cx, top_cy + f32(fs4_step) * (layout.space * 0.5)}

	t_match := score.resolve_note_target(
		&s,
		&layout,
		&fonts.music,
		.Quarter,
		false,
		false,
		.None,
		fs4_world,
	)
	testing.expect(
		t,
		t_match.kind == .Existing_Entry && t_match.will_select && t_match.pitch == fs4,
		"Hover with matching duration must set will_select and preserve F#4",
	)

	t_grow := score.resolve_note_target(
		&s,
		&layout,
		&fonts.music,
		.Half,
		false,
		false,
		.None,
		fs4_world,
	)
	testing.expect(
		t,
		t_grow.kind == .Existing_Entry &&
		!t_grow.will_select &&
		theory.rational_cmp(t_grow.effective_dur, {1, 2}) == 0 &&
		t_grow.pitch == fs4,
		"Hover with valid new duration must preview new duration and preserve F#4",
	)

	t_blocked := score.resolve_note_target(
		&s,
		&layout,
		&fonts.music,
		.Whole,
		false,
		false,
		.None,
		fs4_world,
	)
	testing.expect(
		t,
		t_blocked.kind == .None,
		"Hover with blocked duration must return .None target",
	)

	// Hovering near the upper/lower edge of the F#4 notehead (+/-0.45 * space, outside raw +/-0.25 step rounding)
	// must decisively lock onto F#4 rather than jumping to the adjacent pitch step.
	fs4_upper_rim := [2]f32{spans[0].cx + layout.space * 0.35, fs4_world.y - layout.space * 0.45}
	t_rim := score.resolve_note_target(
		&s,
		&layout,
		&fonts.music,
		.Quarter,
		false,
		false,
		.None,
		fs4_upper_rim,
	)
	testing.expect(
		t,
		t_rim.kind == .Existing_Entry &&
		t_rim.will_select &&
		t_rim.staff_step == fs4_step &&
		t_rim.pitch == fs4,
		"Off-center hover inside notehead hitbox must decisively lock onto F#4",
	)

	// Hovering outside the shrunk horizontal hitbox in a full measure or left of C4 in measure 0
	// must float smoothly (.None) rather than yanking onto the note or jumping ahead to append_cx.
	fs4_outside_x := [2]f32{spans[0].cx + layout.space * 0.95, fs4_world.y}
	if abs(fs4_outside_x.x - spans[1].cx) > layout.space * 0.85 {
		t_gap := score.resolve_note_target(
			&s,
			&layout,
			&fonts.music,
			.Quarter,
			false,
			false,
			.None,
			fs4_outside_x,
		)
		testing.expect(
			t,
			t_gap.kind == .None,
			"Hover in inter-entry gap of full measure should float smoothly (.None)",
		)
	}

	mf0 := score.compute_staff_measure_frame(&s, &layout, &fonts.music, 0, 0, 0, 0)
	spans0: [score.MAX_VOICE_ENTRIES]score.Entry_Span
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
		spans0[:],
	)
	c4_step := theory.pitch_to_staff_step(c4, .Treble)
	c4_y := top_cy + f32(c4_step) * (layout.space * 0.5)
	t_left_of_c4 := score.resolve_note_target(
		&s,
		&layout,
		&fonts.music,
		.Quarter,
		false,
		false,
		.None,
		{spans0[0].cx - layout.space * 0.85, c4_y},
	)
	testing.expect(
		t,
		t_left_of_c4.kind == .None,
		"Approaching C4 from the left outside hitbox must not jump ahead to append_cx",
	)

	append0_x := score.beat_to_x(mf0.notes_x0, mf0.usable_w, layout.space, {1, 2}, mf0.cap)
	t_append := score.resolve_note_target(
		&s,
		&layout,
		&fonts.music,
		.Quarter,
		false,
		false,
		.None,
		{append0_x, c4_y},
	)
	testing.expect(
		t,
		t_append.kind == .Append_Entry,
		"Hovering at usable append slot should resolve .Append_Entry",
	)

	// Also verify toggle_dot from .Note_Select toggles off when tool.is_dotted was already true
	tool := score.Editor_Tool {
		mode      = .Note_Select,
		duration  = .Quarter,
		is_dotted = true,
	}
	score.toggle_dot(&tool)
	testing.expect(
		t,
		tool.mode == .Note_Entry && !tool.is_dotted,
		"toggle_dot from .Note_Select should toggle is_dotted off",
	)
}

@(test)
test_text_and_tempo_layout_repositioning :: proc(t: ^testing.T) {
	s := score.make_demo()
	defer score.destroy(&s)

	delete(s.subtitle)
	s.subtitle = strings.clone("Op. 1")
	score.add_part_from_preset(&s, .Violin)
	score.apply_score_tempo(&s, {}, 120.0)
	sel_bar2 := score.Selection {
		active        = true,
		start_staff   = 0,
		end_staff     = 1,
		start_measure = 2,
		end_measure   = 3,
	}
	score.apply_score_tempo(&s, sel_bar2, 92.0)

	font_bytes, font_err := os.read_entire_file("Bravura.otf", context.allocator)
	testing.expect(t, font_err == nil, "Bravura.otf should be readable")
	defer delete(font_bytes)
	fonts := layer.Fonts{}
	fonts.music.font_bytes = font_bytes
	defer {
		fonts.music.font_bytes = nil
	}

	layout := score.compute_score_layout(&s, &fonts.music)

	hist: score.History
	defer score.history_destroy(&hist)
	pre := score.history_capture(&s, {}, .Layout, {})

	// 1. Hit-test and drag Title, Subtitle, Composer, System Part Label, and Tempo Mark
	title_g := score.compute_title_geometry(&s, &layout, nil)
	testing.expect(t, title_g.visible, "Title geometry should be visible")
	title_hit := score.resolve_layout_target(
		&s,
		&layout,
		&fonts.music,
		{title_g.handle_x, title_g.handle_y},
	)
	testing.expect(t, title_hit.kind == .Title_Text, "Handle hit should resolve .Title_Text")
	ld := score.begin_layout_drag(&s, title_hit)
	score.update_layout_drag(
		&s,
		&layout,
		&fonts.music,
		&ld,
		{title_hit.x + 12.0, title_hit.y + 6.0},
	)
	testing.expect(t, score.finish_layout_drag(&s, &layout, &ld), "Dragging Title should succeed")
	testing.expect(
		t,
		abs(s.title_offset.x - 2.0) < 0.01 && abs(s.title_offset.y - 1.0) < 0.01,
		"Title offset should be (2.0, 1.0) staff spaces",
	)

	// Body drag on Composer
	comp_g := score.compute_composer_geometry(&s, &layout, nil)
	comp_center := [2]f32{comp_g.box.x + comp_g.box.w * 0.5, comp_g.box.y + comp_g.box.h * 0.5}
	comp_hit := score.resolve_layout_target(&s, &layout, &fonts.music, comp_center)
	testing.expect(t, comp_hit.kind == .Composer_Text, "Body hit should resolve .Composer_Text")
	ld = score.begin_layout_drag(&s, comp_hit)
	score.update_layout_drag(
		&s,
		&layout,
		&fonts.music,
		&ld,
		{comp_center.x - 18.0, comp_center.y - 6.0},
	)
	testing.expect(t, score.finish_layout_drag(&s, &layout, &ld), "Dragging Composer should succeed")
	testing.expect(
		t,
		abs(s.composer_offset.x - (-3.0)) < 0.01 && abs(s.composer_offset.y - (-1.0)) < 0.01,
		"Composer offset should be (-3.0, -1.0) staff spaces",
	)

	// Numeric popup apply on Subtitle, Part Label (sys 0, part 1), and Tempo Mark (bar 2)
	sub_target := score.Layout_Target{kind = .Subtitle_Text}
	testing.expect(
		t,
		score.apply_layout_target_value(&s, &layout, &fonts.music, sub_target, -9.0, 3.0),
		"Applying subtitle offset via popup metrics should succeed",
	)
	lbl_target := score.Layout_Target{kind = .Part_Label_Text, sys_idx = 0, part_idx = 1}
	lbl_g := score.compute_part_label_geometry(&s, &layout, nil, 0, 1)
	lbl_hit := score.resolve_layout_target(&s, &layout, &fonts.music, {lbl_g.handle_x, lbl_g.handle_y})
	testing.expect(
		t,
		lbl_hit.kind == .Part_Label_Text && lbl_hit.part_idx == 1,
		"Part label handle should resolve .Part_Label_Text",
	)
	testing.expect(
		t,
		score.apply_layout_target_value(&s, &layout, &fonts.music, lbl_target, -3.0, 6.0),
		"Applying part label offset should succeed",
	)

	tempo_g := score.compute_tempo_mark_geometry(&s, &layout, &fonts.music, nil, 0, 2)
	testing.expect(t, tempo_g.visible, "Tempo mark at bar 2 should be visible")
	tempo_hit := score.resolve_layout_target(
		&s,
		&layout,
		&fonts.music,
		{tempo_g.handle_x, tempo_g.handle_y},
	)
	testing.expect(
		t,
		tempo_hit.kind == .Tempo_Mark && tempo_hit.measure_idx == 2,
		"Tempo mark handle should resolve .Tempo_Mark for bar 2",
	)
	testing.expect(
		t,
		score.apply_layout_target_value(&s, &layout, &fonts.music, tempo_hit, 15.0, -6.0),
		"Applying tempo mark offset should succeed",
	)

	// Isolated part header positioning
	score.set_active_part_view(&s, 1)
	iso_layout := score.compute_score_layout(&s, &fonts.music)
	hdr_g := score.compute_part_header_geometry(&s, &iso_layout, nil)
	testing.expect(t, hdr_g.visible, "Isolated part header should be visible")
	hdr_hit := score.resolve_layout_target(
		&s,
		&iso_layout,
		&fonts.music,
		{hdr_g.handle_x, hdr_g.handle_y},
	)
	testing.expect(
		t,
		hdr_hit.kind == .Part_Header_Text && hdr_hit.part_idx == 1,
		"Isolated part header handle should resolve .Part_Header_Text",
	)
	testing.expect(
		t,
		score.apply_layout_target_value(&s, &iso_layout, &fonts.music, hdr_hit, 12.0, -3.0),
		"Applying isolated part header offset should succeed",
	)
	score.set_active_part_view(&s, -1)

	score.history_record_pre(&hist, pre)

	// 2. Round-trip TOML serialization of all new offsets
	tmp_path := "/tmp/prelude_test_text_offsets.toml"
	defer os.remove(tmp_path)
	testing.expect(t, score.save(&s, tmp_path), "Saving score with text/tempo offsets should succeed")
	loaded, l_ok := score.load(tmp_path)
	testing.expect(t, l_ok, "Loading score with text/tempo offsets should succeed")
	defer score.destroy(&loaded)

	testing.expect(
		t,
		abs(loaded.title_offset.x - 2.0) < 0.01 && abs(loaded.title_offset.y - 1.0) < 0.01,
		"title_offset should round-trip",
	)
	testing.expect(
		t,
		abs(loaded.subtitle_offset.x - (-1.5)) < 0.01 && abs(loaded.subtitle_offset.y - 0.5) < 0.01,
		"subtitle_offset should round-trip",
	)
	testing.expect(
		t,
		abs(loaded.composer_offset.x - (-3.0)) < 0.01 && abs(loaded.composer_offset.y - (-1.0)) < 0.01,
		"composer_offset should round-trip",
	)
	testing.expect(
		t,
		len(loaded.tempo_offsets) > 2 &&
		abs(loaded.tempo_offsets[2].x - 2.5) < 0.01 &&
		abs(loaded.tempo_offsets[2].y - (-1.0)) < 0.01,
		"tempo_offsets[2] should round-trip",
	)
	testing.expect(
		t,
		abs(loaded.parts[1].header_offset.x - 2.0) < 0.01 &&
		abs(loaded.parts[1].header_offset.y - (-0.5)) < 0.01,
		"part header_offset should round-trip",
	)
	testing.expect(
		t,
		len(loaded.parts[1].label_offsets) > 0 &&
		abs(loaded.parts[1].label_offsets[0].x - (-0.5)) < 0.01 &&
		abs(loaded.parts[1].label_offsets[0].y - 1.0) < 0.01,
		"part label_offsets[0] should round-trip",
	)

	// 3. Resetting targets clears offsets, and undo/redo restores cleanly
	testing.expect(
		t,
		score.reset_layout_target(&loaded, &layout, title_hit),
		"Resetting Title offset should succeed",
	)
	testing.expect(
		t,
		!score.has_vec2_offset(loaded.title_offset),
		"Title offset should return to zero after reset",
	)

	sel_dummy := score.Selection{}
	tool_dummy := score.Editor_Tool{mode = .Layout}
	testing.expect(t, score.history_undo(&hist, &s, &sel_dummy, &tool_dummy), "Undo should succeed")
	testing.expect(
		t,
		!score.has_vec2_offset(s.title_offset) && !score.has_vec2_offset(s.composer_offset),
		"Undo should revert text offsets to zero",
	)
	testing.expect(t, score.history_redo(&hist, &s, &sel_dummy, &tool_dummy), "Redo should succeed")
	testing.expect(
		t,
		abs(s.title_offset.x - 2.0) < 0.01 && abs(s.composer_offset.x - (-3.0)) < 0.01,
		"Redo should restore text offsets",
	)
}

@(test)
test_slur_and_tie_peak_arch_handles :: proc(t: ^testing.T) {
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

	c4 := theory.Pitch{step = .C, octave = 4, alter = 0}
	g4 := theory.Pitch{step = .G, octave = 4, alter = 0}

	// Bar 0: C4~ (1/4), ~C4 (1/4), C4 (1/4), G4 (1/4) with a slur across beats 3-4
	score.apply_note_target(
		&s,
		score.Note_Target{
			kind          = .Append_Entry,
			part_idx      = 0,
			staff_idx     = 0,
			measure_idx   = 0,
			pitch         = c4,
			written_pitch = c4,
			effective_dur = {1, 4},
		},
		.Quarter,
		false,
		false,
		.None,
	)
	score.apply_note_target(
		&s,
		score.Note_Target{
			kind          = .Append_Entry,
			part_idx      = 0,
			staff_idx     = 0,
			measure_idx   = 0,
			pitch         = c4,
			written_pitch = c4,
			effective_dur = {1, 4},
		},
		.Quarter,
		false,
		false,
		.None,
		.None,
		true,
	)
	score.apply_note_target(
		&s,
		score.Note_Target{
			kind          = .Append_Entry,
			part_idx      = 0,
			staff_idx     = 0,
			measure_idx   = 0,
			pitch         = c4,
			written_pitch = c4,
			effective_dur = {1, 4},
		},
		.Quarter,
		false,
		false,
		.None,
	)
	score.apply_note_target(
		&s,
		score.Note_Target{
			kind          = .Append_Entry,
			part_idx      = 0,
			staff_idx     = 0,
			measure_idx   = 0,
			pitch         = g4,
			written_pitch = g4,
			effective_dur = {1, 4},
		},
		.Quarter,
		false,
		false,
		.None,
	)
	sel_slur := score.Selection {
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
		score.apply_selection_phrase(&s, sel_slur, .Slur_Above),
		"Applying Slur_Above should succeed",
	)

	layout := score.compute_score_layout(&s, &fonts.music)
	sys := layout.systems[0]
	staff := &s.parts[0].staves[0]

	// 1. Hit-test Slur Peak handle (.Phrase_Peak) and drag its arch steeper upward (-Y)
	pg0 := score.compute_phrase_system_geometry(
		&s,
		&layout,
		&fonts.music,
		0,
		0,
		0,
		sys.y,
		staff.phrases[0],
	)
	testing.expect(t, pg0.visible && pg0.above, "Slur_Above should initially arch above")
	phr_peak_hit := score.resolve_layout_target(
		&s,
		&layout,
		&fonts.music,
		{pg0.peak_x, pg0.peak_y},
	)
	testing.expect(
		t,
		phr_peak_hit.kind == .Phrase_Peak && phr_peak_hit.phrase_idx == 0,
		"Hovering slur apex must resolve .Phrase_Peak",
	)

	ld := score.begin_layout_drag(&s, phr_peak_hit)
	score.update_layout_drag(
		&s,
		&layout,
		&fonts.music,
		&ld,
		{pg0.peak_x - pg0.down_nx * 9.0, pg0.peak_y - pg0.down_ny * 9.0},
	)
	testing.expect(
		t,
		score.finish_layout_drag(&s, &layout, &ld),
		"Dragging slur peak should succeed",
	)
	pg1 := score.compute_phrase_system_geometry(
		&s,
		&layout,
		&fonts.music,
		0,
		0,
		0,
		sys.y,
		staff.phrases[0],
	)
	testing.expect(
		t,
		pg1.arch_h > pg0.arch_h + 8.0,
		"Pulling slur peak outward must increase arch height",
	)

	// 2. Hit-test Tie Peak handle (.Tie_Peak), drag across notehead to invert tie from below to above
	mf := score.compute_staff_measure_frame(&s, &layout, &fonts.music, 0, 0, 0, 0)
	v0 := &staff.measures[0].voices[0]
	spans: [score.MAX_VOICE_ENTRIES]score.Entry_Span
	beam_stems: [score.MAX_VOICE_ENTRIES]score.Entry_Beam_Stem
	beam_segs: [score.MAX_BEAM_SEGMENTS]score.Beam_Segment
	top_cy := sys.y + layout.line_thick * 0.5
	span_n := score.compute_voice_entry_spans(
		v0.entries[:],
		mf.notes_x0,
		mf.usable_w,
		layout.space,
		mf.cap,
		staff.clef,
		mf.written_key,
		mf.d_to_written,
		mf.c_to_written,
		&fonts.music,
		spans[:],
	)
	score.compute_voice_beams(
		v0.entries[:span_n],
		spans[:span_n],
		staff.measures[0].meta.time_sig,
		staff.clef,
		top_cy,
		layout.space,
		mf.d_to_written,
		mf.c_to_written,
		&fonts.music,
		beam_stems[:span_n],
		beam_segs[:],
	)
	tie_arcs: [score.MAX_MEASURE_TIE_ARCS]score.Tie_Arc_Geometry
	tie_cnt := score.collect_voice_measure_tie_arcs(
		&s,
		&layout,
		&fonts.music,
		0,
		0,
		0,
		0,
		0,
		mf,
		spans[:span_n],
		beam_stems[:span_n],
		top_cy,
		tie_arcs[:],
	)
	testing.expect(t, tie_cnt == 1 && !tie_arcs[0].above, "C4 stem-up tie should initially curve below")

	tie_hit := score.resolve_layout_target(
		&s,
		&layout,
		&fonts.music,
		{tie_arcs[0].peak_x, tie_arcs[0].peak_y},
	)
	testing.expect(
		t,
		tie_hit.kind == .Tie_Peak && tie_hit.entry_idx == 0 && tie_hit.note_idx == 0,
		"Hovering tie apex must resolve .Tie_Peak",
	)
	ld = score.begin_layout_drag(&s, tie_hit)
	score.update_layout_drag(
		&s,
		&layout,
		&fonts.music,
		&ld,
		{tie_arcs[0].peak_x, tie_arcs[0].peak_y - 18.0},
	)
	testing.expect(t, score.finish_layout_drag(&s, &layout, &ld), "Dragging tie peak should succeed")

	tie_cnt2 := score.collect_voice_measure_tie_arcs(
		&s,
		&layout,
		&fonts.music,
		0,
		0,
		0,
		0,
		0,
		mf,
		spans[:span_n],
		beam_stems[:span_n],
		top_cy,
		tie_arcs[:],
	)
	testing.expect(
		t,
		tie_cnt2 == 1 && tie_arcs[0].above && tie_arcs[0].is_custom,
		"Dragging tie peak upward across notehead should flip tie above",
	)

	// 3. Round-trip save & load preserves both slur arch and tie arch
	tmp_path := "/tmp/prelude_test_curve_peaks.toml"
	defer os.remove(tmp_path)
	testing.expect(t, score.save(&s, tmp_path), "Saving score with custom curve arches should succeed")
	loaded, l_ok := score.load(tmp_path)
	testing.expect(t, l_ok, "Reloading score with custom curve arches should succeed")
	defer score.destroy(&loaded)

	testing.expect(
		t,
		abs(loaded.parts[0].staves[0].phrases[0].arch - staff.phrases[0].arch) < 0.01,
		"Slur arch should round-trip via TOML",
	)
	testing.expect(
		t,
		abs(
			loaded.parts[0].staves[0].measures[0].voices[0].entries[0].notes[0].tie_arch -
			v0.entries[0].notes[0].tie_arch,
		) <
			0.01,
		"Tie arch should round-trip via TOML",
	)

	// 4. Resetting both peak targets restores default arches
	testing.expect(
		t,
		score.reset_layout_target(&loaded, &layout, phr_peak_hit) &&
		score.reset_layout_target(&loaded, &layout, tie_hit),
		"Resetting slur and tie peak targets should succeed",
	)
	testing.expect(
		t,
		abs(loaded.parts[0].staves[0].phrases[0].arch) < 0.0005 &&
		abs(loaded.parts[0].staves[0].measures[0].voices[0].entries[0].notes[0].tie_arch) < 0.0005,
		"Reset should restore default 0.0 arch offsets",
	)
}

@(test)
test_staff_spacing_and_page_margins_layout :: proc(t: ^testing.T) {
	s := score.make_demo()
	defer score.destroy(&s)

	// Expand demo Piano to a grand staff (Treble + Bass) and add a Violin part, across 8 bars (2 systems)
	_, added_vln := score.add_part(&s, "Violin", .Treble, false, {}, .Strings)
	testing.expect(t, added_vln, "Adding Violin part should succeed")
	bass_staff := score.Staff{clef = .Bass}
	for m in 0 ..< score.measure_count(&s) {
		score.ensure_staff_measure(&bass_staff, m, 4, 4, 0)
	}
	append(&s.parts[0].staves, bass_staff)
	sel := score.Selection{}
	for _ in 0 ..< 4 {
		score.add_measure_at_selection(&s, &sel)
	}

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
		layout.system_count == 2 && layout.total_staves == 3,
		"8 bars across Piano grand staff + Violin should produce 2 systems of 3 staves",
	)

	// 1. Page Margins: Left & Right 1:1 dragging, rail fallback hit-test, Escape cancel, Top/Bottom popup value
	ml_target, ml_ok := score.compute_page_margin_target(&s, &layout, .Margin_Left, 0)
	mr_target, mr_ok := score.compute_page_margin_target(&s, &layout, .Margin_Right, 0)
	testing.expect(t, ml_ok && mr_ok, "Left and Right margin targets should resolve on page 0")

	ml_hit := score.hit_test_layout_box(&s, &layout, &fonts.music, {ml_target.x, ml_target.y})
	testing.expect(t, ml_hit.kind == .Margin_Left, "Left margin handle box must hit-test")
	sys_barline_hit := score.resolve_layout_target(
		&s,
		&layout,
		&fonts.music,
		{mr_target.x, layout.systems[1].y + layout.space * 2.0},
	)
	testing.expect(
		t,
		sys_barline_hit.kind == .Barline,
		"Closing barline on a system must keep priority over the right margin rail",
	)
	rail_hit := score.resolve_layout_target(
		&s,
		&layout,
		&fonts.music,
		{mr_target.x, s.page.height_pt - s.page.margin_bottom - 36.0},
	)
	testing.expect(
		t,
		rail_hit.kind == .Margin_Right,
		"Hovering along open right margin guide rail must resolve .Margin_Right",
	)

	ld := score.begin_layout_drag(&s, ml_hit)
	score.update_layout_drag(&s, &layout, &fonts.music, &ld, {ml_hit.x + 18.0, ml_hit.y})
	testing.expect(t, score.finish_layout_drag(&s, &layout, &ld), "Dragging left margin should commit")
	testing.expect(
		t,
		abs(s.page.margin_left - 90.0) < 0.05,
		"Dragging left margin right by +18 pt should increase margin_left from 72 to 90",
	)

	layout = score.compute_score_layout(&s, &fonts.music)
	mr_hit := score.hit_test_layout_box(&s, &layout, &fonts.music, {mr_target.x, mr_target.y})
	ld = score.begin_layout_drag(&s, mr_hit)
	score.update_layout_drag(&s, &layout, &fonts.music, &ld, {mr_hit.x + 12.0, mr_hit.y})
	testing.expect(t, score.finish_layout_drag(&s, &layout, &ld), "Dragging right margin should commit")
	testing.expect(
		t,
		abs(s.page.margin_right - 42.0) < 0.05,
		"Dragging right margin outward (+12 pt right) should narrow margin_right from 54 to 42",
	)

	// Verify Escape cancellation restores margin_top
	layout = score.compute_score_layout(&s, &fonts.music)
	mt_target, mt_ok := score.compute_page_margin_target(&s, &layout, .Margin_Top, 0)
	testing.expect(t, mt_ok, "Top margin target should resolve")
	ld = score.begin_layout_drag(&s, mt_target)
	score.update_layout_drag(&s, &layout, &fonts.music, &ld, {mt_target.x, mt_target.y + 20.0})
	score.cancel_layout_drag(&s, &ld)
	testing.expect(
		t,
		abs(s.page.margin_top - 72.0) < 0.05,
		"Cancelling top margin drag must restore 72 pt",
	)
	testing.expect(
		t,
		score.apply_layout_target_value(&s, &layout, &fonts.music, mt_target, 84.0),
		"Applying numeric value to Top Page Margin should succeed",
	)
	testing.expect(t, abs(s.page.margin_top - 84.0) < 0.05, "margin_top should be 84 pt")

	// 2. System Vertical Position (.System_Pos): 1:1 dragging on System 1
	layout = score.compute_score_layout(&s, &fonts.music)
	testing.expect(
		t,
		abs(layout.systems[0].x - 90.0) < 0.05 && abs(layout.staff_w - (612.0 - 90.0 - 42.0)) < 0.05,
		"System x and staff_w must reflect updated left and right margins",
	)
	orig_sys1_y := layout.systems[1].y
	sys1_pos_target, s1_ok := score.compute_staff_position_target(&s, &layout, 1, 0)
	testing.expect(
		t,
		s1_ok && sys1_pos_target.kind == .System_Pos,
		"Top staff of System 1 must expose .System_Pos",
	)
	sys1_hit := score.hit_test_layout_box(
		&s,
		&layout,
		&fonts.music,
		{sys1_pos_target.x, sys1_pos_target.y},
	)
	testing.expect(
		t,
		sys1_hit.kind == .System_Pos && sys1_hit.sys_idx == 1,
		"System 1 spine handle must hit-test as .System_Pos",
	)
	ld = score.begin_layout_drag(&s, sys1_hit)
	score.update_layout_drag(&s, &layout, &fonts.music, &ld, {sys1_hit.x, sys1_hit.y - 15.0})
	testing.expect(
		t,
		score.finish_layout_drag(&s, &layout, &ld),
		"Dragging System 1 upward should commit",
	)
	layout = score.compute_score_layout(&s, &fonts.music)
	testing.expect(
		t,
		abs(layout.systems[1].y - (orig_sys1_y - 15.0)) < 0.1,
		"Dragging System 1 upward by 15 pt must shift System 1 Y by -15 pt (1:1 tracking)",
	)

	// 3. Inter-Staff Spacing (.Staff_Spacing):
	//    (a) Simple drag (sync_all = false) adjusts ONLY the grabbed system (System 1) 1:1
	//    (b) Shift/Ctrl drag (sync_all = true) updates all systems across all pages to match while tracking cursor 1:1
	orig_sys0_h := score.system_height_at(&layout, 0)
	orig_sys1_h := score.system_height_at(&layout, 1)
	st1_on_sys1, st_ok := score.compute_staff_position_target(&s, &layout, 1, 1)
	testing.expect(
		t,
		st_ok && st1_on_sys1.kind == .Staff_Spacing,
		"Staff 1 on System 1 must expose .Staff_Spacing",
	)
	orig_handle_y := st1_on_sys1.y
	st1_hit := score.hit_test_layout_box(
		&s,
		&layout,
		&fonts.music,
		{st1_on_sys1.x, st1_on_sys1.y},
	)
	testing.expect(
		t,
		st1_hit.kind == .Staff_Spacing && st1_hit.flat_staff == 1 && st1_hit.sys_idx == 1,
		"Staff 1 spine handle must hit-test as .Staff_Spacing on System 1",
	)

	// (a) Simple click-and-drag (no Shift/Ctrl): resizes System 1 only
	ld = score.begin_layout_drag(&s, st1_hit)
	score.update_layout_drag(
		&s,
		&layout,
		&fonts.music,
		&ld,
		{st1_hit.x, orig_handle_y - 16.0},
		false,
	)
	testing.expect(
		t,
		score.finish_layout_drag(&s, &layout, &ld),
		"Single-system Staff 1 spacing drag should commit",
	)
	layout = score.compute_score_layout(&s, &fonts.music)
	after_single_st1, _ := score.compute_staff_position_target(&s, &layout, 1, 1)
	testing.expect(
		t,
		abs(after_single_st1.y - (orig_handle_y - 16.0)) < 0.1,
		"Single-system Staff 1 handle on System 1 must track mouse 1:1 (-16 pt)",
	)
	testing.expect(
		t,
		abs(score.system_height_at(&layout, 0) - orig_sys0_h) < 0.05 &&
		abs(score.system_height_at(&layout, 1) - (orig_sys1_h - 16.0)) < 0.1,
		"Single-system drag on System 1 must leave System 0 unchanged and shrink only System 1 by 16 pt",
	)

	// Reset single-system tweak on System 1, then test (b) Shift/Ctrl synced drag across all systems/pages
	testing.expect(
		t,
		score.reset_layout_target(&s, &layout, after_single_st1, false),
		"Resetting per-system staff spacing on System 1 must succeed",
	)
	layout = score.compute_score_layout(&s, &fonts.music)
	st1_hit_sync, _ := score.compute_staff_position_target(&s, &layout, 1, 1)
	ld = score.begin_layout_drag(&s, st1_hit_sync)
	score.update_layout_drag(
		&s,
		&layout,
		&fonts.music,
		&ld,
		{st1_hit_sync.x, orig_handle_y - 16.0},
		true,
	)
	testing.expect(
		t,
		score.finish_layout_drag(&s, &layout, &ld),
		"Shift/Ctrl synced Staff 1 spacing drag should commit",
	)
	layout = score.compute_score_layout(&s, &fonts.music)
	after_st1, _ := score.compute_staff_position_target(&s, &layout, 1, 1)
	testing.expect(
		t,
		abs(after_st1.y - (orig_handle_y - 16.0)) < 0.1,
		"Synced Staff 1 handle on System 1 must track mouse 1:1 (-16 pt total, -8 pt per system)",
	)
	testing.expect(
		t,
		abs(score.system_height_at(&layout, 0) - (orig_sys0_h - 8.0)) < 0.1 &&
		abs(score.system_height_at(&layout, 1) - (orig_sys1_h - 8.0)) < 0.1 &&
		abs(layout.system_h - (orig_sys0_h - 8.0)) < 0.1,
		"Shift/Ctrl synced staff spacing drag of -16 pt at System 1 must shrink every system by 8 pt",
	)

	// Add a per-system tweak on System 0 Staff 2 (Violin staff) to test combined staff_gaps + sys_staff_gaps TOML round-trip
	st2_sys0, st2_ok := score.compute_staff_position_target(&s, &layout, 0, 2)
	testing.expect(t, st2_ok, "Staff 2 on System 0 should expose .Staff_Spacing")
	testing.expect(
		t,
		score.apply_layout_target_value(&s, &layout, &fonts.music, st2_sys0, 9.0, 0.0, nil, false),
		"Per-system numeric staff gap override on (sys=0, staff=2) should succeed",
	)

	// 4. Isolated-part independence & TOML persistence round-trip
	score.set_active_part_view(&s, 0)
	iso_layout := score.compute_score_layout(&s, &fonts.music)
	testing.expect(
		t,
		!score.has_f32_offset(score.effective_staff_gap_at(&s, 0, 1)),
		"Isolated Piano part must start with independent default staff_gaps",
	)
	iso_st1, iso_ok := score.compute_staff_position_target(&s, &iso_layout, 0, 1)
	testing.expect(t, iso_ok, "Isolated Piano grand staff should expose .Staff_Spacing on bass staff")
	testing.expect(
		t,
		score.apply_layout_target_value(&s, &iso_layout, &fonts.music, iso_st1, 12.0, 0.0, nil, true),
		"Widening isolated Piano grand-staff spacing globally via numeric value should succeed",
	)
	score.set_active_part_view(&s, -1)

	tmp_path := "/tmp/prelude_test_staff_margins.toml"
	defer os.remove(tmp_path)
	testing.expect(
		t,
		score.save(&s, tmp_path),
		"Saving score with custom margins, staff_gaps, sys_staff_gaps, and sys_y_offsets should succeed",
	)
	loaded, l_ok := score.load(tmp_path)
	testing.expect(t, l_ok, "Reloading score with custom margins and staff layout should succeed")
	defer score.destroy(&loaded)

	testing.expect(
		t,
		abs(loaded.page.margin_left - 90.0) < 0.05 &&
		abs(loaded.page.margin_right - 42.0) < 0.05 &&
		abs(loaded.page.margin_top - 84.0) < 0.05,
		"Custom page margins must round-trip via TOML",
	)
	loaded_sys0_st2_gap, has_loaded_sys_gap := score.active_sys_staff_gap_at(&loaded, 0, 2)
	testing.expect(
		t,
		abs(score.active_sys_y_offset_at(&loaded, 1) - score.active_sys_y_offset_at(&s, 1)) < 0.01 &&
		abs(score.active_staff_gap_at(&loaded, 1) - score.active_staff_gap_at(&s, 1)) < 0.01 &&
		has_loaded_sys_gap &&
		abs(loaded_sys0_st2_gap - 1.5) < 0.01 &&
		abs(loaded.parts[0].staff_gaps[1] - 2.0) < 0.01,
		"Full-score and isolated-part staff_gaps, sys_staff_gaps, and sys_y_offsets must round-trip via TOML",
	)

	// 5. Resetting restores defaults and omits sparse keys on save
	loaded_layout := score.compute_score_layout(&loaded, &fonts.music)
	testing.expect(
		t,
		score.reset_layout_target(&loaded, &loaded_layout, ml_hit) &&
		score.reset_layout_target(&loaded, &loaded_layout, mr_hit) &&
		score.reset_layout_target(&loaded, &loaded_layout, mt_target) &&
		score.reset_layout_target(&loaded, &loaded_layout, sys1_hit) &&
		score.reset_layout_target(&loaded, &loaded_layout, st1_hit_sync) &&
		score.reset_layout_target(&loaded, &loaded_layout, st2_sys0),
		"Resetting margin, system position, global staff spacing, and per-system staff spacing targets must succeed",
	)
	score.set_active_part_view(&loaded, 0)
	iso_loaded_layout := score.compute_score_layout(&loaded, &fonts.music)
	testing.expect(
		t,
		score.reset_layout_target(&loaded, &iso_loaded_layout, iso_st1),
		"Resetting isolated-part staff spacing must succeed",
	)
	score.set_active_part_view(&loaded, -1)
	testing.expect(t, score.save(&loaded, tmp_path), "Saving reset score should succeed")
	saved_bytes, read_err := os.read_entire_file(tmp_path, context.allocator)
	testing.expect(t, read_err == nil, "Saved TOML file should be readable")
	defer delete(saved_bytes)
	saved_str := string(saved_bytes)
	testing.expect(
		t,
		!strings.contains(saved_str, "staff_gaps") &&
		!strings.contains(saved_str, "sys_staff_gaps") &&
		!strings.contains(saved_str, "sys_y_offsets"),
		"Default-reset staff_gaps, sys_staff_gaps, and sys_y_offsets must be omitted on save (sparse defaults)",
	)
}

@(test)
test_rest_reposition_layout :: proc(t: ^testing.T) {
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

	c4 := theory.Pitch{step = .C, octave = 4, alter = 0}
	g4 := theory.Pitch{step = .G, octave = 4, alter = 0}

	// Bar 0: C4 (1/4), Rest (1/4), G4 (1/2)
	score.apply_note_target(
		&s,
		score.Note_Target{
			kind          = .Append_Entry,
			part_idx      = 0,
			staff_idx     = 0,
			measure_idx   = 0,
			pitch         = c4,
			written_pitch = c4,
			effective_dur = {1, 4},
		},
		.Quarter,
		false,
		false,
		.None,
	)
	score.apply_note_target(
		&s,
		score.Note_Target{
			kind          = .Append_Entry,
			part_idx      = 0,
			staff_idx     = 0,
			measure_idx   = 0,
			effective_dur = {1, 4},
		},
		.Quarter,
		false,
		true,
		.None,
	)
	score.apply_note_target(
		&s,
		score.Note_Target{
			kind          = .Append_Entry,
			part_idx      = 0,
			staff_idx     = 0,
			measure_idx   = 0,
			pitch         = g4,
			written_pitch = g4,
			effective_dur = {1, 2},
		},
		.Half,
		false,
		false,
		.None,
	)

	layout := score.compute_score_layout(&s, &fonts.music)
	sys := layout.systems[0]
	staff := &s.parts[0].staves[0]
	v0 := &staff.measures[0].voices[0]
	mf := score.compute_staff_measure_frame(&s, &layout, &fonts.music, 0, 0, 0, 0)
	spans: [score.MAX_VOICE_ENTRIES]score.Entry_Span
	score.compute_voice_entry_spans(
		v0.entries[:],
		mf.notes_x0,
		mf.usable_w,
		layout.space,
		mf.cap,
		staff.clef,
		mf.written_key,
		mf.d_to_written,
		mf.c_to_written,
		&fonts.music,
		spans[:],
	)

	rest_cx := spans[1].cx
	rest_hy := score.entry_handle_y(
		&v0.entries[1],
		staff.clef,
		sys.y,
		layout.line_thick,
		layout.space,
		mf.d_to_written,
		mf.c_to_written,
	)

	// 1. Both the rest's handle box above the staff AND its glyph body inside the staff must hit-test
	box_hit := score.hit_test_layout_box(&s, &layout, &fonts.music, {rest_cx, rest_hy})
	testing.expect(
		t,
		box_hit.kind == .Note_Handle && box_hit.entry_idx == 1,
		"Rest handle box above the staff must hit-test as .Note_Handle",
	)
	rest_body_y := sys.y + layout.line_thick * 0.5 + 2.0 * layout.space
	body_hit := score.resolve_layout_target(&s, &layout, &fonts.music, {rest_cx, rest_body_y})
	testing.expect(
		t,
		body_hit.kind == .Note_Handle && body_hit.entry_idx == 1,
		"Hovering directly on the rest glyph must resolve .Note_Handle",
	)

	// 2. Numeric metrics & value application work on rest entries just like note entries
	rest_metrics, m_ok := score.layout_target_metrics(&s, &layout, &fonts.music, box_hit)
	testing.expect(
		t,
		m_ok && rest_metrics.max_val > rest_metrics.min_val,
		"Rest handle must provide valid horizontal drag/popup bounds",
	)
	testing.expect(
		t,
		score.apply_layout_target_value(
			&s,
			&layout,
			&fonts.music,
			box_hit,
			rest_metrics.default_val + 6.0,
		),
		"Applying numeric position to a rest handle must succeed",
	)
	testing.expect(
		t,
		v0.entries[1].x_offset > 0.005,
		"Applying numeric offset right of default must update rest x_offset",
	)

	// 3. Dragging the rest horizontally updates entry.x_offset, persists via TOML, and resets cleanly
	ld := score.begin_layout_drag(&s, body_hit)
	score.update_layout_drag(&s, &layout, &fonts.music, &ld, {rest_cx + 10.0, rest_body_y})
	testing.expect(t, score.finish_layout_drag(&s, &layout, &ld), "Dragging rest horizontally should commit")
	testing.expect(
		t,
		v0.entries[1].x_offset > 0.01,
		"Dragging rest right must store a positive x_offset on the rest entry",
	)

	tmp_path := "/tmp/prelude_test_rest_reposition.toml"
	defer os.remove(tmp_path)
	testing.expect(t, score.save(&s, tmp_path), "Saving score with repositioned rest should succeed")
	loaded, l_ok := score.load(tmp_path)
	testing.expect(t, l_ok, "Reloading score with repositioned rest should succeed")
	defer score.destroy(&loaded)

	loaded_rest := &loaded.parts[0].staves[0].measures[0].voices[0].entries[1]
	testing.expect(
		t,
		len(loaded_rest.notes) == 0 && abs(loaded_rest.x_offset - v0.entries[1].x_offset) < 0.005,
		"Repositioned rest x_offset must round-trip via TOML",
	)

	loaded_layout := score.compute_score_layout(&loaded, &fonts.music)
	testing.expect(
		t,
		score.reset_layout_target(&loaded, &loaded_layout, box_hit) &&
		abs(loaded_rest.x_offset) < 0.0005,
		"Resetting rest handle must restore x_offset = 0.0",
	)
}

@(test)
test_accidental_and_articulation_reposition_layout :: proc(t: ^testing.T) {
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

	fs4 := theory.Pitch{step = .F, octave = 4, alter = 1}
	cs5 := theory.Pitch{step = .C, octave = 5, alter = 1}

	// Bar 0: F#4:1/4!accent, C#5:1/4!staccato
	score.apply_note_target(
		&s,
		score.Note_Target{
			kind          = .Append_Entry,
			part_idx      = 0,
			staff_idx     = 0,
			measure_idx   = 0,
			pitch         = fs4,
			written_pitch = fs4,
			effective_dur = {1, 4},
		},
		.Quarter,
		false,
		false,
		.Sharp,
		.Accent,
	)
	score.apply_note_target(
		&s,
		score.Note_Target{
			kind          = .Append_Entry,
			part_idx      = 0,
			staff_idx     = 0,
			measure_idx   = 0,
			pitch         = cs5,
			written_pitch = cs5,
			effective_dur = {1, 4},
		},
		.Quarter,
		false,
		false,
		.Sharp,
		.Staccato,
	)

	layout := score.compute_score_layout(&s, &fonts.music)
	sys := layout.systems[0]
	staff := &s.parts[0].staves[0]
	v0 := &staff.measures[0].voices[0]
	mf := score.compute_staff_measure_frame(&s, &layout, &fonts.music, 0, 0, 0, 0)
	top_cy := sys.y + layout.line_thick * 0.5
	spans: [score.MAX_VOICE_ENTRIES]score.Entry_Span
	beam_stems: [score.MAX_VOICE_ENTRIES]score.Entry_Beam_Stem
	beam_segs: [score.MAX_BEAM_SEGMENTS]score.Beam_Segment
	span_n := score.compute_voice_entry_spans(
		v0.entries[:],
		mf.notes_x0,
		mf.usable_w,
		layout.space,
		mf.cap,
		staff.clef,
		mf.written_key,
		mf.d_to_written,
		mf.c_to_written,
		&fonts.music,
		spans[:],
	)
	score.compute_voice_beams(
		v0.entries[:span_n],
		spans[:span_n],
		staff.measures[0].meta.time_sig,
		staff.clef,
		top_cy,
		layout.space,
		mf.d_to_written,
		mf.c_to_written,
		&fonts.music,
		beam_stems[:span_n],
		beam_segs[:],
	)

	// 1. Hit-test F#4's accidental handle box AND direct glyph body, and drag it 2D (-4.8 pt X, +1.8 pt Y)
	ag0 := score.compute_note_accidental_geometry(
		&fonts.music,
		&v0.entries[0],
		0,
		staff.clef,
		true,
		spans[0].cx,
		top_cy,
		layout.space,
		mf.d_to_written,
		mf.c_to_written,
		mf.bar_x,
		mf.bar_w,
	)
	testing.expect(t, ag0.visible, "F#4 accidental geometry should be visible")
	acc_box_hit := score.hit_test_layout_box(
		&s,
		&layout,
		&fonts.music,
		{ag0.handle_x, ag0.handle_y},
	)
	testing.expect(
		t,
		acc_box_hit.kind == .Accidental && acc_box_hit.entry_idx == 0 && acc_box_hit.note_idx == 0,
		"Accidental handle box must hit-test as .Accidental",
	)
	acc_body_hit := score.resolve_layout_target(
		&s,
		&layout,
		&fonts.music,
		{ag0.box.x + ag0.box.w * 0.5, ag0.box.y + ag0.box.h * 0.5},
	)
	testing.expect(
		t,
		acc_body_hit.kind == .Accidental && acc_body_hit.entry_idx == 0,
		"Clicking directly on the accidental glyph must resolve .Accidental rather than .Note_Handle",
	)

	ld := score.begin_layout_drag(&s, acc_box_hit)
	score.update_layout_drag(
		&s,
		&layout,
		&fonts.music,
		&ld,
		{acc_box_hit.x - 4.8, acc_box_hit.y + 1.8},
	)
	testing.expect(
		t,
		score.finish_layout_drag(&s, &layout, &ld),
		"Dragging accidental in 2D should commit",
	)
	testing.expect(
		t,
		abs(v0.entries[0].notes[0].acc_offset.x - (-4.8 / layout.space)) < 0.01 &&
		abs(v0.entries[0].notes[0].acc_offset.y - (1.8 / layout.space)) < 0.01,
		"Accidental 2D offset should match dragged (-4.8 pt, +1.8 pt) in staff spaces",
	)

	// 2. Hit-test both below-note Accent (entry 0, stem up) and above-note Staccato (entry 1, stem down)
	art0 := score.compute_entry_articulation_geometry(
		&fonts.music,
		&v0.entries[0],
		staff.clef,
		spans[0].cx,
		top_cy,
		layout.space,
		mf.d_to_written,
		mf.c_to_written,
		beam_stems[0],
		mf.bar_x,
		mf.bar_w,
	)
	art1 := score.compute_entry_articulation_geometry(
		&fonts.music,
		&v0.entries[1],
		staff.clef,
		spans[1].cx,
		top_cy,
		layout.space,
		mf.d_to_written,
		mf.c_to_written,
		beam_stems[1],
		mf.bar_x,
		mf.bar_w,
	)
	testing.expect(t, art0.visible && art1.visible, "Both accent and staccato geometries should be visible")

	art0_box_hit := score.hit_test_layout_box(
		&s,
		&layout,
		&fonts.music,
		{art0.handle_x, art0.handle_y},
	)
	art1_body_hit := score.resolve_layout_target(
		&s,
		&layout,
		&fonts.music,
		{art1.box.x + art1.box.w * 0.5, art1.box.y + art1.box.h * 0.5},
	)
	testing.expect(
		t,
		art0_box_hit.kind == .Articulation_Mark && art0_box_hit.entry_idx == 0,
		"Accent handle box below staff must hit-test as .Articulation_Mark",
	)
	testing.expect(
		t,
		art1_body_hit.kind == .Articulation_Mark && art1_body_hit.entry_idx == 1,
		"Clicking directly on staccato glyph above note must resolve .Articulation_Mark",
	)

	// Verify Escape cancel on Accent drag, then apply numeric 2D value (+3.0 pt X, +6.0 pt Y)
	ld = score.begin_layout_drag(&s, art0_box_hit)
	score.update_layout_drag(
		&s,
		&layout,
		&fonts.music,
		&ld,
		{art0_box_hit.x + 9.0, art0_box_hit.y + 9.0},
	)
	score.cancel_layout_drag(&s, &ld)
	testing.expect(
		t,
		!score.has_vec2_offset(v0.entries[0].artic_offset),
		"Cancelling articulation drag must restore (0, 0) offset",
	)
	testing.expect(
		t,
		score.apply_layout_target_value(&s, &layout, &fonts.music, art0_box_hit, 3.0, 6.0),
		"Applying numeric 2D offset to Accent should succeed",
	)

	// Drag Staccato 2D upward (-5.4 pt Y, -1.2 pt X)
	ld = score.begin_layout_drag(&s, art1_body_hit)
	score.update_layout_drag(
		&s,
		&layout,
		&fonts.music,
		&ld,
		{art1_body_hit.x - 1.2, art1_body_hit.y - 5.4},
	)
	testing.expect(
		t,
		score.finish_layout_drag(&s, &layout, &ld),
		"Dragging staccato glyph in 2D should commit",
	)

	// 3. History clone & TOML save/load round-trip
	cloned := score.clone_score(&s)
	defer score.destroy(&cloned)
	testing.expect(
		t,
		cloned.parts[0].staves[0].measures[0].voices[0].entries[0].artic_offset ==
			v0.entries[0].artic_offset &&
		cloned.parts[0].staves[0].measures[0].voices[0].entries[0].notes[0].acc_offset ==
			v0.entries[0].notes[0].acc_offset,
		"clone_score must preserve both acc_offset and artic_offset for Undo/Redo",
	)

	tmp_path := "/tmp/prelude_test_acc_artic_offsets.toml"
	defer os.remove(tmp_path)
	testing.expect(
		t,
		score.save(&s, tmp_path),
		"Saving score with accidental and articulation offsets should succeed",
	)
	loaded, l_ok := score.load(tmp_path)
	testing.expect(t, l_ok, "Reloading score with accidental and articulation offsets should succeed")
	defer score.destroy(&loaded)

	lv0 := &loaded.parts[0].staves[0].measures[0].voices[0]
	testing.expect(
		t,
		abs(lv0.entries[0].notes[0].acc_offset.x - v0.entries[0].notes[0].acc_offset.x) < 0.005 &&
		abs(lv0.entries[0].notes[0].acc_offset.y - v0.entries[0].notes[0].acc_offset.y) < 0.005,
		"Accidental 2D offset must round-trip via TOML",
	)
	testing.expect(
		t,
		abs(lv0.entries[0].artic_offset.x - v0.entries[0].artic_offset.x) < 0.005 &&
		abs(lv0.entries[0].artic_offset.y - v0.entries[0].artic_offset.y) < 0.005 &&
		abs(lv0.entries[1].artic_offset.x - v0.entries[1].artic_offset.x) < 0.005 &&
		abs(lv0.entries[1].artic_offset.y - v0.entries[1].artic_offset.y) < 0.005,
		"Articulation 2D offsets must round-trip via TOML",
	)

	// 4. Resetting restores default (0, 0) offsets and omits bracket/paren suffixes on save
	loaded_layout := score.compute_score_layout(&loaded, &fonts.music)
	testing.expect(
		t,
		score.reset_layout_target(&loaded, &loaded_layout, acc_box_hit) &&
		score.reset_layout_target(&loaded, &loaded_layout, art0_box_hit) &&
		score.reset_layout_target(&loaded, &loaded_layout, art1_body_hit),
		"Resetting accidental and articulation targets must succeed",
	)
	testing.expect(t, score.save(&loaded, tmp_path), "Saving reset score should succeed")
	saved_bytes, read_err := os.read_entire_file(tmp_path, context.allocator)
	testing.expect(t, read_err == nil, "Saved TOML should be readable")
	defer delete(saved_bytes)
	saved_str := string(saved_bytes)
	testing.expect(
		t,
		!strings.contains(saved_str, "F#4[") && !strings.contains(saved_str, "!accent("),
		"Reset accidental and articulation offsets must be omitted on save (sparse defaults)",
	)
}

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

@(test)
test_musicxml_export_import_and_auto_toml_conversion :: proc(t: ^testing.T) {
	xml_path := "/tmp/prelude_test_rt.musicxml"
	auto_toml_path := "/tmp/prelude_test_rt.toml"
	mxl_path := "/tmp/prelude_test_rt.mxl"
	mxl_toml_path := "/tmp/prelude_test_rt_mxl.toml"
	defer os.remove(xml_path)
	defer os.remove(auto_toml_path)
	defer os.remove(mxl_path)
	defer os.remove(mxl_toml_path)
	os.remove(auto_toml_path)

	// Build a rich multi-part score with grand staff, transposing Bb Clarinet, grace notes, chords, ties, slurs, dynamics, and text
	src := score.Score {
		version  = score.FORMAT_VERSION,
		title    = strings.clone("Autumn Intermezzo"),
		subtitle = strings.clone("Op. 14"),
		composer = strings.clone("C. Schumann"),
		page     = layer.default_page_setup(),
	}
	defer score.destroy(&src)

	piano := score.Part {
		name  = strings.clone("Piano"),
		sound = .Piano,
	}
	rh := score.Staff{clef = .Treble}
	lh := score.Staff{clef = .Bass}
	score.ensure_staff_measure(&rh, 0, 4, 4, 1, 108.0) // G Major, 4/4, 108 BPM
	score.ensure_staff_measure(&rh, 1, 3, 4, 1, 108.0) // G Major, 3/4
	score.ensure_staff_measure(&lh, 0, 4, 4, 1, 108.0)
	score.ensure_staff_measure(&lh, 1, 3, 4, 1, 108.0)

	// RH Bar 0: 8th grace F#4 -> quarter G4+B4 chord (staccato) -> half D5 -> quarter G5 (tie_start)
	{
		v := theory.Voice{}
		ge := theory.Entry {
			duration     = {1, 8},
			is_grace     = true,
			grace_anchor = .Next,
		}
		append(&ge.notes, theory.Note{pitch = {step = .F, octave = 4, alter = 1}})
		append(&v.entries, ge)

		e0 := theory.Entry {
			duration     = {1, 4},
			articulation = .Staccato,
		}
		append(
			&e0.notes,
			theory.Note{pitch = {step = .G, octave = 4}},
			theory.Note{pitch = {step = .B, octave = 4}},
		)
		append(&v.entries, e0)

		e1 := theory.Entry{duration = {1, 2}}
		append(&e1.notes, theory.Note{pitch = {step = .D, octave = 5}})
		append(&v.entries, e1)

		e2 := theory.Entry{duration = {1, 4}}
		append(&e2.notes, theory.Note{pitch = {step = .G, octave = 5}, tie_start = true})
		append(&v.entries, e2)
		append(&rh.measures[0].voices, v)
	}
	// RH Bar 1: dotted-half G5 (tie_end)
	{
		v := theory.Voice{}
		e0 := theory.Entry{duration = {3, 4}}
		append(&e0.notes, theory.Note{pitch = {step = .G, octave = 5}, tie_end = true})
		append(&v.entries, e0)
		append(&rh.measures[1].voices, v)
	}
	append(
		&rh.dynamics,
		theory.Dynamic_Mark {
			kind          = .MF,
			start_measure = 0,
			start_beat    = {0, 1},
			end_measure   = 0,
			end_beat      = {0, 1},
		},
		theory.Dynamic_Mark {
			kind          = .Hairpin_Cresc,
			start_measure = 0,
			start_beat    = {1, 4},
			end_measure   = 0,
			end_beat      = {1, 1},
		},
	)
	append(
		&rh.phrases,
		theory.Phrase_Mark {
			kind          = .Slur_Above,
			start_measure = 0,
			start_beat    = {1, 4},
			end_measure   = 0,
			end_beat      = {3, 4},
		},
	)
	append(&rh.texts, score.Staff_Text{text = strings.clone("dolce"), measure = 0, beat = {0, 1}})

	// LH Bar 0: whole note G2
	{
		v := theory.Voice{}
		e0 := theory.Entry{duration = {1, 1}}
		append(&e0.notes, theory.Note{pitch = {step = .G, octave = 2}})
		append(&v.entries, e0)
		append(&lh.measures[0].voices, v)
	}
	append(&piano.staves, rh, lh)
	append(&src.parts, piano)

	// Part 2: Clarinet in Bb (transpose = {-1, -2}: Concert G4 -> Written A4, Concert G major (1#) -> Written A major (3#))
	clar := score.Part {
		name      = strings.clone("Clarinet in Bb"),
		sound     = .Clarinet,
		transpose = theory.transposition_from_preset(.Bb_Treble),
	}
	cl_staff := score.Staff{clef = .Treble}
	score.ensure_staff_measure(&cl_staff, 0, 4, 4, 1, 108.0)
	score.ensure_staff_measure(&cl_staff, 1, 3, 4, 1, 108.0)
	{
		v := theory.Voice{}
		e0 := theory.Entry {
			duration     = {1, 1},
			articulation = .Accent,
		}
		append(&e0.notes, theory.Note{pitch = {step = .G, octave = 4}}) // Concert G4
		append(&v.entries, e0)
		append(&cl_staff.measures[0].voices, v)
	}
	append(&clar.staves, cl_staff)
	append(&src.parts, clar)

	score.ensure_barlines_len(&src, 2)
	src.barlines[1] = .Repeat_End
	score.ensure_breaks_len(&src, 2)
	src.breaks[1] = .Force_Next

	// 1. Export to MusicXML
	testing.expect(t, score.export_musicxml(&src, xml_path), "MusicXML export should succeed")
	xml_bytes, xml_read_err := os.read_entire_file(xml_path, context.allocator)
	testing.expect(t, xml_read_err == nil && len(xml_bytes) > 0, "Exported MusicXML must exist")
	defer delete(xml_bytes)
	testing.expect(
		t,
		strings.contains(string(xml_bytes), "<fifths>3</fifths>") &&
		strings.contains(string(xml_bytes), "<step>A</step>"),
		"Bb Clarinet must export in written pitch (A4 in 3 sharps)",
	)

	// 2. Import MusicXML via score.load and verify automatic .toml file_path assignment
	imp, ok_imp := score.load(xml_path)
	testing.expect(t, ok_imp, "MusicXML import via score.load must succeed")
	defer score.destroy(&imp)

	testing.expect(
		t,
		imp.file_path == auto_toml_path,
		"Opening a .musicxml file must redirect file_path to the .toml equivalent",
	)
	testing.expect(
		t,
		imp.title == "Autumn Intermezzo" &&
		imp.subtitle == "Op. 14" &&
		imp.composer == "C. Schumann",
		"MusicXML metadata must round-trip cleanly",
	)
	testing.expect(t, len(imp.parts) == 2, "Expected 2 imported parts")
	if len(imp.parts) == 2 {
		testing.expect(
			t,
			len(imp.parts[0].staves) == 2 &&
			imp.parts[0].staves[0].clef == .Treble &&
			imp.parts[0].staves[1].clef == .Bass,
			"Piano grand staff clefs must round-trip",
		)
		irh := &imp.parts[0].staves[0]
		m0 := irh.measures[0]
		m1 := irh.measures[1]
		testing.expect(
			t,
			m0.meta.time_sig == {4, 4} &&
			m1.meta.time_sig == {3, 4} &&
			m0.meta.key_sig == 1 &&
			abs(m0.meta.tempo_bpm - 108.0) < 0.1,
			"Time sigs, concert key sig, and tempo must round-trip",
		)
		if len(m0.voices) > 0 && len(m0.voices[0].entries) == 4 {
			ve := m0.voices[0].entries[:]
			testing.expect(
				t,
				ve[0].is_grace &&
				ve[0].grace_anchor == .Next &&
				ve[0].notes[0].pitch == (theory.Pitch{step = .F, octave = 4, alter = 1}),
				"Grace note F#4 must round-trip",
			)
			testing.expect(
				t,
				len(ve[1].notes) == 2 && ve[1].articulation == .Staccato,
				"Chord and staccato articulation must round-trip",
			)
			testing.expect(
				t,
				ve[3].notes[0].tie_start && m1.voices[0].entries[0].notes[0].tie_end,
				"Cross-barline tie must round-trip",
			)
		} else {
			testing.expect(t, false, "Expected 4 entries (1 grace + 3 regular) in RH bar 0")
		}
		testing.expect(
			t,
			len(irh.dynamics) == 2 &&
			irh.dynamics[0].kind == .MF &&
			irh.dynamics[1].kind == .Hairpin_Cresc &&
			len(irh.phrases) == 1 &&
			irh.phrases[0].kind == .Slur_Above &&
			len(irh.texts) == 1 &&
			irh.texts[0].text == "dolce",
			"Dynamics, hairpin, slur, and staff text must round-trip",
		)

		// Verify Clarinet transposed written pitch A4 came back as concert pitch G4!
		iclar := &imp.parts[1]
		testing.expect(
			t,
			iclar.transpose == (theory.Transposition{-1, -2}) &&
			iclar.staves[0].measures[0].meta.key_sig == 1 &&
			iclar.staves[0].measures[0].voices[0].entries[0].notes[0].pitch ==
				(theory.Pitch{step = .G, octave = 4}),
			"Transposing Clarinet must convert written pitch/key back into concert pitch",
		)
	}
	testing.expect(
		t,
		score.barline_style_at(&imp, 1) == .Repeat_End &&
		len(imp.breaks) > 1 &&
		imp.breaks[1] == .Force_Next,
		"Barlines and system breaks must round-trip",
	)

	// 3. Simulate first manipulation / explicit Ctrl+S -> save_score must write custom TOML without touching .musicxml
	testing.expect(t, score.save_score(&imp), "save_score after MusicXML import must write .toml")
	toml_bytes, toml_err := os.read_entire_file(auto_toml_path, context.allocator)
	orig_after, orig_err := os.read_entire_file(xml_path, context.allocator)
	defer delete(toml_bytes)
	defer delete(orig_after)
	testing.expect(
		t,
		toml_err == nil &&
		strings.has_prefix(string(toml_bytes), "version = 2") &&
		orig_err == nil &&
		strings.has_prefix(string(orig_after), "<?xml"),
		"Auto-save must serialize custom TOML to sibling .toml while leaving original .musicxml intact",
	)
	reloaded_toml, ok_rt := score.load(auto_toml_path)
	testing.expect(t, ok_rt, "Auto-converted .toml file must reload cleanly")
	defer score.destroy(&reloaded_toml)

	// 4. Test compressed .mxl (ZIP + raw deflate + META-INF/container.xml) import
	{
		container_str := "<?xml version=\"1.0\" encoding=\"UTF-8\"?><container><rootfiles><rootfile full-path=\"score.musicxml\"/></rootfiles></container>"
		comp_xml: [dynamic]u8
		defer delete(comp_xml)
		comp_err := deflate.compress_raw(&comp_xml, xml_bytes)
		testing.expect(t, comp_err == nil, "Deflate compression for test .mxl should succeed")

		write_le16 :: proc(b: ^[dynamic]u8, v: u16) {
			append(b, u8(v & 0xFF), u8((v >> 8) & 0xFF))
		}
		write_le32 :: proc(b: ^[dynamic]u8, v: u32) {
			append(
				b,
				u8(v & 0xFF),
				u8((v >> 8) & 0xFF),
				u8((v >> 16) & 0xFF),
				u8((v >> 24) & 0xFF),
			)
		}

		zip_buf: [dynamic]u8
		defer delete(zip_buf)

		// Entry 0: stored META-INF/container.xml
		fn0 := "META-INF/container.xml"
		off0 := u32(len(zip_buf))
		write_le32(&zip_buf, 0x04034b50)
		write_le16(&zip_buf, 20)
		write_le16(&zip_buf, 0)
		write_le16(&zip_buf, 0) // stored
		write_le16(&zip_buf, 0)
		write_le16(&zip_buf, 0)
		write_le32(&zip_buf, 0)
		write_le32(&zip_buf, u32(len(container_str)))
		write_le32(&zip_buf, u32(len(container_str)))
		write_le16(&zip_buf, u16(len(fn0)))
		write_le16(&zip_buf, 0)
		append(&zip_buf, ..transmute([]u8)fn0)
		append(&zip_buf, ..transmute([]u8)container_str)

		// Entry 1: deflated score.musicxml
		fn1 := "score.musicxml"
		off1 := u32(len(zip_buf))
		write_le32(&zip_buf, 0x04034b50)
		write_le16(&zip_buf, 20)
		write_le16(&zip_buf, 0)
		write_le16(&zip_buf, 8) // deflate
		write_le16(&zip_buf, 0)
		write_le16(&zip_buf, 0)
		write_le32(&zip_buf, 0)
		write_le32(&zip_buf, u32(len(comp_xml)))
		write_le32(&zip_buf, u32(len(xml_bytes)))
		write_le16(&zip_buf, u16(len(fn1)))
		write_le16(&zip_buf, 0)
		append(&zip_buf, ..transmute([]u8)fn1)
		append(&zip_buf, ..comp_xml[:])

		// Central Directory + EOCD
		cd_start := u32(len(zip_buf))
		// CD 0
		write_le32(&zip_buf, 0x02014b50)
		write_le16(&zip_buf, 20)
		write_le16(&zip_buf, 20)
		write_le16(&zip_buf, 0)
		write_le16(&zip_buf, 0)
		write_le16(&zip_buf, 0)
		write_le16(&zip_buf, 0)
		write_le32(&zip_buf, 0)
		write_le32(&zip_buf, u32(len(container_str)))
		write_le32(&zip_buf, u32(len(container_str)))
		write_le16(&zip_buf, u16(len(fn0)))
		write_le16(&zip_buf, 0)
		write_le16(&zip_buf, 0)
		write_le16(&zip_buf, 0)
		write_le16(&zip_buf, 0)
		write_le32(&zip_buf, 0)
		write_le32(&zip_buf, off0)
		append(&zip_buf, ..transmute([]u8)fn0)
		// CD 1
		write_le32(&zip_buf, 0x02014b50)
		write_le16(&zip_buf, 20)
		write_le16(&zip_buf, 20)
		write_le16(&zip_buf, 0)
		write_le16(&zip_buf, 8)
		write_le16(&zip_buf, 0)
		write_le16(&zip_buf, 0)
		write_le32(&zip_buf, 0)
		write_le32(&zip_buf, u32(len(comp_xml)))
		write_le32(&zip_buf, u32(len(xml_bytes)))
		write_le16(&zip_buf, u16(len(fn1)))
		write_le16(&zip_buf, 0)
		write_le16(&zip_buf, 0)
		write_le16(&zip_buf, 0)
		write_le16(&zip_buf, 0)
		write_le32(&zip_buf, 0)
		write_le32(&zip_buf, off1)
		append(&zip_buf, ..transmute([]u8)fn1)

		cd_size := u32(len(zip_buf)) - cd_start
		write_le32(&zip_buf, 0x06054b50)
		write_le16(&zip_buf, 0)
		write_le16(&zip_buf, 0)
		write_le16(&zip_buf, 2)
		write_le16(&zip_buf, 2)
		write_le32(&zip_buf, cd_size)
		write_le32(&zip_buf, cd_start)
		write_le16(&zip_buf, 0)

		testing.expect(
			t,
			os.write_entire_file(mxl_path, zip_buf[:]) == nil,
			"Writing test .mxl archive must succeed",
		)
		mxl_score, ok_mxl := score.load(mxl_path)
		testing.expect(t, ok_mxl, "Compressed .mxl import must succeed")
		defer score.destroy(&mxl_score)
		testing.expect(
			t,
			mxl_score.title == "Autumn Intermezzo" && len(mxl_score.parts) == 2,
			"Compressed .mxl must unpack and parse full score",
		)
	}
}

@(test)
test_midi_export_import_and_auto_toml_conversion :: proc(t: ^testing.T) {
	mid_path := "/tmp/prelude_test_midi_rt.mid"
	auto_toml_path := "/tmp/prelude_test_midi_rt.toml"
	bare_mid_path := "/tmp/bare_sketch.mid"
	defer os.remove(mid_path)
	defer os.remove(auto_toml_path)
	defer os.remove(bare_mid_path)
	os.remove(auto_toml_path)

	src := score.Score {
		version  = score.FORMAT_VERSION,
		title    = strings.clone("Nocturne in F"),
		subtitle = strings.clone(""),
		composer = strings.clone("F. Chopin"),
		page     = layer.default_page_setup(),
	}
	defer score.destroy(&src)

	piano := score.Part {
		name  = strings.clone("Piano"),
		sound = .Piano,
	}
	rh := score.Staff{clef = .Treble}
	lh := score.Staff{clef = .Bass}
	score.ensure_staff_measure(&rh, 0, 3, 4, -1, 96.0) // F Major (-1 flat), 3/4, 96 BPM
	score.ensure_staff_measure(&rh, 1, 3, 4, -1, 96.0)
	score.ensure_staff_measure(&lh, 0, 3, 4, -1, 96.0)
	score.ensure_staff_measure(&lh, 1, 3, 4, -1, 96.0)

	// RH Bar 0: grace G4 -> quarter A4+C5 chord -> quarter Bb4 -> quarter C5 (tie_start)
	{
		v := theory.Voice{}
		ge := theory.Entry {
			duration     = {1, 8},
			is_grace     = true,
			grace_anchor = .Next,
		}
		append(&ge.notes, theory.Note{pitch = {step = .G, octave = 4}})
		append(&v.entries, ge)

		e0 := theory.Entry{duration = {1, 4}}
		append(
			&e0.notes,
			theory.Note{pitch = {step = .A, octave = 4}},
			theory.Note{pitch = {step = .C, octave = 5}},
		)
		append(&v.entries, e0)

		e1 := theory.Entry{duration = {1, 4}}
		append(&e1.notes, theory.Note{pitch = {step = .B, octave = 4, alter = -1}}) // Bb4
		append(&v.entries, e1)

		e2 := theory.Entry{duration = {1, 4}}
		append(&e2.notes, theory.Note{pitch = {step = .C, octave = 5}, tie_start = true})
		append(&v.entries, e2)
		append(&rh.measures[0].voices, v)
	}
	// RH Bar 1: half C5 (tie_end) + quarter F5
	{
		v := theory.Voice{}
		e0 := theory.Entry{duration = {1, 2}}
		append(&e0.notes, theory.Note{pitch = {step = .C, octave = 5}, tie_end = true})
		append(&v.entries, e0)

		e1 := theory.Entry{duration = {1, 4}}
		append(&e1.notes, theory.Note{pitch = {step = .F, octave = 5}})
		append(&v.entries, e1)
		append(&rh.measures[1].voices, v)
	}
	append(
		&rh.dynamics,
		theory.Dynamic_Mark {
			kind          = .P,
			start_measure = 0,
			start_beat    = {0, 1},
			end_measure   = 0,
			end_beat      = {0, 1},
		},
		theory.Dynamic_Mark {
			kind          = .FF,
			start_measure = 1,
			start_beat    = {1, 2},
			end_measure   = 1,
			end_beat      = {1, 2},
		},
	)

	// LH Bar 0 & Bar 1: dotted-half F2 and C3 (wide register triggers grand-staff split on MIDI import!)
	{
		v0 := theory.Voice{}
		e0 := theory.Entry{duration = {3, 4}}
		append(&e0.notes, theory.Note{pitch = {step = .F, octave = 2}})
		append(&v0.entries, e0)
		append(&lh.measures[0].voices, v0)

		v1 := theory.Voice{}
		e1 := theory.Entry{duration = {3, 4}}
		append(&e1.notes, theory.Note{pitch = {step = .C, octave = 3}})
		append(&v1.entries, e1)
		append(&lh.measures[1].voices, v1)
	}
	append(&piano.staves, rh, lh)
	append(&src.parts, piano)

	vln := score.Part {
		name  = strings.clone("Violin"),
		sound = .Strings,
	}
	vs := score.Staff{clef = .Treble}
	score.ensure_staff_measure(&vs, 0, 3, 4, -1, 96.0)
	score.ensure_staff_measure(&vs, 1, 3, 4, -1, 96.0)
	{
		v := theory.Voice{}
		e0 := theory.Entry{duration = {3, 4}}
		append(&e0.notes, theory.Note{pitch = {step = .A, octave = 5}})
		append(&v.entries, e0)
		append(&vs.measures[0].voices, v)
	}
	append(&vln.staves, vs)
	append(&src.parts, vln)

	// 1. Export to MIDI
	testing.expect(t, score.export_midi(&src, mid_path), "MIDI export should succeed")
	mid_bytes, mid_err := os.read_entire_file(mid_path, context.allocator)
	testing.expect(
		t,
		mid_err == nil && len(mid_bytes) > 14 && string(mid_bytes[:4]) == "MThd",
		"Exported MIDI must start with MThd header",
	)
	defer delete(mid_bytes)

	// 2. Import MIDI via score.load
	imp, ok_imp := score.load(mid_path)
	testing.expect(t, ok_imp, "MIDI import via score.load must succeed")
	defer score.destroy(&imp)

	testing.expect(
		t,
		imp.file_path == auto_toml_path,
		"Opening a .mid file must redirect file_path to the .toml equivalent",
	)
	testing.expect(
		t,
		imp.title == "Nocturne in F" && imp.composer == "F. Chopin",
		"MIDI title and composer metadata must round-trip",
	)
	testing.expect(t, len(imp.parts) == 2 && score.measure_count(&imp) == 2, "Expected 2 parts and 2 bars")
	if len(imp.parts) == 2 {
		testing.expect(
			t,
			len(imp.parts[0].staves) == 2 &&
			imp.parts[0].staves[0].clef == .Treble &&
			imp.parts[0].staves[1].clef == .Bass,
			"Wide-range Piano MIDI track must infer Treble + Bass grand staff",
		)
		m0 := imp.parts[0].staves[0].measures[0]
		testing.expect(
			t,
			m0.meta.time_sig == {3, 4} &&
			m0.meta.key_sig == -1 &&
			abs(m0.meta.tempo_bpm - 96.0) < 0.2,
			"MIDI time signature (3/4), key signature (-1 flat), and tempo (96 BPM) must round-trip",
		)

		// Verify Bb4 enharmonic spelling in F Major (-1 flat), grace note, chord, and cross-barline tie
		found_bb4 := false
		found_grace := false
		found_chord := false
		found_tie := false
		for &e in m0.voices[0].entries {
			if e.is_grace &&
			   len(e.notes) > 0 &&
			   e.notes[0].pitch == (theory.Pitch{step = .G, octave = 4}) {
				found_grace = true
			}
			if len(e.notes) == 2 {
				found_chord = true
			}
			for n in e.notes {
				if n.pitch == (theory.Pitch{step = .B, octave = 4, alter = -1}) {
					found_bb4 = true
				}
				if n.pitch == (theory.Pitch{step = .C, octave = 5}) && n.tie_start {
					found_tie = true
				}
			}
		}
		testing.expect(
			t,
			found_bb4 && found_grace && found_chord && found_tie,
			"MIDI import must reconstruct Bb4 flat spelling, grace note, chord, and cross-barline tie",
		)
		testing.expect(
			t,
			len(imp.parts[0].staves[0].dynamics) >= 2,
			"MIDI velocity contrast (p -> ff) must infer dynamic markings",
		)
	}

	// 3. Verify auto-save to .toml leaves original .mid intact
	testing.expect(t, score.save_score(&imp), "save_score after MIDI import must write .toml")
	toml_bytes, toml_err := os.read_entire_file(auto_toml_path, context.allocator)
	mid_after, mid_after_err := os.read_entire_file(mid_path, context.allocator)
	defer delete(toml_bytes)
	defer delete(mid_after)
	testing.expect(
		t,
		toml_err == nil &&
		strings.has_prefix(string(toml_bytes), "version = 2") &&
		mid_after_err == nil &&
		string(mid_after[:4]) == "MThd",
		"Auto-save must write custom TOML v2 while leaving original .mid untouched",
	)

	// 4. Test bare Format-0 MIDI with no meta events (verifying defaults: 4/4, 120 BPM, C major, stem title)
	bare_smf := [?]u8 {
		'M', 'T', 'h', 'd', 0, 0, 0, 6, 0, 0, 0, 1, 0, 96, // Format 0, 1 track, 96 TPQ
		'M', 'T', 'r', 'k', 0, 0, 0, 13,
		0x00, 0x90, 60, 80, // t=0: Note On C4 vel 80
		0x60, 0x80, 60, 0, // dt=96 (quarter): Note Off C4
		0x00, 0xFF, 0x2F, 0x00, // End of Track
	}
	// Fix MTrk length to 12 bytes
	bare_copy := bare_smf
	bare_copy[21] = 12
	testing.expect(
		t,
		os.write_entire_file(bare_mid_path, bare_copy[:]) == nil,
		"Writing bare Format-0 MIDI must succeed",
	)
	bare_score, ok_bare := score.load(bare_mid_path)
	testing.expect(t, ok_bare, "Bare Format-0 MIDI must import cleanly with defaults")
	defer score.destroy(&bare_score)
	if ok_bare {
		bm := score.measure_meta_at(&bare_score, 0)
		testing.expect(
			t,
			bare_score.title == "bare sketch" &&
			bm.time_sig == {4, 4} &&
			bm.key_sig == 0 &&
			abs(score.measure_effective_bpm(&bare_score, 0) - 120.0) < 0.1,
			"Bare MIDI must fill missing metadata with filename title, 4/4, C Major, and 120 BPM",
		)
	}
}

@(test)
test_all_sample_scores_musicxml_and_midi_conversion :: proc(t: ^testing.T) {
	sample_paths := [?]string {
		"tests/baroque_trio.toml",
		"tests/brass.toml",
		"tests/choral.toml",
		"tests/guitar_harp_nocturne.toml",
		"tests/orchestral_fanfare.toml",
		"tests/single.toml",
		"tests/strings.toml",
		"tests/wind_serenade.toml",
		"tests/woodwinds.toml",
	}

	tmp_xml := "/tmp/prelude_sample_conv.musicxml"
	tmp_mid := "/tmp/prelude_sample_conv.mid"
	tmp_toml := "/tmp/prelude_sample_conv.toml"
	defer os.remove(tmp_xml)
	defer os.remove(tmp_mid)
	defer os.remove(tmp_toml)

	for path in sample_paths {
		orig, ok_orig := score.load(path)
		if !ok_orig {
			continue
		}
		defer score.destroy(&orig)
		orig_bars := score.measure_count(&orig)
		orig_parts := len(orig.parts)

		// 1. Score -> MusicXML -> Score -> TOML
		testing.expectf(t, score.export_musicxml(&orig, tmp_xml), "MusicXML export failed for %s", path)
		from_xml, ok_xml := score.load(tmp_xml)
		testing.expectf(t, ok_xml, "MusicXML reload failed for %s", path)
		if ok_xml {
			testing.expectf(
				t,
				from_xml.file_path == tmp_toml &&
				len(from_xml.parts) == orig_parts &&
				score.measure_count(&from_xml) == orig_bars,
				"MusicXML round-trip part/measure mismatch for %s",
				path,
			)
			testing.expectf(t, score.save(&from_xml, tmp_toml), "TOML save after MusicXML import failed for %s", path)
			score.destroy(&from_xml)
		}

		// 2. Score -> MIDI -> Score -> TOML
		testing.expectf(t, score.export_midi(&orig, tmp_mid), "MIDI export failed for %s", path)
		from_mid, ok_mid := score.load(tmp_mid)
		testing.expectf(t, ok_mid, "MIDI reload failed for %s", path)
		if ok_mid {
			testing.expectf(
				t,
				from_mid.file_path == tmp_toml &&
				len(from_mid.parts) >= 1 &&
				score.measure_count(&from_mid) >= 1,
				"MIDI round-trip structure invalid for %s",
				path,
			)
			testing.expectf(t, score.save(&from_mid, tmp_toml), "TOML save after MIDI import failed for %s", path)
			score.destroy(&from_mid)
		}
	}
}

@(test)
test_chord_seconds_displacement_and_accidental_staggering :: proc(t: ^testing.T) {
	space: f32 = 6.0
	cx: f32 = 120.0
	top_y: f32 = 100.0

	// 1. Stem-up second (Bb4 + C#5 with stem_up override = true, matching beamed 16th in bugs.md)
	{
		e := theory.Entry{duration = {1, 16}}
		defer delete(e.notes)
		append(
			&e.notes,
			theory.Note{pitch = {step = .B, octave = 4, alter = -1}},
			theory.Note{pitch = {step = .C, octave = 5, alter = 1}},
		)
		bar_acc := theory.bar_accidentals_init(0)
		cl := layer.compute_entry_chord_layout(
			nil,
			&e,
			.Treble,
			&bar_acc,
			cx,
			top_y,
			space,
			0,
			0,
			true,
			true, // beamed stem-up
		)
		testing.expect(t, cl.stem_up && cl.note_count == 2, "Expected stem-up 2-note chord layout")
		n_low := cl.notes[0] // Bb4 (lower)
		n_high := cl.notes[1] // C#5 (upper)
		testing.expect(
			t,
			!n_low.shifted &&
			n_high.shifted &&
			abs(n_low.head_x - cl.base_head_x) < 0.001 &&
			abs(n_high.head_x - (cl.base_head_x + cl.head_w - cl.stem_thick)) < 0.001 &&
			abs(n_high.head_x - cl.stem_x) < 0.001,
			"Stem-up second must keep lower note left of stem and shift upper note right by (head_w - stem_thick)",
		)
	}

	// 2. Stem-down second (Bb4 + C#5 quarter note, natural stem-down, plus accidental clearance & staggering)
	{
		e := theory.Entry{duration = {1, 4}}
		defer delete(e.notes)
		append(
			&e.notes,
			theory.Note{pitch = {step = .B, octave = 4, alter = -1}},
			theory.Note{pitch = {step = .C, octave = 5, alter = 1}},
		)
		bar_acc := theory.bar_accidentals_init(0)
		cl := layer.compute_entry_chord_layout(nil, &e, .Treble, &bar_acc, cx, top_y, space)
		testing.expect(t, !cl.stem_up && cl.note_count == 2, "Bb4 + C#5 standalone must be stem-down")
		n_low := cl.notes[0] // Bb4 (lower)
		n_high := cl.notes[1] // C#5 (upper)
		testing.expect(
			t,
			n_low.shifted &&
			!n_high.shifted &&
			abs(n_high.head_x - cl.stem_x) < 0.001 &&
			abs((n_low.head_x + cl.head_w) - (cl.stem_x + cl.stem_thick)) < 0.001,
			"Stem-down second must keep upper note right of stem and shift lower note left by (head_w - stem_thick)",
		)
		testing.expect(
			t,
			n_low.shows_acc &&
			n_high.shows_acc &&
			(n_high.acc_base_x + n_high.acc_w) <= n_low.head_x - space * 0.24 &&
			(n_low.acc_base_x + n_low.acc_w) <= n_high.acc_base_x - space * 0.19,
			"Stem-down second accidentals must clear the left-shifted notehead AND stagger horizontally without overlap",
		)
	}

	// 3. Close-interval accidental staggering without notehead shift (G#4 + C♮5 in key of 1# / after C#5)
	{
		e := theory.Entry{duration = {1, 16}}
		defer delete(e.notes)
		append(
			&e.notes,
			theory.Note{pitch = {step = .G, octave = 4, alter = 1}},
			theory.Note{pitch = {step = .C, octave = 5, alter = 0}},
		)
		// Key of D major (2 sharps: F#, C#) so C5 requires a natural sign and G#4 requires a sharp sign
		bar_acc := theory.bar_accidentals_init(2)
		cl := layer.compute_entry_chord_layout(nil, &e, .Treble, &bar_acc, cx, top_y, space)
		n_gsharp := cl.notes[0]
		n_cnat := cl.notes[1]
		testing.expect(
			t,
			!n_gsharp.shifted &&
			!n_cnat.shifted &&
			n_gsharp.shows_acc &&
			n_cnat.shows_acc &&
			(n_gsharp.acc_base_x + n_gsharp.acc_w) <= n_cnat.acc_base_x - space * 0.19,
			"G#4 + C natural 5 accidentals must stagger horizontally so they do not clip vertically",
		)
	}

	// 4. 3-note cluster alternating walk (C4 + D4 + E4 stem-up -> L, R, L) & wide octave alignment (F#4 + F#5)
	{
		cluster := theory.Entry{duration = {1, 4}}
		defer delete(cluster.notes)
		append(
			&cluster.notes,
			theory.Note{pitch = {step = .C, octave = 4}},
			theory.Note{pitch = {step = .D, octave = 4}},
			theory.Note{pitch = {step = .E, octave = 4}},
		)
		cl3 := layer.compute_entry_chord_layout(nil, &cluster, .Treble, nil, cx, top_y, space)
		testing.expect(
			t,
			cl3.stem_up &&
			!cl3.notes[0].shifted &&
			cl3.notes[1].shifted &&
			!cl3.notes[2].shifted,
			"Stem-up 3-note second cluster C4+D4+E4 must alternate Left, Right, Left",
		)

		oct_e := theory.Entry{duration = {1, 4}}
		defer delete(oct_e.notes)
		append(
			&oct_e.notes,
			theory.Note{pitch = {step = .F, octave = 4, alter = 1}},
			theory.Note{pitch = {step = .F, octave = 5, alter = 1}},
		)
		bar_acc := theory.bar_accidentals_init(0)
		cl_oct := layer.compute_entry_chord_layout(
			nil,
			&oct_e,
			.Treble,
			&bar_acc,
			cx,
			top_y,
			space,
		)
		testing.expect(
			t,
			abs(cl_oct.notes[0].acc_base_x - cl_oct.notes[1].acc_base_x) < 0.001,
			"Non-overlapping octave accidentals F#4 + F#5 must share the primary accidental column",
		)
	}

	// 5. Full score render & eraser hit-testing on the exact bugs.md measure:
	//    beamed stem-up Bb4+C#5 16th + G#4+C5 16th + D4 8th, followed by tied stem-down Bb4+C#5 quarter & 16th
	{
		s := score.make_demo()
		defer score.destroy(&s)
		v := theory.Voice{}

		e0 := theory.Entry{duration = {1, 16}} // Beamed with D4 -> forces group stem-up!
		append(
			&e0.notes,
			theory.Note{pitch = {step = .B, octave = 4, alter = -1}},
			theory.Note{pitch = {step = .C, octave = 5, alter = 1}},
		)
		e1 := theory.Entry{duration = {1, 16}}
		append(
			&e1.notes,
			theory.Note{pitch = {step = .G, octave = 4, alter = 1}},
			theory.Note{pitch = {step = .C, octave = 5, alter = 0}},
		)
		e2 := theory.Entry{duration = {1, 8}}
		append(&e2.notes, theory.Note{pitch = {step = .C, octave = 4, alter = 0}})

		e3 := theory.Entry{duration = {1, 4}} // Stem-down tied quarter
		append(
			&e3.notes,
			theory.Note{pitch = {step = .B, octave = 4, alter = -1}, tie_start = true},
			theory.Note{pitch = {step = .C, octave = 5, alter = 1}, tie_start = true},
		)
		e4 := theory.Entry{duration = {1, 16}} // Stem-down tied 16th
		append(
			&e4.notes,
			theory.Note{pitch = {step = .B, octave = 4, alter = -1}, tie_end = true},
			theory.Note{pitch = {step = .C, octave = 5, alter = 1}, tie_end = true},
		)
		append(&v.entries, e0, e1, e2, e3, e4)
		theory.inject_remainder_rests(&v.entries, len(v.entries), {7, 16})
		append(&s.parts[0].staves[0].measures[0].voices, v)

		font_bytes, font_err := os.read_entire_file("Bravura.otf", context.allocator)
		testing.expect(t, font_err == nil, "Bravura.otf should be readable")
		defer delete(font_bytes)
		fonts := layer.Fonts{}
		fonts.music.font_bytes = font_bytes

		layout := score.compute_score_layout(&s, &fonts.music)
		cmds: [dynamic]layer.Pdf_Cmd
		defer delete(cmds)
		pdf_layer := layer.Layer{space = .World, visible = true, pdf_cmds = &cmds}
		score.draw_score(&pdf_layer, &s, &layout, &fonts)

		// Collect rendered black notehead glyphs and verify e0 (stem-up) vs e3 (stem-down) displacement
		heads: [dynamic]layer.Pdf_Glyph
		defer delete(heads)
		for cmd in cmds {
			if g, is_g := cmd.(layer.Pdf_Glyph); is_g && g.cp == theory.SMUFL_NOTEHEAD_BLACK {
				append(&heads, g)
			}
		}
		// e0 (2 heads), e1 (2 heads), e2 (1 head), e3 (2 heads), e4 (2 heads) = 9 black noteheads
		testing.expect(t, len(heads) == 9, "Expected 9 rendered black noteheads in test measure")
		if len(heads) == 9 {
			// e0 (beamed stem-up): heads[0] is Bb4 (left), heads[1] is C#5 (shifted right)
			testing.expect(
				t,
				heads[1].origin_x > heads[0].origin_x + layout.space * 0.8,
				"Beamed stem-up Bb4+C#5 must render C#5 shifted right of Bb4",
			)
			// e3 (standalone stem-down): heads[5] is Bb4 (shifted left), heads[6] is C#5 (right)
			testing.expect(
				t,
				heads[5].origin_x < heads[6].origin_x - layout.space * 0.8,
				"Tied stem-down Bb4+C#5 must render Bb4 shifted left of C#5",
			)

			// Verify eraser hit-test distinguishes the left-shifted Bb4 and right C#5 on e3
			hw_est := layout.space * 1.18
			hit_low := score.resolve_erase_target(
				&s,
				&layout,
				&fonts.music,
				{heads[5].origin_x + hw_est * 0.5, heads[5].origin_y},
			)
			hit_high := score.resolve_erase_target(
				&s,
				&layout,
				&fonts.music,
				{heads[6].origin_x + hw_est * 0.5, heads[6].origin_y},
			)
			testing.expect(
				t,
				hit_low.valid &&
				hit_low.entry_idx == 3 &&
				hit_low.note_idx == 0 &&
				hit_high.valid &&
				hit_high.entry_idx == 3 &&
				hit_high.note_idx == 1,
				"Hit-testing must lock onto displaced left and right noteheads accurately",
			)
		}
	}
}

@(test)
test_reposition_beat_vertical_note_alignment :: proc(t: ^testing.T) {
	// Grand-staff Piano (2 staves) + Violin (1 staff) = 3 staves total
	s := score.make_demo()
	defer score.destroy(&s)

	bass_staff := score.Staff{clef = .Bass}
	for m in 0 ..< score.measure_count(&s) {
		score.ensure_staff_measure(&bass_staff, m, 4, 4, 0)
	}
	append(&s.parts[0].staves, bass_staff)
	_, added_vln := score.add_part(&s, "Violin", .Treble, false, {}, .Strings)
	testing.expect(t, added_vln, "Adding Violin part should succeed")
	score.clear_measure(&s.parts[0].staves[0].measures[0])
	score.clear_measure(&s.parts[0].staves[1].measures[0])
	score.clear_measure(&s.parts[1].staves[0].measures[0])

	font_bytes, font_err := os.read_entire_file("Bravura.otf", context.allocator)
	testing.expect(t, font_err == nil, "Bravura.otf should be readable")
	defer delete(font_bytes)
	fonts := layer.Fonts{}
	fonts.music.font_bytes = font_bytes
	defer {
		fonts.music.font_bytes = nil
	}

	make_entry :: proc(p: theory.Pitch, dur: theory.Rational) -> theory.Entry {
		e := theory.Entry{duration = dur}
		append(&e.notes, theory.Note{pitch = p})
		return e
	}

	// Bar 0:
	// - Piano Treble (part 0, staff 0): C5 (1/4, beat 0), E5 (1/4, beat 1/4), G5 (1/2, beat 1/2)
	// - Piano Bass   (part 0, staff 1): C3 (1/8, beat 0), D3 (1/8, beat 1/8), E3 (1/4, beat 1/4), G2 (1/2, beat 1/2)
	// - Violin       (part 1, staff 0): G4 (1/4, beat 0), C5 (1/4, beat 1/4), E5 (1/2, beat 1/2)
	append(&s.parts[0].staves[0].measures[0].voices, theory.Voice{})
	tr_v := &s.parts[0].staves[0].measures[0].voices[0]
	append(&tr_v.entries, make_entry({step = .C, octave = 5, alter = 0}, {1, 4}))
	append(&tr_v.entries, make_entry({step = .E, octave = 5, alter = 0}, {1, 4}))
	append(&tr_v.entries, make_entry({step = .G, octave = 5, alter = 0}, {1, 2}))

	append(&s.parts[0].staves[1].measures[0].voices, theory.Voice{})
	ba_v := &s.parts[0].staves[1].measures[0].voices[0]
	append(&ba_v.entries, make_entry({step = .C, octave = 3, alter = 0}, {1, 8}))
	append(&ba_v.entries, make_entry({step = .D, octave = 3, alter = 0}, {1, 8}))
	append(&ba_v.entries, make_entry({step = .E, octave = 3, alter = 0}, {1, 4}))
	append(&ba_v.entries, make_entry({step = .G, octave = 2, alter = 0}, {1, 2}))

	append(&s.parts[1].staves[0].measures[0].voices, theory.Voice{})
	vl_v := &s.parts[1].staves[0].measures[0].voices[0]
	append(&vl_v.entries, make_entry({step = .G, octave = 4, alter = 0}, {1, 4}))
	append(&vl_v.entries, make_entry({step = .C, octave = 5, alter = 0}, {1, 4}))
	append(&vl_v.entries, make_entry({step = .E, octave = 5, alter = 0}, {1, 2}))

	entry_world_cx :: proc(
		s: ^score.Score,
		layout: ^score.Score_Layout,
		atlas: ^layer.Glyph_Atlas,
		p_i, st_i, m_i, v_i, e_i: int,
	) -> f32 {
		staff := &s.parts[p_i].staves[st_i]
		voice := &staff.measures[m_i].voices[v_i]
		mf := score.compute_staff_measure_frame(s, layout, atlas, p_i, st_i, 0, m_i)
		spans: [score.MAX_VOICE_ENTRIES]score.Entry_Span
		score.compute_voice_entry_spans(
			voice.entries[:],
			mf.notes_x0,
			mf.usable_w,
			layout.space,
			mf.cap,
			staff.clef,
			mf.written_key,
			mf.d_to_written,
			mf.c_to_written,
			atlas,
			spans[:],
		)
		return spans[e_i].cx
	}

	layout := score.compute_score_layout(&s, &fonts.music)
	orig_tr_cx := entry_world_cx(&s, &layout, &fonts.music, 0, 0, 0, 0, 1)
	orig_ba_cx := entry_world_cx(&s, &layout, &fonts.music, 0, 1, 0, 0, 2)
	orig_vl_cx := entry_world_cx(&s, &layout, &fonts.music, 1, 0, 0, 0, 1)
	testing.expect(
		t,
		abs(orig_tr_cx - orig_ba_cx) < 0.05 && abs(orig_tr_cx - orig_vl_cx) < 0.05,
		"Beat 2 (1/4) notes across Treble, Bass (after two 8ths), and Violin must start vertically aligned",
	)

	// Locate Piano Treble Beat-2 handle target
	tr_staff_y := score.staff_y_in_system(&layout, 0, 0)
	tr_hy := score.entry_handle_y(
		&tr_v.entries[1],
		s.parts[0].staves[0].clef,
		tr_staff_y,
		layout.line_thick,
		layout.space,
		0,
		0,
	)
	tr_hit := score.hit_test_layout_box(&s, &layout, &fonts.music, {orig_tr_cx, tr_hy})
	testing.expect(
		t,
		tr_hit.kind == .Note_Handle &&
		tr_hit.part_idx == 0 &&
		tr_hit.staff_idx == 0 &&
		tr_hit.entry_idx == 1,
		"Hit-testing Piano Treble Beat-2 handle box should resolve .Note_Handle",
	)

	// 1. Simple drag (sync_all = false): moves ONLY Piano Treble Beat 2
	ld := score.begin_layout_drag(&s, tr_hit)
	testing.expect(
		t,
		ld.peer_count == 2,
		"Beat-2 drag on Piano Treble must discover both Piano Bass (e_idx=2) and Violin (e_idx=1) peers",
	)
	score.update_layout_drag(
		&s,
		&layout,
		&fonts.music,
		&ld,
		{orig_tr_cx + 12.0, tr_hy},
		false,
	)
	testing.expect(
		t,
		score.finish_layout_drag(&s, &layout, &ld),
		"Single-note drag should commit",
	)
	single_tr_cx := entry_world_cx(&s, &layout, &fonts.music, 0, 0, 0, 0, 1)
	single_ba_cx := entry_world_cx(&s, &layout, &fonts.music, 0, 1, 0, 0, 2)
	single_vl_cx := entry_world_cx(&s, &layout, &fonts.music, 1, 0, 0, 0, 1)
	testing.expect(
		t,
		abs(single_tr_cx - (orig_tr_cx + 12.0)) < 0.1 &&
		abs(single_ba_cx - orig_ba_cx) < 0.05 &&
		abs(single_vl_cx - orig_vl_cx) < 0.05,
		"Simple drag (no Shift/Ctrl) must move only the grabbed note while leaving other staves untouched",
	)

	// 2. Shift/Ctrl synced drag (sync_all = true): aligns all notes on Beat 2 vertically!
	tr_hit_2 := score.hit_test_layout_box(&s, &layout, &fonts.music, {single_tr_cx, tr_hy})
	ld = score.begin_layout_drag(&s, tr_hit_2)
	score.update_layout_drag(
		&s,
		&layout,
		&fonts.music,
		&ld,
		{orig_tr_cx + 16.0, tr_hy},
		true,
	)
	sync_tr_cx := entry_world_cx(&s, &layout, &fonts.music, 0, 0, 0, 0, 1)
	sync_ba_cx := entry_world_cx(&s, &layout, &fonts.music, 0, 1, 0, 0, 2)
	sync_vl_cx := entry_world_cx(&s, &layout, &fonts.music, 1, 0, 0, 0, 1)
	testing.expect(
		t,
		abs(sync_tr_cx - (orig_tr_cx + 16.0)) < 0.1 &&
		abs(sync_ba_cx - sync_tr_cx) < 0.05 &&
		abs(sync_vl_cx - sync_tr_cx) < 0.05,
		"Shift/Ctrl drag must move all Beat-2 notes across staves and parts to the exact same horizontal X",
	)
	// Non-matching beats (Beat 1, Beat 1.5 eighth note, Beat 3) must remain untouched
	testing.expect(
		t,
		abs(tr_v.entries[0].x_offset) < 0.0005 &&
		abs(tr_v.entries[2].x_offset) < 0.0005 &&
		abs(ba_v.entries[0].x_offset) < 0.0005 &&
		abs(ba_v.entries[1].x_offset) < 0.0005 &&
		abs(ba_v.entries[3].x_offset) < 0.0005 &&
		abs(vl_v.entries[0].x_offset) < 0.0005 &&
		abs(vl_v.entries[2].x_offset) < 0.0005,
		"Notes on other beats must remain completely unaffected during beat-synced drag",
	)

	// 3. Releasing Shift/Ctrl mid-drag restores peer staves immediately; re-pressing re-syncs
	score.update_layout_drag(
		&s,
		&layout,
		&fonts.music,
		&ld,
		{orig_tr_cx + 16.0, tr_hy},
		false,
	)
	testing.expect(
		t,
		abs(ba_v.entries[2].x_offset) < 0.0005 && abs(vl_v.entries[1].x_offset) < 0.0005,
		"Releasing Shift/Ctrl mid-drag must restore peer notes to their pre-drag positions",
	)
	score.update_layout_drag(
		&s,
		&layout,
		&fonts.music,
		&ld,
		{orig_tr_cx + 16.0, tr_hy},
		true,
	)
	testing.expect(
		t,
		score.finish_layout_drag(&s, &layout, &ld),
		"Committing Shift/Ctrl beat-synced drag should succeed",
	)

	// 4. Shift/Ctrl Reset (sync_all = true) resets all notes on that beat across visible staves
	tr_hit_3 := score.hit_test_layout_box(&s, &layout, &fonts.music, {sync_tr_cx, tr_hy})
	testing.expect(
		t,
		score.reset_layout_target(&s, &layout, tr_hit_3, true),
		"Synced reset on Beat 2 must succeed",
	)
	testing.expect(
		t,
		abs(tr_v.entries[1].x_offset) < 0.0005 &&
		abs(ba_v.entries[2].x_offset) < 0.0005 &&
		abs(vl_v.entries[1].x_offset) < 0.0005,
		"Shift/Ctrl reset must clear custom x_offset on all vertically aligned notes on that beat",
	)
}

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