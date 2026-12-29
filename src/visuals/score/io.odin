package score

import "../../shared"
import "../layer"
import "../theory"
import "../toml"
import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"

Score_Format :: enum {
	TOML,
	MusicXML,
	MIDI,
}

is_supported_score_filename :: proc(name: string) -> bool {
	return shared.is_supported_score_filename(name)
}

score_filename_badge :: proc(name: string) -> string {
	return shared.score_filename_badge(name)
}

detect_score_format :: proc(path: string, data: []u8) -> Score_Format {
	if len(data) >= 4 {
		if data[0] == 'M' && data[1] == 'T' && data[2] == 'h' && data[3] == 'd' {
			return .MIDI
		}
		if data[0] == 'P' && data[1] == 'K' && data[2] == 3 && data[3] == 4 {
			return .MusicXML
		}
	}
	trimmed := data
	if len(trimmed) >= 3 && trimmed[0] == 0xEF && trimmed[1] == 0xBB && trimmed[2] == 0xBF {
		trimmed = trimmed[3:]
	}
	for len(trimmed) > 0 &&
	    (trimmed[0] == ' ' || trimmed[0] == '\t' || trimmed[0] == '\r' || trimmed[0] == '\n') {
		trimmed = trimmed[1:]
	}
	if len(trimmed) >= 5 && trimmed[0] == '<' {
		head := string(trimmed[:min(len(trimmed), 128)])
		if strings.has_prefix(head, "<?xml") ||
		   strings.has_prefix(head, "<!DOCTYPE") ||
		   strings.has_prefix(head, "<score-partwise") ||
		   strings.has_prefix(head, "<score-timewise") {
			return .MusicXML
		}
	}
	last_sep := max(strings.last_index_byte(path, '/'), strings.last_index_byte(path, '\\'))
	dot := strings.last_index_byte(path, '.')
	if dot > last_sep {
		ext := path[dot:]
		if shared.equal_ci(ext, ".mid") || shared.equal_ci(ext, ".midi") {
			return .MIDI
		}
		if shared.equal_ci(ext, ".musicxml") ||
		   shared.equal_ci(ext, ".xml") ||
		   shared.equal_ci(ext, ".mxl") {
			return .MusicXML
		}
	}
	return .TOML
}

toml_path_for_source :: proc(path: string) -> string {
	if len(path) == 0 {
		return strings.clone("score.toml")
	}
	last_sep := max(strings.last_index_byte(path, '/'), strings.last_index_byte(path, '\\'))
	dot := strings.last_index_byte(path, '.')
	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	if dot > last_sep + 1 || (last_sep < 0 && dot > 0) {
		strings.write_string(&b, path[:dot])
	}
	else {
		strings.write_string(&b, path)
	}
	strings.write_string(&b, ".toml")
	return strings.clone(strings.to_string(b))
}

stem_to_default_title :: proc(path: string) -> string {
	last_sep := max(strings.last_index_byte(path, '/'), strings.last_index_byte(path, '\\'))
	base := last_sep >= 0 ? path[last_sep + 1:] : path
	if dot := strings.last_index_byte(base, '.'); dot > 0 {
		base = base[:dot]
	}
	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	for i in 0 ..< len(base) {
		c := base[i]
		if c == '_' || c == '-' {
			if len(b.buf) > 0 && b.buf[len(b.buf) - 1] != ' ' {
				strings.write_byte(&b, ' ')
			}
		}
		else {
			strings.write_byte(&b, c)
		}
	}
	res := strings.trim_space(strings.to_string(b))
	return strings.clone(len(res) > 0 ? res : "Imported Score")
}

score_export_filename :: proc(b: ^strings.Builder, s: ^Score, ext: string) -> string {
	strings.builder_reset(b)
	if len(s.file_path) > 0 {
		last_sep := max(
			strings.last_index_byte(s.file_path, '/'),
			strings.last_index_byte(s.file_path, '\\'),
		)
		dot := strings.last_index_byte(s.file_path, '.')
		if dot > last_sep + 1 || (last_sep < 0 && dot > 0) {
			strings.write_string(b, s.file_path[:dot])
			strings.write_string(b, ext)
			return strings.to_string(b^)
		}
	}
	return build_score_filename(b, s.title, ext)
}

@(private = "file")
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

