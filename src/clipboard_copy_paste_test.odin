package main

import "core:strings"
import "core:testing"
import "visuals"
import "visuals/layer"
import "visuals/score"
import "visuals/theory"
import win "visuals/window"

@(private = "file")
set_bar_single_whole :: proc(staff: ^score.Staff, m_idx: int, p: theory.Pitch) {
	sm := &staff.measures[m_idx]
	score.clear_measure(sm)
	v := theory.Voice{}
	notes := make([dynamic]theory.Note, 0, 1)
	append(&notes, theory.Note{pitch = p})
	append(&v.entries, theory.Entry{duration = {1, 1}, notes = notes})
	append(&sm.voices, v)
}

@(test)
test_copy_paste_whole_note_on_beat3_and_rhythmic_offsets :: proc(t: ^testing.T) {
	s := score.make_demo()
	defer score.destroy(&s)
	clip: score.Score_Clipboard
	defer score.clipboard_destroy(&clip)

	st0 := &s.parts[0].staves[0]
	for m in 0 ..< 4 {
		score.clear_measure(&st0.measures[m])
	}

	// Put a single Whole Note C4 in Bar 0
	c4 := theory.Pitch{step = .C, octave = 4, alter = 0}
	set_bar_single_whole(st0, 0, c4)

	// 1. Copy Bar 0 (full 4/4 measure of a whole note)
	sel_bar0 := score.Selection {
		active        = true,
		start_staff   = 0,
		end_staff     = 0,
		start_measure = 0,
		end_measure   = 0,
	}
	testing.expect(
		t,
		score.copy_selection(&s, sel_bar0, &clip),
		"Copying Bar 0 whole note should succeed",
	)

	// 2. Paste onto Beat 3 (offset 1/2) of empty Bar 1
	out_sel := score.Selection{}
	testing.expect(
		t,
		score.paste_selection_at(&s, 0, 1, {1, 2}, &clip, &out_sel),
		"Pasting whole note onto Beat 3 of Bar 1 should succeed",
	)
	testing.expect(
		t,
		out_sel.start_measure == 1 &&
			out_sel.start_beat == (theory.Rational{1, 2}) &&
			out_sel.end_measure == 2 &&
			out_sel.end_beat == (theory.Rational{1, 2}),
		"Updated selection after paste must span Bar 1 Beat 3 to Bar 2 Beat 3",
	)

	// Bar 1 must be: [Half Rest (1/2), Half Note C4 (1/2, tie_start=true, tie_end=false)]
	b1_entries := st0.measures[1].voices[0].entries[:]
	testing.expect(
		t,
		len(b1_entries) == 2 &&
			len(b1_entries[0].notes) == 0 &&
			b1_entries[0].duration == (theory.Rational{1, 2}) &&
			len(b1_entries[1].notes) == 1 &&
			b1_entries[1].duration == (theory.Rational{1, 2}) &&
			b1_entries[1].notes[0].pitch == c4 &&
			b1_entries[1].notes[0].tie_start &&
			!b1_entries[1].notes[0].tie_end,
		"Bar 1 must contain a Half Rest on Beats 1-2 followed by a tied Half Note C4 on Beats 3-4",
	)

	// Bar 2 must be: [Half Note C4 (1/2, tie_end=true, tie_start=false), Half Rest (1/2)]
	b2_entries := st0.measures[2].voices[0].entries[:]
	testing.expect(
		t,
		len(b2_entries) == 2 &&
			len(b2_entries[0].notes) == 1 &&
			b2_entries[0].duration == (theory.Rational{1, 2}) &&
			b2_entries[0].notes[0].pitch == c4 &&
			b2_entries[0].notes[0].tie_end &&
			!b2_entries[0].notes[0].tie_start &&
			len(b2_entries[1].notes) == 0 &&
			b2_entries[1].duration == (theory.Rational{1, 2}),
		"Bar 2 must contain a tied Half Note C4 on Beats 1-2 followed by a Half Rest on Beats 3-4",
	)

	// 3. Copy those two tied half notes across the barline (out_sel) and paste back onto Beat 1 of Bar 3:
	//    They must recombine cleanly into a single Whole Note C4!
	testing.expect(
		t,
		score.copy_selection(&s, out_sel, &clip),
		"Copying cross-barline tied half notes should succeed",
	)
	testing.expect(
		t,
		score.paste_selection_at(&s, 0, 3, {0, 1}, &clip),
		"Pasting tied half notes onto Beat 1 of Bar 3 should succeed",
	)
	b3_entries := st0.measures[3].voices[0].entries[:]
	testing.expect(
		t,
		len(b3_entries) == 1 &&
			b3_entries[0].duration == (theory.Rational{1, 1}) &&
			len(b3_entries[0].notes) == 1 &&
			b3_entries[0].notes[0].pitch == c4 &&
			!b3_entries[0].notes[0].tie_start &&
			!b3_entries[0].notes[0].tie_end,
		"Tied half notes pasted back onto Beat 1 of 4/4 must recombine into a single Whole Note",
	)

	// 4. Paste onto Beat 2 (1/4) of the LAST measure (Bar 3) -> must auto-append Bar 4 and produce:
	//    Bar 3: [Quarter Rest (1/4), Dotted Half C4 (3/4, tie_start)]
	//    Bar 4: [Quarter C4 (1/4, tie_end), Quarter Rest (1/4), Half Rest (1/2)]
	score.clear_measure(&st0.measures[3])
	testing.expect(
		t,
		score.paste_selection_at(&s, 0, 3, {1, 4}, &clip),
		"Pasting at Beat 2 of final bar should auto-append Bar 4",
	)
	testing.expect(t, score.measure_count(&s) == 5, "Score should grow from 4 to 5 measures")
	st0 = &s.parts[0].staves[0]
	b3_e := st0.measures[3].voices[0].entries[:]
	b4_e := st0.measures[4].voices[0].entries[:]
	testing.expect(
		t,
		len(b3_e) == 2 &&
			len(b3_e[0].notes) == 0 &&
			b3_e[0].duration == (theory.Rational{1, 4}) &&
			b3_e[1].duration == (theory.Rational{3, 4}) &&
			b3_e[1].notes[0].pitch == c4 &&
			b3_e[1].notes[0].tie_start,
		"Beat 2 paste must produce Quarter Rest + Dotted Half Note (3/4) in Bar 3",
	)
	testing.expect(
		t,
		len(b4_e) == 3 &&
			len(b4_e[0].notes) == 1 &&
			b4_e[0].duration == (theory.Rational{1, 4}) &&
			b4_e[0].notes[0].pitch == c4 &&
			b4_e[0].notes[0].tie_end &&
			len(b4_e[1].notes) == 0 &&
			b4_e[1].duration == (theory.Rational{1, 4}) &&
			len(b4_e[2].notes) == 0 &&
			b4_e[2].duration == (theory.Rational{1, 2}),
		"Bar 4 must receive tied Quarter Note (1/4) + Quarter Rest (1/4) + Half Rest (1/2)",
	)

	// 5. Eighth-note offbeat paste ("& of Beat 2" = 3/8) in 4/4:
	//    Must split at the 4/4 half-bar midpoint (1/2) AND barline into: 1/8 ~ 1/2 | ~ 3/8!
	score.clear_measure(&st0.measures[1])
	score.clear_measure(&st0.measures[2])
	testing.expect(
		t,
		score.paste_selection_at(&s, 0, 1, {3, 8}, &clip),
		"Pasting whole note at 3/8 ('& of 2') should succeed",
	)
	off_b1 := st0.measures[1].voices[0].entries[:]
	off_b2 := st0.measures[2].voices[0].entries[:]
	testing.expect(
		t,
		len(off_b1) == 4 &&
			len(off_b1[0].notes) == 0 &&
			off_b1[0].duration == (theory.Rational{1, 4}) &&
			len(off_b1[1].notes) == 0 &&
			off_b1[1].duration == (theory.Rational{1, 8}) &&
			off_b1[2].duration == (theory.Rational{1, 8}) &&
			off_b1[2].notes[0].tie_start &&
			!off_b1[2].notes[0].tie_end &&
			off_b1[3].duration == (theory.Rational{1, 2}) &&
			off_b1[3].notes[0].tie_end &&
			off_b1[3].notes[0].tie_start,
		"Bar 1 at 3/8 must be Quarter Rest + Eighth Rest + Eighth Note (1/8) tied to Half Note (1/2)",
	)
	testing.expect(
		t,
		len(off_b2) >= 2 &&
			off_b2[0].duration == (theory.Rational{3, 8}) &&
			off_b2[0].notes[0].tie_end &&
			!off_b2[0].notes[0].tie_start,
		"Bar 2 continuation from 3/8 paste must start with tied Dotted Quarter Note (3/8)",
	)

	// 6. Splicing over existing whole notes preserves non-overwritten prefix and suffix
	g4 := theory.Pitch{step = .G, octave = 4, alter = 0}
	e4 := theory.Pitch{step = .E, octave = 4, alter = 0}
	set_bar_single_whole(st0, 1, g4)
	set_bar_single_whole(st0, 2, e4)
	testing.expect(
		t,
		score.paste_selection_at(&s, 0, 1, {1, 2}, &clip),
		"Splicing whole note over middle of two existing whole notes should succeed",
	)
	sp_b1 := st0.measures[1].voices[0].entries[:]
	sp_b2 := st0.measures[2].voices[0].entries[:]
	testing.expect(
		t,
		len(sp_b1) == 2 &&
			sp_b1[0].duration == (theory.Rational{1, 2}) &&
			sp_b1[0].notes[0].pitch == g4 &&
			!sp_b1[0].notes[0].tie_start &&
			sp_b1[1].duration == (theory.Rational{1, 2}) &&
			sp_b1[1].notes[0].pitch == c4 &&
			sp_b1[1].notes[0].tie_start,
		"Existing G4 whole note in Bar 1 must trim to untied Half Note G4 before pasted Half Note C4",
	)
	testing.expect(
		t,
		len(sp_b2) == 2 &&
			sp_b2[0].duration == (theory.Rational{1, 2}) &&
			sp_b2[0].notes[0].pitch == c4 &&
			sp_b2[0].notes[0].tie_end &&
			sp_b2[1].duration == (theory.Rational{1, 2}) &&
			sp_b2[1].notes[0].pitch == e4 &&
			!sp_b2[1].notes[0].tie_end,
		"Existing E4 whole note in Bar 2 must trim to surviving Half Note E4 after pasted Half Note C4",
	)

	// 7. Cross-meter paste: 4/4 whole note (1/1) pasted into 3/4 measures -> Dotted Half (3/4) tied to Quarter (1/4) + two Quarter Rests
	for &part in s.parts {
		for &st in part.staves {
			st.measures[1].meta.time_sig = {3, 4}
			st.measures[2].meta.time_sig = {3, 4}
		}
	}
	score.clear_measure(&st0.measures[1])
	score.clear_measure(&st0.measures[2])
	testing.expect(
		t,
		score.paste_selection_at(&s, 0, 1, {0, 1}, &clip),
		"Pasting 4/4 whole note into 3/4 bars should succeed",
	)
	m34_b1 := st0.measures[1].voices[0].entries[:]
	m34_b2 := st0.measures[2].voices[0].entries[:]
	testing.expect(
		t,
		len(m34_b1) == 1 &&
			m34_b1[0].duration == (theory.Rational{3, 4}) &&
			m34_b1[0].notes[0].tie_start &&
			len(m34_b2) == 3 &&
			m34_b2[0].duration == (theory.Rational{1, 4}) &&
			m34_b2[0].notes[0].tie_end &&
			len(m34_b2[1].notes) == 0 &&
			m34_b2[1].duration == (theory.Rational{1, 4}) &&
			len(m34_b2[2].notes) == 0 &&
			m34_b2[2].duration == (theory.Rational{1, 4}),
		"4/4 whole note pasted into 3/4 must split into Dotted Half (3/4) tied to Quarter (1/4) + two Quarter Rests",
	)
}

