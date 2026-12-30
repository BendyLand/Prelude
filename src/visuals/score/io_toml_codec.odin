package score

import "../theory"
import "../toml"
import "core:fmt"
import "core:strconv"
import "core:strings"

@(private = "package")
parse_voice_key :: proc(k: string) -> (int, bool) {
	s := k
	if len(s) > 0 && (s[0] == 'v' || s[0] == 'V') {
		s = s[1:]
	}
	num, ok := strconv.parse_int(s)
	if !ok || num < 1 {
		return 0, false
	}
	return num - 1, true
}

@(private = "package")
write_meta_voice :: proc(b: ^strings.Builder, measures: []Staff_Measure) {
	strings.write_string(b, "meta = \"|")
	for &m, i in measures {
		cur := m.meta
		if i == 0 {
			fmt.sbprintf(b, " time:%d/%d key:%d", cur.time_sig.num, cur.time_sig.den, cur.key_sig)
			if cur.tempo_bpm > 0.0 {
				fmt.sbprintf(b, " tempo:%g", theory.clamp_tempo_bpm(cur.tempo_bpm))
			}
		}
		else {
			prev_ts, prev_key := staff_measure_end_signatures(&measures[i - 1])
			prev_bpm := measures[i - 1].meta.tempo_bpm
			time_changed := cur.time_sig != prev_ts
			key_changed := cur.key_sig != prev_key
			tempo_changed := abs(cur.tempo_bpm - prev_bpm) >= 0.05 && cur.tempo_bpm > 0.0
			if time_changed {
				fmt.sbprintf(b, " time:%d/%d", cur.time_sig.num, cur.time_sig.den)
			}
			if key_changed {
				fmt.sbprintf(b, " key:%d", cur.key_sig)
			}
			if tempo_changed {
				fmt.sbprintf(b, " tempo:%g", theory.clamp_tempo_bpm(cur.tempo_bpm))
			}
		}
		for sc in m.sig_changes {
			if sc.anchor.beat.num <= 0 || sc.anchor.beat.den <= 0 {
				continue
			}
			nb := theory.rational_reduce(sc.anchor.beat)
			if .Time in sc.fields && sc.time_sig.num > 0 && sc.time_sig.den > 0 {
				fmt.sbprintf(b, " @%d/%d:time:%d/%d", nb.num, nb.den, sc.time_sig.num, sc.time_sig.den)
			}
			if .Key in sc.fields {
				fmt.sbprintf(b, " @%d/%d:key:%d", nb.num, nb.den, sc.key_sig)
			}
		}
		strings.write_string(b, " |")
	}
	strings.write_byte(b, '"')
}

