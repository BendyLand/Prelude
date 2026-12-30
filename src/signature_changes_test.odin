package main

import "core:os"
import "core:testing"
import "visuals"
import "visuals/layer"
import "visuals/score"
import "visuals/theory"
import win "visuals/window"

@(test)
test_mid_score_signature_propagation_refitting_and_reset :: proc(t: ^testing.T) {
	s := score.make_demo()
	defer score.destroy(&s)

	for score.measure_count(&s) < 8 {
		testing.expect(t, score.insert_measure(&s, score.measure_count(&s)), "Insert measure")
	}

	st0 := &s.parts[0].staves[0]
	for m in 0 ..< 8 {
		score.clear_measure(&st0.measures[m])
	}

	// Bar 1 (m=1): single Whole Note C4 (1/1)
	{
		v := theory.Voice{}
		ns := make([dynamic]theory.Note, 0, 1)
		append(&ns, theory.Note{pitch = {.C, 4, 0}})
		append(&v.entries, theory.Entry{duration = {1, 1}, notes = ns})
		append(&st0.measures[1].voices, v)
	}
	// Bar 2 (m=2): 4 Quarter Notes C4, D4, E4, F4
	{
		v := theory.Voice{}
		steps := [4]theory.Step{.C, .D, .E, .F}
		for stp in steps {
			ns := make([dynamic]theory.Note, 0, 1)
			append(&ns, theory.Note{pitch = {stp, 4, 0}})
			append(&v.entries, theory.Entry{duration = {1, 4}, notes = ns})
		}
		append(&st0.measures[2].voices, v)
	}
	// Bar 3 (m=3): Quarter C4 + Quarter Rest + Half Rest (1/1)
	{
		v := theory.Voice{}
		ns := make([dynamic]theory.Note, 0, 1)
		append(&ns, theory.Note{pitch = {.C, 4, 0}})
		append(&v.entries, theory.Entry{duration = {1, 4}, notes = ns})
		append(&v.entries, theory.Entry{duration = {1, 4}})
		append(&v.entries, theory.Entry{duration = {1, 2}})
		append(&st0.measures[3].voices, v)
	}

	// 1. Single-bar selection on Bar 2 (m=1): change to 3/4, D Major (+2) -> propagates Bars 1..7
	sel_m1 := score.Selection {
		active        = true,
		start_staff   = 0,
		end_staff     = 0,
		start_measure = 1,
		end_measure   = 1,
	}
	testing.expect(
		t,
		score.apply_selection_signatures(&s, sel_m1, {3, 4}, 2, true, true),
		"Applying 3/4, D Major at Bar 2 should mutate score",
	)
	testing.expect(
		t,
		score.measure_meta_at(&s, 0).time_sig == (theory.Rational{4, 4}) &&
			score.measure_meta_at(&s, 0).key_sig == 0,
		"Bar 1 (m=0) must stay 4/4, C Major",
	)
	for m in 1 ..< 8 {
		meta := score.measure_meta_at(&s, m)
		testing.expectf(
			t,
			meta.time_sig == (theory.Rational{3, 4}) && meta.key_sig == 2,
			"Bar m=%d must propagate 3/4, D Major (+2)",
			m,
		)
	}

	// Verify automatic voice refitting on shrinking 4/4 -> 3/4
	m1_entries := st0.measures[1].voices[0].entries[:]
	testing.expect(
		t,
		len(m1_entries) == 1 &&
			m1_entries[0].duration == (theory.Rational{3, 4}) &&
			m1_entries[0].notes[0].pitch == (theory.Pitch{.C, 4, 0}),
		"Whole note in m=1 must refit to Dotted Half Note (3/4)",
	)
	m2_entries := st0.measures[2].voices[0].entries[:]
	testing.expect(
		t,
		len(m2_entries) == 3 &&
			theory.voice_duration_sum(m2_entries) == (theory.Rational{3, 4}),
		"4 quarter notes in m=2 must trim cleanly to 3 quarter notes (3/4)",
	)
	m3_entries := st0.measures[3].voices[0].entries[:]
	testing.expect(
		t,
		theory.voice_duration_sum(m3_entries) == (theory.Rational{3, 4}),
		"Padded measure m=3 must refit total duration to 3/4",
	)

	// 2. Single-bar selection on Bar 6 (m=5): change to 6/8, F Major (-1) -> propagates m=5..7
	sel_m5 := score.Selection {
		active        = true,
		start_staff   = 0,
		end_staff     = 0,
		start_measure = 5,
		end_measure   = 5,
	}
	testing.expect(
		t,
		score.apply_selection_signatures(&s, sel_m5, {6, 8}, -1, true, true),
		"Applying 6/8, F Major at m=5 should mutate score",
	)
	// Now edit m=1 again to G Major (+1), 3/4: must stop at m=5 without clobbering m=5..7!
	testing.expect(
		t,
		score.apply_selection_signatures(&s, sel_m1, {3, 4}, 1, true, true),
		"Updating m=1 key to G Major (+1) should mutate m=1..4",
	)
	for m in 1 ..= 4 {
		testing.expect(
			t,
			score.measure_meta_at(&s, m).key_sig == 1 &&
				score.measure_meta_at(&s, m).time_sig == (theory.Rational{3, 4}),
			"m=1..4 must update to G Major (+1), 3/4",
		)
	}
	for m in 5 ..< 8 {
		testing.expect(
			t,
			score.measure_meta_at(&s, m).key_sig == -1 &&
				score.measure_meta_at(&s, m).time_sig == (theory.Rational{6, 8}),
			"Downstream change at m=5..7 must remain 6/8, F Major (-1)",
		)
	}

	// 3. Multi-measure range selection m=2..3: set to 4/4, C Major (0) -> m=4 stays 3/4, G Major (+1)!
	sel_range := score.Selection {
		active        = true,
		start_staff   = 0,
		end_staff     = 0,
		start_measure = 2,
		end_measure   = 3,
	}
	testing.expect(
		t,
		score.apply_selection_signatures(&s, sel_range, {4, 4}, 0, true, true),
		"Bounded range m=2..3 signature change to 4/4, C Major should succeed",
	)
	testing.expect(
		t,
		score.measure_meta_at(&s, 2).time_sig == (theory.Rational{4, 4}) &&
			score.measure_meta_at(&s, 3).time_sig == (theory.Rational{4, 4}) &&
			score.measure_meta_at(&s, 4).time_sig == (theory.Rational{3, 4}) &&
			score.measure_meta_at(&s, 4).key_sig == 1,
		"Bounded range m=2..3 must leave m=4 in 3/4, G Major",
	)
	// Also verify growing m=3 from 3/4 -> 4/4 re-padded trailing rests cleanly to 4/4!
	testing.expect(
		t,
		theory.voice_duration_sum(st0.measures[3].voices[0].entries[:]) == (theory.Rational{1, 1}),
		"Growing m=3 from 3/4 back to 4/4 must re-pad trailing rests to full 4/4 bar",
	)

	// 4. Reset m=1 (`Inherit Prev`) -> reverts m=1 to Bar 0's 4/4, C Major
	testing.expect(
		t,
		score.reset_selection_signatures(&s, sel_m1),
		"Resetting m=1 should inherit Bar 0's 4/4, C Major",
	)
	testing.expect(
		t,
		score.measure_meta_at(&s, 1).time_sig == (theory.Rational{4, 4}) &&
			score.measure_meta_at(&s, 1).key_sig == 0 &&
			!score.measure_has_signature_change(&s, 1),
		"m=1 must now inherit 4/4, C Major without a signature change",
	)
}

