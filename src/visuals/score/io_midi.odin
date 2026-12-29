package score

import "../../shared"
import "../layer"
import "../theory"
import "core:fmt"
import "core:os"
import "core:slice"
import "core:strings"

MIDI_EXPORT_TPQ :: 480
MIDI_EXPORT_WHOLE_TICKS :: MIDI_EXPORT_TPQ * 4 // 1920 ticks per whole note
MIDI_QUANT_DEN :: 32 // 1/32 whole-note quantization grid

// ---------------------------------------------------------------------------
// Key-Aware MIDI Pitch Spelling & Gain/Velocity Mapping
// ---------------------------------------------------------------------------

@(private = "file")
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

@(private = "file")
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

@(private = "file")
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

@(private = "file")
read_u16be :: proc(data: []u8, pos: int) -> (u16, bool) {
	if pos < 0 || pos + 2 > len(data) {
		return 0, false
	}
	return (u16(data[pos]) << 8) | u16(data[pos + 1]), true
}

@(private = "file")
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

@(private = "file")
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

@(private = "file")
write_u16be :: proc(buf: ^[dynamic]u8, v: u16) {
	append(buf, u8((v >> 8) & 0xFF), u8(v & 0xFF))
}

@(private = "file")
write_u32be :: proc(buf: ^[dynamic]u8, v: u32) {
	append(buf, u8((v >> 24) & 0xFF), u8((v >> 16) & 0xFF), u8((v >> 8) & 0xFF), u8(v & 0xFF))
}

@(private = "file")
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

// ---------------------------------------------------------------------------
// MIDI Import
// ---------------------------------------------------------------------------

@(private = "file")
Raw_Midi_Note :: struct {
	start_tick: i64,
	end_tick:   i64,
	pitch:      u8,
	velocity:   u8,
	channel:    u8,
}

@(private = "file")
Midi_Tempo_Evt :: struct {
	tick: i64,
	bpm:  f32,
}

@(private = "file")
Midi_Time_Sig_Evt :: struct {
	tick: i64,
	ts:   theory.Rational,
}

@(private = "file")
Midi_Key_Sig_Evt :: struct {
	tick:   i64,
	fifths: i8,
}

@(private = "file")
Midi_Note_Stream :: struct {
	name:    string,
	channel: u8,
	program: int,
	notes:   [dynamic]Raw_Midi_Note,
}

@(private = "file")
Midi_Bar_Span :: struct {
	start_tick: i64,
	end_tick:   i64,
	meta:       theory.Measure_Meta,
	cap_units:  int, // capacity in 1/32 whole-note units
}

@(private = "file")
Quant_Slice :: struct {
	u_start:   int,
	u_end:     int,
	pitch:     theory.Pitch,
	velocity:  u8,
	tie_start: bool,
	tie_end:   bool,
}

@(private = "file")
Quant_Grace :: struct {
	u_beat: int,
	pitch:  theory.Pitch,
	order:  i64,
}

@(private = "file")
Quant_Chord :: struct {
	u_start:  int,
	u_end:    int,
	velocity: u8,
	notes:    [dynamic]theory.Note,
}

@(private = "file")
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

@(private = "file")
append_quantized_voice_rests :: proc(entries: ^[dynamic]theory.Entry, units: int) {
	if units <= 0 {
		return
	}
	dur := theory.rational_reduce({i32(units), MIDI_QUANT_DEN})
	theory.inject_remainder_rests(entries, len(entries^), dur)
}

@(private = "file")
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

@(private = "file")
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
	target_end := max(i64(1), max_end_tick)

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

// ---------------------------------------------------------------------------
// Standard MIDI File (Type 1) Export
// ---------------------------------------------------------------------------

@(private = "file")
Midi_Scheduled_Note :: struct {
	start_tick: i64,
	end_tick:   i64,
	pitch:      u8,
	velocity:   u8,
}

@(private = "file")
Midi_Track_Event :: struct {
	tick:  i64,
	is_on: bool,
	b0:    u8,
	b1:    u8,
	b2:    u8,
}

@(private = "file")
Midi_Pending_Tie :: struct {
	active:          bool,
	pitch:           theory.Pitch,
	start_tick:      i64,
	end_tick:        i64,
	abs_start_whole: f64,
	abs_end_whole:   f64,
	artic:           theory.Articulation_Kind,
}

@(private = "file")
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
			ts := theory.measure_capacity(meta)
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