@(private = "file")
write_meta_voice :: proc(b: ^strings.Builder, measures: []Staff_Measure) {
	strings.write_string(b, "meta = \"|")
	for &m, i in measures {
		cur := m.meta
		if i == 0 {
			fmt.sbprintf(b, " time:%d/%d key:%d", cur.time_sig.num, cur.time_sig.den, cur.key_sig)
			if cur.tempo_bpm > 0.0 {
				fmt.sbprintf(b, " tempo:%g", theory.clamp_tempo_bpm(cur.tempo_bpm))
			}
			strings.write_string(b, " |")
			continue
		}
		prev := measures[i - 1].meta
		time_changed := cur.time_sig != prev.time_sig
		key_changed := cur.key_sig != prev.key_sig
		tempo_changed := abs(cur.tempo_bpm - prev.tempo_bpm) >= 0.05 && cur.tempo_bpm > 0.0
		if time_changed {
			fmt.sbprintf(b, " time:%d/%d", cur.time_sig.num, cur.time_sig.den)
		}
		if key_changed {
			fmt.sbprintf(b, " key:%d", cur.key_sig)
		}
		if tempo_changed {
			fmt.sbprintf(b, " tempo:%g", theory.clamp_tempo_bpm(cur.tempo_bpm))
		}
		strings.write_string(b, " |")
	}
	strings.write_byte(b, '"')
}

@(private = "file")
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

					for tok in tokens {
						colon := strings.index_byte(tok, ':')
						if colon < 0 {
							continue
						}
						k := tok[:colon]
						v := tok[colon + 1:]
						switch k {
						case "time":
							if ts, ok := theory.parse_rational(v); ok {
								cur_ts_num = ts.num
								cur_ts_den = ts.den
							}
						case "key":
							if fifths, ok := strconv.parse_int(v); ok {
								cur_key = i8(fifths)
							}
						case "tempo", "bpm":
							if bpm_val, ok := strconv.parse_f32(v); ok && bpm_val > 0.0 {
								cur_bpm = theory.clamp_tempo_bpm(bpm_val)
							}
						}
					}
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

@(private = "file")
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

@(private = "file")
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

@(private = "file")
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

@(private = "file")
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

@(private = "file")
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

@(private = "file")
has_any_vec2_offsets :: proc(offs: [][2]f32, limit: int) -> bool {
	for idx in 0 ..< min(len(offs), limit) {
		if has_vec2_offset(offs[idx]) {
			return true
		}
	}
	return false
}

@(private = "file")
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

@(private = "file")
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

@(private = "file")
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

@(private = "file")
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

@(private = "file")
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

@(private = "file")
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

@(private = "file")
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

@(private = "file")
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

@(private = "file")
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

@(private = "file")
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

@(private = "file")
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