@(test)
test_copy_paste_transposing_instruments_and_annotations :: proc(t: ^testing.T) {
	s := score.make_demo()
	defer score.destroy(&s)
	clip: score.Score_Clipboard
	defer score.clipboard_destroy(&clip)

	// Part 0 = Flute (Concert, {0, 0}); add Bb Clarinet ({-1, -2}), F Horn ({-4, -7}), Eb Alto Sax ({-5, -9})
	cl_idx, cl_ok := score.add_part_from_preset(&s, .Clarinet_Bb)
	hn_idx, hn_ok := score.add_part_from_preset(&s, .Horn_F)
	sx_idx, sx_ok := score.add_part_from_preset(&s, .Alto_Sax)
	testing.expect(t, cl_ok && hn_ok && sx_ok, "Adding transposing parts must succeed")

	fl_staff := &s.parts[0].staves[0]
	score.clear_measure(&fl_staff.measures[0])

	// Build Bar 0 on Flute: grace B3 -> quarter C4 ("do", Accent), quarter E4, quarter G4, quarter A#4
	v := theory.Voice{}
	g_notes := make([dynamic]theory.Note, 0, 1)
	append(&g_notes, theory.Note{pitch = {.B, 3, 0}})
	append(
		&v.entries,
		theory.Entry{duration = {1, 8}, notes = g_notes, is_grace = true, grace_anchor = .Next},
	)

	mel := [4]theory.Pitch{{.C, 4, 0}, {.E, 4, 0}, {.G, 4, 0}, {.A, 4, 1}}
	for p, idx in mel {
		ns := make([dynamic]theory.Note, 0, 1)
		append(&ns, theory.Note{pitch = p})
		e := theory.Entry {
			duration     = {1, 4},
			notes        = ns,
			articulation = idx == 0 ? .Accent : .None,
		}
		if idx == 0 {
			append(&e.lyrics, theory.Lyric_Syllable{verse = 0, text = strings.clone("do")})
		}
		append(&v.entries, e)
	}
	append(&fl_staff.measures[0].voices, v)

	clear(&fl_staff.dynamics)
	clear(&fl_staff.phrases)
	append(
		&fl_staff.dynamics,
		theory.Dynamic_Mark {
			kind          = .Hairpin_Cresc,
			start_measure = 0,
			start_beat    = {0, 1},
			end_measure   = 0,
			end_beat      = {1, 1},
		},
	)
	append(
		&fl_staff.phrases,
		theory.Phrase_Mark {
			kind          = .Slur,
			start_measure = 0,
			start_beat    = {0, 1},
			end_measure   = 0,
			end_beat      = {3, 4},
		},
	)

	// Copy Flute Bar 0
	fl_sel := score.Selection {
		active        = true,
		start_staff   = 0,
		end_staff     = 0,
		start_measure = 0,
		end_measure   = 0,
	}
	testing.expect(t, score.copy_selection(&s, fl_sel, &clip), "Copying Flute Bar 0 must succeed")

	// Paste onto Bb Clarinet starting at Bar 1, Beat 3 (1/2)!
	cl_flat, cl_f_ok := score.staff_flat_index(&s, cl_idx, 0)
	testing.expect(t, cl_f_ok, "Bb Clarinet flat staff index must resolve")
	cl_paste_sel := score.Selection{}
	testing.expect(
		t,
		score.paste_selection_at(&s, cl_flat, 1, {1, 2}, &clip, &cl_paste_sel),
		"Pasting Flute Bar 0 onto Bb Clarinet Bar 1 Beat 3 must succeed",
	)

	cl_staff := &s.parts[cl_idx].staves[0]
	cl_dw, cl_cw, _ := theory.effective_transposition(s.parts[cl_idx].transpose, 0, true)

	// Clarinet Bar 1: [Half Rest (1/2), Grace C#4, Quarter Written D4 ("do", Accent), Quarter Written F#4]
	cl_b1 := cl_staff.measures[1].voices[0].entries[:]
	testing.expect(
		t,
		len(cl_b1) == 4 &&
			len(cl_b1[0].notes) == 0 &&
			cl_b1[0].duration == (theory.Rational{1, 2}) &&
			cl_b1[1].is_grace &&
			theory.transpose_pitch(cl_b1[1].notes[0].pitch, cl_dw, cl_cw) ==
				(theory.Pitch{.C, 4, 1}) &&
			theory.transpose_pitch(cl_b1[2].notes[0].pitch, cl_dw, cl_cw) ==
				(theory.Pitch{.D, 4, 0}) &&
			cl_b1[2].articulation == .Accent &&
			len(cl_b1[2].lyrics) == 1 &&
			cl_b1[2].lyrics[0].text == "do" &&
			theory.transpose_pitch(cl_b1[3].notes[0].pitch, cl_dw, cl_cw) ==
				(theory.Pitch{.F, 4, 1}),
		"Bb Clarinet Bar 1 must shift melody to Beat 3 and transpose written pitches up M2 (D4, F#4)",
	)

	// Clarinet Bar 2: [Quarter Written A4, Quarter Written C5/B#4 (MIDI 72), Half Rest (1/2)]
	cl_b2 := cl_staff.measures[2].voices[0].entries[:]
	testing.expect(
		t,
		len(cl_b2) == 3 &&
			theory.transpose_pitch(cl_b2[0].notes[0].pitch, cl_dw, cl_cw) ==
				(theory.Pitch{.A, 4, 0}) &&
			theory.pitch_to_midi(cl_b2[1].notes[0].pitch) == 70,
		"Bb Clarinet Bar 2 must receive remaining two beats at exact concert MIDI pitches",
	)

	// Slur and hairpin on Clarinet must also shift by +1/2 beat across the barline!
	testing.expect(
		t,
		len(cl_staff.dynamics) == 1 &&
			cl_staff.dynamics[0].start_measure == 1 &&
			cl_staff.dynamics[0].start_beat == (theory.Rational{1, 2}) &&
			cl_staff.dynamics[0].end_measure == 2 &&
			cl_staff.dynamics[0].end_beat == (theory.Rational{1, 2}),
		"Pasted hairpin must shift to Bar 1 @ 1/2 .. Bar 2 @ 1/2",
	)
	testing.expect(
		t,
		len(cl_staff.phrases) == 1 &&
			cl_staff.phrases[0].start_measure == 1 &&
			cl_staff.phrases[0].start_beat == (theory.Rational{1, 2}) &&
			cl_staff.phrases[0].end_measure == 2 &&
			cl_staff.phrases[0].end_beat == (theory.Rational{1, 4}),
		"Pasted slur [0, 3/4] must shift to Bar 1 @ 1/2 .. Bar 2 @ 1/4",
	)

	// Now copy from Bb Clarinet (`cl_paste_sel`: Bar 1 @ 1/2 .. Bar 2 @ 1/2) and paste onto Eb Alto Sax Bar 0 Beat 1!
	testing.expect(
		t,
		score.copy_selection(&s, cl_paste_sel, &clip),
		"Copying shifted passage from Bb Clarinet must succeed",
	)
	sx_flat, sx_f_ok := score.staff_flat_index(&s, sx_idx, 0)
	testing.expect(t, sx_f_ok, "Eb Alto Sax flat staff index must resolve")
	testing.expect(
		t,
		score.paste_selection_at(&s, sx_flat, 0, {0, 1}, &clip),
		"Pasting Clarinet passage onto Eb Alto Sax Bar 0 Beat 1 must succeed",
	)

	sx_staff := &s.parts[sx_idx].staves[0]
	sx_dw, sx_cw, _ := theory.effective_transposition(s.parts[sx_idx].transpose, 0, true)
	sx_b0 := sx_staff.measures[0].voices[0].entries[:]
	// Entry 0 is grace G#4; Entries 1..4 are Written A4, C#5, E5, and clean G5 (NOT double-sharp F##5!)
	testing.expect(
		t,
		len(sx_b0) == 5 &&
			sx_b0[0].is_grace &&
			theory.transpose_pitch(sx_b0[1].notes[0].pitch, sx_dw, sx_cw) ==
				(theory.Pitch{.A, 4, 0}) &&
			theory.transpose_pitch(sx_b0[2].notes[0].pitch, sx_dw, sx_cw) ==
				(theory.Pitch{.C, 5, 1}) &&
			theory.transpose_pitch(sx_b0[3].notes[0].pitch, sx_dw, sx_cw) ==
				(theory.Pitch{.E, 5, 0}) &&
			theory.transpose_pitch(sx_b0[4].notes[0].pitch, sx_dw, sx_cw) ==
				(theory.Pitch{.G, 5, 0}) &&
			theory.pitch_to_midi(sx_b0[4].notes[0].pitch) == 70,
		"Eb Alto Sax must display clean Written A4, C#5, E5, G5 (respelling F##5 -> G5 while keeping concert MIDI 70)",
	)

	// Also paste onto F Horn Bar 0 Beat 1 -> Written G4, B4, D5, F5 (Concert C4, E4, G4, Bb4)
	hn_flat, _ := score.staff_flat_index(&s, hn_idx, 0)
	testing.expect(
		t,
		score.paste_selection_at(&s, hn_flat, 0, {0, 1}, &clip),
		"Pasting onto F Horn Bar 0 Beat 1 must succeed",
	)
	hn_dw, hn_cw, _ := theory.effective_transposition(s.parts[hn_idx].transpose, 0, true)
	hn_b0 := s.parts[hn_idx].staves[0].measures[0].voices[0].entries[:]
	testing.expect(
		t,
		theory.transpose_pitch(hn_b0[1].notes[0].pitch, hn_dw, hn_cw) == (theory.Pitch{.G, 4, 0}) &&
			theory.transpose_pitch(hn_b0[2].notes[0].pitch, hn_dw, hn_cw) ==
				(theory.Pitch{.B, 4, 0}) &&
			theory.transpose_pitch(hn_b0[3].notes[0].pitch, hn_dw, hn_cw) ==
				(theory.Pitch{.D, 5, 0}),
		"F Horn written pitches must transpose up P5 to G4, B4, D5",
	)
}