@(test)
test_key_cancellation_engraving_and_all_io_formats :: proc(t: ^testing.T) {
	// Verify key cancellation math
	cs1, st1, cnt1 := layer.key_sig_cancellation_span(2, 0)
	testing.expect(t, cs1 && st1 == 0 && cnt1 == 2, "D Major (+2) -> C Major (0) must cancel 2 sharps")
	cs2, st2, cnt2 := layer.key_sig_cancellation_span(3, 1)
	testing.expect(t, cs2 && st2 == 1 && cnt2 == 2, "A Major (+3) -> G Major (+1) must cancel sharps 1..2")
	cs3, st3, cnt3 := layer.key_sig_cancellation_span(-3, -1)
	testing.expect(t, !cs3 && st3 == 1 && cnt3 == 2, "Eb Major (-3) -> F Major (-1) must cancel flats 1..2")
	cs4, st4, cnt4 := layer.key_sig_cancellation_span(2, -1)
	testing.expect(t, cs4 && st4 == 0 && cnt4 == 2, "D Major (+2) -> F Major (-1) must cancel all 2 sharps")

	s := score.make_demo()
	defer score.destroy(&s)
	for score.measure_count(&s) < 6 {
		score.insert_measure(&s, score.measure_count(&s))
	}
	_, cl_ok := score.add_part_from_preset(&s, .Clarinet_Bb)
	testing.expect(t, cl_ok, "Adding Bb Clarinet part should succeed")

	// Clear notes so only signature accidentals emit accidental glyphs during PDF render check
	for &part in s.parts {
		for &st in part.staves {
			for &sm in st.measures {
				score.clear_measure(&sm)
			}
		}
	}

	// Bar 0: 4/4, D Major (+2)
	// Bar 1 (mid-system): 3/4, C Major (0) -> must emit cancellation naturals!
	// Bar 3: 3/4, Bb Major (-2)
	// Bar 4 (start of System 2): 5/4, C Major (0) -> system header must emit cancellation naturals!
	score.apply_selection_signatures(&s, {active = true, start_measure = 0, end_measure = 0}, {4, 4}, 2)
	score.apply_selection_signatures(&s, {active = true, start_measure = 1, end_measure = 2}, {3, 4}, 0)
	score.apply_selection_signatures(&s, {active = true, start_measure = 3, end_measure = 3}, {3, 4}, -2)
	score.apply_selection_signatures(&s, {active = true, start_measure = 4, end_measure = 5}, {5, 4}, 0)

	music_bytes, m_err := os.read_entire_file("Bravura.otf", context.allocator)
	mono_bytes, t_err := os.read_entire_file("liberation/LiberationMono-Regular.ttf", context.allocator)
	testing.expect(t, m_err == nil && t_err == nil, "Test fonts must read")
	defer {
		delete(music_bytes)
		delete(mono_bytes)
	}
	fonts := layer.Fonts{}
	fonts.music.font_bytes = music_bytes
	fonts.text.font_bytes = mono_bytes
	defer {
		fonts.music.font_bytes = nil
		fonts.text.font_bytes = nil
	}

	layout := score.compute_score_layout(&s, &fonts.music)
	pdf_cmds: [dynamic]layer.Pdf_Cmd
	defer delete(pdf_cmds)
	pdf_layer := layer.Layer{space = .World, visible = true, pdf_cmds = &pdf_cmds}
	score.draw_score(&pdf_layer, &s, &layout, &fonts)

	nat_glyphs := 0
	for cmd in pdf_cmds {
		if g, is_g := cmd.(layer.Pdf_Glyph); is_g && g.cp == theory.SMUFL_ACCIDENTAL_NATURAL {
			nat_glyphs += 1
		}
	}
	testing.expect(
		t,
		nat_glyphs >= 4,
		"Rendering key changes to C Major mid-system and across a system break must draw cancellation naturals",
	)

	// Hit-test mid-system signature change on Bar 1
	bar1_x, _ := score.measure_x_and_w(&layout, 1)
	st0_y := score.staff_y_in_system(&layout, 0, 0)
	hit_m, _, _, hit_ok := score.hit_test_signature_at_world(
		&s,
		&layout,
		&fonts.music,
		{bar1_x + layout.space * 1.2, st0_y + layout.staff_h * 0.5},
	)
	testing.expect(t, hit_ok && hit_m == 1, "Mid-system signature change on Bar 1 must hit-test")

	// Round-trip TOML, MusicXML, and MIDI with mid-score time & key changes
	tmp_toml :: "/tmp/prelude_sig_changes_test.toml"
	tmp_mxml :: "/tmp/prelude_sig_changes_test.musicxml"
	tmp_midi :: "/tmp/prelude_sig_changes_test.mid"
	defer {
		os.remove(tmp_toml)
		os.remove(tmp_mxml)
		os.remove(tmp_midi)
	}

	testing.expect(t, score.save(&s, tmp_toml), "TOML save must succeed")
	rt_toml, ok_toml := score.load(tmp_toml)
	testing.expect(t, ok_toml, "TOML load must succeed")
	defer score.destroy(&rt_toml)
	testing.expect(
		t,
		score.measure_meta_at(&rt_toml, 0).key_sig == 2 &&
			score.measure_meta_at(&rt_toml, 1).time_sig == (theory.Rational{3, 4}) &&
			score.measure_meta_at(&rt_toml, 1).key_sig == 0 &&
			score.measure_meta_at(&rt_toml, 3).key_sig == -2 &&
			score.measure_meta_at(&rt_toml, 4).time_sig == (theory.Rational{5, 4}) &&
			score.measure_meta_at(&rt_toml, 4).key_sig == 0,
		"TOML round-trip must preserve all mid-score time & key changes",
	)

	s.file_path = clone_sig_test_str("/tmp/prelude_sig_changes_test.toml")
	testing.expect(t, score.export_score_musicxml(&s), "MusicXML export must succeed")
	rt_mxml, ok_mxml := score.load(tmp_mxml)
	testing.expect(t, ok_mxml, "MusicXML reload must succeed")
	defer score.destroy(&rt_mxml)
	testing.expect(
		t,
		score.measure_meta_at(&rt_mxml, 0).key_sig == 2 &&
			score.measure_meta_at(&rt_mxml, 1).time_sig == (theory.Rational{3, 4}) &&
			score.measure_meta_at(&rt_mxml, 1).key_sig == 0 &&
			score.measure_meta_at(&rt_mxml, 3).key_sig == -2 &&
			score.measure_meta_at(&rt_mxml, 4).time_sig == (theory.Rational{5, 4}),
		"MusicXML round-trip must preserve mid-score time & concert key changes across transposing parts",
	)

	testing.expect(t, score.export_score_midi(&s), "MIDI export must succeed")
	rt_midi, ok_midi := score.load(tmp_midi)
	testing.expect(t, ok_midi, "MIDI reload must succeed")
	defer score.destroy(&rt_midi)
	testing.expect(
		t,
		score.measure_meta_at(&rt_midi, 0).time_sig == (theory.Rational{4, 4}) &&
			score.measure_meta_at(&rt_midi, 1).time_sig == (theory.Rational{3, 4}) &&
			score.measure_meta_at(&rt_midi, 4).time_sig == (theory.Rational{5, 4}),
		"MIDI round-trip must preserve mid-score time signature changes",
	)
}

