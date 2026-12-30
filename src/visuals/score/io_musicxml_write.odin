package score

import "../theory"
import "core:fmt"
import "core:os"
import "core:strings"

@(private = "file")
lcm_i64 :: proc(a, b: i64) -> i64 {
	if a <= 0 {
		return b
	}
	if b <= 0 {
		return a
	}
	return (a / theory.gcd(a, b)) * b
}

@(private = "file")
compute_part_divisions :: proc(part: ^Part) -> i64 {
	// Divisions are per quarter note (1/4 of a whole note).
	// For whole-note rational num/den, quarter-note units = (4 * num) / den.
	divs: i64 = 64
	for &staff in part.staves {
		for &sm in staff.measures {
			for &v in sm.voices {
				for &e in v.entries {
					if e.is_grace || e.duration.den <= 0 {
						continue
					}
					d := i64(e.duration.den)
					g := theory.gcd(i64(4), d)
					need := d / g
					next := lcm_i64(divs, need)
					if next <= 15360 {
						divs = next
					}
				}
			}
		}
		for dm in staff.dynamics {
			if dm.start_beat.den > 0 {
				need := i64(dm.start_beat.den) / theory.gcd(i64(4), i64(dm.start_beat.den))
				if next := lcm_i64(divs, need); next <= 15360 {
					divs = next
				}
			}
			if dm.end_beat.den > 0 {
				need := i64(dm.end_beat.den) / theory.gcd(i64(4), i64(dm.end_beat.den))
				if next := lcm_i64(divs, need); next <= 15360 {
					divs = next
				}
			}
		}
	}
	return max(i64(1), divs)
}

@(private = "file")
rational_to_divisions :: proc(r: theory.Rational, divisions: i64) -> i64 {
	if r.num <= 0 || r.den <= 0 {
		return 0
	}
	num := i64(r.num) * 4 * divisions
	den := i64(r.den)
	return max(i64(0), (num + den / 2) / den)
}

@(private = "file")
write_musicxml_clef :: proc(b: ^strings.Builder, clef: theory.Clef, staff_num: int, has_multi_staves: bool) {
	if has_multi_staves {
		fmt.sbprintf(b, "        <clef number=\"%d\">\n", staff_num)
	}
	else {
		strings.write_string(b, "        <clef>\n")
	}
	switch clef {
	case .Treble:
		strings.write_string(b, "          <sign>G</sign>\n          <line>2</line>\n")
	case .Treble_8vb:
		strings.write_string(
			b,
			"          <sign>G</sign>\n          <line>2</line>\n          <clef-octave-change>-1</clef-octave-change>\n",
		)
	case .Bass:
		strings.write_string(b, "          <sign>F</sign>\n          <line>4</line>\n")
	case .Alto:
		strings.write_string(b, "          <sign>C</sign>\n          <line>3</line>\n")
	case .Tenor:
		strings.write_string(b, "          <sign>C</sign>\n          <line>4</line>\n")
	case .Percussion:
		strings.write_string(b, "          <sign>percussion</sign>\n          <line>2</line>\n")
	}
	strings.write_string(b, "        </clef>\n")
}

