package score

import "../theory"
import "core:slice"

// ---------------------------------------------------------------------------
// Key-Aware MIDI Pitch Spelling & Gain/Velocity Mapping
// ---------------------------------------------------------------------------
@(private = "package")
midi_note_to_pitch :: proc(midi_note: int, key_sig: i8) -> theory.Pitch {
	n := clamp(midi_note, 0, 127)
	pc := n %% 12

	// 1. Prefer an exact diatonic scale degree from the active key signature
	acc_state := theory.bar_accidentals_init(key_sig)
	key_alters := acc_state.active[4]
	for step in theory.Step {
		alt := int(key_alters[step])
		step_pc := (theory.STEP_SEMITONES[step] + alt) %% 12
		if step_pc == pc {
			oct := (n - alt - theory.STEP_SEMITONES[step]) / 12 - 1
			if oct >= 0 && oct <= 9 {
				p := theory.Pitch {
					step   = step,
					alter  = i8(alt),
					octave = i8(oct),
				}
				if theory.pitch_to_midi(p) == n {
					return p
				}
			}
		}
	}

	// 2. Chromatic accidentals outside the key signature: spell with sharps in sharp/neutral keys, flats in flat keys
	Spec :: struct {
		step:  theory.Step,
		alter: i8,
	}
	@(static, rodata)
	sharp_table := [12]Spec {
		0  = {.C, 0},
		1  = {.C, 1},
		2  = {.D, 0},
		3  = {.D, 1},
		4  = {.E, 0},
		5  = {.F, 0},
		6  = {.F, 1},
		7  = {.G, 0},
		8  = {.G, 1},
		9  = {.A, 0},
		10 = {.A, 1},
		11 = {.B, 0},
	}
	@(static, rodata)
	flat_table := [12]Spec {
		0  = {.C, 0},
		1  = {.D, -1},
		2  = {.D, 0},
		3  = {.E, -1},
		4  = {.E, 0},
		5  = {.F, 0},
		6  = {.G, -1},
		7  = {.G, 0},
		8  = {.A, -1},
		9  = {.A, 0},
		10 = {.B, -1},
		11 = {.B, 0},
	}
	@(static, rodata)
	c_neutral_table := [12]Spec {
		0  = {.C, 0},
		1  = {.C, 1},
		2  = {.D, 0},
		3  = {.E, -1},
		4  = {.E, 0},
		5  = {.F, 0},
		6  = {.F, 1},
		7  = {.G, 0},
		8  = {.G, 1},
		9  = {.A, 0},
		10 = {.B, -1},
		11 = {.B, 0},
	}

	chosen := c_neutral_table[pc]
	if key_sig > 0 {
		chosen = sharp_table[pc]
	}
	else if key_sig < 0 {
		chosen = flat_table[pc]
		if key_sig >= -2 && pc == 6 {
			// F# is the leading tone of G minor in 1-2 flat keys
			chosen = {.F, 1}
		}
	}

	oct := (n - int(chosen.alter) - theory.STEP_SEMITONES[chosen.step]) / 12 - 1
	return theory.Pitch {
		step   = chosen.step,
		alter  = chosen.alter,
		octave = i8(clamp(oct, 0, 9)),
	}
}