@(private = "package")
parse_meta_voice :: proc(text: string, staff: ^Staff, default_bpm: f32 = 0.0) {
	cur_bar := 0
	cur_ts_num: i32 = 4
	cur_ts_den: i32 = 4
	cur_key: i8 = 0
	cur_bpm: f32 = default_bpm > 0.0 ? theory.clamp_tempo_bpm(default_bpm) : 0.0

	if len(text) > 0 {
		rest := text
		for raw_line in strings.split_lines_iterator(&rest) {
			line := strings.trim_space(raw_line)
			if len(line) == 0 || line[0] != '|' {
				continue
			}
			trimmed := strings.trim_suffix(strings.trim_prefix(line, "|"), "|")
			for bar_text in strings.split_iterator(&trimmed, "|") {
				seg := strings.trim_space(bar_text)

				if len(seg) > 0 {
					tokens := strings.fields(seg)
					defer delete(tokens)

					if len(tokens) == 1 &&
					   len(tokens[0]) >= 2 &&
					   (tokens[0][0] == 'x' || tokens[0][0] == 'X') {
						if skip, ok := strconv.parse_int(tokens[0][1:]); ok && skip > 0 {
							for _ in 0 ..< skip {
								ensure_staff_measure(
									staff,
									cur_bar,
									cur_ts_num,
									cur_ts_den,
									cur_key,
									cur_bpm,
								)
								cur_bar += 1
							}
							continue
						}
					}

					bar_ts_num := cur_ts_num
					bar_ts_den := cur_ts_den
					bar_key := cur_key
					mid_changes: [16]theory.Signature_Change
					mid_cnt := 0
					for tok in tokens {
						if len(tok) > 2 && tok[0] == '@' {
							rest_tok := tok[1:]
							c0 := strings.index_byte(rest_tok, ':')
							if c0 > 0 && c0 + 1 < len(rest_tok) {
								b_rat, b_ok := theory.parse_rational(rest_tok[:c0])
								kv := rest_tok[c0 + 1:]
								c1 := strings.index_byte(kv, ':')
								if b_ok && b_rat.num > 0 && b_rat.den > 0 && c1 > 0 && mid_cnt < len(mid_changes) {
									mk := kv[:c1]
									mv := kv[c1 + 1:]
									if mk == "time" {
										if ts, ok := theory.parse_rational(mv); ok && ts.num > 0 && ts.den > 0 {
											mid_changes[mid_cnt] = {
												anchor   = {measure = cur_bar, beat = theory.rational_reduce(b_rat)},
												fields   = {.Time},
												time_sig = ts,
											}
											mid_cnt += 1
											cur_ts_num, cur_ts_den = ts.num, ts.den
										}
									}
									else if mk == "key" {
										if fifths, ok := strconv.parse_int(mv); ok {
											kf := i8(clamp(fifths, -7, 7))
											mid_changes[mid_cnt] = {
												anchor  = {measure = cur_bar, beat = theory.rational_reduce(b_rat)},
												fields  = {.Key},
												key_sig = kf,
											}
											mid_cnt += 1
											cur_key = kf
										}
									}
								}
							}
							continue
						}
						colon := strings.index_byte(tok, ':')
						if colon < 0 {
							continue
						}
						k := tok[:colon]
						v := tok[colon + 1:]
						switch k {
						case "time":
							if ts, ok := theory.parse_rational(v); ok && ts.num > 0 && ts.den > 0 {
								bar_ts_num, bar_ts_den = ts.num, ts.den
								cur_ts_num, cur_ts_den = ts.num, ts.den
							}
						case "key":
							if fifths, ok := strconv.parse_int(v); ok {
								kf := i8(clamp(fifths, -7, 7))
								bar_key = kf
								cur_key = kf
							}
						case "tempo", "bpm":
							if bpm_val, ok := strconv.parse_f32(v); ok && bpm_val > 0.0 {
								cur_bpm = theory.clamp_tempo_bpm(bpm_val)
							}
						}
					}
					ensure_staff_measure(staff, cur_bar, bar_ts_num, bar_ts_den, bar_key, cur_bpm)
					clear(&staff.measures[cur_bar].sig_changes)
					for mi in 0 ..< mid_cnt {
						insert_or_update_measure_sig_change(&staff.measures[cur_bar], mid_changes[mi])
					}
					cur_bar += 1
					continue
				}
				ensure_staff_measure(staff, cur_bar, cur_ts_num, cur_ts_den, cur_key, cur_bpm)
				cur_bar += 1
			}
		}
	}

	for i in cur_bar ..< len(staff.measures) {
		staff.measures[i].meta = theory.Measure_Meta {
			time_sig  = {cur_ts_num, cur_ts_den},
			key_sig   = cur_key,
			tempo_bpm = cur_bpm,
		}
	}
}

@(private = "package")
parse_voice_text :: proc(text: string, staff: ^Staff, voice_idx: int) {
	cur_bar := 0
	rest := text
	for raw_line in strings.split_lines_iterator(&rest) {
		line := strings.trim_space(raw_line)
		if len(line) == 0 || line[0] != '|' {
			continue
		}
		trimmed := strings.trim_suffix(strings.trim_prefix(line, "|"), "|")
		for bar_text in strings.split_iterator(&trimmed, "|") {
			for len(staff.measures) <= cur_bar {
				append(&staff.measures, Staff_Measure{})
			}
			sm := &staff.measures[cur_bar]
			for len(sm.voices) <= voice_idx {
				append(&sm.voices, theory.Voice{})
			}
			theory.parse_bar(strings.trim_space(bar_text), &sm.voices[voice_idx])
			cur_bar += 1
		}
	}
}

@(private = "package")
write_compact_offset_val :: proc(b: ^strings.Builder, val: f32) {
	buf: [32]u8
	raw := fmt.bprintf(buf[:], "%.4f", val)
	end := len(raw)
	for end > 0 && raw[end - 1] == '0' {
		end -= 1
	}
	if end > 0 && raw[end - 1] == '.' {
		end -= 1
	}
	if end == 0 || (end == 1 && raw[0] == '-') {
		strings.write_byte(b, '0')
		return
	}
	strings.write_string(b, raw[:end])
}

