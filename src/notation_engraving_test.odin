package main

import "core:os"
import "core:testing"
import "visuals/layer"
import "visuals/score"
import "visuals/theory"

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