@(private = "package")
gain_mul_to_midi_velocity :: proc(mul: f32, artic: theory.Articulation_Kind) -> u8 {
	// Piecewise-linear map matching dynamic_gain_mul levels:
	// ppp(0.22)->20, pp(0.36)->34, p(0.54)->50, mp(0.76)->66, mf(1.00)->80, f(1.32)->98, ff(1.68)->112, fff(2.05)->124
	vel: f32
	if mul <= 0.36 {
		t := clamp((mul - 0.22) / 0.14, 0.0, 1.0)
		vel = 20.0 + t * 14.0
	}
	else if mul <= 0.54 {
		t := (mul - 0.36) / 0.18
		vel = 34.0 + t * 16.0
	}
	else if mul <= 0.76 {
		t := (mul - 0.54) / 0.22
		vel = 50.0 + t * 16.0
	}
	else if mul <= 1.00 {
		t := (mul - 0.76) / 0.24
		vel = 66.0 + t * 14.0
	}
	else if mul <= 1.32 {
		t := (mul - 1.00) / 0.32
		vel = 80.0 + t * 18.0
	}
	else if mul <= 1.68 {
		t := (mul - 1.32) / 0.36
		vel = 98.0 + t * 14.0
	}
	else {
		t := clamp((mul - 1.68) / 0.37, 0.0, 1.0)
		vel = 112.0 + t * 12.0
	}

	#partial switch artic {
	case .Accent, .Accent_Staccato, .Tenuto_Accent:
		vel += 9.0
	case .Marcato, .Marcato_Staccato, .Marcato_Tenuto:
		vel += 13.0
	}
	return u8(clamp(int(vel + 0.5), 1, 127))
}

@(private = "package")
midi_velocity_to_dynamic :: proc(vel: u8) -> theory.Dynamic_Kind {
	switch {
	case vel < 27:
		return .PPP
	case vel < 42:
		return .PP
	case vel < 58:
		return .P
	case vel < 73:
		return .MP
	case vel < 90:
		return .MF
	case vel < 106:
		return .F
	case vel < 118:
		return .FF
	case:
		return .FFF
	}
}

// ---------------------------------------------------------------------------
// Binary Big-Endian & VLQ Helpers
// ---------------------------------------------------------------------------
@(private = "package")
read_u16be :: proc(data: []u8, pos: int) -> (u16, bool) {
	if pos < 0 || pos + 2 > len(data) {
		return 0, false
	}
	return (u16(data[pos]) << 8) | u16(data[pos + 1]), true
}

@(private = "package")
read_u32be :: proc(data: []u8, pos: int) -> (u32, bool) {
	if pos < 0 || pos + 4 > len(data) {
		return 0, false
	}
	return(
		(u32(data[pos]) << 24) |
		(u32(data[pos + 1]) << 16) |
		(u32(data[pos + 2]) << 8) |
		u32(data[pos + 3]) \
	),
		true
}

@(private = "package")
read_vlq :: proc(data: []u8, pos: ^int) -> (i64, bool) {
	if pos^ >= len(data) {
		return 0, false
	}
	val: i64 = 0
	for i in 0 ..< 4 {
		if pos^ >= len(data) {
			return 0, false
		}
		b := data[pos^]
		pos^ += 1
		val = (val << 7) | i64(b & 0x7F)
		if (b & 0x80) == 0 {
			return val, true
		}
		_ = i
	}
	return val, true
}

@(private = "package")
write_u16be :: proc(buf: ^[dynamic]u8, v: u16) {
	append(buf, u8((v >> 8) & 0xFF), u8(v & 0xFF))
}

@(private = "package")
write_u32be :: proc(buf: ^[dynamic]u8, v: u32) {
	append(buf, u8((v >> 24) & 0xFF), u8((v >> 16) & 0xFF), u8((v >> 8) & 0xFF), u8(v & 0xFF))
}

@(private = "package")
write_vlq :: proc(buf: ^[dynamic]u8, val: i64) {
	v := max(i64(0), val)
	tmp: [5]u8
	tmp[0] = u8(v & 0x7F)
	cnt := 1
	v >>= 7
	for v > 0 && cnt < len(tmp) {
		tmp[cnt] = u8((v & 0x7F) | 0x80)
		cnt += 1
		v >>= 7
	}
	for i := cnt - 1; i >= 0; i -= 1 {
		append(buf, tmp[i])
	}
}