@(private = "file")
write_musicxml_barline :: proc(b: ^strings.Builder, loc: string, style: theory.Barline_Style) {
	if style == .Single_Thin {
		return
	}
	fmt.sbprintf(b, "      <barline location=\"%s\">\n", loc)
	#partial switch style {
	case .Single_Thick:
		strings.write_string(b, "        <bar-style>heavy</bar-style>\n")
	case .Double_Thin:
		strings.write_string(b, "        <bar-style>light-light</bar-style>\n")
	case .Final:
		strings.write_string(b, "        <bar-style>light-heavy</bar-style>\n")
	case .Double_Thick:
		strings.write_string(b, "        <bar-style>heavy-heavy</bar-style>\n")
	case .Dashed:
		strings.write_string(b, "        <bar-style>dashed</bar-style>\n")
	case .Invisible:
		strings.write_string(b, "        <bar-style>none</bar-style>\n")
	case .Repeat_Start:
		strings.write_string(b, "        <bar-style>heavy-light</bar-style>\n")
		strings.write_string(b, "        <repeat direction=\"forward\"/>\n")
	case .Repeat_End:
		strings.write_string(b, "        <bar-style>light-heavy</bar-style>\n")
		strings.write_string(b, "        <repeat direction=\"backward\"/>\n")
	case .Repeat_Both:
		if loc == "left" {
			strings.write_string(b, "        <bar-style>heavy-light</bar-style>\n")
			strings.write_string(b, "        <repeat direction=\"forward\"/>\n")
		}
		else {
			strings.write_string(b, "        <bar-style>light-heavy</bar-style>\n")
			strings.write_string(b, "        <repeat direction=\"backward\"/>\n")
		}
	}
	strings.write_string(b, "      </barline>\n")
}

@(private = "file")
write_musicxml_articulations :: proc(b: ^strings.Builder, kind: theory.Articulation_Kind) {
	if kind == .None {
		return
	}
	if kind == .Down_Bow || kind == .Up_Bow {
		strings.write_string(b, "          <technical>\n")
		if kind == .Down_Bow {
			strings.write_string(b, "            <down-bow/>\n")
		}
		else {
			strings.write_string(b, "            <up-bow/>\n")
		}
		strings.write_string(b, "          </technical>\n")
		return
	}
	strings.write_string(b, "          <articulations>\n")
	#partial switch kind {
	case .Staccato:
		strings.write_string(b, "            <staccato/>\n")
	case .Staccatissimo:
		strings.write_string(b, "            <staccatissimo/>\n")
	case .Tenuto:
		strings.write_string(b, "            <tenuto/>\n")
	case .Accent:
		strings.write_string(b, "            <accent/>\n")
	case .Marcato:
		strings.write_string(b, "            <strong-accent/>\n")
	case .Tenuto_Staccato:
		strings.write_string(b, "            <tenuto/>\n            <staccato/>\n")
	case .Accent_Staccato:
		strings.write_string(b, "            <accent/>\n            <staccato/>\n")
	case .Marcato_Staccato:
		strings.write_string(b, "            <strong-accent/>\n            <staccato/>\n")
	case .Tenuto_Accent:
		strings.write_string(b, "            <tenuto/>\n            <accent/>\n")
	case .Marcato_Tenuto:
		strings.write_string(b, "            <strong-accent/>\n            <tenuto/>\n")
	}
	strings.write_string(b, "          </articulations>\n")
}

@(private = "file")
write_musicxml_cursor_move :: proc(b: ^strings.Builder, cur_divs: ^i64, target_divs: i64) {
	if target_divs < cur_divs^ {
		fmt.sbprintf(
			b,
			"      <backup>\n        <duration>%d</duration>\n      </backup>\n",
			cur_divs^ - target_divs,
		)
		cur_divs^ = target_divs
	}
	else if target_divs > cur_divs^ {
		fmt.sbprintf(
			b,
			"      <forward>\n        <duration>%d</duration>\n      </forward>\n",
			target_divs - cur_divs^,
		)
		cur_divs^ = target_divs
	}
}