@(private = "package")
write_vec2_offset_line :: proc(b: ^strings.Builder, key: string, v: [2]f32) {
	if !has_vec2_offset(v) {
		return
	}
	strings.write_string(b, key)
	strings.write_string(b, " = \"")
	write_compact_offset_val(b, v.x)
	strings.write_byte(b, ',')
	write_compact_offset_val(b, v.y)
	strings.write_string(b, "\"\n")
}

@(private = "package")
write_text_style_line :: proc(
	b: ^strings.Builder,
	key: string,
	style, def: theory.Text_Style,
) {
	if theory.text_style_matches_default(style, def) {
		return
	}
	strings.write_string(b, key)
	strings.write_string(b, " = \"")
	theory.write_text_style_spec(b, style, def)
	strings.write_string(b, "\"\n")
}

@(private = "package")
parse_vec2_offset_pair :: proc(raw: string) -> ([2]f32, bool) {
	comma := strings.index_byte(raw, ',')
	if comma <= 0 || comma + 1 >= len(raw) {
		return {}, false
	}
	vx, ok_x := strconv.parse_f32(strings.trim_space(raw[:comma]))
	vy, ok_y := strconv.parse_f32(strings.trim_space(raw[comma + 1:]))
	if !ok_x || !ok_y {
		return {}, false
	}
	return {vx, vy}, true
}

@(private = "package")
has_any_vec2_offsets :: proc(offs: [][2]f32, limit: int) -> bool {
	for idx in 0 ..< min(len(offs), limit) {
		if has_vec2_offset(offs[idx]) {
			return true
		}
	}
	return false
}

@(private = "package")
write_indexed_vec2_offsets :: proc(
	b: ^strings.Builder,
	key: string,
	offs: [][2]f32,
	limit: int,
) {
	if !has_any_vec2_offsets(offs, limit) {
		return
	}
	strings.write_string(b, key)
	strings.write_string(b, " = \"")
	first := true
	for idx in 0 ..< min(len(offs), limit) {
		v := offs[idx]
		if !has_vec2_offset(v) {
			continue
		}
		if !first {
			strings.write_byte(b, ' ')
		}
		first = false
		fmt.sbprintf(b, "%d:", idx)
		write_compact_offset_val(b, v.x)
		strings.write_byte(b, ',')
		write_compact_offset_val(b, v.y)
	}
	strings.write_string(b, "\"\n")
}

@(private = "package")
parse_indexed_vec2_offsets :: proc(raw: string, out: ^[dynamic][2]f32, max_len: int) {
	if len(raw) == 0 {
		return
	}
	tokens := strings.fields(raw)
	defer delete(tokens)
	for tok in tokens {
		colon := strings.index_byte(tok, ':')
		if colon <= 0 || colon + 1 >= len(tok) {
			continue
		}
		idx, ok_idx := strconv.parse_int(tok[:colon])
		v, ok_v := parse_vec2_offset_pair(tok[colon + 1:])
		if !ok_idx || !ok_v || idx < 0 || idx >= max_len {
			continue
		}
		if has_vec2_offset(v) {
			ensure_vec2_slice_len(out, idx + 1)
			out[idx] = v
		}
	}
}

@(private = "package")
has_any_f32_offsets :: proc(offs: []f32, min_idx, limit: int) -> bool {
	lo := max(0, min_idx)
	hi := min(len(offs), limit)
	for idx in lo ..< hi {
		if has_f32_offset(offs[idx]) {
			return true
		}
	}
	return false
}

@(private = "package")
write_indexed_f32_offsets :: proc(
	b: ^strings.Builder,
	key: string,
	offs: []f32,
	min_idx, limit: int,
) {
	if !has_any_f32_offsets(offs, min_idx, limit) {
		return
	}
	strings.write_string(b, key)
	strings.write_string(b, " = \"")
	first := true
	lo := max(0, min_idx)
	hi := min(len(offs), limit)
	for idx in lo ..< hi {
		v := offs[idx]
		if !has_f32_offset(v) {
			continue
		}
		if !first {
			strings.write_byte(b, ' ')
		}
		first = false
		fmt.sbprintf(b, "%d:", idx)
		write_compact_offset_val(b, v)
	}
	strings.write_string(b, "\"\n")
}