@(private = "package")
decompose_grid_units :: proc(units: int) -> (pieces: [8]int, count: int) {
	@(static, rodata)
	std_units := [10]int{32, 24, 16, 12, 8, 6, 4, 3, 2, 1}
	rem := max(0, units)
	for rem > 0 && count < len(pieces) {
		picked := 1
		for u in std_units {
			if u <= rem {
				picked = u
				break
			}
		}
		pieces[count] = picked
		count += 1
		rem -= picked
	}
	return
}

@(private = "package")
append_quantized_voice_rests :: proc(entries: ^[dynamic]theory.Entry, units: int) {
	if units <= 0 {
		return
	}
	dur := theory.rational_reduce({i32(units), MIDI_QUANT_DEN})
	theory.inject_remainder_rests(entries, len(entries^), dur)
}

@(private = "package")
append_quantized_chord :: proc(
	entries: ^[dynamic]theory.Entry,
	qc: ^Quant_Chord,
	graces: []Quant_Grace,
	graces_used: []bool,
) {
	// Emit any `.Next`-anchored grace notes sitting at `qc.u_start`
	for g, gi in graces {
		if !graces_used[gi] && g.u_beat == qc.u_start && len(entries^) < MAX_VOICE_ENTRIES {
			ge := theory.Entry {
				duration     = {1, 8},
				is_grace     = true,
				grace_anchor = .Next,
				grace_beat   = theory.rational_reduce({i32(g.u_beat), MIDI_QUANT_DEN}),
			}
			append(&ge.notes, theory.Note{pitch = g.pitch})
			append(entries, ge)
			graces_used[gi] = true
		}
	}

	pieces, p_cnt := decompose_grid_units(qc.u_end - qc.u_start)
	for p_i in 0 ..< p_cnt {
		if len(entries^) >= MAX_VOICE_ENTRIES {
			break
		}
		dur := theory.rational_reduce({i32(pieces[p_i]), MIDI_QUANT_DEN})
		ne := theory.Entry {
			duration = dur,
		}
		for src_n in qc.notes {
			n := src_n
			if p_i > 0 {
				n.tie_end = true
			}
			if p_i + 1 < p_cnt {
				n.tie_start = true
			}
			append(&ne.notes, n)
		}
		theory.sort_chord_notes(ne.notes[:])
		append(entries, ne)
	}
}

