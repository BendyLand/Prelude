package score

import "../../shared"
import "../theory"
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
