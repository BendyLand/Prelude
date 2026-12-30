package score

import "../../shared"
import "../layer"
import "../theory"
import "core:slice"
import "core:strings"

@(private = "package")
load_midi_bytes :: proc(data: []u8, path: string) -> (s: Score, ok: bool) {
	if len(data) < 14 ||
	   data[0] != 'M' ||
	   data[1] != 'T' ||
	   data[2] != 'h' ||
	   data[3] != 'd' {
		return {}, false
	}
	hdr_len, ok_hl := read_u32be(data, 4)
	fmt_type, ok_ft := read_u16be(data, 8)
	ntrks, ok_nt := read_u16be(data, 10)
	div_raw, ok_dv := read_u16be(data, 12)
	if !ok_hl || !ok_ft || !ok_nt || !ok_dv || hdr_len < 6 || ntrks == 0 {
		return {}, false
	}
	_ = fmt_type

	tpq := 480
	if (div_raw & 0x8000) == 0 {
		tpq = max(1, int(div_raw))
	}
	else {
		fps_neg := int(i8((div_raw >> 8) & 0xFF))
		fps := max(1, -fps_neg)
		tpf := max(1, int(div_raw & 0xFF))
		tpq = max(1, (fps * tpf) / 2)
	}

	tempos: [dynamic]Midi_Tempo_Evt
	time_sigs: [dynamic]Midi_Time_Sig_Evt
	key_sigs: [dynamic]Midi_Key_Sig_Evt
	streams: [dynamic]Midi_Note_Stream
	defer {
		delete(tempos)
		delete(time_sigs)
		delete(key_sigs)
		for &st in streams {
			delete(st.name)
			delete(st.notes)
		}
		delete(streams)
	}

	Active_On :: struct {
		active:     bool,
		start_tick: i64,
		velocity:   u8,
	}

	seq_title := ""
	seq_composer := ""
	defer {
		delete(seq_title)
		delete(seq_composer)
	}

	pos := 8 + int(hdr_len)
	max_end_tick: i64 = 0

	for trk_i in 0 ..< int(ntrks) {
		if pos + 8 > len(data) {
			break
		}
		chunk_id := string(data[pos:pos + 4])
		chunk_len, ok_cl := read_u32be(data, pos + 4)
		if !ok_cl {
			break
		}
		trk_start := pos + 8
		trk_end := min(len(data), trk_start + int(chunk_len))
		pos = trk_start + int(chunk_len)
		if chunk_id != "MTrk" || trk_end <= trk_start {
			continue
		}

		tpos := trk_start
		cur_tick: i64 = 0
		running_status: u8 = 0
		trk_name := ""
		defer delete(trk_name)

		ch_prog: [16]int
		for ci in 0 ..< 16 {
			ch_prog[ci] = -1
		}
		active_notes: [16][128]Active_On
		ch_notes: [16][dynamic]Raw_Midi_Note
		defer for ci in 0 ..< 16 {
			delete(ch_notes[ci])
		}

		for tpos < trk_end {
			delta, ok_d := read_vlq(data[:trk_end], &tpos)
			if !ok_d || tpos >= trk_end {
				break
			}
			cur_tick += max(i64(0), delta)

			status := data[tpos]
			if (status & 0x80) != 0 {
				tpos += 1
				if status < 0xF0 {
					running_status = status
				}
				else if status == 0xF0 || status == 0xF7 || status == 0xFF {
					running_status = 0
				}
			}
			else {
				if running_status == 0 {
					tpos += 1
					continue
				}
				status = running_status
			}

			if status == 0xFF {
				if tpos >= trk_end {
					break
				}
				meta_type := data[tpos]
				tpos += 1
				mlen, ok_ml := read_vlq(data[:trk_end], &tpos)
				if !ok_ml || mlen < 0 || tpos + int(mlen) > trk_end {
					break
				}
				mdata := data[tpos:tpos + int(mlen)]
				tpos += int(mlen)

				switch meta_type {
				case 0x03: // Sequence / Track Name
					txt := strings.trim_space(string(mdata))
					if len(txt) > 0 && len(trk_name) == 0 {
						trk_name = strings.clone(txt)
					}
				case 0x01, 0x02: // Text / Copyright
					txt := strings.trim_space(string(mdata))
					if len(seq_composer) == 0 && shared.contains_ci(txt, "composer:") {
						colon := strings.index_byte(txt, ':')
						if colon >= 0 && colon + 1 < len(txt) {
							seq_composer = strings.clone(strings.trim_space(txt[colon + 1:]))
						}
					}
				case 0x51: // Set Tempo
					if len(mdata) >= 3 {
						usec :=
							(u32(mdata[0]) << 16) | (u32(mdata[1]) << 8) | u32(mdata[2])
						if usec > 0 {
							bpm := theory.clamp_tempo_bpm(60_000_000.0 / f32(usec))
							append(&tempos, Midi_Tempo_Evt{tick = cur_tick, bpm = bpm})
						}
					}
				case 0x58: // Time Signature
					if len(mdata) >= 2 && mdata[0] > 0 && mdata[1] <= 5 {
						ts := theory.Rational {
							num = i32(clamp(int(mdata[0]), 1, 32)),
							den = i32(int(1) << uint(mdata[1])),
						}
						append(&time_sigs, Midi_Time_Sig_Evt{tick = cur_tick, ts = ts})
					}
				case 0x59: // Key Signature
					if len(mdata) >= 1 {
						sf := clamp(i8(mdata[0]), -7, 7)
						append(&key_sigs, Midi_Key_Sig_Evt{tick = cur_tick, fifths = sf})
					}
				case 0x2F: // End of Track
					tpos = trk_end
				}
				continue
			}

			if status == 0xF0 || status == 0xF7 {
				slen, ok_sl := read_vlq(data[:trk_end], &tpos)
				if !ok_sl || slen < 0 || tpos + int(slen) > trk_end {
					break
				}
				tpos += int(slen)
				continue
			}
			if status >= 0xF1 {
				// System common / realtime bytes
				if status == 0xF2 {
					tpos = min(trk_end, tpos + 2)
				}
				else if status == 0xF1 || status == 0xF3 {
					tpos = min(trk_end, tpos + 1)
				}
				continue
			}

			msg := status & 0xF0
			ch := status & 0x0F
			switch msg {
			case 0x80, 0x90:
				if tpos + 2 > trk_end {
					tpos = trk_end
					break
				}
				note_num := data[tpos] & 0x7F
				vel := data[tpos + 1] & 0x7F
				tpos += 2
				is_on := msg == 0x90 && vel > 0
				ao := &active_notes[ch][note_num]
				if is_on {
					if ao.active && cur_tick > ao.start_tick {
						append(
							&ch_notes[ch],
							Raw_Midi_Note {
								start_tick = ao.start_tick,
								end_tick   = cur_tick,
								pitch      = note_num,
								velocity   = ao.velocity,
								channel    = ch,
							},
						)
						max_end_tick = max(max_end_tick, cur_tick)
					}
					ao^ = {
						active     = true,
						start_tick = cur_tick,
						velocity   = vel,
					}
				}
				else if ao.active {
					end_t := max(ao.start_tick + 1, cur_tick)
					append(
						&ch_notes[ch],
						Raw_Midi_Note {
							start_tick = ao.start_tick,
							end_tick   = end_t,
							pitch      = note_num,
							velocity   = ao.velocity,
							channel    = ch,
						},
					)
					max_end_tick = max(max_end_tick, end_t)
					ao.active = false
				}
			case 0xA0, 0xB0, 0xE0:
				tpos = min(trk_end, tpos + 2)
			case 0xC0:
				if tpos < trk_end {
					prog := int(data[tpos] & 0x7F)
					tpos += 1
					if ch_prog[ch] < 0 {
						ch_prog[ch] = prog
					}
				}
			case 0xD0:
				tpos = min(trk_end, tpos + 1)
			}
		}

		// Close any dangling active notes at track end
		for ch_i in 0 ..< 16 {
			for p_i in 0 ..< 128 {
				ao := &active_notes[ch_i][p_i]
				if ao.active {
					end_t := max(ao.start_tick + i64(max(1, tpq / 4)), cur_tick)
					append(
						&ch_notes[ch_i],
						Raw_Midi_Note {
							start_tick = ao.start_tick,
							end_tick   = end_t,
							pitch      = u8(p_i),
							velocity   = ao.velocity,
							channel    = u8(ch_i),
						},
					)
					max_end_tick = max(max_end_tick, end_t)
					ao.active = false
				}
			}
		}

		active_ch_count := 0
		for ch_i in 0 ..< 16 {
			if len(ch_notes[ch_i]) > 0 {
				active_ch_count += 1
			}
		}

		if active_ch_count == 0 {
			if trk_i == 0 && len(trk_name) > 0 && len(seq_title) == 0 {
				seq_title = strings.clone(trk_name)
			}
			continue
		}

		// If track uses 1 channel (normal Format-1 track), emit 1 stream; if multi-channel (Format-0), split by channel
		for ch_i in 0 ..< 16 {
			if len(ch_notes[ch_i]) == 0 {
				continue
			}
			st := Midi_Note_Stream {
				channel = u8(ch_i),
				program = ch_prog[ch_i],
			}
			if active_ch_count == 1 && len(trk_name) > 0 {
				st.name = strings.clone(trk_name)
			}
			else if ch_prog[ch_i] >= 0 {
				_, gm_name := gm_program_to_sound(ch_prog[ch_i])
				st.name = strings.clone(gm_name)
			}
			else {
				st.name = strings.clone(len(trk_name) > 0 ? trk_name : "Part")
			}
			st.notes = ch_notes[ch_i]
			ch_notes[ch_i] = nil
			append(&streams, st)
		}
	}

	// Prefer pitched channels over GM Channel 10 percussion unless percussion is all that exists
	has_pitched_stream := false
	for &st in streams {
		if st.channel != 9 && len(st.notes) > 0 {
			has_pitched_stream = true
			break
		}
	}

	slice.sort_by(tempos[:], proc(a, b: Midi_Tempo_Evt) -> bool { return a.tick < b.tick })
	slice.sort_by(time_sigs[:], proc(a, b: Midi_Time_Sig_Evt) -> bool { return a.tick < b.tick })
	slice.sort_by(key_sigs[:], proc(a, b: Midi_Key_Sig_Evt) -> bool { return a.tick < b.tick })

	// Build measure timeline from tick 0 .. max_end_tick (or at least 1 measure)
	bars: [dynamic]Midi_Bar_Span
	defer delete(bars)

	cur_ts := theory.Rational{4, 4}
	cur_key: i8 = 0
	cur_bpm: f32 = len(tempos) > 0 ? 0.0 : shared.DEFAULT_BPM
	ts_i := 0
	ks_i := 0
	tm_i := 0
	cur_bar_tick: i64 = 0
	max_meta_tick: i64 = 0
	if len(time_sigs) > 0 {
		max_meta_tick = max(max_meta_tick, time_sigs[len(time_sigs) - 1].tick + 1)
	}
	if len(key_sigs) > 0 {
		max_meta_tick = max(max_meta_tick, key_sigs[len(key_sigs) - 1].tick + 1)
	}
	target_end := max(i64(1), max(max_end_tick, max_meta_tick))

	for cur_bar_tick < target_end && len(bars) < MAX_MEASURES {
		for ts_i < len(time_sigs) && time_sigs[ts_i].tick <= cur_bar_tick {
			cur_ts = time_sigs[ts_i].ts
			ts_i += 1
		}
		bar_ticks := max(
			i64(1),
			(i64(4 * tpq) * i64(cur_ts.num)) / i64(max(i32(1), cur_ts.den)),
		)
		next_bar_tick := cur_bar_tick + bar_ticks
		for ks_i < len(key_sigs) && key_sigs[ks_i].tick < cur_bar_tick + bar_ticks / 2 {
			cur_key = key_sigs[ks_i].fifths
			ks_i += 1
		}
		for tm_i < len(tempos) && tempos[tm_i].tick < next_bar_tick {
			cur_bpm = tempos[tm_i].bpm
			tm_i += 1
		}
		if cur_bpm <= 0.0 {
			cur_bpm = shared.DEFAULT_BPM
		}
		cap_u := max(
			1,
			int((i64(MIDI_QUANT_DEN) * i64(cur_ts.num)) / i64(max(i32(1), cur_ts.den))),
		)
		append(
			&bars,
			Midi_Bar_Span {
				start_tick = cur_bar_tick,
				end_tick = next_bar_tick,
				meta = {time_sig = cur_ts, key_sig = cur_key, tempo_bpm = cur_bpm},
				cap_units = cap_u,
			},
		)
		cur_bar_tick = next_bar_tick
	}

	if len(bars) == 0 {
		append(
			&bars,
			Midi_Bar_Span {
				start_tick = 0,
				end_tick   = i64(4 * tpq),
				meta       = {time_sig = {4, 4}, key_sig = 0, tempo_bpm = shared.DEFAULT_BPM},
				cap_units  = MIDI_QUANT_DEN,
			},
		)
	}

	s.version = FORMAT_VERSION
	s.title = len(seq_title) > 0 ? strings.clone(seq_title) : stem_to_default_title(path)
	s.subtitle = strings.clone("")
	s.composer = strings.clone(seq_composer)
	s.page = layer.default_page_setup()

	for &st in streams {
		if len(s.parts) >= MAX_PARTS {
			break
		}
		if has_pitched_stream && st.channel == 9 {
			continue
		}
		if len(st.notes) == 0 {
			continue
		}

		snd := theory.Sound_Kind.Auto
		fallback_name := "Part"
		if st.program >= 0 {
			snd, fallback_name = gm_program_to_sound(st.program)
		}
		pname := len(st.name) > 0 ? st.name : fallback_name
		if snd == .Auto {
			inst := shared.instrument_for_part_name(pname)
			#partial switch inst {
			case .Piano:
				snd = .Piano
			case .Harpsichord:
				snd = .Harpsichord
			case .Guitar:
				snd = .Guitar
			case .Harp:
				snd = .Harp
			case .Pizzicato:
				snd = .Pizzicato
			case .Mallet:
				snd = .Mallet
			case .Brass:
				snd = .Brass
			case .Flute:
				snd = .Flute
			case .Clarinet:
				snd = .Clarinet
			case .Oboe:
				snd = .Oboe
			case .Strings:
				snd = .Strings
			case .Choir:
				snd = .Choir
			}
		}

		// Compute pitch register for clef & grand-staff inference
		pitches := make([]int, len(st.notes))
		min_p := 127
		max_p := 0
		for n, ni in st.notes {
			pv := int(n.pitch)
			pitches[ni] = pv
			min_p = min(min_p, pv)
			max_p = max(max_p, pv)
		}
		slice.sort(pitches)
		median_p := pitches[len(pitches) / 2]
		delete(pitches)

		is_keyboard_like :=
			snd == .Piano ||
			snd == .Harpsichord ||
			snd == .Harp ||
			shared.contains_ci(pname, "piano") ||
			shared.contains_ci(pname, "keyboard") ||
			shared.contains_ci(pname, "harp")
		use_grand := is_keyboard_like && min_p <= 56 && max_p >= 64 && len(st.notes) >= 4

		part := Part {
			name      = strings.clone(pname),
			sound     = snd,
			transpose = theory.default_transposition_for_name(pname),
		}

		if use_grand {
			rh_notes: [dynamic]Raw_Midi_Note
			lh_notes: [dynamic]Raw_Midi_Note
			defer {
				delete(rh_notes)
				delete(lh_notes)
			}
			for n in st.notes {
				if n.pitch >= 60 {
					append(&rh_notes, n)
				}
				else {
					append(&lh_notes, n)
				}
			}
			treble := Staff {
				clef = .Treble,
			}
			bass := Staff {
				clef = .Bass,
			}
			for bm, m_i in bars {
				ensure_staff_measure(
					&treble,
					m_i,
					bm.meta.time_sig.num,
					bm.meta.time_sig.den,
					bm.meta.key_sig,
					bm.meta.tempo_bpm,
				)
				ensure_staff_measure(
					&bass,
					m_i,
					bm.meta.time_sig.num,
					bm.meta.time_sig.den,
					bm.meta.key_sig,
					bm.meta.tempo_bpm,
				)
			}
			populate_staff_from_midi_notes(&treble, rh_notes[:], bars[:], tpq, true)
			populate_staff_from_midi_notes(&bass, lh_notes[:], bars[:], tpq, false)
			sanitize_staff_ties(&treble)
			sanitize_staff_ties(&bass)
			sort_staff_dynamics(treble.dynamics[:])
			append(&part.staves, treble)
			append(&part.staves, bass)
		}
		else {
			clef := theory.Clef.Treble
			if part.transpose == theory.TRANSPOSITION_PRESETS[.Octave_Down] {
				// Written an octave higher than concert: Guitar (Treble) vs Double Bass (Bass)
				clef = (median_p + 12) < 55 ? .Bass : .Treble
			}
			else if shared.contains_ci(pname, "viola") {
				clef = .Alto
			}
			else if median_p < 55 {
				clef = .Bass
			}
			staff := Staff {
				clef = clef,
			}
			for bm, m_i in bars {
				ensure_staff_measure(
					&staff,
					m_i,
					bm.meta.time_sig.num,
					bm.meta.time_sig.den,
					bm.meta.key_sig,
					bm.meta.tempo_bpm,
				)
			}
			populate_staff_from_midi_notes(&staff, st.notes[:], bars[:], tpq, true)
			sanitize_staff_ties(&staff)
			sort_staff_dynamics(staff.dynamics[:])
			append(&part.staves, staff)
		}

		append(&s.parts, part)
	}

	// If MIDI file had zero notes across all tracks, create one empty Piano part so the file still opens cleanly
	if len(s.parts) == 0 {
		part := Part {
			name  = strings.clone("Piano"),
			sound = .Piano,
		}
		treble := Staff {
			clef = .Treble,
		}
		for bm, m_i in bars {
			ensure_staff_measure(
				&treble,
				m_i,
				bm.meta.time_sig.num,
				bm.meta.time_sig.den,
				bm.meta.key_sig,
				bm.meta.tempo_bpm,
			)
		}
		append(&part.staves, treble)
		append(&s.parts, part)
	}

	ensure_barlines_len(&s, len(bars))
	s.barlines[len(bars) - 1] = .Final
	return s, true
}
