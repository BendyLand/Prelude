package main

import "core:os"
import "core:testing"
import "visuals"
import "visuals/layer"
import "visuals/score"
import "visuals/theory"
import win "visuals/window"

@(private = "file")
make_single_note_entry :: proc(
	p: theory.Pitch,
	dur: theory.Rational = {1, 4},
	tie_start: bool = false,
	tie_end: bool = false,
) -> theory.Entry {
	notes := make([dynamic]theory.Note, 0, 1)
	append(
		&notes,
		theory.Note {
			pitch     = p,
			tie_start = tie_start,
			tie_end   = tie_end,
			tie_arch  = (tie_start || tie_end) ? 0.35 : 0.0,
		},
	)
	return theory.Entry{duration = dur, notes = notes}
}

@(private = "file")
set_bar_quarter_pitches :: proc(staff: ^score.Staff, m_idx: int, pitches: [4]theory.Pitch) {
	sm := &staff.measures[m_idx]
	for &v in sm.voices {
		for &e in v.entries {
			theory.destroy_entry(&e)
		}
		delete(v.entries)
	}
	clear(&sm.voices)

	v := theory.Voice{}
	for p in pitches {
		append(&v.entries, make_single_note_entry(p, {1, 4}))
	}
	append(&sm.voices, v)
}

@(test)
test_range_transpose_intervals_and_submeasure :: proc(t: ^testing.T) {
	// Verify all 14 exact intervals up and down from C4
	c4 := theory.Pitch{step = .C, octave = 4, alter = 0}
	expected_up := [theory.Transpose_Interval]theory.Pitch {
		.Chromatic_Semitone = {.C, 4, 1},
		.Minor_2nd          = {.D, 4, -1},
		.Major_2nd          = {.D, 4, 0},
		.Minor_3rd          = {.E, 4, -1},
		.Major_3rd          = {.E, 4, 0},
		.Perfect_4th        = {.F, 4, 0},
		.Augmented_4th      = {.F, 4, 1},
		.Diminished_5th     = {.G, 4, -1},
		.Perfect_5th        = {.G, 4, 0},
		.Minor_6th          = {.A, 4, -1},
		.Major_6th          = {.A, 4, 0},
		.Minor_7th          = {.B, 4, -1},
		.Major_7th          = {.B, 4, 0},
		.Perfect_Octave     = {.C, 5, 0},
	}
	for iv in theory.Transpose_Interval {
		d_up, c_up := theory.transpose_interval_deltas(iv, true, 0)
		up_p := theory.transpose_pitch(c4, d_up, c_up)
		testing.expectf(
			t,
			up_p == expected_up[iv],
			"Interval %v up from C4: got %v, want %v",
			iv,
			up_p,
			expected_up[iv],
		)
		d_dn, c_dn := theory.transpose_interval_deltas(iv, false, 0)
		back_p := theory.transpose_pitch(up_p, d_dn, c_dn)
		testing.expectf(
			t,
			back_p == c4,
			"Interval %v down round-trip: got %v, want C4",
			iv,
			back_p,
		)
	}

	s := score.make_demo()
	defer score.destroy(&s)

	staff0 := &s.parts[0].staves[0]
	bar_notes := [4]theory.Pitch {
		{.C, 4, 0},
		{.D, 4, 0},
		{.E, 4, 0},
		{.G, 4, 0},
	}
	for m in 0 ..< 4 {
		set_bar_quarter_pitches(staff0, m, bar_notes)
	}

	// Transpose only Bars 1..2 (0-indexed) on Staff 0 up a Major 3rd (+2 diatonic, +4 chromatic)
	sel_bars_1_2 := score.Selection {
		active        = true,
		start_staff   = 0,
		end_staff     = 0,
		start_measure = 1,
		end_measure   = 2,
	}
	testing.expect(
		t,
		score.transpose_selection_interval(&s, sel_bars_1_2, .Major_3rd, true, 0),
		"Transposing Bars 1..2 up Major 3rd should mutate score",
	)

	// Bar 0 and Bar 3 must remain unchanged; Bars 1 and 2 must be E4, F#4, G#4, B4
	want_m3 := [4]theory.Pitch {
		{.E, 4, 0},
		{.F, 4, 1},
		{.G, 4, 1},
		{.B, 4, 0},
	}
	for i in 0 ..< 4 {
		testing.expect(
			t,
			staff0.measures[0].voices[0].entries[i].notes[0].pitch == bar_notes[i],
			"Bar 0 (before selection) must remain untouched",
		)
		testing.expect(
			t,
			staff0.measures[3].voices[0].entries[i].notes[0].pitch == bar_notes[i],
			"Bar 3 (after selection) must remain untouched",
		)
		testing.expect(
			t,
			staff0.measures[1].voices[0].entries[i].notes[0].pitch == want_m3[i],
			"Bar 1 must be transposed up Major 3rd",
		)
		testing.expect(
			t,
			staff0.measures[2].voices[0].entries[i].notes[0].pitch == want_m3[i],
			"Bar 2 must be transposed up Major 3rd",
		)
	}

	// Sub-measure beat window on Bar 0: transpose only Beats 2-3 ([1/4, 3/4)) down a Perfect 5th + 1 extra octave
	sel_sub := score.Selection {
		active        = true,
		start_staff   = 0,
		end_staff     = 0,
		start_measure = 0,
		end_measure   = 0,
		start_beat    = {1, 4},
		end_beat      = {3, 4},
	}
	testing.expect(
		t,
		score.transpose_selection_interval(&s, sel_sub, .Perfect_5th, false, 1),
		"Sub-measure transpose down P5 + 1 Oct should mutate score",
	)
	testing.expect(
		t,
		staff0.measures[0].voices[0].entries[0].notes[0].pitch == theory.Pitch{.C, 4, 0},
		"Beat 1 outside sub-measure window must stay C4",
	)
	testing.expect(
		t,
		staff0.measures[0].voices[0].entries[1].notes[0].pitch == theory.Pitch{.G, 2, 0},
		"Beat 2 (D4) down P5 + 1 Oct must become G2",
	)
	testing.expect(
		t,
		staff0.measures[0].voices[0].entries[2].notes[0].pitch == theory.Pitch{.A, 2, 0},
		"Beat 3 (E4) down P5 + 1 Oct must become A2",
	)
	testing.expect(
		t,
		staff0.measures[0].voices[0].entries[3].notes[0].pitch == theory.Pitch{.G, 4, 0},
		"Beat 4 outside sub-measure window must stay G4",
	)

	// Verify single-pass TOML save/load round-trip preserves new pitches directly
	tmp_toml :: "/tmp/prelude_range_transpose_test.toml"
	defer os.remove(tmp_toml)
	testing.expect(t, score.save(&s, tmp_toml), "TOML save after range transpose must succeed")
	reloaded, parse_ok := score.load(tmp_toml)
	testing.expect(t, parse_ok, "TOML load after range transpose must succeed")
	defer score.destroy(&reloaded)

	r_staff0 := &reloaded.parts[0].staves[0]
	testing.expect(
		t,
		r_staff0.measures[0].voices[0].entries[1].notes[0].pitch == theory.Pitch{.G, 2, 0},
		"Reloaded TOML must persist G2 directly",
	)
	testing.expect(
		t,
		r_staff0.measures[1].voices[0].entries[1].notes[0].pitch == theory.Pitch{.F, 4, 1},
		"Reloaded TOML must persist F#4 directly",
	)
}