save :: proc(s: ^Score, path: string) -> bool {
	s.version = FORMAT_VERSION
	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	fmt.sbprintfln(&b, "version = %d", s.version)
	strings.write_string(&b, "title = ")
	toml.write_toml_string(&b, s.title)
	strings.write_byte(&b, '\n')
	strings.write_string(&b, "subtitle = ")
	toml.write_toml_string(&b, s.subtitle)
	strings.write_byte(&b, '\n')
	strings.write_string(&b, "composer = ")
	toml.write_toml_string(&b, s.composer)
	strings.write_byte(&b, '\n')
	p := s.page
	strings.write_string(&b, "\n[page]\n")
	fmt.sbprintfln(&b, "width_pt = %g", p.width_pt)
	fmt.sbprintfln(&b, "height_pt = %g", p.height_pt)
	fmt.sbprintfln(&b, "margin_top = %g", p.margin_top)
	fmt.sbprintfln(&b, "margin_bottom = %g", p.margin_bottom)
	fmt.sbprintfln(&b, "margin_left = %g", p.margin_left)
	fmt.sbprintfln(&b, "margin_right = %g", p.margin_right)
	fmt.sbprintfln(&b, "staff_space_pt = %g", p.staff_space_pt)

	total_bars := measure_count(s)
	has_breaks, has_widths, has_sys_widths := has_layout_overrides(
		s.breaks[:],
		s.measure_weights[:],
		s.sys_widths[:],
		total_bars,
	)
	has_start_barline := s.start_barline != .Single_Thin
	has_barlines := false
	for idx in 0 ..< min(len(s.barlines), total_bars) {
		if s.barlines[idx] != .Single_Thin {
			has_barlines = true
			break
		}
	}
	has_view_mode := s.view_mode != .Page_Vertical
	has_title_off := has_vec2_offset(s.title_offset)
	has_sub_off := has_vec2_offset(s.subtitle_offset)
	has_comp_off := has_vec2_offset(s.composer_offset)
	has_title_style := !theory.text_style_matches_default(s.title_style, DEFAULT_TITLE_STYLE)
	has_sub_style := !theory.text_style_matches_default(s.subtitle_style, DEFAULT_SUBTITLE_STYLE)
	has_comp_style := !theory.text_style_matches_default(s.composer_style, DEFAULT_COMPOSER_STYLE)
	has_tempo_offs := has_any_vec2_offsets(s.tempo_offsets[:], total_bars)
	all_staves := 0
	for &part in s.parts {
		all_staves += len(part.staves)
	}
	has_staff_gaps := has_any_f32_offsets(s.staff_gaps[:], 1, min(all_staves, MAX_STAVES))
	has_sys_staff_gaps := has_any_sys_staff_gaps(s.sys_staff_gaps[:], all_staves)
	has_sys_y_offs := has_any_f32_offsets(s.sys_y_offsets[:], 0, MAX_SYSTEMS)
	if has_breaks ||
	   has_start_barline ||
	   has_barlines ||
	   has_widths ||
	   has_sys_widths ||
	   s.concert_pitch ||
	   has_view_mode ||
	   has_title_off ||
	   has_sub_off ||
	   has_comp_off ||
	   has_title_style ||
	   has_sub_style ||
	   has_comp_style ||
	   has_tempo_offs ||
	   has_staff_gaps ||
	   has_sys_staff_gaps ||
	   has_sys_y_offs {
		strings.write_string(&b, "\n[layout]\n")
		if has_view_mode {
			fmt.sbprintfln(&b, "view = \"%s\"", view_mode_to_string(s.view_mode))
		}
		if s.concert_pitch {
			strings.write_string(&b, "concert_pitch = true\n")
		}
		write_vec2_offset_line(&b, "title_offset", s.title_offset)
		write_vec2_offset_line(&b, "subtitle_offset", s.subtitle_offset)
		write_vec2_offset_line(&b, "composer_offset", s.composer_offset)
		write_text_style_line(&b, "title_style", s.title_style, DEFAULT_TITLE_STYLE)
		write_text_style_line(&b, "subtitle_style", s.subtitle_style, DEFAULT_SUBTITLE_STYLE)
		write_text_style_line(&b, "composer_style", s.composer_style, DEFAULT_COMPOSER_STYLE)
		write_indexed_vec2_offsets(&b, "tempo_offsets", s.tempo_offsets[:], total_bars)
		write_indexed_f32_offsets(
			&b,
			"staff_gaps",
			s.staff_gaps[:],
			1,
			min(all_staves, MAX_STAVES),
		)
		write_sys_staff_gaps(&b, "sys_staff_gaps", s.sys_staff_gaps[:], all_staves)
		write_indexed_f32_offsets(&b, "sys_y_offsets", s.sys_y_offsets[:], 0, MAX_SYSTEMS)
		if has_start_barline {
			fmt.sbprintfln(
				&b,
				"start_barline = \"%s\"",
				theory.barline_style_to_string(s.start_barline),
			)
		}
		if has_barlines {
			strings.write_string(&b, "barlines = \"")
			first := true
			for idx in 0 ..< min(len(s.barlines), total_bars) {
				style := s.barlines[idx]
				if style == .Single_Thin {
					continue
				}
				if !first {
					strings.write_byte(&b, ' ')
				}
				first = false
				fmt.sbprintf(&b, "%d:%s", idx, theory.barline_style_to_string(style))
			}
			strings.write_string(&b, "\"\n")
		}
		write_layout_overrides(
			&b,
			s.breaks[:],
			s.measure_weights[:],
			s.sys_widths[:],
			total_bars,
			has_breaks,
			has_widths,
			has_sys_widths,
		)
	}

	def_custom_style := theory.default_custom_text_style()
	for pt in s.page_texts {
		if len(pt.text) == 0 {
			continue
		}
		strings.write_string(&b, "\n[[texts]]\n")
		if pt.page_idx > 0 {
			fmt.sbprintfln(&b, "page = %d", pt.page_idx)
		}
		strings.write_string(&b, "x = ")
		write_compact_offset_val(&b, pt.pos.x)
		strings.write_byte(&b, '\n')
		strings.write_string(&b, "y = ")
		write_compact_offset_val(&b, pt.pos.y)
		strings.write_byte(&b, '\n')
		strings.write_string(&b, "text = ")
		toml.write_toml_string(&b, pt.text)
		strings.write_byte(&b, '\n')
		write_text_style_line(&b, "style", pt.style, def_custom_style)
		write_vec2_offset_line(&b, "offset", pt.offset)
	}

	for &part in s.parts {
		strings.write_string(&b, "\n[[parts]]\n")
		strings.write_string(&b, "name = ")
		toml.write_toml_string(&b, part.name)
		strings.write_byte(&b, '\n')
		if part.sound != .Auto {
			fmt.sbprintfln(&b, "sound = \"%s\"", theory.sound_to_string(part.sound))
		}
		if part.transpose != {} || theory.default_transposition_for_name(part.name) != {} {
			fmt.sbprintfln(&b, "transpose_diatonic = %d", part.transpose.diatonic)
			fmt.sbprintfln(&b, "transpose_chromatic = %d", part.transpose.chromatic)
		}
		p_brks, p_widths, p_sysw := has_layout_overrides(
			part.breaks[:],
			part.measure_weights[:],
			part.sys_widths[:],
			total_bars,
		)
		write_layout_overrides(
			&b,
			part.breaks[:],
			part.measure_weights[:],
			part.sys_widths[:],
			total_bars,
			p_brks,
			p_widths,
			p_sysw,
		)
		write_vec2_offset_line(&b, "header_offset", part.header_offset)
		write_text_style_line(&b, "header_style", part.header_style, DEFAULT_PART_HEADER_STYLE)
		write_indexed_vec2_offsets(&b, "label_offsets", part.label_offsets[:], MAX_SYSTEMS)
		write_text_style_line(&b, "label_style", part.label_style, DEFAULT_PART_LABEL_STYLE)
		write_indexed_vec2_offsets(&b, "tempo_offsets", part.tempo_offsets[:], total_bars)
		write_indexed_f32_offsets(
			&b,
			"staff_gaps",
			part.staff_gaps[:],
			1,
			min(len(part.staves), MAX_STAVES),
		)
		write_sys_staff_gaps(&b, "sys_staff_gaps", part.sys_staff_gaps[:], len(part.staves))
		write_indexed_f32_offsets(&b, "sys_y_offsets", part.sys_y_offsets[:], 0, MAX_SYSTEMS)
		for &staff in part.staves {
			strings.write_string(&b, "\n[[parts.staves]]\n")
			fmt.sbprintfln(&b, "clef = \"%s\"", theory.clef_to_string(staff.clef))
			if len(staff.dynamics) > 0 {
				strings.write_string(&b, "dynamics = \"")
				first_dyn := true
				for dm in staff.dynamics {
					if dm.kind == .None {
						continue
					}
					if !first_dyn {
						strings.write_byte(&b, ' ')
					}
					first_dyn = false
					theory.write_dynamic_mark(&b, dm)
				}
				strings.write_string(&b, "\"\n")
			}
			if len(staff.phrases) > 0 {
				strings.write_string(&b, "slurs = \"")
				first_phr := true
				for pm in staff.phrases {
					if pm.kind == .None {
						continue
					}
					if !first_phr {
						strings.write_byte(&b, ' ')
					}
					first_phr = false
					theory.write_phrase_mark(&b, pm)
				}
				strings.write_string(&b, "\"\n")
			}
			has_staff_texts := false
			for st in staff.texts {
				if len(st.text) > 0 {
					has_staff_texts = true
					break
				}
			}
			if has_staff_texts {
				strings.write_string(&b, "texts = [ ")
				first_tx := true
				for st in staff.texts {
					if len(st.text) == 0 {
						continue
					}
					if !first_tx {
						strings.write_string(&b, ", ")
					}
					first_tx = false
					strings.write_string(&b, "{ at = \"")
					theory.write_beat_anchor(&b, st.measure, st.beat)
					strings.write_string(&b, "\", text = ")
					toml.write_toml_string(&b, st.text)
					if !theory.text_style_matches_default(st.style, def_custom_style) {
						strings.write_string(&b, ", style = \"")
						theory.write_text_style_spec(&b, st.style, def_custom_style)
						strings.write_byte(&b, '"')
					}
					if has_vec2_offset(st.offset) {
						strings.write_string(&b, ", offset = \"")
						write_compact_offset_val(&b, st.offset.x)
						strings.write_byte(&b, ',')
						write_compact_offset_val(&b, st.offset.y)
						strings.write_byte(&b, '"')
					}
					strings.write_string(&b, " }")
				}
				strings.write_string(&b, " ]\n")
			}
			if len(staff.measures) == 0 {
				strings.write_string(&b, "voices = {}\n")
				continue
			}
			max_voices := 0
			for &sm in staff.measures {
				max_voices = max(max_voices, len(sm.voices))
			}
			strings.write_string(&b, "voices = { ")
			write_meta_voice(&b, staff.measures[:])
			for v_idx in 0 ..< max_voices {
				fmt.sbprintf(&b, ", v%d = \"|", v_idx + 1)
				for &sm in staff.measures {
					if v_idx < len(sm.voices) {
						last_dur := theory.Rational{}
						for &entry in sm.voices[v_idx].entries {
							strings.write_byte(&b, ' ')
							theory.write_entry(&b, &entry, entry.duration != last_dur)
							last_dur = entry.duration
						}
					}
					strings.write_string(&b, " |")
				}
				strings.write_byte(&b, '"')
			}
			strings.write_string(&b, " }\n")
		}
	}
	return os.write_entire_file(path, b.buf[:]) == nil
}

