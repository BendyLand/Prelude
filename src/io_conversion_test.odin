package main

import "core:compress/deflate"
import "core:os"
import "core:strings"
import "core:testing"
import "visuals/layer"
import "visuals/score"
import "visuals/theory"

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