@(test)
test_range_transpose_ties_transposing_parts_and_percussion :: proc(t: ^testing.T) {
	s := score.make_demo()
	defer score.destroy(&s)

	// Add a Bb Clarinet part (transpose = {-1, -2}) and convert a 3rd part's staff to Percussion
	cl_idx, cl_ok := score.add_part_from_preset(&s, .Clarinet_Bb)
	perc_idx, perc_ok := score.add_part_from_preset(&s, .Flute)
	testing.expect(t, cl_ok && perc_ok, "Adding test parts should succeed")
	s.parts[perc_idx].staves[0].clef = .Percussion

	// Set up tied whole notes across all 4 measures on Staff 0:
	// Bar 0 (C4 tie_start) -> Bar 1 (C4 tie_end + tie_start) -> Bar 2 (C4 tie_end + tie_start) -> Bar 3 (C4 tie_end)
	st0 := &s.parts[0].staves[0]
	for m in 0 ..< 4 {
		sm := &st0.measures[m]
		for &v in sm.voices {
			for &e in v.entries {
				theory.destroy_entry(&e)
			}
			delete(v.entries)
		}
		clear(&sm.voices)
		v := theory.Voice{}
		if m == 1 {
			// Include a grace note + a 2-note chord + a lyric + articulation in Bar 1
			g_entry := make_single_note_entry({.B, 3, 0}, {1, 8})
			g_entry.is_grace = true
			g_entry.grace_anchor = .Next
			append(&v.entries, g_entry)
		}
		main_e := make_single_note_entry({.C, 4, 0}, {1, 1}, m < 3, m > 0)
		if m == 1 {
			append(&main_e.notes, theory.Note{pitch = {.E, 4, 0}})
			theory.sort_chord_notes(main_e.notes[:])
			main_e.articulation = .Accent
			append(
				&main_e.lyrics,
				theory.Lyric_Syllable{verse = 0, text = clone_test_str("la")},
			)
		}
		append(&v.entries, main_e)
		append(&sm.voices, v)
	}

	// Put Concert Bb3 (Written C4 on Bb Clarinet) in Bar 1 of Clarinet, and F5 in Bar 1 of Percussion
	cl_staff := &s.parts[cl_idx].staves[0]
	set_bar_quarter_pitches(
		cl_staff,
		1,
		{{.B, 3, -1}, {.C, 4, 0}, {.D, 4, 0}, {.F, 4, 0}},
	)
	perc_staff := &s.parts[perc_idx].staves[0]
	set_bar_quarter_pitches(
		perc_staff,
		1,
		{{.F, 5, 0}, {.C, 5, 0}, {.F, 5, 0}, {.C, 5, 0}},
	)

	// Select Bars 1..2 across ALL staves and transpose up a Minor 3rd (+2 diatonic, +3 chromatic)
	all_staves := score.total_staff_count(&s)
	sel := score.Selection {
		active        = true,
		start_staff   = 0,
		end_staff     = all_staves - 1,
		start_measure = 1,
		end_measure   = 2,
	}
	orig_cl_tr := s.parts[cl_idx].transpose
	testing.expect(
		t,
		score.transpose_selection_interval(&s, sel, .Minor_3rd, true, 0),
		"Full-score Bars 1..2 transpose up Minor 3rd should succeed",
	)

	// 1. Boundary ties (Bar 0 -> Bar 1 and Bar 2 -> Bar 3) must be cleanly unlinked;
	//    Internal tie (Bar 1 -> Bar 2, now Eb4 -> Eb4) must remain tied!
	b0_n := st0.measures[0].voices[0].entries[0].notes[0]
	b1_grace := st0.measures[1].voices[0].entries[0].notes[0]
	b1_n0 := st0.measures[1].voices[0].entries[1].notes[0]
	b1_n1 := st0.measures[1].voices[0].entries[1].notes[1]
	b2_n := st0.measures[2].voices[0].entries[0].notes[0]
	b3_n := st0.measures[3].voices[0].entries[0].notes[0]

	testing.expect(
		t,
		b0_n.pitch == theory.Pitch{.C, 4, 0} && !b0_n.tie_start,
		"Bar 0 note outside selection must keep C4 and unlink outgoing tie_start",
	)
	testing.expect(
		t,
		b1_grace.pitch == theory.Pitch{.D, 4, 0},
		"Grace note B3 inside Bar 1 must transpose up m3 to D4",
	)
	testing.expect(
		t,
		b1_n0.pitch == theory.Pitch{.E, 4, -1} && !b1_n0.tie_end && b1_n0.tie_start,
		"Bar 1 Eb4 must unlink incoming tie_end from Bar 0 while preserving internal tie_start to Bar 2",
	)
	testing.expect(
		t,
		b1_n1.pitch == theory.Pitch{.G, 4, 0},
		"Bar 1 chord upper note E4 must transpose up m3 to G4",
	)
	testing.expect(
		t,
		st0.measures[1].voices[0].entries[1].articulation == .Accent &&
			len(st0.measures[1].voices[0].entries[1].lyrics) == 1 &&
			st0.measures[1].voices[0].entries[1].lyrics[0].text == "la",
		"Articulations and lyrics on transposed entries must stay attached",
	)
	testing.expect(
		t,
		b2_n.pitch == theory.Pitch{.E, 4, -1} && b2_n.tie_end && !b2_n.tie_start,
		"Bar 2 Eb4 must preserve incoming tie_end from Bar 1 and unlink outgoing tie_start to Bar 3",
	)
	testing.expect(
		t,
		b3_n.pitch == theory.Pitch{.C, 4, 0} && !b3_n.tie_end,
		"Bar 3 note outside selection must keep C4 and unlink incoming tie_end",
	)

	// 2. Transposing instrument (Bb Clarinet): concert Bb3 -> Db4; written C4 -> Eb4; part.transpose unchanged!
	testing.expect(
		t,
		s.parts[cl_idx].transpose == orig_cl_tr,
		"Instrument transposition setting must not be altered by range note transposition",
	)
	cl_new_concert := cl_staff.measures[1].voices[0].entries[0].notes[0].pitch
	testing.expect(
		t,
		cl_new_concert == theory.Pitch{.D, 4, -1},
		"Clarinet concert Bb3 up m3 must become concert Db4",
	)
	d_w, c_w, _ := theory.effective_transposition(s.parts[cl_idx].transpose, 0, true)
	cl_new_written := theory.transpose_pitch(cl_new_concert, d_w, c_w)
	testing.expect(
		t,
		cl_new_written == theory.Pitch{.E, 4, -1},
		"Clarinet written C4 up m3 must display as written Eb4",
	)

	// 3. Percussion staff must remain completely untouched
	testing.expect(
		t,
		perc_staff.measures[1].voices[0].entries[0].notes[0].pitch == theory.Pitch{.F, 5, 0} &&
			perc_staff.measures[1].voices[0].entries[1].notes[0].pitch == theory.Pitch{.C, 5, 0},
		"Percussion staff display positions must not be shifted by melodic transposition",
	)
}