@(private = "file")
load_toml_bytes :: proc(data: []u8, path: string) -> (s: Score, ok: bool) {
	root, err, parsed := toml.parse(string(data))
	if !parsed {
		if err.line > 0 {
			fmt.eprintfln("Failed to parse %s (%d:%d): %s", path, err.line, err.col, err.message)
		}
		return {}, false
	}
	defer toml.destroy(root)
	s.version = toml.get_or(root, "version", 0)
	if s.version != FORMAT_VERSION {
		return {}, false
	}
	s.title = strings.clone(toml.get_or(root, "title", ""))
	s.subtitle = strings.clone(toml.get_or(root, "subtitle", ""))
	s.composer = strings.clone(toml.get_or(root, "composer", ""))
	root_bpm := toml.get_or(root, "bpm", f32(0.0))
	if root_bpm <= 0.0 {
		root_bpm = toml.get_or(root, "tempo", f32(0.0))
	}
	if root_bpm <= 0.0 {
		if layout_tbl_early, has_layout_early := toml.get_table(root, "layout"); has_layout_early {
			root_bpm = toml.get_or(layout_tbl_early, "bpm", f32(0.0))
		}
	}
	s.page = layer.default_page_setup()
	if page_tbl, has_page := toml.get_table(root, "page"); has_page {
		s.page.width_pt = toml.get_or(page_tbl, "width_pt", s.page.width_pt)
		s.page.height_pt = toml.get_or(page_tbl, "height_pt", s.page.height_pt)
		s.page.margin_top = toml.get_or(page_tbl, "margin_top", s.page.margin_top)
		s.page.margin_bottom = toml.get_or(page_tbl, "margin_bottom", s.page.margin_bottom)
		s.page.margin_left = toml.get_or(page_tbl, "margin_left", s.page.margin_left)
		s.page.margin_right = toml.get_or(page_tbl, "margin_right", s.page.margin_right)
		s.page.staff_space_pt = toml.get_or(page_tbl, "staff_space_pt", s.page.staff_space_pt)
	}
	if parts_arr, has_parts := toml.get_array(root, "parts"); has_parts {
		for p_item in parts_arr.items {
			p_tbl, is_p_tbl := p_item.(^toml.Table)
			if !is_p_tbl {
				continue
			}
			part_name := strings.clone(toml.get_or(p_tbl, "name", ""))
			part_sound := theory.string_to_sound(toml.get_or(p_tbl, "sound", ""))
			part_tr := theory.default_transposition_for_name(part_name)
			if toml.has_key(p_tbl, "transpose_diatonic") ||
			   toml.has_key(p_tbl, "transpose_chromatic") {
				part_tr = theory.Transposition {
					diatonic  = i8(clamp(toml.get_or(p_tbl, "transpose_diatonic", 0), -28, 28)),
					chromatic = i8(clamp(toml.get_or(p_tbl, "transpose_chromatic", 0), -48, 48)),
				}
			}
			part := Part {
				name      = part_name,
				sound     = part_sound,
				transpose = part_tr,
			}
			parse_layout_overrides(p_tbl, &part.breaks, &part.measure_weights, &part.sys_widths)
			if hdr_off, ok_hdr := parse_vec2_offset_pair(toml.get_or(p_tbl, "header_offset", ""));
			   ok_hdr {
				part.header_offset = hdr_off
			}
			if hdr_st, ok_hs := theory.parse_text_style_spec(
				toml.get_or(p_tbl, "header_style", ""),
				DEFAULT_PART_HEADER_STYLE,
			); ok_hs && !theory.text_style_matches_default(hdr_st, DEFAULT_PART_HEADER_STYLE) {
				part.header_style = hdr_st
			}
			parse_indexed_vec2_offsets(
				toml.get_or(p_tbl, "label_offsets", ""),
				&part.label_offsets,
				MAX_SYSTEMS,
			)
			if lbl_st, ok_ls := theory.parse_text_style_spec(
				toml.get_or(p_tbl, "label_style", ""),
				DEFAULT_PART_LABEL_STYLE,
			); ok_ls && !theory.text_style_matches_default(lbl_st, DEFAULT_PART_LABEL_STYLE) {
				part.label_style = lbl_st
			}
			parse_indexed_vec2_offsets(
				toml.get_or(p_tbl, "tempo_offsets", ""),
				&part.tempo_offsets,
				MAX_MEASURES,
			)
			parse_indexed_f32_offsets(
				toml.get_or(p_tbl, "staff_gaps", ""),
				&part.staff_gaps,
				1,
				MAX_STAVES,
			)
			parse_sys_staff_gaps(toml.get_or(p_tbl, "sys_staff_gaps", ""), &part.sys_staff_gaps)
			parse_indexed_f32_offsets(
				toml.get_or(p_tbl, "sys_y_offsets", ""),
				&part.sys_y_offsets,
				0,
				MAX_SYSTEMS,
			)
			if staves_arr, has_staves := toml.get_array(p_tbl, "staves"); has_staves {
				for st_item in staves_arr.items {
					st_tbl, is_st_tbl := st_item.(^toml.Table)
					if !is_st_tbl {
						continue
					}
					staff := Staff {
						clef = theory.string_to_clef(toml.get_or(st_tbl, "clef", "treble")),
					}
					meta_str := ""
					if voices_tbl, has_voices := toml.get_table(st_tbl, "voices"); has_voices {
						for v_key, v_val in voices_tbl.entries {
							if v_key == "meta" {
								continue
							}
							v_idx, key_ok := parse_voice_key(v_key)
							v_str, is_str := v_val.(string)
							if !key_ok || !is_str {
								continue
							}
							parse_voice_text(v_str, &staff, v_idx)
						}
						meta_str = toml.get_or(voices_tbl, "meta", "")
					}
					parse_meta_voice(meta_str, &staff, root_bpm)
					sanitize_staff_grace_anchors(&staff)
					dyn_str := toml.get_or(st_tbl, "dynamics", "")
					if len(dyn_str) > 0 {
						dyn_tokens := strings.fields(dyn_str)
						defer delete(dyn_tokens)
						for dtok in dyn_tokens {
							if dm, dm_ok := theory.parse_dynamic_mark(dtok); dm_ok {
								append(&staff.dynamics, dm)
							}
						}
						sort_staff_dynamics(staff.dynamics[:])
					}
					slur_str := toml.get_or(st_tbl, "slurs", "")
					if len(slur_str) > 0 {
						slur_tokens := strings.fields(slur_str)
						defer delete(slur_tokens)
						for stok in slur_tokens {
							if pm, pm_ok := theory.parse_phrase_mark(stok); pm_ok {
								append(&staff.phrases, pm)
							}
						}
						sort_staff_phrases(staff.phrases[:])
					}
					if st_texts_arr, has_st_texts := toml.get_array(st_tbl, "texts");
					   has_st_texts {
						def_st := theory.default_custom_text_style()
						for tx_item in st_texts_arr.items {
							tx_tbl, is_tx_tbl := tx_item.(^toml.Table)
							if !is_tx_tbl {
								continue
							}
							tx_str := strings.trim_space(toml.get_or(tx_tbl, "text", ""))
							if len(tx_str) == 0 {
								continue
							}
							m_idx, beat, anchor_ok := theory.parse_beat_anchor(
								toml.get_or(tx_tbl, "at", "0"),
							)
							if !anchor_ok {
								m_idx = 0
								beat = {0, 1}
							}
							st_mark := Staff_Text {
								text    = strings.clone(tx_str),
								measure = clamp(m_idx, 0, MAX_MEASURES - 1),
								beat    = beat,
							}
							if parsed_st, ok_pst := theory.parse_text_style_spec(
								toml.get_or(tx_tbl, "style", ""),
								def_st,
							); ok_pst && !theory.text_style_matches_default(parsed_st, def_st) {
								st_mark.style = parsed_st
							}
							if tx_off, ok_tx_off := parse_vec2_offset_pair(
								toml.get_or(tx_tbl, "offset", ""),
							); ok_tx_off {
								st_mark.offset = tx_off
							}
							append(&staff.texts, st_mark)
						}
						sort_staff_texts(staff.texts[:])
					}
					append(&part.staves, staff)
				}
			}
			append(&s.parts, part)
		}
	}
	if layout_tbl, has_layout := toml.get_table(root, "layout"); has_layout {
		view_str := toml.get_or(layout_tbl, "view", "")
		if len(view_str) > 0 {
			if vm, ok_vm := string_to_view_mode(view_str); ok_vm {
				s.view_mode = vm
			}
		}
		s.concert_pitch = toml.get_or(layout_tbl, "concert_pitch", false)
		start_bar_str := toml.get_or(layout_tbl, "start_barline", "")
		if len(start_bar_str) > 0 {
			if st, ok_st := theory.string_to_barline_style(start_bar_str); ok_st {
				s.start_barline = st
			}
		}
		barlines_str := toml.get_or(layout_tbl, "barlines", "")
		if len(barlines_str) > 0 {
			tokens := strings.fields(barlines_str)
			defer delete(tokens)
			for tok in tokens {
				colon := strings.index_byte(tok, ':')
				if colon < 0 {
					continue
				}
				idx, ok_idx := strconv.parse_int(tok[:colon])
				style, ok_style := theory.string_to_barline_style(tok[colon + 1:])
				if !ok_idx || !ok_style || idx < 0 || idx >= MAX_MEASURES {
					continue
				}
				if style != .Single_Thin {
					ensure_barlines_len(&s, idx + 1)
					s.barlines[idx] = style
				}
			}
		}
		parse_layout_overrides(layout_tbl, &s.breaks, &s.measure_weights, &s.sys_widths)
		if t_off, ok_t := parse_vec2_offset_pair(toml.get_or(layout_tbl, "title_offset", ""));
		   ok_t {
			s.title_offset = t_off
		}
		if sub_off, ok_sub := parse_vec2_offset_pair(
			toml.get_or(layout_tbl, "subtitle_offset", ""),
		); ok_sub {
			s.subtitle_offset = sub_off
		}
		if comp_off, ok_comp := parse_vec2_offset_pair(
			toml.get_or(layout_tbl, "composer_offset", ""),
		); ok_comp {
			s.composer_offset = comp_off
		}
		if t_st, ok_ts := theory.parse_text_style_spec(
			toml.get_or(layout_tbl, "title_style", ""),
			DEFAULT_TITLE_STYLE,
		); ok_ts && !theory.text_style_matches_default(t_st, DEFAULT_TITLE_STYLE) {
			s.title_style = t_st
		}
		if sub_st, ok_subs := theory.parse_text_style_spec(
			toml.get_or(layout_tbl, "subtitle_style", ""),
			DEFAULT_SUBTITLE_STYLE,
		); ok_subs && !theory.text_style_matches_default(sub_st, DEFAULT_SUBTITLE_STYLE) {
			s.subtitle_style = sub_st
		}
		if comp_st, ok_cs := theory.parse_text_style_spec(
			toml.get_or(layout_tbl, "composer_style", ""),
			DEFAULT_COMPOSER_STYLE,
		); ok_cs && !theory.text_style_matches_default(comp_st, DEFAULT_COMPOSER_STYLE) {
			s.composer_style = comp_st
		}
		parse_indexed_vec2_offsets(
			toml.get_or(layout_tbl, "tempo_offsets", ""),
			&s.tempo_offsets,
			MAX_MEASURES,
		)
		parse_indexed_f32_offsets(
			toml.get_or(layout_tbl, "staff_gaps", ""),
			&s.staff_gaps,
			1,
			MAX_STAVES,
		)
		parse_sys_staff_gaps(toml.get_or(layout_tbl, "sys_staff_gaps", ""), &s.sys_staff_gaps)
		parse_indexed_f32_offsets(
			toml.get_or(layout_tbl, "sys_y_offsets", ""),
			&s.sys_y_offsets,
			0,
			MAX_SYSTEMS,
		)
	}
	if page_texts_arr, has_page_texts := toml.get_array(root, "texts"); has_page_texts {
		def_pt_style := theory.default_custom_text_style()
		for pt_item in page_texts_arr.items {
			pt_tbl, is_pt_tbl := pt_item.(^toml.Table)
			if !is_pt_tbl {
				continue
			}
			pt_str := strings.trim_space(toml.get_or(pt_tbl, "text", ""))
			if len(pt_str) == 0 {
				continue
			}
			pt_mark := Page_Text {
				text     = strings.clone(pt_str),
				page_idx = max(0, toml.get_or(pt_tbl, "page", 0)),
				pos      = {
					toml.get_or(pt_tbl, "x", s.page.margin_left),
					toml.get_or(pt_tbl, "y", s.page.margin_top),
				},
			}
			if parsed_st, ok_pst := theory.parse_text_style_spec(
				toml.get_or(pt_tbl, "style", ""),
				def_pt_style,
			); ok_pst && !theory.text_style_matches_default(parsed_st, def_pt_style) {
				pt_mark.style = parsed_st
			}
			if pt_off, ok_pt_off := parse_vec2_offset_pair(toml.get_or(pt_tbl, "offset", ""));
			   ok_pt_off {
				pt_mark.offset = pt_off
			}
			append(&s.page_texts, pt_mark)
		}
	}
	s.file_path = strings.clone(path)
	return s, true
}

