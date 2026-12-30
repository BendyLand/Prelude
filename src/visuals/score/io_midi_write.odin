package score

import "../theory"
import "core:os"
import "core:slice"
import "core:strings"

@(private = "file")
emit_midi_scheduled_note :: proc(
	out: ^[dynamic]Midi_Scheduled_Note,
	s: ^Score,
	part_idx, staff_idx: int,
	pitch: theory.Pitch,
	start_tick, end_tick: i64,
	abs_start_whole, abs_end_whole: f64,
	artic: theory.Articulation_Kind,
	apply_gate: bool,
) {
	if end_tick <= start_tick {
		return
	}
	midi_num := clamp(theory.pitch_to_midi(pitch), 0, 127)
	onset_mul, _, _, _, _, _, _ := evaluate_staff_note_dynamics(
		s,
		part_idx,
		staff_idx,
		abs_start_whole,
		abs_end_whole,
	)
	vel := gain_mul_to_midi_velocity(onset_mul, artic)

	eff_end := end_tick
	if apply_gate {
		gate := articulation_midi_gate_ratio(artic)
		if gate < 0.999 {
			gated_dur := max(i64(1), i64(f64(end_tick - start_tick) * gate + 0.5))
			eff_end = start_tick + gated_dur
		}
	}

	append(
		out,
		Midi_Scheduled_Note {
			start_tick = start_tick,
			end_tick   = max(start_tick + 1, eff_end),
			pitch      = u8(midi_num),
			velocity   = vel,
		},
	)
}

@(private = "file")
flush_midi_tie :: proc(
	t: ^Midi_Pending_Tie,
	out: ^[dynamic]Midi_Scheduled_Note,
	s: ^Score,
	part_idx, staff_idx: int,
) {
	if !t.active {
		return
	}
	emit_midi_scheduled_note(
		out,
		s,
		part_idx,
		staff_idx,
		t.pitch,
		t.start_tick,
		t.end_tick,
		t.abs_start_whole,
		t.abs_end_whole,
		t.artic,
		true,
	)
	t.active = false
}