@(private = "file")
clone_test_str :: proc(src: string) -> string {
	buf := make([]u8, len(src))
	copy(buf, src)
	return string(buf)
}

@(test)
test_range_transpose_diatonic_shortcuts_popup_and_undo :: proc(t: ^testing.T) {
	s := score.make_demo()
	defer score.destroy(&s)
	hist: score.History
	defer score.history_destroy(&hist)

	// Put Bar 0 in G Major (key_sig = 1: F#) with D4, E4, F4(nat), G4
	st0 := &s.parts[0].staves[0]
	st0.measures[0].meta.key_sig = 1
	set_bar_quarter_pitches(
		st0,
		0,
		{{.D, 4, 0}, {.E, 4, 0}, {.F, 4, 0}, {.G, 4, 0}},
	)

	sel := score.Selection {
		active        = true,
		start_staff   = 0,
		end_staff     = 0,
		start_measure = 0,
		end_measure   = 0,
	}

	// Diatonic In-Key transpose up a 3rd (+2 steps) in G Major:
	// D4 -> F#4, E4 -> G4, F4(nat = -1 rel to F#) -> Ab4, G4 -> B4
	testing.expect(
		t,
		score.transpose_selection_diatonic(&s, sel, 2),
		"Diatonic +2 steps in G major should mutate score",
	)
	testing.expect(
		t,
		st0.measures[0].voices[0].entries[0].notes[0].pitch == theory.Pitch{.F, 4, 1} &&
			st0.measures[0].voices[0].entries[1].notes[0].pitch == theory.Pitch{.G, 4, 0} &&
			st0.measures[0].voices[0].entries[2].notes[0].pitch == theory.Pitch{.A, 4, -1} &&
			st0.measures[0].voices[0].entries[3].notes[0].pitch == theory.Pitch{.B, 4, 0},
		"Diatonic in-key transpose must follow active key signature while preserving chromatic alterations",
	)

	// Reset Bar 0 to C Major: C4, E4, G4, C5 and drive full UI popup + Ctrl+Up/Down + Undo/Redo
	st0.measures[0].meta.key_sig = 0
	orig_c_arp := [4]theory.Pitch{{.C, 4, 0}, {.E, 4, 0}, {.G, 4, 0}, {.C, 5, 0}}
	set_bar_quarter_pitches(st0, 0, orig_c_arp)

	fonts := layer.Fonts{}
	cam := layer.Camera{zoom = 1.0}
	tool := score.Editor_Tool{mode = .Select, duration = .Quarter}
	drag := visuals.Drag_State{}

	// 1. Press 'I' to open Transpose Picker popup, press '5' (Perfect 5th) and 'Enter' to apply
	r_open := visuals.handle_editor_event(
		win.Event_Key_Down{key = .I},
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
		r_open.redraw && drag.popup.active && drag.popup.mode == .Transpose_Picker,
		"Key I must open Transpose_Picker popup",
	)

	// Verify all Transpose_Picker rects fit strictly inside the popup card without negative sizes or overlaps
	for diatonic_flag in ([2]bool{false, true}) {
		popup_check := drag.popup
		popup_check.transpose_diatonic = diatonic_flag
		rects := visuals.compute_popup_rects(
			popup_check.anchor_pos,
			800.0,
			600.0,
			&popup_check,
		)
		c := rects.card
		check_in_card :: proc(t: ^testing.T, c, r: layer.Rect, name: string) {
			testing.expectf(
				t,
				r.w > 10.0 &&
					r.h > 10.0 &&
					r.x >= c.x + 8.0 &&
					r.y >= c.y + 24.0 &&
					r.x + r.w <= c.x + c.w - 8.0 &&
					r.y + r.h <= c.y + c.h - 6.0,
				"Transpose popup %s rect %v must lie strictly inside card %v",
				name,
				r,
				c,
			)
		}
		for i in 0 ..< 2 {
			check_in_card(t, c, rects.tr_dir_btns[i], "dir_btn")
			check_in_card(t, c, rects.tr_mode_btns[i], "mode_btn")
		}
		iv_n := diatonic_flag ? 7 : len(theory.Transpose_Interval)
		for i in 0 ..< iv_n {
			check_in_card(t, c, rects.tr_interval_btns[i], "interval_btn")
		}
		for i in 0 ..< 3 {
			check_in_card(t, c, rects.tr_oct_btns[i], "oct_btn")
			if i > 0 {
				testing.expect(
					t,
					rects.tr_oct_btns[i].x >
						rects.tr_oct_btns[i - 1].x + rects.tr_oct_btns[i - 1].w,
					"Octave pills must not overlap horizontally",
				)
			}
		}
		testing.expect(
			t,
			rects.tr_oct_btns[0].x >= c.x + 68.0,
			"First octave pill must stay clear of 'Octaves:' label",
		)
		check_in_card(t, c, rects.btn_apply, "btn_apply")
		check_in_card(t, c, rects.btn_cancel, "btn_cancel")
	}

	_ = visuals.handle_editor_event(
		win.Event_Key_Down{key = .Num_5},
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
		drag.popup.transpose_interval == .Perfect_5th,
		"Key 5 in Transpose_Picker must select Perfect_5th",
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
	testing.expect(
		t,
		r_apply.score_dirty && !drag.popup.active,
		"Enter in Transpose_Picker must apply single-pass transpose and close popup",
	)
	testing.expect(
		t,
		st0.measures[0].voices[0].entries[0].notes[0].pitch == theory.Pitch{.G, 4, 0} &&
			st0.measures[0].voices[0].entries[1].notes[0].pitch == theory.Pitch{.B, 4, 0} &&
			st0.measures[0].voices[0].entries[2].notes[0].pitch == theory.Pitch{.D, 5, 0} &&
			st0.measures[0].voices[0].entries[3].notes[0].pitch == theory.Pitch{.G, 5, 0},
		"C-E-G-C5 transposed up P5 must become G4-B4-D5-G5",
	)

	// 2. Press Ctrl+Up twice (+2 semitones): G4 -> G#4 -> A4 (clean enharmonic spelling, no G##4!)
	for _ in 0 ..< 2 {
		r_step := visuals.handle_editor_event(
			win.Event_Key_Down{key = .Up, ctrl = true},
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
		testing.expect(t, r_step.score_dirty, "Ctrl+Up must nudge selection up 1 semitone")
	}
	testing.expect(
		t,
		st0.measures[0].voices[0].entries[0].notes[0].pitch == theory.Pitch{.A, 4, 0},
		"Two Ctrl+Up semitone steps from G4 must spell A4 cleanly",
	)

	// 3. Undo 3 times (2 semitone nudges + 1 P5 popup transpose) -> back to C4-E4-G4-C5
	for _ in 0 ..< 3 {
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
		testing.expect(t, r_undo.score_dirty, "Ctrl+Z must undo range transposition")
	}
	for i in 0 ..< 4 {
		testing.expect(
			t,
			s.parts[0].staves[0].measures[0].voices[0].entries[i].notes[0].pitch == orig_c_arp[i],
			"Undoing must restore original C-E-G-C5 pitches",
		)
	}
	// 4. Redo 3 times -> back to A4 on beat 1
	for _ in 0 ..< 3 {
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
		testing.expect(t, r_redo.score_dirty, "Ctrl+Y must redo range transposition")
	}
	testing.expect(
		t,
		s.parts[0].staves[0].measures[0].voices[0].entries[0].notes[0].pitch ==
			theory.Pitch{.A, 4, 0},
		"Redoing must restore A4 on beat 1",
	)
}
