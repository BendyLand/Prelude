package main

import "core:os"
import "core:strings"
import "core:testing"
import "visuals/layer"
import "visuals/score"
import "visuals/theory"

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