@(test)
test_copy_cut_paste_keyboard_shortcuts_and_undo :: proc(t: ^testing.T) {
	s := score.make_demo()
	defer score.destroy(&s)
	hist: score.History
	defer score.history_destroy(&hist)
	drag := visuals.Drag_State{}
	defer visuals.drag_destroy(&drag)

	st0 := &s.parts[0].staves[0]
	for m in 0 ..< 4 {
		score.clear_measure(&st0.measures[m])
	}
	f4 := theory.Pitch{step = .F, octave = 4, alter = 0}
	set_bar_single_whole(st0, 0, f4)

	fonts := layer.Fonts{}
	cam := layer.Camera{zoom = 1.0}
	tool := score.Editor_Tool{mode = .Select, duration = .Quarter}
	sel := score.Selection {
		active        = true,
		start_staff   = 0,
		end_staff     = 0,
		start_measure = 0,
		end_measure   = 0,
	}

	// 1. Ctrl+X cuts Bar 0 whole note into drag.clipboard
	r_cut := visuals.handle_editor_event(
		win.Event_Key_Down{key = .X, ctrl = true},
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
		r_cut.score_dirty &&
			len(s.parts[0].staves[0].measures[0].voices) == 0 &&
			score.clipboard_has_content(&drag.clipboard),
		"Ctrl+X must clear Bar 0 and populate clipboard",
	)

	// 2. Select empty Bar 1, press Ctrl+Right twice to reach Beat 3 ([1/2, 3/4)), then Ctrl+V!
	sel = score.Selection {
		active        = true,
		start_staff   = 0,
		end_staff     = 0,
		start_measure = 1,
		end_measure   = 1,
	}
	for _ in 0 ..< 2 {
		_ = visuals.handle_editor_event(
			win.Event_Key_Down{key = .Right, ctrl = true},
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
	}
	testing.expect(
		t,
		sel.start_measure == 1 &&
			sel.start_beat == (theory.Rational{1, 2}) &&
			sel.end_beat == (theory.Rational{3, 4}),
		"Two Ctrl+Right presses on empty Bar 1 must select Beat 3 ([1/2, 3/4))",
	)

	r_paste := visuals.handle_editor_event(
		win.Event_Key_Down{key = .V, ctrl = true},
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
	testing.expect(t, r_paste.score_dirty, "Ctrl+V must paste onto Beat 3 of Bar 1")
	testing.expect(
		t,
		len(s.parts[0].staves[0].measures[1].voices[0].entries) == 2 &&
			s.parts[0].staves[0].measures[1].voices[0].entries[1].notes[0].pitch == f4 &&
			s.parts[0].staves[0].measures[1].voices[0].entries[1].notes[0].tie_start &&
			s.parts[0].staves[0].measures[2].voices[0].entries[0].notes[0].pitch == f4 &&
			s.parts[0].staves[0].measures[2].voices[0].entries[0].notes[0].tie_end,
		"Ctrl+V at Beat 3 must produce two tied half notes F4 across Bar 1 and Bar 2",
	)

	// 3. Undo twice (paste + cut) -> Bar 0 whole note F4 restored, Bar 1 & Bar 2 empty
	for _ in 0 ..< 2 {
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
		testing.expect(t, r_undo.score_dirty, "Ctrl+Z must undo paste and cut")
	}
	testing.expect(
		t,
		len(s.parts[0].staves[0].measures[0].voices) == 1 &&
			s.parts[0].staves[0].measures[0].voices[0].entries[0].duration ==
				(theory.Rational{1, 1}) &&
			len(s.parts[0].staves[0].measures[1].voices) == 0 &&
			len(s.parts[0].staves[0].measures[2].voices) == 0,
		"Undoing paste and cut must restore original Bar 0 whole note and empty Bars 1-2",
	)
}