@(private = "package")
populate_staff_from_midi_notes :: proc(
	staff: ^Staff,
	notes: []Raw_Midi_Note,
	bars: []Midi_Bar_Span,
	tpq: int,
	emit_dynamics: bool,
) {
	if len(bars) == 0 {
		return
	}
	num_bars := len(bars)
	whole_ticks := max(4, tpq * 4)
	grace_max_ticks := max(i64(2), i64(tpq) / 11) // ~43 ticks at 480 TPQ (< 32nd note = 60 ticks)

	// Sort raw notes chronologically
	sorted := make([]Raw_Midi_Note, len(notes))
	defer delete(sorted)
	copy(sorted, notes)
	slice.sort_by(sorted, proc(a, b: Raw_Midi_Note) -> bool {
		if a.start_tick != b.start_tick {
			return a.start_tick < b.start_tick
		}
		return a.pitch < b.pitch
	})

	is_grace_raw := make([]bool, len(sorted))
	metric_start := make([]i64, len(sorted))
	defer delete(is_grace_raw)
	defer delete(metric_start)
	for n, idx in sorted {
		metric_start[idx] = n.start_tick
	}

	// Detect short pre-beat ornamental grace notes immediately abutting a different-pitched principal note
	grace_tol := max(i64(4), grace_max_ticks / 2)
	for n, idx in sorted {
		raw_dur := n.end_tick - n.start_tick
		if raw_dur <= 0 || raw_dur > grace_max_ticks {
			continue
		}
		for j in idx + 1 ..< len(sorted) {
			next_n := sorted[j]
			gap := next_n.start_tick - n.end_tick
			if next_n.start_tick - n.start_tick > grace_max_ticks * 4 {
				break
			}
			if next_n.pitch != n.pitch &&
			   abs(gap) <= grace_tol &&
			   (next_n.end_tick - next_n.start_tick) > grace_max_ticks {
				is_grace_raw[idx] = true
				break
			}
		}
	}

	// Restore metric onset of principal notes/chords whose attacks were delayed by preceding `.Next` grace notes
	for idx in 0 ..< len(sorted) {
		if !is_grace_raw[idx] {
			continue
		}
		origin_t := metric_start[idx]
		g_end := sorted[idx].end_tick
		for j in idx + 1 ..< len(sorted) {
			if sorted[j].start_tick > g_end + grace_tol {
				break
			}
			if abs(sorted[j].start_tick - g_end) <= grace_tol {
				metric_start[j] = min(metric_start[j], origin_t)
				if is_grace_raw[j] {
					g_end = sorted[j].end_tick
				}
			}
		}
	}

	bar_slices := make([][dynamic]Quant_Slice, num_bars)
	bar_graces := make([][dynamic]Quant_Grace, num_bars)
	defer {
		for m in 0 ..< num_bars {
			delete(bar_slices[m])
			delete(bar_graces[m])
		}
		delete(bar_slices)
		delete(bar_graces)
	}

	find_bar_for_tick :: proc(bars: []Midi_Bar_Span, tick: i64) -> int {
		lo := 0
		hi := len(bars) - 1
		for lo <= hi {
			mid := (lo + hi) / 2
			if tick < bars[mid].start_tick {
				hi = mid - 1
			}
			else if tick >= bars[mid].end_tick {
				lo = mid + 1
			}
			else {
				return mid
			}
		}
		return clamp(lo, 0, len(bars) - 1)
	}

	for n, idx in sorted {
		if n.end_tick <= n.start_tick {
			continue
		}
		m0 := find_bar_for_tick(bars, n.start_tick)
		if n.start_tick >= bars[num_bars - 1].end_tick {
			continue
		}

		if is_grace_raw[idx] {
			bm := bars[m0]
			bar_t := max(i64(1), bm.end_tick - bm.start_tick)
			rel_t := clamp(n.end_tick - bm.start_tick, 0, bar_t)
			u_pos := int((rel_t * i64(bm.cap_units) + bar_t / 2) / bar_t)
			if u_pos >= bm.cap_units && m0 + 1 < num_bars {
				m0 += 1
				u_pos = 0
			}
			u_pos = clamp(u_pos, 0, bars[m0].cap_units - 1)
			append(
				&bar_graces[m0],
				Quant_Grace {
					u_beat = u_pos,
					pitch  = midi_note_to_pitch(int(n.pitch), bars[m0].meta.key_sig),
					order  = n.start_tick,
				},
			)
			continue
		}

		// Quantize start & end directly to the 1/32 whole-note grid so late onsets never push note ends across the next beat
		unit_ticks := max(i64(1), i64(whole_ticks) / MIDI_QUANT_DEN)
		eff_start_t := metric_start[idx]
		q_start_tick := ((eff_start_t + unit_ticks / 2) / unit_ticks) * unit_ticks
		q_end_tick := max(
			q_start_tick + unit_ticks,
			((n.end_tick + unit_ticks / 2) / unit_ticks) * unit_ticks,
		)

		cur_tick := max(i64(0), q_start_tick)
		first_seg := true
		for cur_tick < q_end_tick {
			bm_idx := find_bar_for_tick(bars, cur_tick)
			bm := bars[bm_idx]
			if cur_tick >= bm.end_tick {
				break
			}
			seg_end_tick := min(q_end_tick, bm.end_tick)
			bar_t := max(i64(1), bm.end_tick - bm.start_tick)
			u0 := clamp(
				int(((cur_tick - bm.start_tick) * i64(bm.cap_units) + bar_t / 2) / bar_t),
				0,
				bm.cap_units - 1,
			)
			u1 := clamp(
				int(((seg_end_tick - bm.start_tick) * i64(bm.cap_units) + bar_t / 2) / bar_t),
				u0 + 1,
				bm.cap_units,
			)
			has_more := seg_end_tick < q_end_tick && bm_idx + 1 < num_bars
			append(
				&bar_slices[bm_idx],
				Quant_Slice {
					u_start   = u0,
					u_end     = u1,
					pitch     = midi_note_to_pitch(int(n.pitch), bm.meta.key_sig),
					velocity  = n.velocity,
					tie_end   = !first_seg,
					tie_start = has_more,
				},
			)
			first_seg = false
			cur_tick = seg_end_tick
		}
	}

	// Check if velocities vary meaningfully across the staff before emitting dynamic marks
	has_varied_dynamics := false
	if emit_dynamics {
		first_dyn := theory.Dynamic_Kind.None
		for m in 0 ..< num_bars {
			for sl in bar_slices[m] {
				dk := midi_velocity_to_dynamic(sl.velocity)
				if first_dyn == .None {
					first_dyn = dk
					if dk != .MF {
						has_varied_dynamics = true
						break
					}
				}
				else if dk != first_dyn {
					has_varied_dynamics = true
					break
				}
			}
			if has_varied_dynamics {
				break
			}
		}
	}
	active_dyn := theory.Dynamic_Kind.None

	for m_idx in 0 ..< num_bars {
		bm := bars[m_idx]
		ensure_staff_measure(
			staff,
			m_idx,
			bm.meta.time_sig.num,
			bm.meta.time_sig.den,
			bm.meta.key_sig,
			bm.meta.tempo_bpm,
		)
		slices := bar_slices[m_idx][:]
		graces := bar_graces[m_idx][:]
		if len(slices) == 0 && len(graces) == 0 {
			continue
		}

		slice.sort_by(slices, proc(a, b: Quant_Slice) -> bool {
			if a.u_start != b.u_start {
				return a.u_start < b.u_start
			}
			if a.u_end != b.u_end {
				return a.u_end > b.u_end
			}
			return theory.pitch_to_midi(a.pitch) < theory.pitch_to_midi(b.pitch)
		})

		// Group simultaneous `(u_start, u_end)` slices into chords
		chords: [dynamic]Quant_Chord
		defer {
			for &qc in chords {
				delete(qc.notes)
			}
			delete(chords)
		}

		for sl in slices {
			merged := false
			if len(chords) > 0 {
				last := &chords[len(chords) - 1]
				if last.u_start == sl.u_start && last.u_end == sl.u_end {
					dup := false
					for en in last.notes {
						if en.pitch == sl.pitch {
							dup = true
							break
						}
					}
					if !dup {
						append(
							&last.notes,
							theory.Note {
								pitch     = sl.pitch,
								tie_start = sl.tie_start,
								tie_end   = sl.tie_end,
							},
						)
					}
					last.velocity = max(last.velocity, sl.velocity)
					merged = true
				}
			}
			if !merged {
				qc := Quant_Chord {
					u_start  = sl.u_start,
					u_end    = sl.u_end,
					velocity = sl.velocity,
				}
				append(
					&qc.notes,
					theory.Note {
						pitch     = sl.pitch,
						tie_start = sl.tie_start,
						tie_end   = sl.tie_end,
					},
				)
				append(&chords, qc)
			}
		}

		// Partition chords into up to 2 polyphonic voices per staff
		MAX_MIDI_VOICES :: 2
		voice_chords: [MAX_MIDI_VOICES][dynamic]int
		defer for vi in 0 ..< MAX_MIDI_VOICES {
			delete(voice_chords[vi])
		}
		voice_end: [MAX_MIDI_VOICES]int

		for qc, ci in chords {
			placed := false
			for vi in 0 ..< MAX_MIDI_VOICES {
				if qc.u_start >= voice_end[vi] {
					append(&voice_chords[vi], ci)
					voice_end[vi] = qc.u_end
					placed = true
					break
				}
			}
			if !placed {
				// Truncate previous chord in voice 0 so no note onset is dropped
				if len(voice_chords[0]) > 0 {
					prev_ci := voice_chords[0][len(voice_chords[0]) - 1]
					if chords[prev_ci].u_start < qc.u_start {
						chords[prev_ci].u_end = qc.u_start
						for &pn in chords[prev_ci].notes {
							pn.tie_start = false
						}
						append(&voice_chords[0], ci)
						voice_end[0] = qc.u_end
					}
					else {
						// Same onset, different duration when both voices busy: merge into previous chord
						for src_n in qc.notes {
							dup := false
							for en in chords[prev_ci].notes {
								if en.pitch == src_n.pitch {
									dup = true
									break
								}
							}
							if !dup {
								append(&chords[prev_ci].notes, src_n)
							}
						}
					}
				}
			}
		}

		graces_used := make([]bool, len(graces))
		defer delete(graces_used)

		sm := &staff.measures[m_idx]
		for vi in 0 ..< MAX_MIDI_VOICES {
			if len(voice_chords[vi]) == 0 && (vi > 0 || len(graces) == 0) {
				continue
			}
			for len(sm.voices) <= vi {
				append(&sm.voices, theory.Voice{})
			}
			cur_u := 0
			for ci in voice_chords[vi] {
				qc := &chords[ci]
				if qc.u_end <= qc.u_start {
					continue
				}
				if qc.u_start > cur_u {
					append_quantized_voice_rests(&sm.voices[vi].entries, qc.u_start - cur_u)
					cur_u = qc.u_start
				}
				if vi == 0 && has_varied_dynamics && !qc.notes[0].tie_end {
					dk := midi_velocity_to_dynamic(qc.velocity)
					if dk != active_dyn {
						beat := theory.rational_reduce({i32(qc.u_start), MIDI_QUANT_DEN})
						append(
							&staff.dynamics,
							theory.Dynamic_Mark {
								kind          = dk,
								start_measure = m_idx,
								start_beat    = beat,
								end_measure   = m_idx,
								end_beat      = beat,
							},
						)
						active_dyn = dk
					}
				}
				append_quantized_chord(&sm.voices[vi].entries, qc, graces, graces_used)
				cur_u = qc.u_end
			}

			// Any leftover grace notes in voice 0 (e.g. `.Prev` tail grace notes or unanchored)
			if vi == 0 {
				for g, gi in graces {
					if graces_used[gi] || len(sm.voices[0].entries) >= MAX_VOICE_ENTRIES {
						continue
					}
					has_prev := len(sm.voices[0].entries) > 0 && len(sm.voices[0].entries[len(sm.voices[0].entries) - 1].notes) > 0
					ge := theory.Entry {
						duration     = {1, 8},
						is_grace     = true,
						grace_anchor = has_prev ? .Prev : .None,
						grace_beat   = theory.rational_reduce({i32(g.u_beat), MIDI_QUANT_DEN}),
					}
					append(&ge.notes, theory.Note{pitch = g.pitch})
					append(&sm.voices[0].entries, ge)
					graces_used[gi] = true
				}
			}

			if cur_u > 0 && cur_u < bm.cap_units && len(sm.voices[vi].entries) > 0 {
				append_quantized_voice_rests(&sm.voices[vi].entries, bm.cap_units - cur_u)
			}
		}
	}
}

@(private = "package")
articulation_midi_gate_ratio :: proc "contextless" (kind: theory.Articulation_Kind) -> f64 {
	#partial switch kind {
	case .Staccatissimo:
		return 0.34
	case .Staccato, .Accent_Staccato, .Marcato_Staccato:
		return 0.52
	case .Tenuto_Staccato:
		return 0.74
	case .Marcato:
		return 0.85
	}
	return 1.0
}
