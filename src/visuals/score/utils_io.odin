package score

import "../../shared"
import "../theory"
import "core:fmt"
import "core:strconv"
import "core:strings"

build_score_filename :: proc(b: ^strings.Builder, title: string, ext: string) -> string {
	for i in 0 ..< len(title) {
		c := title[i]
		is_alnum := (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9')
		if is_alnum || c == '-' || c == '_' {
			strings.write_byte(b, c)
		}
		else if c == ' ' || c == '\t' {
			if len(b.buf) > 0 && b.buf[len(b.buf) - 1] != '_' {
				strings.write_byte(b, '_')
			}
		}
	}

	for len(b.buf) > 0 {
		last := b.buf[len(b.buf) - 1]
		if last == '_' || last == '-' {
			pop(&b.buf)
		}
		else {
			break
		}
	}

	if len(b.buf) == 0 {
		strings.write_string(b, "score")
	}
	strings.write_string(b, ext)
	return strings.to_string(b^)
}

score_pdf_filename :: proc(b: ^strings.Builder, s: ^Score) -> string {
	strings.builder_reset(b)
	build_score_filename(b, s.title, "")
	if iso_idx, is_iso := isolated_part_index(s); is_iso {
		part_b := strings.builder_make()
		defer strings.builder_destroy(&part_b)
		part_name := s.parts[iso_idx].name
		part_stem := len(part_name) > 0 ? build_score_filename(&part_b, part_name, "") : "part"
		strings.write_byte(b, '_')
		strings.write_string(b, part_stem)
	}
	strings.write_string(b, ".pdf")
	return strings.to_string(b^)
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

// ---------------------------------------------------------------------------
// General MIDI Program <-> Sound_Kind & Transposition Helpers
// ---------------------------------------------------------------------------

@(private = "package")
sound_to_gm_program :: proc(sound: theory.Sound_Kind, part_name: string) -> u8 {
	inst := shared.resolve_sound_instrument(sound, part_name)
	switch inst {
	case .Sine:
		return 80 // Lead 1 (square/pure)
	case .Piano:
		return 0 // Acoustic Grand Piano
	case .Harpsichord:
		return 6 // Harpsichord
	case .Guitar:
		return 24 // Acoustic Guitar (nylon)
	case .Harp:
		return 46 // Orchestral Harp
	case .Pizzicato:
		return 45 // Pizzicato Strings
	case .Mallet:
		return 12 // Marimba
	case .Brass:
		if shared.contains_ci(part_name, "trombone") {
			return 57
		}
		if shared.contains_ci(part_name, "tuba") {
			return 58
		}
		if shared.contains_ci(part_name, "horn") {
			return 60
		}
		return 56 // Trumpet
	case .Flute:
		if shared.contains_ci(part_name, "piccolo") {
			return 72
		}
		return 73 // Flute
	case .Clarinet:
		if shared.contains_ci(part_name, "alto sax") {
			return 65
		}
		if shared.contains_ci(part_name, "tenor sax") {
			return 66
		}
		if shared.contains_ci(part_name, "baritone sax") || shared.contains_ci(part_name, "bari sax") {
			return 67
		}
		if shared.contains_ci(part_name, "soprano sax") {
			return 64
		}
		return 71 // Clarinet
	case .Oboe:
		if shared.contains_ci(part_name, "english horn") || shared.contains_ci(part_name, "cor anglais") {
			return 69
		}
		if shared.contains_ci(part_name, "bassoon") {
			return 70
		}
		return 68 // Oboe
	case .Strings:
		if shared.contains_ci(part_name, "viola") {
			return 41
		}
		if shared.contains_ci(part_name, "cello") {
			return 42
		}
		if shared.contains_ci(part_name, "contrabass") || shared.contains_ci(part_name, "double bass") {
			return 43
		}
		if shared.contains_ci(part_name, "violin") {
			return 40
		}
		return 48 // String Ensemble 1
	case .Choir:
		return 52 // Choir Aahs
	}
	return 0
}

@(private = "package")
gm_program_to_sound :: proc(prog: int) -> (theory.Sound_Kind, string) {
	p := clamp(prog, 0, 127)
	switch p {
	case 0 ..= 5:
		return .Piano, "Piano"
	case 6, 7:
		return .Harpsichord, "Harpsichord"
	case 8 ..= 15, 47:
		return .Mallet, "Marimba"
	case 16 ..= 23:
		return .Choir, "Organ"
	case 24 ..= 31:
		return .Guitar, "Acoustic Guitar"
	case 32 ..= 39:
		return .Strings, "Acoustic Bass"
	case 40:
		return .Strings, "Violin"
	case 41:
		return .Strings, "Viola"
	case 42:
		return .Strings, "Violoncello"
	case 43:
		return .Strings, "Double Bass"
	case 44, 48 ..= 51:
		return .Strings, "Strings"
	case 45:
		return .Pizzicato, "Pizzicato Strings"
	case 46:
		return .Harp, "Concert Harp"
	case 52 ..= 55:
		return .Choir, "Choir"
	case 56, 59:
		return .Brass, "Trumpet"
	case 57:
		return .Brass, "Trombone"
	case 58:
		return .Brass, "Tuba"
	case 60 ..= 63:
		return .Brass, "Horn"
	case 64 ..= 67:
		return .Clarinet, "Saxophone"
	case 68:
		return .Oboe, "Oboe"
	case 69:
		return .Oboe, "English Horn"
	case 70:
		return .Oboe, "Bassoon"
	case 71:
		return .Clarinet, "Clarinet"
	case 72:
		return .Flute, "Piccolo"
	case 73 ..= 79:
		return .Flute, "Flute"
	case 80 ..= 87:
		return .Sine, "Synth Lead"
	case:
		return .Piano, "Part"
	}
}

@(private = "package")
concert_fifths_from_written :: proc(written_fifths: i8, tr: theory.Transposition) -> i8 {
	if tr.diatonic == 0 && tr.chromatic == 0 {
		return clamp(written_fifths, -7, 7)
	}
	delta := 7 * int(tr.chromatic) - 12 * int(tr.diatonic)
	fifths := int(written_fifths) + delta
	for fifths > 6 {
		fifths -= 12
	}
	for fifths < -6 {
		fifths += 12
	}
	return i8(clamp(fifths, -7, 7))
}

@(private = "file")
write_rehearsal_float :: proc(b: ^strings.Builder, val: f32) {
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
parse_rehearsal_xy :: proc(raw: string) -> ([2]f32, bool) {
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
write_escaped_rehearsal_label :: proc(b: ^strings.Builder, text: string) {
	hex_digits := "0123456789ABCDEF"
	for i in 0 ..< len(text) {
		ch := text[i]
		if ch == ' ' {
			strings.write_byte(b, '~')
		}
		else if ch <= 0x20 ||
		   ch == '%' ||
		   ch == '~' ||
		   ch == '(' ||
		   ch == ')' ||
		   ch == '"' ||
		   ch == '\\' {
			strings.write_byte(b, '%')
			strings.write_byte(b, hex_digits[(ch >> 4) & 0x0F])
			strings.write_byte(b, hex_digits[ch & 0x0F])
		}
		else {
			strings.write_byte(b, ch)
		}
	}
}

@(private = "file")
unescape_rehearsal_label :: proc(raw: string) -> string {
	b := strings.builder_make()
	hex_nibble :: proc "contextless" (c: u8) -> (u8, bool) {
		if c >= '0' && c <= '9' {
			return c - '0', true
		}
		if c >= 'A' && c <= 'F' {
			return 10 + (c - 'A'), true
		}
		if c >= 'a' && c <= 'f' {
			return 10 + (c - 'a'), true
		}
		return 0, false
	}
	i := 0
	for i < len(raw) {
		ch := raw[i]
		if ch == '~' {
			strings.write_byte(&b, ' ')
			i += 1
			continue
		}
		if ch == '%' && i + 2 < len(raw) {
			hi, ok_hi := hex_nibble(raw[i + 1])
			lo, ok_lo := hex_nibble(raw[i + 2])
			if ok_hi && ok_lo {
				strings.write_byte(&b, (hi << 4) | lo)
				i += 3
				continue
			}
		}
		strings.write_byte(&b, ch)
		i += 1
	}
	return strings.to_string(b)
}

@(private = "package")
has_any_rehearsal_marks :: proc(marks: []Rehearsal_Mark, total_bars: int) -> bool {
	for rm in marks {
		if rm.measure < 0 || rm.measure >= total_bars || rm.kind == .None {
			continue
		}
		if rm.kind == .Custom && len(rm.label) == 0 {
			continue
		}
		return true
	}
	return false
}

@(private = "package")
write_rehearsal_marks_line :: proc(
	b: ^strings.Builder,
	marks: []Rehearsal_Mark,
	total_bars: int,
) {
	if !has_any_rehearsal_marks(marks, total_bars) {
		return
	}
	strings.write_string(b, "rehearsals = \"")
	first := true
	for rm in marks {
		if rm.measure < 0 || rm.measure >= total_bars || rm.kind == .None {
			continue
		}
		if rm.kind == .Custom && len(rm.label) == 0 {
			continue
		}
		if !first {
			strings.write_byte(b, ' ')
		}
		first = false
		fmt.sbprintf(b, "%d:", rm.measure)
		switch rm.kind {
		case .None:
		case .Measure_Number:
			strings.write_string(b, "num")
		case .Letter:
			strings.write_string(b, "letter")
		case .Custom:
			strings.write_byte(b, '=')
			write_escaped_rehearsal_label(b, rm.label)
		}
		if has_vec2_offset(rm.offset) {
			strings.write_byte(b, '(')
			write_rehearsal_float(b, rm.offset.x)
			strings.write_byte(b, ',')
			write_rehearsal_float(b, rm.offset.y)
			strings.write_byte(b, ')')
		}
	}
	strings.write_string(b, "\"\n")
}

@(private = "package")
parse_rehearsal_marks_line :: proc(raw: string, out: ^[dynamic]Rehearsal_Mark) {
	if len(raw) == 0 || out == nil {
		return
	}
	tokens := strings.fields(raw)
	defer delete(tokens)
	for tok in tokens {
		colon := strings.index_byte(tok, ':')
		if colon <= 0 || colon + 1 >= len(tok) {
			continue
		}
		m_idx, ok_m := strconv.parse_int(tok[:colon])
		if !ok_m || m_idx < 0 || m_idx >= MAX_MEASURES {
			continue
		}
		rhs := tok[colon + 1:]
		off := [2]f32{}
		if lp := strings.last_index_byte(rhs, '('); lp > 0 && rhs[len(rhs) - 1] == ')' {
			if parsed_off, ok_off := parse_rehearsal_xy(rhs[lp + 1 : len(rhs) - 1]); ok_off {
				off = parsed_off
				rhs = rhs[:lp]
			}
		}
		if len(rhs) == 0 {
			continue
		}
		kind := Rehearsal_Mark_Kind.None
		lbl := ""
		if rhs[0] == '=' {
			lbl = unescape_rehearsal_label(rhs[1:])
			if len(lbl) == 0 {
				delete(lbl)
				continue
			}
			kind = .Custom
		}
		else if strings.equal_fold(rhs, "num") ||
		   strings.equal_fold(rhs, "number") ||
		   strings.equal_fold(rhs, "measure") ||
		   strings.equal_fold(rhs, "bar") ||
		   rhs == "#" {
			kind = .Measure_Number
		}
		else if strings.equal_fold(rhs, "letter") || strings.equal_fold(rhs, "auto") {
			kind = .Letter
		}
		else {
			lbl = unescape_rehearsal_label(rhs)
			if len(lbl) == 0 {
				delete(lbl)
				continue
			}
			kind = .Custom
		}

		replaced := false
		for &existing in out^ {
			if existing.measure == m_idx {
				delete(existing.label)
				existing = Rehearsal_Mark {
					kind    = kind,
					measure = m_idx,
					label   = lbl,
					offset  = off,
				}
				replaced = true
				break
			}
		}
		if !replaced {
			append(
				out,
				Rehearsal_Mark {
					kind    = kind,
					measure = m_idx,
					label   = lbl,
					offset  = off,
				},
			)
		}
	}
	sort_rehearsal_marks(out[:])
}

@(private = "package")
import_musicxml_rehearsal_direction :: proc(
	s: ^Score,
	staff: ^Staff,
	m_idx: int,
	dir_beat: theory.Rational,
	rtxt: string,
	is_top_part: bool,
) {
	if len(rtxt) == 0 {
		delete(rtxt)
		return
	}
	if is_top_part && dir_beat.num <= 0 && m_idx >= 0 && m_idx < MAX_MEASURES {
		num_buf: [16]u8
		bar_num_str := fmt.bprintf(num_buf[:], "%d", m_idx + 1)
		kind: Rehearsal_Mark_Kind = rtxt == bar_num_str ? .Measure_Number : .Custom
		lbl := kind == .Custom ? rtxt : ""
		if kind != .Custom {
			delete(rtxt)
		}
		for &existing in s.rehearsal_marks {
			if existing.measure == m_idx {
				delete(existing.label)
				existing.kind = kind
				existing.label = lbl
				return
			}
		}
		insert_at := len(s.rehearsal_marks)
		for rm, i in s.rehearsal_marks {
			if rm.measure > m_idx {
				insert_at = i
				break
			}
		}
		inject_at(
			&s.rehearsal_marks,
			insert_at,
			Rehearsal_Mark{kind = kind, measure = m_idx, label = lbl},
		)
		return
	}
	rb := strings.builder_make()
	strings.write_byte(&rb, '[')
	strings.write_string(&rb, rtxt)
	strings.write_byte(&rb, ']')
	delete(rtxt)
	append(
		&staff.texts,
		Staff_Text {
			text    = strings.to_string(rb),
			measure = m_idx,
			beat    = dir_beat,
			style   = theory.Text_Style {
				font  = .Sans,
				bold  = true,
				align = .Left,
				size  = 11.5,
			},
		},
	)
}