@(private = "package")
parse_indexed_f32_offsets :: proc(raw: string, out: ^[dynamic]f32, min_idx, max_len: int) {
	if len(raw) == 0 {
		return
	}
	tokens := strings.fields(raw)
	defer delete(tokens)
	for tok in tokens {
		colon := strings.index_byte(tok, ':')
		if colon <= 0 || colon + 1 >= len(tok) {
			continue
		}
		idx, ok_idx := strconv.parse_int(tok[:colon])
		v, ok_v := strconv.parse_f32(strings.trim_space(tok[colon + 1:]))
		if !ok_idx || !ok_v || idx < min_idx || idx >= max_len {
			continue
		}
		if has_f32_offset(v) {
			ensure_zero_f32_slice_len(out, idx + 1)
			out[idx] = v
		}
	}
}

@(private = "package")
has_any_sys_staff_gaps :: proc(gaps: []Sys_Staff_Gap, staff_limit: int) -> bool {
	hi := min(staff_limit, MAX_STAVES)
	for entry in gaps {
		sys_i := int(entry.sys_idx)
		st_i := int(entry.flat_staff)
		if sys_i >= 0 && sys_i < MAX_SYSTEMS && st_i >= 1 && st_i < hi && has_f32_offset(entry.gap) {
			return true
		}
	}
	return false
}

@(private = "package")
write_sys_staff_gaps :: proc(
	b: ^strings.Builder,
	key: string,
	gaps: []Sys_Staff_Gap,
	staff_limit: int,
) {
	if !has_any_sys_staff_gaps(gaps, staff_limit) {
		return
	}
	hi := min(staff_limit, MAX_STAVES)
	strings.write_string(b, key)
	strings.write_string(b, " = \"")
	first := true
	for entry in gaps {
		sys_i := int(entry.sys_idx)
		st_i := int(entry.flat_staff)
		if sys_i < 0 || sys_i >= MAX_SYSTEMS || st_i < 1 || st_i >= hi || !has_f32_offset(entry.gap) {
			continue
		}
		if !first {
			strings.write_byte(b, ' ')
		}
		first = false
		fmt.sbprintf(b, "%d.%d:", sys_i, st_i)
		write_compact_offset_val(b, entry.gap)
	}
	strings.write_string(b, "\"\n")
}

@(private = "package")
parse_sys_staff_gaps :: proc(raw: string, out: ^[dynamic]Sys_Staff_Gap) {
	if len(raw) == 0 {
		return
	}
	tokens := strings.fields(raw)
	defer delete(tokens)
	for tok in tokens {
		colon := strings.index_byte(tok, ':')
		if colon <= 0 || colon + 1 >= len(tok) {
			continue
		}
		lhs := tok[:colon]
		dot := strings.index_byte(lhs, '.')
		if dot <= 0 || dot + 1 >= len(lhs) {
			continue
		}
		sys_i, ok_sys := strconv.parse_int(lhs[:dot])
		st_i, ok_st := strconv.parse_int(lhs[dot + 1:])
		v, ok_v := strconv.parse_f32(strings.trim_space(tok[colon + 1:]))
		if !ok_sys || !ok_st || !ok_v {
			continue
		}
		if sys_i < 0 || sys_i >= MAX_SYSTEMS || st_i < 1 || st_i >= MAX_STAVES {
			continue
		}
		if has_f32_offset(v) {
			set_sys_staff_gap_in_list(out, sys_i, st_i, v)
		}
	}
}

@(private = "package")
has_layout_overrides :: proc(
	breaks: []Measure_Break,
	measure_weights: []f32,
	sys_widths: []f32,
	total_bars: int,
) -> (
	has_breaks, has_widths, has_sys_widths: bool,
) {
	for brk in breaks {
		if brk != .Auto {
			has_breaks = true
			break
		}
	}
	for idx in 0 ..< min(len(measure_weights), total_bars) {
		w := measure_weights[idx]
		if w > 0.0 && abs(w - 1.0) >= 0.0005 {
			has_widths = true
			break
		}
	}
	for sw in sys_widths {
		if sw > 0.0 && abs(sw - 1.0) >= 0.0005 {
			has_sys_widths = true
			break
		}
	}
	return
}