load :: proc(path: string) -> (s: Score, ok: bool) {
	data, read_err := os.read_entire_file(path, context.allocator)
	if read_err != nil {
		return {}, false
	}
	defer delete(data)

	switch detect_score_format(path, data) {
	case .TOML:
		return load_toml_bytes(data, path)
	case .MusicXML:
		s, ok = load_musicxml_bytes(data, path)
		if ok {
			delete(s.file_path)
			s.file_path = toml_path_for_source(path)
		}
		return s, ok
	case .MIDI:
		s, ok = load_midi_bytes(data, path)
		if ok {
			delete(s.file_path)
			s.file_path = toml_path_for_source(path)
		}
		return s, ok
	}
	return {}, false
}

save_score :: proc(s: ^Score) -> bool {
	if len(s.file_path) == 0 {
		b := strings.builder_make()
		defer strings.builder_destroy(&b)
		s.file_path = strings.clone(build_score_filename(&b, s.title, ".toml"))
	}
	if save(s, s.file_path) {
		fmt.printfln("Saved %s", s.file_path)
		return true
	}
	fmt.eprintfln("Failed to save %s", s.file_path)
	return false
}

export_score_musicxml :: proc(s: ^Score) -> bool {
	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	path := score_export_filename(&b, s, ".musicxml")
	if export_musicxml(s, path) {
		fmt.printfln("Exported %s", path)
		return true
	}
	fmt.eprintfln("Failed to export %s", path)
	return false
}

export_score_midi :: proc(s: ^Score) -> bool {
	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	path := score_export_filename(&b, s, ".mid")
	if export_midi(s, path) {
		fmt.printfln("Exported %s", path)
		return true
	}
	fmt.eprintfln("Failed to export %s", path)
	return false
}