@(private = "file")
clone_sig_test_str :: proc(src: string) -> string {
	b := make([]u8, len(src))
	copy(b, src)
	return string(b)
}

@(test)
test_mid_measure_signature_anchor_extensibility_and_popup_ui :: proc(t: ^testing.T) {
	s := score.make_demo()
	defer score.destroy(&s)
	hist: score.History
	defer score.history_destroy(&hist)
	drag := visuals.Drag_State{}
	defer visuals.drag_destroy(&drag)

	// 1. Verify extensible intra-measure Signature_Anchor (beat = 1/2 inside Bar 1) + TOML round-trip
	testing.expect(
		t,
		score.apply_signature_change(
			&s,
			theory.Signature_Change {
				anchor   = {measure = 1, beat = {1, 2}},
				fields   = {.Key, .Time},
				time_sig = {2, 4},
				key_sig  = 3,
			},
		),
		"Applying intra-measure Signature_Change at Bar 1 Beat 3 (1/2) must succeed",
	)
	ts_b0, k_b0 := score.score_signature_at(&s, {measure = 1, beat = {1, 4}})
	ts_b2, k_b2 := score.score_signature_at(&s, {measure = 1, beat = {1, 2}})
	ts_m2, k_m2 := score.score_signature_at(&s, {measure = 2, beat = {0, 1}})
	testing.expect(
		t,
		ts_b0 == (theory.Rational{4, 4}) &&
			k_b0 == 0 &&
			ts_b2 == (theory.Rational{2, 4}) &&
			k_b2 == 3 &&
			ts_m2 == (theory.Rational{2, 4}) &&
			k_m2 == 3,
		"score_signature_at must resolve pre-change signature before beat 1/2 and new signature at/after beat 1/2",
	)

	tmp_mid_toml :: "/tmp/prelude_midbar_sig_test.toml"
	defer os.remove(tmp_mid_toml)
	testing.expect(t, score.save(&s, tmp_mid_toml), "Saving intra-measure signature TOML must succeed")
	reloaded, r_ok := score.load(tmp_mid_toml)
	testing.expect(t, r_ok, "Loading intra-measure signature TOML must succeed")
	defer score.destroy(&reloaded)
	rts_b0, rk_b0 := score.score_signature_at(&reloaded, {measure = 1, beat = {0, 1}})
	rts_b2, rk_b2 := score.score_signature_at(&reloaded, {measure = 1, beat = {1, 2}})
	testing.expect(
		t,
		rts_b0 == (theory.Rational{4, 4}) &&
			rk_b0 == 0 &&
			rts_b2 == (theory.Rational{2, 4}) &&
			rk_b2 == 3,
		"TOML voices.meta must round-trip intra-measure @beat signature changes losslessly",
	)

	// 2. Verify UI Signature_Picker popup via 'K' shortcut, rect geometry bounds, and Undo/Redo
	fonts := layer.Fonts{}
	cam := layer.Camera{zoom = 1.0}
	tool := score.Editor_Tool{mode = .Select, duration = .Quarter}
	sel := score.Selection {
		active        = true,
		start_staff   = 0,
		end_staff     = 0,
		start_measure = 2,
		end_measure   = 2,
	}

	r_open := visuals.handle_editor_event(
		win.Event_Key_Down{key = .K},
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
	testing.expect(
		t,
		r_open.redraw && drag.popup.active && drag.popup.mode == .Signature_Picker,
		"Key K must open Signature_Picker popup",
	)

	// Check every rect of Signature_Picker lies strictly inside card without negative widths
	rects := visuals.compute_popup_rects(drag.popup.anchor_pos, 800.0, 600.0, &drag.popup)
	c := rects.card
	check_sig_rect :: proc(t: ^testing.T, c, r: layer.Rect, name: string) {
		testing.expectf(
			t,
			r.w > 10.0 &&
				r.h > 10.0 &&
				r.x >= c.x + 8.0 &&
				r.y >= c.y + 24.0 &&
				r.x + r.w <= c.x + c.w - 8.0 &&
				r.y + r.h <= c.y + c.h - 6.0,
			"Signature popup %s rect %v must fit inside card %v",
			name,
			r,
			c,
		)
	}
	for i in 0 ..< len(theory.TIME_SIG_PRESETS) {
		check_sig_rect(t, c, rects.sig_ts_presets[i], "ts_preset")
	}
	check_sig_rect(t, c, rects.sig_num_dec, "num_dec")
	check_sig_rect(t, c, rects.sig_num_box, "num_box")
	check_sig_rect(t, c, rects.sig_num_inc, "num_inc")
	check_sig_rect(t, c, rects.sig_den_dec, "den_dec")
	check_sig_rect(t, c, rects.sig_den_box, "den_box")
	check_sig_rect(t, c, rects.sig_den_inc, "den_inc")
	check_sig_rect(t, c, rects.sig_key_modes[0], "key_major")
	check_sig_rect(t, c, rects.sig_key_modes[1], "key_minor")
	check_sig_rect(t, c, rects.sig_key_flat, "key_flat")
	check_sig_rect(t, c, rects.sig_key_box, "key_box")
	check_sig_rect(t, c, rects.sig_key_sharp, "key_sharp")
	check_sig_rect(t, c, rects.sig_preview_box, "preview_box")
	check_sig_rect(t, c, rects.btn_apply, "btn_apply")
	check_sig_rect(t, c, rects.btn_reset, "btn_reset")
	check_sig_rect(t, c, rects.btn_cancel, "btn_cancel")

	// Select preset 2 (3/4), step key Left twice (from +3 to +1), and press Enter
	_ = visuals.handle_editor_event(
		win.Event_Key_Down{key = .Num_2},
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
	_ = visuals.handle_editor_event(
		win.Event_Key_Down{key = .Left},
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
	_ = visuals.handle_editor_event(
		win.Event_Key_Down{key = .Left},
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
	r_apply := visuals.handle_editor_event(
		win.Event_Key_Down{key = .Enter},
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
	testing.expect(t, r_apply.score_dirty && !drag.popup.active, "Enter must apply signature change")
	testing.expect(
		t,
		score.measure_meta_at(&s, 2).time_sig == (theory.Rational{3, 4}) &&
			score.measure_meta_at(&s, 2).key_sig == 1,
		"Bar 2 must update to 3/4, G Major (+1)",
	)

	// Undo restores Bar 2 to 2/4, A Major (+3)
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
	testing.expect(
		t,
		r_undo.score_dirty &&
			score.measure_meta_at(&s, 2).time_sig == (theory.Rational{2, 4}) &&
			score.measure_meta_at(&s, 2).key_sig == 3,
		"Ctrl+Z must undo signature change",
	)
}