@(private = "package")
write_layout_overrides :: proc(
	b: ^strings.Builder,
	breaks: []Measure_Break,
	measure_weights: []f32,
	sys_widths: []f32,
	total_bars: int,
	has_breaks, has_widths, has_sys_widths: bool,
) {
	if has_breaks {
		strings.write_string(b, "breaks = \"")
		first := true
		for brk, idx in breaks {
			if brk == .Auto {
				continue
			}
			if !first {
				strings.write_byte(b, ' ')
			}
			first = false
			tag := brk == .Force_Next ? "next" : "lock"
			fmt.sbprintf(b, "%d:%s", idx, tag)
		}
		strings.write_string(b, "\"\n")
	}
	if has_widths {
		strings.write_string(b, "widths = \"")
		first := true
		for idx in 0 ..< min(len(measure_weights), total_bars) {
			w := measure_weights[idx]
			if w <= 0.0 || abs(w - 1.0) < 0.0005 {
				continue
			}
			if !first {
				strings.write_byte(b, ' ')
			}
			first = false
			fmt.sbprintf(b, "%d:%.4f", idx, w)
		}
		strings.write_string(b, "\"\n")
	}
	if has_sys_widths {
		strings.write_string(b, "sys_widths = \"")
		first := true
		for sw, idx in sys_widths {
			if sw <= 0.0 || abs(sw - 1.0) < 0.0005 {
				continue
			}
			if !first {
				strings.write_byte(b, ' ')
			}
			first = false
			fmt.sbprintf(b, "%d:%.4f", idx, sw)
		}
		strings.write_string(b, "\"\n")
	}
}

@(private = "package")
parse_layout_overrides :: proc(
	tbl: ^toml.Table,
	breaks: ^[dynamic]Measure_Break,
	measure_weights: ^[dynamic]f32,
	sys_widths: ^[dynamic]f32,
) {
	breaks_str := toml.get_or(tbl, "breaks", "")
	if len(breaks_str) > 0 {
		tokens := strings.fields(breaks_str)
		defer delete(tokens)
		for tok in tokens {
			colon := strings.index_byte(tok, ':')
			if colon < 0 {
				continue
			}
			idx, ok_idx := strconv.parse_int(tok[:colon])
			if !ok_idx || idx <= 0 || idx >= MAX_MEASURES {
				continue
			}
			tag := tok[colon + 1:]
			brk := Measure_Break.Auto
			if tag == "next" {
				brk = .Force_Next
			}
			else if tag == "lock" {
				brk = .Lock_Prev
			}
			if brk != .Auto {
				ensure_breaks_slice_len(breaks, idx + 1)
				breaks[idx] = brk
			}
		}
	}
	widths_str := toml.get_or(tbl, "widths", "")
	if len(widths_str) > 0 {
		tokens := strings.fields(widths_str)
		defer delete(tokens)
		for tok in tokens {
			colon := strings.index_byte(tok, ':')
			if colon < 0 {
				continue
			}
			idx, ok_idx := strconv.parse_int(tok[:colon])
			val, ok_val := strconv.parse_f32(tok[colon + 1:])
			if !ok_idx || !ok_val || idx < 0 || idx >= MAX_MEASURES {
				continue
			}
			ensure_weights_slice_len(measure_weights, idx + 1)
			measure_weights[idx] = clamp(val, 0.05, 16.0)
		}
	}
	sys_widths_str := toml.get_or(tbl, "sys_widths", "")
	if len(sys_widths_str) > 0 {
		tokens := strings.fields(sys_widths_str)
		defer delete(tokens)
		for tok in tokens {
			colon := strings.index_byte(tok, ':')
			if colon < 0 {
				continue
			}
			idx, ok_idx := strconv.parse_int(tok[:colon])
			val, ok_val := strconv.parse_f32(tok[colon + 1:])
			if !ok_idx || !ok_val || idx < 0 || idx >= MAX_SYSTEMS {
				continue
			}
			for len(sys_widths^) <= idx {
				append(sys_widths, 1.0)
			}
			sys_widths[idx] = clamp(val, 0.05, 1.0)
		}
	}
}

@(private = "package")
parse_lyric_stream_key :: proc(k: string) -> (voice_idx, verse_idx: int, ok: bool) {
	s := strings.trim_space(k)
	if len(s) > 0 && (s[0] == 'v' || s[0] == 'V') {
		s = s[1:]
	}
	if len(s) == 0 {
		return 0, 0, false
	}
	if under := strings.index_byte(s, '_'); under >= 0 {
		v_num, ok_v := strconv.parse_int(s[:under])
		verse_num, ok_vr := strconv.parse_int(s[under + 1:])
		if !ok_v || !ok_vr || v_num < 1 || verse_num < 1 || verse_num > theory.MAX_LYRIC_VERSES {
			return 0, 0, false
		}
		return v_num - 1, verse_num - 1, true
	}
	v_num, ok_v := strconv.parse_int(s)
	if !ok_v || v_num < 1 {
		return 0, 0, false
	}
	return v_num - 1, 0, true
}