export_musicxml :: proc(s: ^Score, path: string) -> bool {
	total_bars := measure_count(s)
	if len(s.parts) == 0 || total_bars <= 0 {
		return false
	}

	b := strings.builder_make()
	defer strings.builder_destroy(&b)

	strings.write_string(&b, "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n")
	strings.write_string(
		&b,
		"<!DOCTYPE score-partwise PUBLIC \"-//Recordare//DTD MusicXML 4.0 Partwise//EN\" \"http://www.musicxml.org/dtds/partwise.dtd\">\n",
	)
	strings.write_string(&b, "<score-partwise version=\"4.0\">\n")

	if len(s.title) > 0 || len(s.subtitle) > 0 {
		strings.write_string(&b, "  <work>\n")
		if len(s.title) > 0 {
			strings.write_string(&b, "    <work-title>")
			write_xml_escaped(&b, s.title)
			strings.write_string(&b, "</work-title>\n")
		}
		if len(s.subtitle) > 0 {
			strings.write_string(&b, "    <work-subtitle>")
			write_xml_escaped(&b, s.subtitle)
			strings.write_string(&b, "</work-subtitle>\n")
		}
		strings.write_string(&b, "  </work>\n")
	}

	strings.write_string(&b, "  <identification>\n")
	if len(s.composer) > 0 {
		strings.write_string(&b, "    <creator type=\"composer\">")
		write_xml_escaped(&b, s.composer)
		strings.write_string(&b, "</creator>\n")
	}
	strings.write_string(
		&b,
		"    <encoding>\n      <software>Prelude</software>\n    </encoding>\n",
	)
	strings.write_string(&b, "  </identification>\n")

	space_pt := s.page.staff_space_pt > 0.0 ? s.page.staff_space_pt : 6.0
	pt_per_tenth := space_pt / 10.0
	staff_mm := (space_pt * 4.0) * (25.4 / 72.0)
	strings.write_string(&b, "  <defaults>\n")
	fmt.sbprintf(
		&b,
		"    <scaling>\n      <millimeters>%.4f</millimeters>\n      <tenths>40</tenths>\n    </scaling>\n",
		staff_mm,
	)
	strings.write_string(&b, "    <page-layout>\n")
	fmt.sbprintf(&b, "      <page-height>%.2f</page-height>\n", s.page.height_pt / pt_per_tenth)
	fmt.sbprintf(&b, "      <page-width>%.2f</page-width>\n", s.page.width_pt / pt_per_tenth)
	strings.write_string(&b, "      <page-margins type=\"both\">\n")
	fmt.sbprintf(
		&b,
		"        <left-margin>%.2f</left-margin>\n",
		s.page.margin_left / pt_per_tenth,
	)
	fmt.sbprintf(
		&b,
		"        <right-margin>%.2f</right-margin>\n",
		s.page.margin_right / pt_per_tenth,
	)
	fmt.sbprintf(&b, "        <top-margin>%.2f</top-margin>\n", s.page.margin_top / pt_per_tenth)
	fmt.sbprintf(
		&b,
		"        <bottom-margin>%.2f</bottom-margin>\n",
		s.page.margin_bottom / pt_per_tenth,
	)
	strings.write_string(&b, "      </page-margins>\n    </page-layout>\n  </defaults>\n")

	// <part-list>
	strings.write_string(&b, "  <part-list>\n")
	next_ch := 1
	for &part, p_idx in s.parts {
		if next_ch == 10 {
			next_ch = 11
		}
		midi_ch := next_ch <= 16 ? next_ch : 1
		next_ch += 1

		pname := len(part.name) > 0 ? part.name : "Part"
		abbr_buf: [32]u8
		abbr := len(part.abbr) > 0 ? part.abbr : theory.abbreviate_part_name(pname, abbr_buf[:])
		gm_prog := int(sound_to_gm_program(part.sound, pname)) + 1

		fmt.sbprintf(&b, "    <score-part id=\"P%d\">\n", p_idx + 1)
		strings.write_string(&b, "      <part-name>")
		write_xml_escaped(&b, pname)
		strings.write_string(&b, "</part-name>\n")
		if len(abbr) > 0 {
			strings.write_string(&b, "      <part-abbreviation>")
			write_xml_escaped(&b, abbr)
			strings.write_string(&b, "</part-abbreviation>\n")
		}
		fmt.sbprintf(&b, "      <score-instrument id=\"P%d-I1\">\n", p_idx + 1)
		strings.write_string(&b, "        <instrument-name>")
		write_xml_escaped(&b, pname)
		strings.write_string(&b, "</instrument-name>\n")
		strings.write_string(&b, "      </score-instrument>\n")
		fmt.sbprintf(&b, "      <midi-instrument id=\"P%d-I1\">\n", p_idx + 1)
		fmt.sbprintf(&b, "        <midi-channel>%d</midi-channel>\n", midi_ch)
		fmt.sbprintf(&b, "        <midi-program>%d</midi-program>\n", gm_prog)
		strings.write_string(&b, "      </midi-instrument>\n")
		strings.write_string(&b, "    </score-part>\n")
	}
	strings.write_string(&b, "  </part-list>\n")

	step_letters := [theory.Step]string {
		.C = "C",
		.D = "D",
		.E = "E",
		.F = "F",
		.G = "G",
		.A = "A",
		.B = "B",
	}

	// <part> elements
	for &part, p_idx in s.parts {
		fmt.sbprintf(&b, "  <part id=\"P%d\">\n", p_idx + 1)
		divisions := compute_part_divisions(&part)
		st_count := len(part.staves)
		has_multi_staves := st_count > 1

		// Pre-track ongoing hyphenated lyric state per (staff, voice, verse) across measures
	MAX_EXPORT_STAVES :: 8
	MAX_EXPORT_VOICES :: 8
	prev_lyric_hyphen: [MAX_EXPORT_STAVES][MAX_EXPORT_VOICES][theory.MAX_LYRIC_VERSES]bool

	for m_idx in 0 ..< total_bars {
			fmt.sbprintf(&b, "    <measure number=\"%d\">\n", m_idx + 1)
			meta := measure_meta_at(s, m_idx)
			prev_meta := m_idx > 0 ? measure_meta_at(s, m_idx - 1) : theory.Measure_Meta{}
			d_to_w, c_to_w, written_key := theory.effective_transposition(
				part.transpose,
				meta.key_sig,
				true,
			)
			_, _, prev_written_key := theory.effective_transposition(
				part.transpose,
				prev_meta.key_sig,
				true,
			)

			if m_idx > 0 && m_idx < len(s.breaks) && s.breaks[m_idx] == .Force_Next {
				strings.write_string(&b, "      <print new-system=\"yes\"/>\n")
			}

			// Left barline (opening barline or forward repeat from previous barline)
			if m_idx == 0 && s.start_barline != .Single_Thin {
				write_musicxml_barline(&b, "left", s.start_barline)
			}
			else if m_idx > 0 {
				prev_rb := barline_style_at(s, m_idx - 1)
				if prev_rb == .Repeat_Start || prev_rb == .Repeat_Both {
					write_musicxml_barline(&b, "left", .Repeat_Start)
				}
			}

			need_key := m_idx == 0 || written_key != prev_written_key
			need_time := m_idx == 0 || meta.time_sig != prev_meta.time_sig
			if m_idx == 0 || need_key || need_time {
				strings.write_string(&b, "      <attributes>\n")
				if m_idx == 0 {
					fmt.sbprintf(&b, "        <divisions>%d</divisions>\n", divisions)
				}
				if need_key {
					fmt.sbprintf(
						&b,
						"        <key>\n          <fifths>%d</fifths>\n        </key>\n",
						written_key,
					)
				}
				if need_time {
					ts := meta.time_sig.num > 0 && meta.time_sig.den > 0 ? meta.time_sig : theory.Rational{4, 4}
					fmt.sbprintf(
						&b,
						"        <time>\n          <beats>%d</beats>\n          <beat-type>%d</beat-type>\n        </time>\n",
						ts.num,
						ts.den,
					)
				}
				if m_idx == 0 {
					if has_multi_staves {
						fmt.sbprintf(&b, "        <staves>%d</staves>\n", st_count)
					}
					for &staff, st_i in part.staves {
						write_musicxml_clef(&b, staff.clef, st_i + 1, has_multi_staves)
					}
					if part.transpose != {} {
						tr_d := int(part.transpose.diatonic)
						tr_c := int(part.transpose.chromatic)
						oct_chg := 0
						for tr_c >= 12 && tr_d >= 7 {
							oct_chg += 1
							tr_c -= 12
							tr_d -= 7
						}
						for tr_c <= -12 && tr_d <= -7 {
							oct_chg -= 1
							tr_c += 12
							tr_d += 7
						}
						strings.write_string(&b, "        <transpose>\n")
						fmt.sbprintf(&b, "          <diatonic>%d</diatonic>\n", tr_d)
						fmt.sbprintf(&b, "          <chromatic>%d</chromatic>\n", tr_c)
						if oct_chg != 0 {
							fmt.sbprintf(&b, "          <octave-change>%d</octave-change>\n", oct_chg)
						}
						strings.write_string(&b, "        </transpose>\n")
					}
				}
				strings.write_string(&b, "      </attributes>\n")
			}

			// Emit score rehearsal mark on top part
			if p_idx == 0 {
				if rm_idx, has_rm := find_rehearsal_mark_at_measure(s, m_idx); has_rm {
					reh_buf: [32]u8
					rtxt := format_rehearsal_mark_text(s, rm_idx, reh_buf[:])
					if len(rtxt) > 0 {
						strings.write_string(&b, "      <direction placement=\"above\">\n")
						strings.write_string(
							&b,
							"        <direction-type>\n          <rehearsal enclosure=\"square\" font-weight=\"bold\">",
						)
						write_xml_escaped(&b, rtxt)
						strings.write_string(&b, "</rehearsal>\n        </direction-type>\n")
						if has_multi_staves {
							strings.write_string(&b, "        <staff>1</staff>\n")
						}
						strings.write_string(&b, "      </direction>\n")
					}
				}
			}

			// Emit score tempo on top part
			if p_idx == 0 && measure_has_visible_tempo_mark(s, m_idx) {
				bpm := theory.clamp_tempo_bpm(meta.tempo_bpm)
				strings.write_string(&b, "      <direction placement=\"above\">\n")
				strings.write_string(&b, "        <direction-type>\n")
				strings.write_string(&b, "          <metronome>\n")
				strings.write_string(&b, "            <beat-unit>quarter</beat-unit>\n")
				fmt.sbprintf(&b, "            <per-minute>%g</per-minute>\n", bpm)
				strings.write_string(&b, "          </metronome>\n")
				strings.write_string(&b, "        </direction-type>\n")
				if has_multi_staves {
					strings.write_string(&b, "        <staff>1</staff>\n")
				}
				fmt.sbprintf(&b, "        <sound tempo=\"%g\"/>\n", bpm)
				strings.write_string(&b, "      </direction>\n")
			}

			cur_divs: i64 = 0
			cap := theory.measure_capacity(meta)
			cap_divs := rational_to_divisions(cap, divisions)

			for &staff, st_i in part.staves {
				staff_num := st_i + 1

				// Emit staff-attached dynamics, wedges, and staff texts in chronological order
				for dm, dm_idx in staff.dynamics {
					if dm.kind == .None {
						continue
					}
					wedge_num := (dm_idx % 6) + 1
					if dm.start_measure == m_idx {
						target_d := rational_to_divisions(dm.start_beat, divisions)
						write_musicxml_cursor_move(&b, &cur_divs, target_d)
						if theory.dynamic_is_hairpin(dm.kind) {
							wtype := dm.kind == .Hairpin_Cresc ? "crescendo" : "diminuendo"
							strings.write_string(&b, "      <direction placement=\"below\">\n")
							fmt.sbprintf(
								&b,
								"        <direction-type>\n          <wedge type=\"%s\" number=\"%d\"/>\n        </direction-type>\n",
								wtype,
								wedge_num,
							)
							if has_multi_staves {
								fmt.sbprintf(&b, "        <staff>%d</staff>\n", staff_num)
							}
							strings.write_string(&b, "      </direction>\n")
						}
						else if theory.dynamic_is_spanner(dm.kind) {
							wtxt := theory.dynamic_written_text(dm.kind)
							strings.write_string(&b, "      <direction placement=\"below\">\n")
							strings.write_string(&b, "        <direction-type>\n          <words>")
							write_xml_escaped(&b, wtxt)
							strings.write_string(&b, "</words>\n        </direction-type>\n")
							if has_multi_staves {
								fmt.sbprintf(&b, "        <staff>%d</staff>\n", staff_num)
							}
							strings.write_string(&b, "      </direction>\n")
						}
						else {
							dtag := theory.dynamic_to_string(dm.kind)
							strings.write_string(&b, "      <direction placement=\"below\">\n")
							fmt.sbprintf(
								&b,
								"        <direction-type>\n          <dynamics>\n            <%s/>\n          </dynamics>\n        </direction-type>\n",
								dtag,
							)
							if has_multi_staves {
								fmt.sbprintf(&b, "        <staff>%d</staff>\n", staff_num)
							}
							strings.write_string(&b, "      </direction>\n")
						}
					}
					if theory.dynamic_is_hairpin(dm.kind) && dm.end_measure == m_idx {
						target_d := rational_to_divisions(dm.end_beat, divisions)
						write_musicxml_cursor_move(&b, &cur_divs, target_d)
						strings.write_string(&b, "      <direction placement=\"below\">\n")
						fmt.sbprintf(
							&b,
							"        <direction-type>\n          <wedge type=\"stop\" number=\"%d\"/>\n        </direction-type>\n",
							wedge_num,
						)
						if has_multi_staves {
							fmt.sbprintf(&b, "        <staff>%d</staff>\n", staff_num)
						}
						strings.write_string(&b, "      </direction>\n")
					}
				}

				for st_tx in staff.texts {
					if st_tx.measure != m_idx || len(st_tx.text) == 0 {
						continue
					}
					target_d := rational_to_divisions(st_tx.beat, divisions)
					write_musicxml_cursor_move(&b, &cur_divs, target_d)
					strings.write_string(&b, "      <direction placement=\"above\">\n")
					strings.write_string(&b, "        <direction-type>\n          <words>")
					write_xml_escaped(&b, st_tx.text)
					strings.write_string(&b, "</words>\n        </direction-type>\n")
					if has_multi_staves {
						fmt.sbprintf(&b, "        <staff>%d</staff>\n", staff_num)
					}
					strings.write_string(&b, "      </direction>\n")
				}

				// Emit voices for this staff
				has_entries := false
				if m_idx < len(staff.measures) {
					sm := &staff.measures[m_idx]
					for &v, v_idx in sm.voices {
						if len(v.entries) == 0 {
							continue
						}
						has_entries = true
						write_musicxml_cursor_move(&b, &cur_divs, 0)
						mxml_voice := st_i * 4 + v_idx + 1
						cur_beat := theory.Rational{0, 1}

						for &entry, e_idx in v.entries {
							eff_beat := voice_entry_effective_beat(v.entries[:], e_idx)
							kind, dots := theory.classify_duration(entry.duration)
							type_str := musicxml_kind_to_type(kind)
							dur_divs := entry.is_grace ? i64(0) : max(i64(1), rational_to_divisions(entry.duration, divisions))

							if len(entry.notes) == 0 {
								if entry.is_grace {
									continue
								}
								strings.write_string(&b, "      <note>\n")
								strings.write_string(&b, "        <rest/>\n")
								fmt.sbprintf(&b, "        <duration>%d</duration>\n", dur_divs)
								fmt.sbprintf(&b, "        <voice>%d</voice>\n", mxml_voice)
								fmt.sbprintf(&b, "        <type>%s</type>\n", type_str)
								for _ in 0 ..< dots {
									strings.write_string(&b, "        <dot/>\n")
								}
								if has_multi_staves {
									fmt.sbprintf(&b, "        <staff>%d</staff>\n", staff_num)
								}
								strings.write_string(&b, "      </note>\n")
								cur_divs += dur_divs
								cur_beat = theory.rational_add(cur_beat, entry.duration)
								continue
							}

							for note, n_idx in entry.notes {
								wp := theory.transpose_pitch(note.pitch, d_to_w, c_to_w)
								strings.write_string(&b, "      <note>\n")
								if entry.is_grace {
									if kind >= .Eighth {
										strings.write_string(&b, "        <grace slash=\"yes\"/>\n")
									}
									else {
										strings.write_string(&b, "        <grace/>\n")
									}
								}
								if n_idx > 0 {
									strings.write_string(&b, "        <chord/>\n")
								}
								if staff.clef == .Percussion {
									strings.write_string(&b, "        <unpitched>\n")
									fmt.sbprintf(
										&b,
										"          <display-step>%s</display-step>\n          <display-octave>%d</display-octave>\n",
										step_letters[wp.step],
										wp.octave,
									)
									strings.write_string(&b, "        </unpitched>\n")
								}
								else {
									strings.write_string(&b, "        <pitch>\n")
									fmt.sbprintf(&b, "          <step>%s</step>\n", step_letters[wp.step])
									if wp.alter != 0 {
										fmt.sbprintf(&b, "          <alter>%d</alter>\n", wp.alter)
									}
									fmt.sbprintf(&b, "          <octave>%d</octave>\n", wp.octave)
									strings.write_string(&b, "        </pitch>\n")
								}
								if !entry.is_grace {
									fmt.sbprintf(&b, "        <duration>%d</duration>\n", dur_divs)
								}
								if note.tie_end {
									strings.write_string(&b, "        <tie type=\"stop\"/>\n")
								}
								if note.tie_start {
									strings.write_string(&b, "        <tie type=\"start\"/>\n")
								}
								fmt.sbprintf(&b, "        <voice>%d</voice>\n", mxml_voice)
								fmt.sbprintf(&b, "        <type>%s</type>\n", type_str)
								for _ in 0 ..< dots {
									strings.write_string(&b, "        <dot/>\n")
								}
								if entry.stem_dir == .Up {
									strings.write_string(&b, "        <stem>up</stem>\n")
								}
								else if entry.stem_dir == .Down {
									strings.write_string(&b, "        <stem>down</stem>\n")
								}
								if note.harmonic {
									strings.write_string(&b, "        <notehead filled=\"no\">diamond</notehead>\n")
								}
								if has_multi_staves {
									fmt.sbprintf(&b, "        <staff>%d</staff>\n", staff_num)
								}

								// Collect notations (tied, slurs/glissando on primary note of voice 0, articulations, tremolo)
								has_phrase_not := false
								if v_idx == 0 && n_idx == 0 && !entry.is_grace {
									for pm in staff.phrases {
										if pm.kind == .None {
											continue
										}
										if (pm.start_measure == m_idx &&
											   theory.rational_cmp(pm.start_beat, eff_beat) == 0) ||
										   (pm.end_measure == m_idx &&
												   theory.rational_cmp(pm.end_beat, eff_beat) == 0) {
											has_phrase_not = true
											break
										}
									}
								}
								has_art_not := n_idx == 0 && entry.articulation != .None
								has_trem_not := n_idx == 0 && entry.tremolo >= 1 && entry.tremolo <= 3
								if note.tie_start ||
								   note.tie_end ||
								   has_phrase_not ||
								   has_art_not ||
								   has_trem_not {
									strings.write_string(&b, "        <notations>\n")
									if note.tie_end {
										strings.write_string(&b, "          <tied type=\"stop\"/>\n")
									}
									if note.tie_start {
										strings.write_string(&b, "          <tied type=\"start\"/>\n")
									}
									if has_phrase_not {
										for pm, pm_idx in staff.phrases {
											if pm.kind == .None {
												continue
											}
											pnum := (pm_idx % 6) + 1
											tag := pm.kind == .Portamento ? "glissando" : "slur"
											if pm.end_measure == m_idx &&
											   theory.rational_cmp(pm.end_beat, eff_beat) == 0 {
												fmt.sbprintf(
													&b,
													"          <%s type=\"stop\" number=\"%d\"/>\n",
													tag,
													pnum,
												)
											}
											if pm.start_measure == m_idx &&
											   theory.rational_cmp(pm.start_beat, eff_beat) == 0 {
												plc := ""
												if pm.kind == .Slur_Above {
													plc = " placement=\"above\""
												}
												else if pm.kind == .Slur_Below {
													plc = " placement=\"below\""
												}
												fmt.sbprintf(
													&b,
													"          <%s type=\"start\" number=\"%d\"%s/>\n",
													tag,
													pnum,
													plc,
												)
											}
										}
									}
									if has_art_not {
										write_musicxml_articulations(&b, entry.articulation)
									}
									if has_trem_not {
										fmt.sbprintf(
											&b,
											"          <ornaments>\n            <tremolo type=\"single\">%d</tremolo>\n          </ornaments>\n",
											int(entry.tremolo),
										)
									}
									strings.write_string(&b, "        </notations>\n")
								}
								if n_idx == 0 && !entry.is_grace && len(entry.lyrics) > 0 {
									st_slot := clamp(st_i, 0, MAX_EXPORT_STAVES - 1)
									v_slot := clamp(v_idx, 0, MAX_EXPORT_VOICES - 1)
									for syl in entry.lyrics {
										vr := clamp(int(syl.verse), 0, theory.MAX_LYRIC_VERSES - 1)
										if syl.link == .Melisma {
											fmt.sbprintf(
												&b,
												"        <lyric number=\"%d\">\n          <extend type=\"continue\"/>\n        </lyric>\n",
												vr + 1,
											)
											continue
										}
										if len(syl.text) == 0 {
											continue
										}
										was_hyph := prev_lyric_hyphen[st_slot][v_slot][vr]
										is_hyph := syl.link == .Hyphen
										syl_kind := "single"
										if !was_hyph && is_hyph {
											syl_kind = "begin"
										}
										else if was_hyph && is_hyph {
											syl_kind = "middle"
										}
										else if was_hyph && !is_hyph {
											syl_kind = "end"
										}
										prev_lyric_hyphen[st_slot][v_slot][vr] = is_hyph
										fmt.sbprintf(&b, "        <lyric number=\"%d\">\n", vr + 1)
										fmt.sbprintf(
											&b,
											"          <syllabic>%s</syllabic>\n          <text>",
											syl_kind,
										)
										write_xml_escaped(&b, syl.text)
										strings.write_string(&b, "</text>\n")
										if syl.link == .Extender {
											strings.write_string(
												&b,
												"          <extend type=\"start\"/>\n",
											)
										}
										strings.write_string(&b, "        </lyric>\n")
									}
								}
								strings.write_string(&b, "      </note>\n")
							}

							if !entry.is_grace {
								cur_divs += dur_divs
								cur_beat = theory.rational_add(cur_beat, entry.duration)
							}
						}
					}
				}

				if !has_entries && cap_divs > 0 {
					write_musicxml_cursor_move(&b, &cur_divs, 0)
					mxml_voice := st_i * 4 + 1
					strings.write_string(&b, "      <note>\n")
					strings.write_string(&b, "        <rest measure=\"yes\"/>\n")
					fmt.sbprintf(&b, "        <duration>%d</duration>\n", cap_divs)
					fmt.sbprintf(&b, "        <voice>%d</voice>\n", mxml_voice)
					if has_multi_staves {
						fmt.sbprintf(&b, "        <staff>%d</staff>\n", staff_num)
					}
					strings.write_string(&b, "      </note>\n")
					cur_divs += cap_divs
				}
			}

			// Right barline
			rb := barline_style_at(s, m_idx)
			if rb != .Single_Thin && rb != .Repeat_Start {
				write_musicxml_barline(&b, "right", rb)
			}

			strings.write_string(&b, "    </measure>\n")
		}

		strings.write_string(&b, "  </part>\n")
	}

	strings.write_string(&b, "</score-partwise>\n")
	return os.write_entire_file(path, b.buf[:]) == nil
}