export_midi :: proc(s: ^Score, path: string) -> bool {
	total_bars := measure_count(s)
	if len(s.parts) == 0 || total_bars <= 0 {
		return false
	}

	// Precompute measure tick offsets
	bar_start_ticks := make([]i64, total_bars)
	bar_dur_ticks := make([]i64, total_bars)
	defer {
		delete(bar_start_ticks)
		delete(bar_dur_ticks)
	}

	cur_bar_t: i64 = 0
	for m in 0 ..< total_bars {
		meta := measure_meta_at(s, m)
		cap := theory.measure_capacity(meta)
		dt := max(
			i64(1),
			(i64(MIDI_EXPORT_WHOLE_TICKS) * i64(cap.num)) / i64(max(i32(1), cap.den)),
		)
		bar_start_ticks[m] = cur_bar_t
		bar_dur_ticks[m] = dt
		cur_bar_t += dt
	}

	tracks: [dynamic][dynamic]u8
	defer {
		for &trk in tracks {
			delete(trk)
		}
		delete(tracks)
	}

	// -----------------------------------------------------------------------
	// Track 0: Conductor Track (Title, Composer, Tempo, Time Sig, Key Sig)
	// -----------------------------------------------------------------------
	{
		t0: [dynamic]u8
		last_tick: i64 = 0

		title_txt := len(s.title) > 0 ? s.title : "Prelude Score"
		write_vlq(&t0, 0)
		append(&t0, 0xFF, 0x03)
		write_vlq(&t0, i64(len(title_txt)))
		for i in 0 ..< len(title_txt) {
			append(&t0, title_txt[i])
		}

		if len(s.composer) > 0 {
			comp_buf := strings.builder_make()
			defer strings.builder_destroy(&comp_buf)
			strings.write_string(&comp_buf, "Composer: ")
			strings.write_string(&comp_buf, s.composer)
			ctxt := strings.to_string(comp_buf)
			write_vlq(&t0, 0)
			append(&t0, 0xFF, 0x01)
			write_vlq(&t0, i64(len(ctxt)))
			for i in 0 ..< len(ctxt) {
				append(&t0, ctxt[i])
			}
		}

		prev_ts := theory.Rational{}
		prev_key: i8 = 127
		prev_bpm: f32 = -1.0

		for m in 0 ..< total_bars {
			bt := bar_start_ticks[m]
			meta := measure_meta_at(s, m)
			ts := meta.time_sig
			if ts.num <= 0 || ts.den <= 0 {
				ts = {4, 4}
			}
			bpm := measure_effective_bpm(s, m)

			if m == 0 || ts != prev_ts {
				dd_pow: u8 = 2
				switch ts.den {
				case 1:
					dd_pow = 0
				case 2:
					dd_pow = 1
				case 4:
					dd_pow = 2
				case 8:
					dd_pow = 3
				case 16:
					dd_pow = 4
				case 32:
					dd_pow = 5
				}
				write_vlq(&t0, bt - last_tick)
				last_tick = bt
				append(&t0, 0xFF, 0x58, 0x04, u8(clamp(ts.num, 1, 127)), dd_pow, 24, 8)
				prev_ts = ts
			}

			if m == 0 || meta.key_sig != prev_key {
				write_vlq(&t0, bt - last_tick)
				last_tick = bt
				append(&t0, 0xFF, 0x59, 0x02, u8(clamp(meta.key_sig, -7, 7)), 0x00)
				prev_key = meta.key_sig
			}

			if m == 0 || abs(bpm - prev_bpm) >= 0.05 {
				usec := u32(clamp(int(60_000_000.0 / max(1.0, bpm) + 0.5), 1, 0xFFFFFF))
				write_vlq(&t0, bt - last_tick)
				last_tick = bt
				append(
					&t0,
					0xFF,
					0x51,
					0x03,
					u8((usec >> 16) & 0xFF),
					u8((usec >> 8) & 0xFF),
					u8(usec & 0xFF),
				)
				prev_bpm = bpm
			}
		}

		write_vlq(&t0, 0)
		append(&t0, 0xFF, 0x2F, 0x00)
		append(&tracks, t0)
	}

	// -----------------------------------------------------------------------
	// Tracks 1..N: One Track per Part
	// -----------------------------------------------------------------------
	next_ch: u8 = 0
	for &part, p_idx in s.parts {
		if next_ch == 9 {
			next_ch = 10
		}
		ch := next_ch < 16 ? next_ch : u8(p_idx % 9)
		next_ch += 1

		sched_notes: [dynamic]Midi_Scheduled_Note
		defer delete(sched_notes)

		for &staff, st_idx in part.staves {
			max_voices := 0
			for &sm in staff.measures {
				max_voices = max(max_voices, len(sm.voices))
			}

			for v_idx in 0 ..< max_voices {
				ties: [16]Midi_Pending_Tie

				for m_idx in 0 ..< total_bars {
					if m_idx >= len(staff.measures) || v_idx >= len(staff.measures[m_idx].voices) {
						for &t in ties {
							flush_midi_tie(&t, &sched_notes, s, p_idx, st_idx)
						}
						continue
					}

					sm := &staff.measures[m_idx]
					entries := sm.voices[v_idx].entries[:]
					e_cnt := min(len(entries), MAX_VOICE_ENTRIES)
					if e_cnt == 0 {
						for &t in ties {
							flush_midi_tie(&t, &sched_notes, s, p_idx, st_idx)
						}
						continue
					}

					b_start := bar_start_ticks[m_idx]
					bar_abs_w := staff_pos_to_whole(&staff, m_idx, {0, 1})

					nom_start: [MAX_VOICE_ENTRIES]i64
					nom_end: [MAX_VOICE_ENTRIES]i64
					eff_start: [MAX_VOICE_ENTRIES]i64
					eff_end: [MAX_VOICE_ENTRIES]i64
					g_ticks: [MAX_VOICE_ENTRIES]i64

					cur_off := theory.Rational{0, 1}
					for e_i in 0 ..< e_cnt {
						e := &entries[e_i]
						if e.is_grace {
							// Keep grace ornament ticks <= 36 so MIDI import cleanly re-detects grace notes
							g_ticks[e_i] = 30
							continue
						}
						next_off := theory.rational_add(cur_off, e.duration)
						if e.duration.num > 0 && e.duration.den > 0 {
							s_t :=
								b_start +
								(i64(MIDI_EXPORT_WHOLE_TICKS) * i64(cur_off.num)) /
									i64(max(i32(1), cur_off.den))
							e_t := max(
								s_t + 1,
								b_start +
									(i64(MIDI_EXPORT_WHOLE_TICKS) * i64(next_off.num)) /
										i64(max(i32(1), next_off.den)),
							)
							nom_start[e_i] = s_t
							nom_end[e_i] = e_t
							eff_start[e_i] = s_t
							eff_end[e_i] = e_t
						}
						cur_off = next_off
					}

					// `.Next` grace clusters steal from onset of principal note
					scan_i := 0
					for scan_i < e_cnt {
						if !entries[scan_i].is_grace || entries[scan_i].grace_anchor != .Next {
							scan_i += 1
							continue
						}
						g0 := scan_i
						g1 := scan_i
						for g1 + 1 < e_cnt &&
						    entries[g1 + 1].is_grace &&
						    entries[g1 + 1].grace_anchor == .Next {
							g1 += 1
						}
						scan_i = g1 + 1
						pr_i := g1 + 1
						if pr_i < e_cnt &&
						   !entries[pr_i].is_grace &&
						   len(entries[pr_i].notes) > 0 &&
						   eff_end[pr_i] > eff_start[pr_i] {
							p_span := eff_end[pr_i] - eff_start[pr_i]
							cnt_g := i64(g1 - g0 + 1)
							per_g := min(i64(30), max(i64(4), (p_span * 35) / (100 * cnt_g)))
							p_has_tie_end := false
							for np in entries[pr_i].notes {
								if np.tie_end {
									p_has_tie_end = true
									break
								}
							}
							ct := eff_start[pr_i]
							for k in g0 ..= g1 {
								eff_start[k] = ct
								eff_end[k] = ct + per_g
								ct += per_g
							}
							if !p_has_tie_end && ct < eff_end[pr_i] {
								eff_start[pr_i] = ct
							}
						}
					}

					// `.Prev` grace clusters steal from tail of preceding principal note
					scan_i = 0
					for scan_i < e_cnt {
						if !entries[scan_i].is_grace || entries[scan_i].grace_anchor != .Prev {
							scan_i += 1
							continue
						}
						g0 := scan_i
						g1 := scan_i
						for g1 + 1 < e_cnt &&
						    entries[g1 + 1].is_grace &&
						    entries[g1 + 1].grace_anchor == .Prev {
							g1 += 1
						}
						scan_i = g1 + 1
						pr_i := g0 - 1
						if pr_i >= 0 &&
						   !entries[pr_i].is_grace &&
						   len(entries[pr_i].notes) > 0 &&
						   eff_end[pr_i] > eff_start[pr_i] {
							p_span := eff_end[pr_i] - eff_start[pr_i]
							cnt_g := i64(g1 - g0 + 1)
							per_g := min(i64(30), max(i64(4), (p_span * 35) / (100 * cnt_g)))
							tot_g := per_g * cnt_g
							p_has_tie_start := false
							for np in entries[pr_i].notes {
								if np.tie_start {
									p_has_tie_start = true
									break
								}
							}
							tail_s :=
								eff_end[pr_i] > eff_start[pr_i] + tot_g ? (eff_end[pr_i] - tot_g) : (eff_start[pr_i] + 1)
							ct := tail_s
							for k in g0 ..= g1 {
								eff_start[k] = ct
								eff_end[k] = ct + per_g
								ct += per_g
							}
							if !p_has_tie_start && tail_s > eff_start[pr_i] {
								eff_end[pr_i] = tail_s
							}
						}
					}

					// Unanchored `.None` grace notes
					for e_i in 0 ..< e_cnt {
						e := &entries[e_i]
						if !e.is_grace || eff_end[e_i] > eff_start[e_i] {
							continue
						}
						eb := voice_entry_effective_beat(entries[:e_cnt], e_i)
						st :=
							b_start +
							(i64(MIDI_EXPORT_WHOLE_TICKS) * i64(eb.num)) /
								i64(max(i32(1), eb.den))
						eff_start[e_i] = st
						eff_end[e_i] = st + g_ticks[e_i]
					}

					for e_i in 0 ..< e_cnt {
						e := &entries[e_i]
						if e.is_grace {
							if len(e.notes) == 0 || eff_end[e_i] <= eff_start[e_i] {
								continue
							}
							gs := eff_start[e_i]
							ge := eff_end[e_i]
							abs_s := bar_abs_w + f64(gs - b_start) / f64(MIDI_EXPORT_WHOLE_TICKS)
							abs_e := bar_abs_w + f64(ge - b_start) / f64(MIDI_EXPORT_WHOLE_TICKS)
							for note in e.notes {
								emit_midi_scheduled_note(
									&sched_notes,
									s,
									p_idx,
									st_idx,
									note.pitch,
									gs,
									ge,
									abs_s,
									abs_e,
									e.articulation,
									false,
								)
							}
							continue
						}

						if nom_end[e_i] <= nom_start[e_i] {
							continue
						}
						for &t in ties {
							if t.active && t.end_tick != nom_start[e_i] {
								flush_midi_tie(&t, &sched_notes, s, p_idx, st_idx)
							}
						}
						if len(e.notes) == 0 {
							continue
						}

						abs_s :=
							bar_abs_w +
							f64(nom_start[e_i] - b_start) / f64(MIDI_EXPORT_WHOLE_TICKS)
						abs_e :=
							bar_abs_w + f64(nom_end[e_i] - b_start) / f64(MIDI_EXPORT_WHOLE_TICKS)
						ps := eff_start[e_i]
						pe := max(ps + 1, eff_end[e_i])

						for note in e.notes {
							if note.tie_end {
								matched := false
								for &t in ties {
									if t.active &&
									   t.pitch == note.pitch &&
									   t.end_tick == nom_start[e_i] {
										t.end_tick = note.tie_start ? nom_end[e_i] : pe
										t.abs_end_whole = abs_e
										if !note.tie_start {
											flush_midi_tie(&t, &sched_notes, s, p_idx, st_idx)
										}
										matched = true
										break
									}
								}
								if !matched {
									if note.tie_start {
										open_midi_tie(
											&ties,
											&sched_notes,
											s,
											p_idx,
											st_idx,
											note.pitch,
											ps,
											nom_end[e_i],
											abs_s,
											abs_e,
											e.articulation,
										)
									}
									else {
										emit_midi_scheduled_note(
											&sched_notes,
											s,
											p_idx,
											st_idx,
											note.pitch,
											ps,
											pe,
											abs_s,
											abs_e,
											e.articulation,
											true,
										)
									}
								}
							}
							else if note.tie_start {
								open_midi_tie(
									&ties,
									&sched_notes,
									s,
									p_idx,
									st_idx,
									note.pitch,
									ps,
									nom_end[e_i],
									abs_s,
									abs_e,
									e.articulation,
								)
							}
							else {
								emit_midi_scheduled_note(
									&sched_notes,
									s,
									p_idx,
									st_idx,
									note.pitch,
									ps,
									pe,
									abs_s,
									abs_e,
									e.articulation,
									true,
								)
							}
						}
					}
				}

				for &t in ties {
					flush_midi_tie(&t, &sched_notes, s, p_idx, st_idx)
				}
			}
		}

		// Prevent overlapping identical pitches on the same channel so Note-Offs never truncate overlapping voices
		slice.sort_by(sched_notes[:], proc(a, b: Midi_Scheduled_Note) -> bool {
			if a.start_tick != b.start_tick {
				return a.start_tick < b.start_tick
			}
			if a.pitch != b.pitch {
				return a.pitch < b.pitch
			}
			return a.end_tick < b.end_tick
		})
		for i in 0 ..< len(sched_notes) {
			for j in i + 1 ..< len(sched_notes) {
				if sched_notes[j].start_tick >= sched_notes[i].end_tick {
					break
				}
				if sched_notes[j].pitch == sched_notes[i].pitch {
					if sched_notes[j].start_tick > sched_notes[i].start_tick {
						sched_notes[i].end_tick = sched_notes[j].start_tick
					}
					else {
						// Unison duplicate at exact same start_tick: keep longer note
						sched_notes[i].end_tick = max(sched_notes[i].end_tick, sched_notes[j].end_tick)
						sched_notes[j].end_tick = sched_notes[j].start_tick
					}
				}
			}
		}

		evts: [dynamic]Midi_Track_Event
		defer delete(evts)
		for sn in sched_notes {
			if sn.end_tick <= sn.start_tick {
				continue
			}
			append(
				&evts,
				Midi_Track_Event {
					tick  = sn.start_tick,
					is_on = true,
					b0    = 0x90 | ch,
					b1    = sn.pitch,
					b2    = sn.velocity,
				},
				Midi_Track_Event {
					tick  = sn.end_tick,
					is_on = false,
					b0    = 0x80 | ch,
					b1    = sn.pitch,
					b2    = 0,
				},
			)
		}

		// Sort by tick, placing Note-Offs BEFORE Note-Ons at identical ticks
		slice.sort_by(evts[:], proc(a, b: Midi_Track_Event) -> bool {
			if a.tick != b.tick {
				return a.tick < b.tick
			}
			if a.is_on != b.is_on {
				return !a.is_on
			}
			return a.b1 < b.b1
		})

		trk: [dynamic]u8
		pname := len(part.name) > 0 ? part.name : "Part"
		write_vlq(&trk, 0)
		append(&trk, 0xFF, 0x03)
		write_vlq(&trk, i64(len(pname)))
		for i in 0 ..< len(pname) {
			append(&trk, pname[i])
		}

		gm_prog := sound_to_gm_program(part.sound, pname)
		write_vlq(&trk, 0)
		append(&trk, 0xC0 | ch, gm_prog & 0x7F)

		last_t: i64 = 0
		for ev in evts {
			dt := max(i64(0), ev.tick - last_t)
			write_vlq(&trk, dt)
			append(&trk, ev.b0, ev.b1, ev.b2)
			last_t = ev.tick
		}

		write_vlq(&trk, 0)
		append(&trk, 0xFF, 0x2F, 0x00)
		append(&tracks, trk)
	}

	// Assemble final SMF binary (`MThd` + `MTrk` chunks)
	out: [dynamic]u8
	defer delete(out)
	append(&out, 'M', 'T', 'h', 'd')
	write_u32be(&out, 6)
	write_u16be(&out, 1) // Format 1
	write_u16be(&out, u16(len(tracks)))
	write_u16be(&out, u16(MIDI_EXPORT_TPQ))

	for &trk in tracks {
		append(&out, 'M', 'T', 'r', 'k')
		write_u32be(&out, u32(len(trk)))
		append(&out, ..trk[:])
	}

	return os.write_entire_file(path, out[:]) == nil
}

@(private = "file")
open_midi_tie :: proc(
	ties: ^[16]Midi_Pending_Tie,
	out: ^[dynamic]Midi_Scheduled_Note,
	s: ^Score,
	part_idx, staff_idx: int,
	pitch: theory.Pitch,
	start_tick, end_tick: i64,
	abs_start_whole, abs_end_whole: f64,
	artic: theory.Articulation_Kind,
) {
	slot := -1
	for &t, i in ties {
		if !t.active {
			slot = i
			break
		}
	}
	if slot < 0 {
		flush_midi_tie(&ties[0], out, s, part_idx, staff_idx)
		slot = 0
	}
	ties[slot] = Midi_Pending_Tie {
		active          = true,
		pitch           = pitch,
		start_tick      = start_tick,
		end_tick        = end_tick,
		abs_start_whole = abs_start_whole,
		abs_end_whole   = abs_end_whole,
		artic           = artic,
	}
}