@(private = "package")
write_staff_lyrics :: proc(b: ^strings.Builder, staff: ^Staff) {
	if staff == nil || len(staff.measures) == 0 {
		return
	}
	max_voices := 0
	for &sm in staff.measures {
		max_voices = max(max_voices, len(sm.voices))
	}
	if max_voices == 0 {
		return
	}

	any_stream := false
	for v_idx in 0 ..< max_voices {
		for verse in 0 ..< theory.MAX_LYRIC_VERSES {
			stream_has_any := false
			for &sm in staff.measures {
				if v_idx >= len(sm.voices) {
					continue
				}
				for &e in sm.voices[v_idx].entries {
					if e.is_grace || len(e.notes) == 0 {
						continue
					}
					if _, ok := theory.entry_lyric_for_verse(&e, verse); ok {
						stream_has_any = true
						break
					}
				}
				if stream_has_any {
					break
				}
			}
			if !stream_has_any {
				continue
			}
			if !any_stream {
				strings.write_string(b, "lyrics = { ")
			}
			else {
				strings.write_string(b, ", ")
			}
			any_stream = true
			if verse == 0 {
				fmt.sbprintf(b, "v%d = \"|", v_idx + 1)
			}
			else {
				fmt.sbprintf(b, "v%d_%d = \"|", v_idx + 1, verse + 1)
			}
			for &sm in staff.measures {
				bar_has_any := false
				if v_idx < len(sm.voices) {
					for &e in sm.voices[v_idx].entries {
						if !e.is_grace && len(e.notes) > 0 {
							if _, ok := theory.entry_lyric_for_verse(&e, verse); ok {
								bar_has_any = true
								break
							}
						}
					}
				}
				if bar_has_any && v_idx < len(sm.voices) {
					for &e in sm.voices[v_idx].entries {
						if e.is_grace || len(e.notes) == 0 {
							continue
						}
						strings.write_byte(b, ' ')
						if syl_ptr, ok := theory.entry_lyric_for_verse(&e, verse); ok {
							theory.write_lyric_token(b, syl_ptr^)
						}
						else {
							strings.write_byte(b, '.')
						}
					}
				}
				strings.write_string(b, " |")
			}
			strings.write_byte(b, '"')
		}
	}
	if any_stream {
		strings.write_string(b, " }\n")
	}
}

@(private = "package")
parse_staff_lyrics_stream :: proc(text: string, staff: ^Staff, voice_idx, verse_idx: int) {
	if staff == nil ||
	   len(text) == 0 ||
	   voice_idx < 0 ||
	   verse_idx < 0 ||
	   verse_idx >= theory.MAX_LYRIC_VERSES {
		return
	}
	cur_bar := 0
	rest := text
	for raw_line in strings.split_lines_iterator(&rest) {
		line := strings.trim_space(raw_line)
		if len(line) == 0 || line[0] != '|' {
			continue
		}
		trimmed := strings.trim_suffix(strings.trim_prefix(line, "|"), "|")
		for bar_text in strings.split_iterator(&trimmed, "|") {
			seg := strings.trim_space(bar_text)
			if cur_bar < len(staff.measures) && len(seg) > 0 {
				sm := &staff.measures[cur_bar]
				if voice_idx < len(sm.voices) {
					entries := sm.voices[voice_idx].entries[:]
					tokens := strings.fields(seg)
					defer delete(tokens)
					tok_i := 0
					for &e in entries {
						if e.is_grace || len(e.notes) == 0 {
							continue
						}
						if tok_i >= len(tokens) {
							break
						}
						txt, lnk, off, is_empty, p_ok := theory.parse_lyric_token(tokens[tok_i])
						tok_i += 1
						if p_ok && !is_empty {
							theory.set_entry_lyric(&e, verse_idx, txt, lnk, false, off)
						}
						if len(txt) > 0 {
							delete(txt)
						}
					}
				}
			}
			cur_bar += 1
		}
	}
}
