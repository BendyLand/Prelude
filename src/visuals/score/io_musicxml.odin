package score

import "../../shared"
import "../layer"
import "../theory"
import "core:compress/deflate"
import "core:encoding/xml"
import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"

// ---------------------------------------------------------------------------
// General MIDI Program <-> Sound_Kind Helpers (shared with io_midi.odin)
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

// ---------------------------------------------------------------------------
// Compressed MusicXML (.mxl) ZIP Extractor
// ---------------------------------------------------------------------------

@(private = "file")
read_u16le :: proc(buf: []u8, off: int) -> (u16, bool) {
	if off < 0 || off + 2 > len(buf) {
		return 0, false
	}
	return u16(buf[off]) | (u16(buf[off + 1]) << 8), true
}

@(private = "file")
read_u32le :: proc(buf: []u8, off: int) -> (u32, bool) {
	if off < 0 || off + 4 > len(buf) {
		return 0, false
	}
	return(
		u32(buf[off]) |
		(u32(buf[off + 1]) << 8) |
		(u32(buf[off + 2]) << 16) |
		(u32(buf[off + 3]) << 24) \
	),
		true
}

@(private = "file")
Zip_Entry_Meta :: struct {
	name:         string,
	method:       u16,
	comp_size:    u32,
	uncomp_size:  u32,
	local_offset: u32,
}

@(private = "file")
extract_zip_entry :: proc(archive: []u8, meta: Zip_Entry_Meta) -> (out: []u8, ok: bool) {
	lh := int(meta.local_offset)
	sig, ok_sig := read_u32le(archive, lh)
	if !ok_sig || sig != 0x04034b50 {
		return nil, false
	}
	fname_len, ok_fn := read_u16le(archive, lh + 26)
	extra_len, ok_ex := read_u16le(archive, lh + 28)
	if !ok_fn || !ok_ex {
		return nil, false
	}
	data_start := lh + 30 + int(fname_len) + int(extra_len)
	data_end := data_start + int(meta.comp_size)
	if data_start < 0 || data_end > len(archive) || data_end < data_start {
		return nil, false
	}
	payload := archive[data_start:data_end]
	if meta.method == 0 {
		res := make([]u8, len(payload))
		copy(res, payload)
		return res, true
	}
	if meta.method == 8 {
		dyn_out: [dynamic]u8
		expected := meta.uncomp_size > 0 && meta.uncomp_size < 64 * 1024 * 1024 ? int(meta.uncomp_size) : -1
		if err := deflate.decompress_raw(&dyn_out, payload, expected); err != nil {
			delete(dyn_out)
			return nil, false
		}
		return dyn_out[:], true
	}
	return nil, false
}

@(private = "file")
parse_mxl_container_rootfile :: proc(container_xml: []u8) -> string {
	opts := xml.Options {
		flags = {.Ignore_Unsupported},
	}
	doc, err := xml.parse_bytes(container_xml, opts)
	if doc == nil || err != .None {
		if doc != nil {
			xml.destroy(doc)
		}
		return ""
	}
	defer xml.destroy(doc)

	for elem, idx in doc.elements {
		if elem.kind == .Element && elem.ident == "rootfile" {
			if full_path, found := xml.find_attribute_val_by_key(
				doc,
				xml.Element_ID(idx),
				"full-path",
			); found && len(full_path) > 0 {
				return strings.clone(full_path)
			}
		}
	}
	return ""
}

@(private = "file")
unpack_mxl_if_zip :: proc(raw_data: []u8) -> (xml_bytes: []u8, owns_bytes: bool, ok: bool) {
	if len(raw_data) < 4 ||
	   raw_data[0] != 'P' ||
	   raw_data[1] != 'K' ||
	   raw_data[2] != 3 ||
	   raw_data[3] != 4 {
		return raw_data, false, true
	}

	entries: [dynamic]Zip_Entry_Meta
	defer delete(entries)

	// Locate End of Central Directory record (PK\x05\x06) near the tail of the archive
	min_eocd := max(0, len(raw_data) - 65558)
	eocd_off := -1
	for i := len(raw_data) - 22; i >= min_eocd; i -= 1 {
		if raw_data[i] == 'P' &&
		   raw_data[i + 1] == 'K' &&
		   raw_data[i + 2] == 5 &&
		   raw_data[i + 3] == 6 {
			eocd_off = i
			break
		}
	}

	if eocd_off >= 0 {
		cd_count, ok_cnt := read_u16le(raw_data, eocd_off + 10)
		cd_off, ok_off := read_u32le(raw_data, eocd_off + 16)
		if ok_cnt && ok_off {
			pos := int(cd_off)
			for _ in 0 ..< int(cd_count) {
				sig, ok_s := read_u32le(raw_data, pos)
				if !ok_s || sig != 0x02014b50 || pos + 46 > len(raw_data) {
					break
				}
				method, _ := read_u16le(raw_data, pos + 10)
				comp_sz, _ := read_u32le(raw_data, pos + 20)
				uncomp_sz, _ := read_u32le(raw_data, pos + 24)
				fn_len, _ := read_u16le(raw_data, pos + 28)
				ex_len, _ := read_u16le(raw_data, pos + 30)
				cm_len, _ := read_u16le(raw_data, pos + 32)
				lh_off, _ := read_u32le(raw_data, pos + 42)
				name_end := pos + 46 + int(fn_len)
				if name_end > len(raw_data) {
					break
				}
				append(
					&entries,
					Zip_Entry_Meta {
						name = string(raw_data[pos + 46:name_end]),
						method = method,
						comp_size = comp_sz,
						uncomp_size = uncomp_sz,
						local_offset = lh_off,
					},
				)
				pos = name_end + int(ex_len) + int(cm_len)
			}
		}
	}

	// Fallback: walk sequential local headers if central directory wasn't found
	if len(entries) == 0 {
		pos := 0
		for pos + 30 <= len(raw_data) {
			sig, ok_s := read_u32le(raw_data, pos)
			if !ok_s || sig != 0x04034b50 {
				break
			}
			method, _ := read_u16le(raw_data, pos + 8)
			comp_sz, _ := read_u32le(raw_data, pos + 18)
			uncomp_sz, _ := read_u32le(raw_data, pos + 22)
			fn_len, _ := read_u16le(raw_data, pos + 26)
			ex_len, _ := read_u16le(raw_data, pos + 28)
			name_end := pos + 30 + int(fn_len)
			if name_end > len(raw_data) {
				break
			}
			append(
				&entries,
				Zip_Entry_Meta {
					name = string(raw_data[pos + 30:name_end]),
					method = method,
					comp_size = comp_sz,
					uncomp_size = uncomp_sz,
					local_offset = u32(pos),
				},
			)
			pos = name_end + int(ex_len) + int(comp_sz)
		}
	}

	if len(entries) == 0 {
		return nil, false, false
	}

	target_name := ""
	defer if len(target_name) > 0 {
		delete(target_name)
	}
	for e in entries {
		if shared.equal_ci(e.name, "META-INF/container.xml") {
			if c_bytes, ok_c := extract_zip_entry(raw_data, e); ok_c {
				target_name = parse_mxl_container_rootfile(c_bytes)
				delete(c_bytes)
			}
			break
		}
	}

	if len(target_name) > 0 {
		for e in entries {
			if e.name == target_name || shared.equal_ci(e.name, target_name) {
				if out, ok_e := extract_zip_entry(raw_data, e); ok_e {
					return out, true, true
				}
			}
		}
	}

	for e in entries {
		if strings.has_prefix(e.name, "META-INF/") || shared.contains_ci(e.name, "container.xml") {
			continue
		}
		if shared.contains_ci(e.name, ".musicxml") || shared.contains_ci(e.name, ".xml") {
			if out, ok_e := extract_zip_entry(raw_data, e); ok_e {
				return out, true, true
			}
		}
	}

	return nil, false, false
}

// ---------------------------------------------------------------------------
// XML DOM Traversal Helpers
// ---------------------------------------------------------------------------

@(private = "file")
xml_elem_text :: proc(doc: ^xml.Document, id: xml.Element_ID) -> string {
	if int(id) < 0 || int(id) >= int(doc.element_count) {
		return ""
	}
	el := doc.elements[id]
	for v in el.value {
		if str, is_str := v.(string); is_str {
			return strings.trim_space(str)
		}
	}
	return ""
}

@(private = "file")
xml_child_text :: proc(doc: ^xml.Document, parent_id: xml.Element_ID, ident: string) -> (string, bool) {
	if cid, ok := xml.find_child_by_ident(doc, parent_id, ident); ok {
		return xml_elem_text(doc, cid), true
	}
	return "", false
}

@(private = "file")
xml_child_int :: proc(doc: ^xml.Document, parent_id: xml.Element_ID, ident: string) -> (int, bool) {
	if txt, ok := xml_child_text(doc, parent_id, ident); ok && len(txt) > 0 {
		return strconv.parse_int(txt)
	}
	return 0, false
}

@(private = "file")
xml_child_f32 :: proc(doc: ^xml.Document, parent_id: xml.Element_ID, ident: string) -> (f32, bool) {
	if txt, ok := xml_child_text(doc, parent_id, ident); ok && len(txt) > 0 {
		return strconv.parse_f32(txt)
	}
	return 0.0, false
}

@(private = "file")
collapse_single_line :: proc(raw: string) -> string {
	trimmed := strings.trim_space(raw)
	if len(trimmed) == 0 {
		return ""
	}
	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	for i in 0 ..< len(trimmed) {
		c := trimmed[i]
		if c == '\r' || c == '\n' || c == '\t' {
			if len(b.buf) > 0 && b.buf[len(b.buf) - 1] != ' ' {
				strings.write_byte(&b, ' ')
			}
		}
		else {
			strings.write_byte(&b, c)
		}
	}
	return strings.clone(strings.trim_space(strings.to_string(b)))
}

@(private = "file")
musicxml_type_to_kind :: proc(type_str: string) -> (theory.Note_Kind, bool) {
	switch type_str {
	case "whole", "breve", "long", "maxima":
		return .Whole, true
	case "half":
		return .Half, true
	case "quarter":
		return .Quarter, true
	case "eighth":
		return .Eighth, true
	case "16th":
		return .Sixteenth, true
	case "32nd", "64th", "128th", "256th":
		return .Thirty_Second, true
	}
	return .Quarter, false
}

@(private = "file")
musicxml_kind_to_type :: proc(kind: theory.Note_Kind) -> string {
	switch kind {
	case .Whole:
		return "whole"
	case .Half:
		return "half"
	case .Quarter:
		return "quarter"
	case .Eighth:
		return "eighth"
	case .Sixteenth:
		return "16th"
	case .Thirty_Second:
		return "32nd"
	}
	return "quarter"
}

@(private = "file")
rational_from_kind_and_dots :: proc(kind: theory.Note_Kind, dots: int) -> theory.Rational {
	base := theory.NOTE_KIND_RATIONALS[kind]
	switch clamp(dots, 0, 2) {
	case 1:
		return theory.rational_reduce({base.num * 3, base.den * 2})
	case 2:
		return theory.rational_reduce({base.num * 7, base.den * 4})
	}
	return base
}

@(private = "file")
parse_musicxml_clef :: proc(doc: ^xml.Document, clef_id: xml.Element_ID) -> theory.Clef {
	sign, _ := xml_child_text(doc, clef_id, "sign")
	line, has_line := xml_child_int(doc, clef_id, "line")
	oct_chg, _ := xml_child_int(doc, clef_id, "clef-octave-change")
	if shared.equal_ci(sign, "F") {
		return .Bass
	}
	if shared.equal_ci(sign, "C") {
		if has_line && line == 4 {
			return .Tenor
		}
		return .Alto
	}
	if oct_chg < 0 {
		return .Treble_8vb
	}
	return .Treble
}

@(private = "file")
parse_musicxml_barline :: proc(doc: ^xml.Document, bar_id: xml.Element_ID) -> (style: theory.Barline_Style, is_left: bool) {
	if loc, has_loc := xml.find_attribute_val_by_key(doc, bar_id, "location"); has_loc {
		is_left = shared.equal_ci(loc, "left")
	}
	bar_style, _ := xml_child_text(doc, bar_id, "bar-style")
	rep_dir := ""
	if rep_id, has_rep := xml.find_child_by_ident(doc, bar_id, "repeat"); has_rep {
		rep_dir, _ = xml.find_attribute_val_by_key(doc, rep_id, "direction")
	}
	if shared.equal_ci(rep_dir, "forward") {
		return .Repeat_Start, is_left
	}
	if shared.equal_ci(rep_dir, "backward") {
		return .Repeat_End, is_left
	}
	switch bar_style {
	case "light-heavy":
		return .Final, is_left
	case "light-light":
		return .Double_Thin, is_left
	case "heavy":
		return .Single_Thick, is_left
	case "heavy-heavy", "heavy-light":
		return .Double_Thick, is_left
	case "dashed", "dotted":
		return .Dashed, is_left
	case "none":
		return .Invisible, is_left
	}
	return .Single_Thin, is_left
}

@(private = "file")
merge_barline_styles :: proc(existing, incoming: theory.Barline_Style) -> theory.Barline_Style {
	if incoming == .Single_Thin {
		return existing
	}
	if existing == .Single_Thin {
		return incoming
	}
	if (existing == .Repeat_End && incoming == .Repeat_Start) ||
	   (existing == .Repeat_Start && incoming == .Repeat_End) {
		return .Repeat_Both
	}
	return incoming
}

@(private = "file")
parse_musicxml_articulations :: proc(doc: ^xml.Document, art_id: xml.Element_ID) -> theory.Articulation_Kind {
	has_stac := false
	has_staccatiss := false
	has_ten := false
	has_acc := false
	has_marc := false

	for v in doc.elements[art_id].value {
		cid, is_el := v.(xml.Element_ID)
		if !is_el || doc.elements[cid].kind != .Element {
			continue
		}
		switch doc.elements[cid].ident {
		case "staccato":
			has_stac = true
		case "staccatissimo", "spiccato":
			has_staccatiss = true
		case "tenuto":
			has_ten = true
		case "accent":
			has_acc = true
		case "strong-accent":
			has_marc = true
		}
	}

	if has_marc && has_stac {
		return .Marcato_Staccato
	}
	if has_marc && has_ten {
		return .Marcato_Tenuto
	}
	if has_acc && has_stac {
		return .Accent_Staccato
	}
	if has_ten && has_stac {
		return .Tenuto_Staccato
	}
	if has_ten && has_acc {
		return .Tenuto_Accent
	}
	if has_marc {
		return .Marcato
	}
	if has_acc {
		return .Accent
	}
	if has_staccatiss {
		return .Staccatissimo
	}
	if has_ten {
		return .Tenuto
	}
	if has_stac {
		return .Staccato
	}
	return .None
}

@(private = "file")
sound_from_musicxml_hint :: proc(inst_sound, part_name: string, midi_prog_1based: int) -> theory.Sound_Kind {
	if midi_prog_1based >= 1 && midi_prog_1based <= 128 {
		snd, _ := gm_program_to_sound(midi_prog_1based - 1)
		return snd
	}
	if len(inst_sound) > 0 {
		if shared.contains_ci(inst_sound, "harpsichord") {
			return .Harpsichord
		}
		if shared.contains_ci(inst_sound, "piano") || shared.contains_ci(inst_sound, "keyboard") {
			return .Piano
		}
		if shared.contains_ci(inst_sound, "harp") {
			return .Harp
		}
		if shared.contains_ci(inst_sound, "guitar") || shared.contains_ci(inst_sound, "pluck") {
			return .Guitar
		}
		if shared.contains_ci(inst_sound, "pizz") {
			return .Pizzicato
		}
		if shared.contains_ci(inst_sound, "marimba") ||
		   shared.contains_ci(inst_sound, "pitched-percussion") ||
		   shared.contains_ci(inst_sound, "xylophone") ||
		   shared.contains_ci(inst_sound, "vibraphone") {
			return .Mallet
		}
		if shared.contains_ci(inst_sound, "brass") {
			return .Brass
		}
		if shared.contains_ci(inst_sound, "flute") {
			return .Flute
		}
		if shared.contains_ci(inst_sound, "reed.clarinet") ||
		   shared.contains_ci(inst_sound, "reed.saxophone") {
			return .Clarinet
		}
		if shared.contains_ci(inst_sound, "reed.oboe") ||
		   shared.contains_ci(inst_sound, "reed.bassoon") ||
		   shared.contains_ci(inst_sound, "reed.english-horn") {
			return .Oboe
		}
		if shared.contains_ci(inst_sound, "strings") {
			return .Strings
		}
		if shared.contains_ci(inst_sound, "voice") {
			return .Choir
		}
	}
	_ = part_name
	return .Auto
}

// ---------------------------------------------------------------------------
// MusicXML Import
// ---------------------------------------------------------------------------

@(private = "file")
MXML_Part_Spec :: struct {
	id:        string,
	name:      string,
	sound:     theory.Sound_Kind,
	transpose: theory.Transposition,
	measures:  [dynamic]xml.Element_ID,
}

@(private = "file")
Open_Wedge :: struct {
	active: bool,
	kind:   theory.Dynamic_Kind,
	m_idx:  int,
	beat:   theory.Rational,
}

@(private = "file")
Open_Slur :: struct {
	active: bool,
	kind:   theory.Phrase_Kind,
	m_idx:  int,
	beat:   theory.Rational,
}

@(private = "file")
Last_Voice_Entry :: struct {
	valid:     bool,
	entry_idx: int,
}

@(private = "package")
load_musicxml_bytes :: proc(raw_data: []u8, path: string) -> (s: Score, ok: bool) {
	xml_bytes, owns_xml, unpacked := unpack_mxl_if_zip(raw_data)
	if !unpacked || len(xml_bytes) == 0 {
		return {}, false
	}
	defer if owns_xml {
		delete(xml_bytes)
	}

	opts := xml.Options {
		flags = {.Ignore_Unsupported, .Decode_SGML_Entities},
	}
	doc, xml_err := xml.parse_bytes(xml_bytes, opts)
	if doc == nil || xml_err != .None || doc.element_count == 0 {
		if doc != nil {
			xml.destroy(doc)
		}
		return {}, false
	}
	defer xml.destroy(doc)

	root_id := xml.Element_ID(0)
	root_ident := doc.elements[root_id].ident
	is_partwise := root_ident == "score-partwise"
	is_timewise := root_ident == "score-timewise"
	if !is_partwise && !is_timewise {
		return {}, false
	}

	s.version = FORMAT_VERSION
	s.page = layer.default_page_setup()

	raw_title := ""
	raw_subtitle := ""
	raw_composer := ""

	if work_id, has_work := xml.find_child_by_ident(doc, root_id, "work"); has_work {
		if wt, ok_wt := xml_child_text(doc, work_id, "work-title"); ok_wt && len(wt) > 0 {
			raw_title = wt
		}
		if ws, ok_ws := xml_child_text(doc, work_id, "work-subtitle"); ok_ws && len(ws) > 0 {
			raw_subtitle = ws
		}
	}
	if len(raw_title) == 0 {
		if mt, ok_mt := xml_child_text(doc, root_id, "movement-title"); ok_mt && len(mt) > 0 {
			raw_title = mt
		}
	}
	if ident_id, has_ident := xml.find_child_by_ident(doc, root_id, "identification"); has_ident {
		for v in doc.elements[ident_id].value {
			cid, is_el := v.(xml.Element_ID)
			if !is_el || doc.elements[cid].kind != .Element || doc.elements[cid].ident != "creator" {
				continue
			}
			ctype, _ := xml.find_attribute_val_by_key(doc, cid, "type")
			if len(ctype) == 0 || shared.equal_ci(ctype, "composer") {
				txt := xml_elem_text(doc, cid)
				if len(txt) > 0 {
					raw_composer = txt
					break
				}
			}
		}
	}

	// Fallback to <credit> elements for title / subtitle / composer if omitted in <work>/<identification>
	for v in doc.elements[root_id].value {
		cid, is_el := v.(xml.Element_ID)
		if !is_el || doc.elements[cid].kind != .Element || doc.elements[cid].ident != "credit" {
			continue
		}
		ctype, _ := xml_child_text(doc, cid, "credit-type")
		cwords, _ := xml_child_text(doc, cid, "credit-words")
		if len(cwords) == 0 {
			continue
		}
		if len(raw_title) == 0 && shared.equal_ci(ctype, "title") {
			raw_title = cwords
		}
		else if len(raw_subtitle) == 0 && shared.equal_ci(ctype, "subtitle") {
			raw_subtitle = cwords
		}
		else if len(raw_composer) == 0 && shared.equal_ci(ctype, "composer") {
			raw_composer = cwords
		}
	}

	s.title = len(raw_title) > 0 ? collapse_single_line(raw_title) : stem_to_default_title(path)
	s.subtitle = collapse_single_line(raw_subtitle)
	s.composer = collapse_single_line(raw_composer)

	// Parse <defaults> scaling and page layout if present
	if def_id, has_def := xml.find_child_by_ident(doc, root_id, "defaults"); has_def {
		pt_per_tenth: f32 = s.page.staff_space_pt / 10.0
		if sc_id, has_sc := xml.find_child_by_ident(doc, def_id, "scaling"); has_sc {
			mm, ok_mm := xml_child_f32(doc, sc_id, "millimeters")
			tn, ok_tn := xml_child_f32(doc, sc_id, "tenths")
			if ok_mm && ok_tn && mm > 0.0 && tn > 0.0 {
				pt_per_tenth = (mm / tn) * (72.0 / 25.4)
				s.page.staff_space_pt = clamp(pt_per_tenth * 10.0, 3.5, 12.0)
			}
		}
		if pl_id, has_pl := xml.find_child_by_ident(doc, def_id, "page-layout"); has_pl {
			if pw, ok_pw := xml_child_f32(doc, pl_id, "page-width"); ok_pw && pw > 0.0 {
				s.page.width_pt = clamp(pw * pt_per_tenth, 240.0, 2400.0)
			}
			if ph, ok_ph := xml_child_f32(doc, pl_id, "page-height"); ok_ph && ph > 0.0 {
				s.page.height_pt = clamp(ph * pt_per_tenth, 240.0, 2400.0)
			}
			for v in doc.elements[pl_id].value {
				mid, is_el := v.(xml.Element_ID)
				if !is_el ||
				   doc.elements[mid].kind != .Element ||
				   doc.elements[mid].ident != "page-margins" {
					continue
				}
				mtype, _ := xml.find_attribute_val_by_key(doc, mid, "type")
				if len(mtype) > 0 && !shared.equal_ci(mtype, "both") && !shared.equal_ci(mtype, "odd") {
					continue
				}
				if ml, ok_ml := xml_child_f32(doc, mid, "left-margin"); ok_ml && ml >= 0.0 {
					s.page.margin_left = clamp(ml * pt_per_tenth, 18.0, 220.0)
				}
				if mr, ok_mr := xml_child_f32(doc, mid, "right-margin"); ok_mr && mr >= 0.0 {
					s.page.margin_right = clamp(mr * pt_per_tenth, 18.0, 220.0)
				}
				if mt, ok_mt := xml_child_f32(doc, mid, "top-margin"); ok_mt && mt >= 0.0 {
					s.page.margin_top = clamp(mt * pt_per_tenth, 18.0, 220.0)
				}
				if mb, ok_mb := xml_child_f32(doc, mid, "bottom-margin"); ok_mb && mb >= 0.0 {
					s.page.margin_bottom = clamp(mb * pt_per_tenth, 18.0, 220.0)
				}
				break
			}
		}
	}

	part_specs: [dynamic]MXML_Part_Spec
	defer {
		for &ps in part_specs {
			delete(ps.name)
			delete(ps.measures)
		}
		delete(part_specs)
	}

	if pl_id, has_pl := xml.find_child_by_ident(doc, root_id, "part-list"); has_pl {
		for v in doc.elements[pl_id].value {
			sp_id, is_el := v.(xml.Element_ID)
			if !is_el ||
			   doc.elements[sp_id].kind != .Element ||
			   doc.elements[sp_id].ident != "score-part" {
				continue
			}
			if len(part_specs) >= MAX_PARTS {
				break
			}
			pid, _ := xml.find_attribute_val_by_key(doc, sp_id, "id")
			pname_raw, _ := xml_child_text(doc, sp_id, "part-name")
			inst_sound := ""
			if si_id, has_si := xml.find_child_by_ident(doc, sp_id, "score-instrument"); has_si {
				if len(pname_raw) == 0 {
					pname_raw, _ = xml_child_text(doc, si_id, "instrument-name")
				}
				inst_sound, _ = xml_child_text(doc, si_id, "instrument-sound")
			}
			midi_prog := 0
			if mi_id, has_mi := xml.find_child_by_ident(doc, sp_id, "midi-instrument"); has_mi {
				midi_prog, _ = xml_child_int(doc, mi_id, "midi-program")
			}
			clean_name := collapse_single_line(pname_raw)
			if len(clean_name) == 0 {
				delete(clean_name)
				buf: [24]u8
				clean_name = strings.clone(fmt.bprintf(buf[:], "Part %d", len(part_specs) + 1))
			}
			append(
				&part_specs,
				MXML_Part_Spec {
					id = pid,
					name = clean_name,
					sound = sound_from_musicxml_hint(inst_sound, clean_name, midi_prog),
					transpose = theory.default_transposition_for_name(clean_name),
				},
			)
		}
	}

	find_or_add_part_spec :: proc(specs: ^[dynamic]MXML_Part_Spec, pid: string) -> int {
		for &ps, idx in specs {
			if ps.id == pid {
				return idx
			}
		}
		if len(specs^) >= MAX_PARTS {
			return -1
		}
		buf: [24]u8
		pname := strings.clone(fmt.bprintf(buf[:], "Part %d", len(specs^) + 1))
		append(specs, MXML_Part_Spec{id = pid, name = pname})
		return len(specs^) - 1
	}

	if is_partwise {
		for v in doc.elements[root_id].value {
			p_el, is_el := v.(xml.Element_ID)
			if !is_el || doc.elements[p_el].kind != .Element || doc.elements[p_el].ident != "part" {
				continue
			}
			pid, _ := xml.find_attribute_val_by_key(doc, p_el, "id")
			spec_idx := find_or_add_part_spec(&part_specs, pid)
			if spec_idx < 0 {
				continue
			}
			for mv in doc.elements[p_el].value {
				m_el, is_mel := mv.(xml.Element_ID)
				if !is_mel ||
				   doc.elements[m_el].kind != .Element ||
				   doc.elements[m_el].ident != "measure" {
					continue
				}
				if len(part_specs[spec_idx].measures) >= MAX_MEASURES {
					break
				}
				append(&part_specs[spec_idx].measures, m_el)
			}
		}
	}
	else {
		m_count := 0
		for v in doc.elements[root_id].value {
			m_el, is_el := v.(xml.Element_ID)
			if !is_el ||
			   doc.elements[m_el].kind != .Element ||
			   doc.elements[m_el].ident != "measure" {
				continue
			}
			if m_count >= MAX_MEASURES {
				break
			}
			m_count += 1
			for pv in doc.elements[m_el].value {
				p_el, is_pel := pv.(xml.Element_ID)
				if !is_pel ||
				   doc.elements[p_el].kind != .Element ||
				   doc.elements[p_el].ident != "part" {
					continue
				}
				pid, _ := xml.find_attribute_val_by_key(doc, p_el, "id")
				spec_idx := find_or_add_part_spec(&part_specs, pid)
				if spec_idx >= 0 && len(part_specs[spec_idx].measures) < MAX_MEASURES {
					append(&part_specs[spec_idx].measures, p_el)
				}
			}
		}
	}

	if len(part_specs) == 0 {
		destroy(&s)
		return {}, false
	}

	global_tempos: [MAX_MEASURES]f32
	global_ts: [MAX_MEASURES]theory.Rational
	global_key: [MAX_MEASURES]i8
	global_meta_set: [MAX_MEASURES]bool
	total_measures := 0
	MAX_PART_STAVES :: 4
	MAX_STAFF_VOICES :: 8

	for &ps in part_specs {
		if len(ps.measures) == 0 {
			continue
		}
		total_measures = max(total_measures, len(ps.measures))

		// Pre-scan part measures for max staff count, initial clefs, and initial transposition
		num_staves := 1
		staff_clefs := [MAX_PART_STAVES]theory.Clef{.Treble, .Bass, .Treble, .Bass}
		clef_assigned: [MAX_PART_STAVES]bool
		part_tr := ps.transpose
		found_tr := false

		for m_el in ps.measures {
			for mv in doc.elements[m_el].value {
				cid, is_el := mv.(xml.Element_ID)
				if !is_el || doc.elements[cid].kind != .Element {
					continue
				}
				ident := doc.elements[cid].ident
				if ident == "attributes" {
					if st_cnt, ok_st := xml_child_int(doc, cid, "staves"); ok_st {
						num_staves = max(num_staves, clamp(st_cnt, 1, MAX_PART_STAVES))
					}
					for av in doc.elements[cid].value {
						acid, is_ael := av.(xml.Element_ID)
						if !is_ael || doc.elements[acid].kind != .Element {
							continue
						}
						if doc.elements[acid].ident == "clef" {
							cnum := 1
							if num_str, has_num := xml.find_attribute_val_by_key(
								doc,
								acid,
								"number",
							); has_num {
								if parsed_n, ok_n := strconv.parse_int(num_str); ok_n {
									cnum = parsed_n
								}
							}
							num_staves = max(num_staves, clamp(cnum, 1, MAX_PART_STAVES))
							s_i := clamp(cnum - 1, 0, MAX_PART_STAVES - 1)
							if !clef_assigned[s_i] {
								staff_clefs[s_i] = parse_musicxml_clef(doc, acid)
								clef_assigned[s_i] = true
							}
						}
						else if doc.elements[acid].ident == "transpose" && !found_tr {
							d_val, _ := xml_child_int(doc, acid, "diatonic")
							c_val, ok_c := xml_child_int(doc, acid, "chromatic")
							oct_val, _ := xml_child_int(doc, acid, "octave-change")
							if ok_c || oct_val != 0 {
								tot_c := c_val + oct_val * 12
								tot_d := d_val + oct_val * 7
								if d_val == 0 && c_val != 0 {
									// Approximate diatonic steps if MusicXML omitted <diatonic>
									@(static, rodata)
									semi_to_diat := [12]int{0, 0, 1, 2, 2, 3, 3, 4, 5, 5, 6, 6}
									abs_c := abs(c_val)
									approx_d := (abs_c / 12) * 7 + semi_to_diat[abs_c % 12]
									tot_d = (c_val < 0 ? -approx_d : approx_d) + oct_val * 7
								}
								part_tr = theory.Transposition {
									diatonic  = i8(clamp(tot_d, -28, 28)),
									chromatic = i8(clamp(tot_c, -48, 48)),
								}
								found_tr = true
							}
						}
					}
				}
				else if ident == "note" {
					if st_n, ok_sn := xml_child_int(doc, cid, "staff"); ok_sn {
						num_staves = max(num_staves, clamp(st_n, 1, MAX_PART_STAVES))
					}
				}
			}
		}

		part := Part {
			name      = strings.clone(ps.name),
			sound     = ps.sound,
			transpose = part_tr,
		}
		for st_i in 0 ..< num_staves {
			append(&part.staves, Staff{clef = staff_clefs[st_i]})
		}

		divisions := 1
		cur_ts := theory.Rational{4, 4}
		cur_written_fifths: i8 = 0
		cur_tr := part_tr
		cur_bpm: f32 = 0.0

		wedges: [MAX_PART_STAVES][8]Open_Wedge
		slurs: [MAX_PART_STAVES][8]Open_Slur

		for m_el, m_idx in ps.measures {
			// Per-measure voice mapping per staff
			voice_tags: [MAX_PART_STAVES][MAX_STAFF_VOICES]string
			voice_tag_cnt: [MAX_PART_STAVES]int
			last_entry: [MAX_PART_STAVES][MAX_STAFF_VOICES]Last_Voice_Entry
			cursor := theory.Rational{0, 1}

			for st_i in 0 ..< num_staves {
				ensure_staff_measure(
					&part.staves[st_i],
					m_idx,
					cur_ts.num,
					cur_ts.den,
					concert_fifths_from_written(cur_written_fifths, cur_tr),
					cur_bpm,
				)
			}

			for mv in doc.elements[m_el].value {
				cid, is_el := mv.(xml.Element_ID)
				if !is_el || doc.elements[cid].kind != .Element {
					continue
				}
				switch doc.elements[cid].ident {
				case "print":
					new_sys, _ := xml.find_attribute_val_by_key(doc, cid, "new-system")
					new_pg, _ := xml.find_attribute_val_by_key(doc, cid, "new-page")
					if m_idx > 0 &&
					   (shared.equal_ci(new_sys, "yes") || shared.equal_ci(new_pg, "yes")) {
						ensure_breaks_len(&s, m_idx + 1)
						s.breaks[m_idx] = .Force_Next
					}

				case "barline":
					bstyle, is_left := parse_musicxml_barline(doc, cid)
					if bstyle != .Single_Thin {
						if is_left {
							if m_idx == 0 {
								s.start_barline = merge_barline_styles(s.start_barline, bstyle)
							}
							else {
								ensure_barlines_len(&s, m_idx)
								s.barlines[m_idx - 1] = merge_barline_styles(
									s.barlines[m_idx - 1],
									bstyle,
								)
							}
						}
						else {
							ensure_barlines_len(&s, m_idx + 1)
							s.barlines[m_idx] = merge_barline_styles(s.barlines[m_idx], bstyle)
						}
					}

				case "attributes":
					if div_val, ok_d := xml_child_int(doc, cid, "divisions");
					   ok_d && div_val > 0 {
						divisions = div_val
					}
					if tr_id, has_tr := xml.find_child_by_ident(doc, cid, "transpose"); has_tr {
						d_val, _ := xml_child_int(doc, tr_id, "diatonic")
						c_val, ok_c := xml_child_int(doc, tr_id, "chromatic")
						oct_val, _ := xml_child_int(doc, tr_id, "octave-change")
						if ok_c || oct_val != 0 {
							tot_c := c_val + oct_val * 12
							tot_d := d_val + oct_val * 7
							if d_val == 0 && c_val != 0 {
								@(static, rodata)
								semi_to_diat := [12]int{0, 0, 1, 2, 2, 3, 3, 4, 5, 5, 6, 6}
								abs_c := abs(c_val)
								approx_d := (abs_c / 12) * 7 + semi_to_diat[abs_c % 12]
								tot_d = (c_val < 0 ? -approx_d : approx_d) + oct_val * 7
							}
							cur_tr = theory.Transposition {
								diatonic  = i8(clamp(tot_d, -28, 28)),
								chromatic = i8(clamp(tot_c, -48, 48)),
							}
						}
					}
					if key_id, has_k := xml.find_child_by_ident(doc, cid, "key"); has_k {
						if f_val, ok_f := xml_child_int(doc, key_id, "fifths"); ok_f {
							cur_written_fifths = i8(clamp(f_val, -7, 7))
						}
					}
					if time_id, has_t := xml.find_child_by_ident(doc, cid, "time"); has_t {
						sym, _ := xml.find_attribute_val_by_key(doc, time_id, "symbol")
						beats_v, ok_b := xml_child_int(doc, time_id, "beats")
						btype_v, ok_bt := xml_child_int(doc, time_id, "beat-type")
						if ok_b && ok_bt && beats_v > 0 && btype_v > 0 {
							cur_ts = {i32(clamp(beats_v, 1, 32)), i32(clamp(btype_v, 1, 32))}
						}
						else if shared.equal_ci(sym, "cut") {
							cur_ts = {2, 2}
						}
						else if shared.equal_ci(sym, "common") {
							cur_ts = {4, 4}
						}
					}
					c_fifths := concert_fifths_from_written(cur_written_fifths, cur_tr)
					for st_i in 0 ..< num_staves {
						part.staves[st_i].measures[m_idx].meta.time_sig = cur_ts
						part.staves[st_i].measures[m_idx].meta.key_sig = c_fifths
					}
					if !global_meta_set[m_idx] {
						global_ts[m_idx] = cur_ts
						global_key[m_idx] = c_fifths
						global_meta_set[m_idx] = true
					}

				case "backup":
					if dur_v, ok_d := xml_child_int(doc, cid, "duration"); ok_d && dur_v > 0 {
						step := theory.rational_reduce({i32(dur_v), i32(4 * max(1, divisions))})
						cursor = theory.rational_sub(cursor, step)
						if cursor.num < 0 {
							cursor = {0, 1}
						}
					}

				case "forward":
					if dur_v, ok_d := xml_child_int(doc, cid, "duration"); ok_d && dur_v > 0 {
						step := theory.rational_reduce({i32(dur_v), i32(4 * max(1, divisions))})
						cursor = theory.rational_add(cursor, step)
					}

				case "sound":
					if t_str, has_t := xml.find_attribute_val_by_key(doc, cid, "tempo"); has_t {
						if bpm_v, ok_b := strconv.parse_f32(t_str); ok_b && bpm_v > 0.0 {
							cur_bpm = theory.clamp_tempo_bpm(bpm_v)
							global_tempos[m_idx] = cur_bpm
						}
					}

				case "direction":
					st_num := 1
					if sn, ok_sn := xml_child_int(doc, cid, "staff"); ok_sn {
						st_num = sn
					}
					st_i := clamp(st_num - 1, 0, num_staves - 1)
					dir_beat := cursor
					if off_v, ok_off := xml_child_int(doc, cid, "offset"); ok_off && off_v != 0 {
						off_r := theory.rational_reduce({i32(off_v), i32(4 * max(1, divisions))})
						dir_beat = theory.rational_add(dir_beat, off_r)
						if dir_beat.num < 0 {
							dir_beat = {0, 1}
						}
					}
					cap := theory.measure_capacity(part.staves[st_i].measures[m_idx].meta)
					if theory.rational_cmp(dir_beat, cap) > 0 {
						dir_beat = cap
					}

					has_metronome_in_dir := false
					for dv in doc.elements[cid].value {
						dcid, is_del := dv.(xml.Element_ID)
						if !is_del || doc.elements[dcid].kind != .Element {
							continue
						}
						if doc.elements[dcid].ident == "sound" {
							if t_str, has_t := xml.find_attribute_val_by_key(doc, dcid, "tempo");
							   has_t {
								if bpm_v, ok_b := strconv.parse_f32(t_str); ok_b && bpm_v > 0.0 {
									cur_bpm = theory.clamp_tempo_bpm(bpm_v)
									global_tempos[m_idx] = cur_bpm
								}
							}
						}
						else if doc.elements[dcid].ident == "direction-type" {
							for dtv in doc.elements[dcid].value {
								dtid, is_dtel := dtv.(xml.Element_ID)
								if !is_dtel || doc.elements[dtid].kind != .Element {
									continue
								}
								switch doc.elements[dtid].ident {
								case "metronome":
									has_metronome_in_dir = true
									bunit, _ := xml_child_text(doc, dtid, "beat-unit")
									pm, ok_pm := xml_child_f32(doc, dtid, "per-minute")
									_, has_bdot := xml.find_child_by_ident(
										doc,
										dtid,
										"beat-unit-dot",
									)
									if ok_pm && pm > 0.0 {
										ukind, ok_uk := musicxml_type_to_kind(bunit)
										u_rat :=
											ok_uk ? rational_from_kind_and_dots(ukind, has_bdot ? 1 : 0) : theory.Rational{1, 4}
										q_mul := theory.rational_to_f32(u_rat) * 4.0
										cur_bpm = theory.clamp_tempo_bpm(
											pm * (q_mul > 0.0 ? q_mul : 1.0),
										)
										if global_tempos[m_idx] <= 0.0 {
											global_tempos[m_idx] = cur_bpm
										}
									}

								case "dynamics":
									for dynv in doc.elements[dtid].value {
										dyn_el, is_dyn := dynv.(xml.Element_ID)
										if !is_dyn || doc.elements[dyn_el].kind != .Element {
											continue
										}
										dtag := doc.elements[dyn_el].ident
										dkind, d_ok := theory.string_to_dynamic(dtag)
										if !d_ok {
											if dtag == "sf" ||
											   dtag == "sfp" ||
											   dtag == "sfpp" ||
											   dtag == "fz" ||
											   dtag == "rfz" ||
											   dtag == "rf" ||
											   dtag == "sffz" {
												dkind = .SFZ
												d_ok = true
											}
											else if dtag == "pppp" ||
											   dtag == "ppppp" ||
											   dtag == "pppppp" {
												dkind = .PPP
												d_ok = true
											}
											else if dtag == "ffff" ||
											   dtag == "fffff" ||
											   dtag == "ffffff" {
												dkind = .FFF
												d_ok = true
											}
										}
										if d_ok && dkind != .None {
											append(
												&part.staves[st_i].dynamics,
												theory.Dynamic_Mark {
													kind = dkind,
													start_measure = m_idx,
													start_beat = dir_beat,
													end_measure = m_idx,
													end_beat = dir_beat,
												},
											)
										}
									}

								case "wedge":
									wtype, _ := xml.find_attribute_val_by_key(doc, dtid, "type")
									wnum := 1
									if wn_str, has_wn := xml.find_attribute_val_by_key(
										doc,
										dtid,
										"number",
									); has_wn {
										if pn, ok_pn := strconv.parse_int(wn_str); ok_pn {
											wnum = pn
										}
									}
									w_slot := clamp(wnum - 1, 0, 7)
									if shared.equal_ci(wtype, "crescendo") {
										wedges[st_i][w_slot] = Open_Wedge {
											active = true,
											kind   = .Hairpin_Cresc,
											m_idx  = m_idx,
											beat   = dir_beat,
										}
									}
									else if shared.equal_ci(wtype, "diminuendo") {
										wedges[st_i][w_slot] = Open_Wedge {
											active = true,
											kind   = .Hairpin_Dim,
											m_idx  = m_idx,
											beat   = dir_beat,
										}
									}
									else if shared.equal_ci(wtype, "stop") {
										ow := &wedges[st_i][w_slot]
										if ow.active {
											end_m := m_idx
											end_b := dir_beat
											if compare_dynamic_pos(
												end_m,
												end_b,
												ow.m_idx,
												ow.beat,
											) <=
											   0 {
												end_b = cap
											}
											append(
												&part.staves[st_i].dynamics,
												theory.Dynamic_Mark {
													kind = ow.kind,
													start_measure = ow.m_idx,
													start_beat = ow.beat,
													end_measure = end_m,
													end_beat = end_b,
												},
											)
											ow.active = false
										}
									}

								case "words":
									if has_metronome_in_dir {
										continue
									}
									wtxt := strings.trim_space(xml_elem_text(doc, dtid))
									if len(wtxt) == 0 {
										continue
									}
									if dkind, d_ok := theory.string_to_dynamic(wtxt);
									   d_ok && theory.dynamic_is_spanner(dkind) {
										append(
											&part.staves[st_i].dynamics,
											theory.Dynamic_Mark {
												kind = dkind,
												start_measure = m_idx,
												start_beat = dir_beat,
												end_measure = m_idx,
												end_beat = cap,
											},
										)
									}
									else {
										clean_w := collapse_single_line(wtxt)
										if len(clean_w) > 0 {
											append(
												&part.staves[st_i].texts,
												Staff_Text {
													text = clean_w,
													measure = m_idx,
													beat = dir_beat,
												},
											)
										}
										else {
											delete(clean_w)
										}
									}
								}
							}
						}
					}

				case "note":
					if pr_attr, has_pr := xml.find_attribute_val_by_key(doc, cid, "print-object");
					   has_pr && shared.equal_ci(pr_attr, "no") {
						// Still advance timeline cursor for hidden spacer notes unless chord/grace
						_, is_gr_h := xml.find_child_by_ident(doc, cid, "grace")
						_, is_ch_h := xml.find_child_by_ident(doc, cid, "chord")
						if !is_gr_h && !is_ch_h {
							if dur_h, ok_dh := xml_child_int(doc, cid, "duration");
							   ok_dh && dur_h > 0 {
								cursor = theory.rational_add(
									cursor,
									theory.rational_reduce(
										{i32(dur_h), i32(4 * max(1, divisions))},
									),
								)
							}
						}
						continue
					}

					_, is_grace := xml.find_child_by_ident(doc, cid, "grace")
					_, is_chord := xml.find_child_by_ident(doc, cid, "chord")
					rest_id, is_rest := xml.find_child_by_ident(doc, cid, "rest")
					_, is_cue := xml.find_child_by_ident(doc, cid, "cue")
					if is_cue && is_grace {
						is_cue = false
					}
					_ = is_cue

					st_num := 1
					if sn, ok_sn := xml_child_int(doc, cid, "staff"); ok_sn {
						st_num = sn
					}
					st_i := clamp(st_num - 1, 0, num_staves - 1)
					sm := &part.staves[st_i].measures[m_idx]
					cap := theory.measure_capacity(sm.meta)

					vtag, has_vtag := xml_child_text(doc, cid, "voice")
					if !has_vtag || len(vtag) == 0 {
						vtag = "1"
					}
					v_idx := -1
					for vi in 0 ..< voice_tag_cnt[st_i] {
						if voice_tags[st_i][vi] == vtag {
							v_idx = vi
							break
						}
					}
					if v_idx < 0 {
						if voice_tag_cnt[st_i] < MAX_STAFF_VOICES {
							v_idx = voice_tag_cnt[st_i]
							voice_tags[st_i][v_idx] = vtag
							voice_tag_cnt[st_i] += 1
						}
						else {
							v_idx = MAX_STAFF_VOICES - 1
						}
					}

					// Count augmentation dots & note <type>
					dots := 0
					for nv in doc.elements[cid].value {
						ncid, is_nel := nv.(xml.Element_ID)
						if is_nel &&
						   doc.elements[ncid].kind == .Element &&
						   doc.elements[ncid].ident == "dot" {
							dots += 1
						}
					}
					type_str, has_type := xml_child_text(doc, cid, "type")
					type_kind, ok_tk := musicxml_type_to_kind(type_str)

					dur: theory.Rational
					if is_grace {
						dur =
							(has_type && ok_tk) ? rational_from_kind_and_dots(type_kind, dots) : theory.Rational{1, 8}
					}
					else if dur_v, ok_dv := xml_child_int(doc, cid, "duration");
					   ok_dv && dur_v > 0 {
						dur = theory.rational_reduce({i32(dur_v), i32(4 * max(1, divisions))})
					}
					else if is_rest {
						meas_rest, _ := xml.find_attribute_val_by_key(doc, rest_id, "measure")
						if shared.equal_ci(meas_rest, "yes") || !has_type || !ok_tk {
							dur = cap
						}
						else {
							dur = rational_from_kind_and_dots(type_kind, dots)
						}
					}
					else if has_type && ok_tk {
						dur = rational_from_kind_and_dots(type_kind, dots)
					}
					else {
						dur = {1, 4}
					}

					// Parse pitch, ties, articulations, slurs
					note_val := theory.Note{}
					has_pitch := false
					if !is_rest {
						if pitch_id, ok_p := xml.find_child_by_ident(doc, cid, "pitch"); ok_p {
							step_str, _ := xml_child_text(doc, pitch_id, "step")
							oct_v, ok_oct := xml_child_int(doc, pitch_id, "octave")
							alt_f, ok_alt := xml_child_f32(doc, pitch_id, "alter")
							step := theory.Step.C
							if len(step_str) > 0 {
								switch step_str[0] {
								case 'C', 'c':
									step = .C
								case 'D', 'd':
									step = .D
								case 'E', 'e':
									step = .E
								case 'F', 'f':
									step = .F
								case 'G', 'g':
									step = .G
								case 'A', 'a':
									step = .A
								case 'B', 'b':
									step = .B
								}
							}
							alt_i := ok_alt ? int(alt_f >= 0 ? alt_f + 0.5 : alt_f - 0.5) : 0
							wp := theory.Pitch {
								step   = step,
								alter  = i8(clamp(alt_i, -2, 2)),
								octave = i8(clamp(ok_oct ? oct_v : 4, 0, 9)),
							}
							note_val.pitch = theory.transpose_pitch(
								wp,
								int(cur_tr.diatonic),
								int(cur_tr.chromatic),
							)
							has_pitch = true
						}
						else if unp_id, ok_up := xml.find_child_by_ident(doc, cid, "unpitched");
						   ok_up {
							step_str, _ := xml_child_text(doc, unp_id, "display-step")
							oct_v, ok_oct := xml_child_int(doc, unp_id, "display-octave")
							step := theory.Step.C
							if len(step_str) > 0 {
								switch step_str[0] {
								case 'D', 'd':
									step = .D
								case 'E', 'e':
									step = .E
								case 'F', 'f':
									step = .F
								case 'G', 'g':
									step = .G
								case 'A', 'a':
									step = .A
								case 'B', 'b':
									step = .B
								}
							}
							note_val.pitch = theory.Pitch {
								step   = step,
								octave = i8(clamp(ok_oct ? oct_v : 4, 0, 9)),
							}
							has_pitch = true
						}
					}

					for nv in doc.elements[cid].value {
						ncid, is_nel := nv.(xml.Element_ID)
						if !is_nel ||
						   doc.elements[ncid].kind != .Element ||
						   doc.elements[ncid].ident != "tie" {
							continue
						}
						ttype, _ := xml.find_attribute_val_by_key(doc, ncid, "type")
						if shared.equal_ci(ttype, "start") {
							note_val.tie_start = true
						}
						else if shared.equal_ci(ttype, "stop") {
							note_val.tie_end = true
						}
					}

					entry_artic := theory.Articulation_Kind.None
					note_onset_beat := cursor
					if is_chord && last_entry[st_i][v_idx].valid {
						for len(sm.voices) <= v_idx {
							append(&sm.voices, theory.Voice{})
						}
						le := last_entry[st_i][v_idx].entry_idx
						if le >= 0 && le < len(sm.voices[v_idx].entries) {
							note_onset_beat = voice_entry_effective_beat(
								sm.voices[v_idx].entries[:],
								le,
							)
						}
					}

					if not_id, has_not := xml.find_child_by_ident(doc, cid, "notations"); has_not {
						for notv in doc.elements[not_id].value {
							ntid, is_ntel := notv.(xml.Element_ID)
							if !is_ntel || doc.elements[ntid].kind != .Element {
								continue
							}
							switch doc.elements[ntid].ident {
							case "tied":
								ttype, _ := xml.find_attribute_val_by_key(doc, ntid, "type")
								if shared.equal_ci(ttype, "start") {
									note_val.tie_start = true
								}
								else if shared.equal_ci(ttype, "stop") {
									note_val.tie_end = true
								}
							case "articulations":
								parsed_art := parse_musicxml_articulations(doc, ntid)
								if parsed_art != .None {
									entry_artic = parsed_art
								}
							case "slur", "glissando", "slide":
								is_port :=
									doc.elements[ntid].ident == "glissando" ||
									doc.elements[ntid].ident == "slide"
								stype, _ := xml.find_attribute_val_by_key(doc, ntid, "type")
								snum := 1
								if sn_str, has_sn := xml.find_attribute_val_by_key(
									doc,
									ntid,
									"number",
								); has_sn {
									if pn, ok_pn := strconv.parse_int(sn_str); ok_pn {
										snum = pn
									}
								}
								s_slot := clamp(snum - 1, 0, 7)
								if shared.equal_ci(stype, "start") {
									plc, _ := xml.find_attribute_val_by_key(
										doc,
										ntid,
										"placement",
									)
									pkind := theory.Phrase_Kind.Slur
									if is_port {
										pkind = .Portamento
									}
									else if shared.equal_ci(plc, "above") {
										pkind = .Slur_Above
									}
									else if shared.equal_ci(plc, "below") {
										pkind = .Slur_Below
									}
									slurs[st_i][s_slot] = Open_Slur {
										active = true,
										kind   = pkind,
										m_idx  = m_idx,
										beat   = note_onset_beat,
									}
								}
								else if shared.equal_ci(stype, "stop") {
									os_ptr := &slurs[st_i][s_slot]
									if os_ptr.active {
										if compare_dynamic_pos(
											m_idx,
											note_onset_beat,
											os_ptr.m_idx,
											os_ptr.beat,
										) >
										   0 {
											append(
												&part.staves[st_i].phrases,
												theory.Phrase_Mark {
													kind = os_ptr.kind,
													start_measure = os_ptr.m_idx,
													start_beat = os_ptr.beat,
													end_measure = m_idx,
													end_beat = note_onset_beat,
												},
											)
										}
										os_ptr.active = false
									}
								}
							}
						}
					}

					for len(sm.voices) <= v_idx {
						append(&sm.voices, theory.Voice{})
					}

					if is_chord && has_pitch && last_entry[st_i][v_idx].valid {
						le_idx := last_entry[st_i][v_idx].entry_idx
						if le_idx >= 0 && le_idx < len(sm.voices[v_idx].entries) {
							target_e := &sm.voices[v_idx].entries[le_idx]
							dup := false
							for existing_n in target_e.notes {
								if existing_n.pitch == note_val.pitch {
									dup = true
									break
								}
							}
							if !dup {
								append(&target_e.notes, note_val)
								theory.sort_chord_notes(target_e.notes[:])
							}
							if entry_artic != .None && target_e.articulation == .None {
								target_e.articulation = entry_artic
							}
							continue
						}
					}

					if is_grace {
						if has_pitch && len(sm.voices[v_idx].entries) < MAX_VOICE_ENTRIES {
							ge := theory.Entry {
								duration     = dur,
								articulation = entry_artic,
								is_grace     = true,
								grace_anchor = .Next,
								grace_beat   = cursor,
							}
							append(&ge.notes, note_val)
							append(&sm.voices[v_idx].entries, ge)
							last_entry[st_i][v_idx] = {
								valid     = true,
								entry_idx = len(sm.voices[v_idx].entries) - 1,
							}
						}
						continue
					}

					// Regular note or rest: ensure voice timeline reaches `cursor`
					target_v := v_idx
					cur_v_end := theory.voice_duration_sum(sm.voices[target_v].entries[:])
					if theory.rational_cmp(cursor, cur_v_end) < 0 {
						// Overlapping notes sharing a <voice> tag without <chord/>:
						// merge if identical onset & duration, otherwise allocate an overflow voice.
						merged_same_onset := false
						if has_pitch && last_entry[st_i][target_v].valid {
							le_idx := last_entry[st_i][target_v].entry_idx
							if le_idx >= 0 && le_idx < len(sm.voices[target_v].entries) {
								le_beat := voice_entry_effective_beat(
									sm.voices[target_v].entries[:],
									le_idx,
								)
								le_ptr := &sm.voices[target_v].entries[le_idx]
								if !le_ptr.is_grace &&
								   len(le_ptr.notes) > 0 &&
								   theory.rational_cmp(le_beat, cursor) == 0 &&
								   theory.rational_cmp(le_ptr.duration, dur) == 0 {
									append(&le_ptr.notes, note_val)
									theory.sort_chord_notes(le_ptr.notes[:])
									merged_same_onset = true
								}
							}
						}
						if merged_same_onset {
							cursor = theory.rational_add(cursor, dur)
							continue
						}
						alt_v := -1
						for cand_v in 0 ..< min(len(sm.voices) + 1, MAX_STAFF_VOICES) {
							for len(sm.voices) <= cand_v {
								append(&sm.voices, theory.Voice{})
							}
							cand_end := theory.voice_duration_sum(sm.voices[cand_v].entries[:])
							if theory.rational_cmp(cand_end, cursor) <= 0 {
								alt_v = cand_v
								break
							}
						}
						if alt_v >= 0 {
							target_v = alt_v
							cur_v_end = theory.voice_duration_sum(sm.voices[target_v].entries[:])
						}
					}

					if theory.rational_cmp(cursor, cur_v_end) > 0 {
						gap := theory.rational_sub(cursor, cur_v_end)
						theory.inject_remainder_rests(
							&sm.voices[target_v].entries,
							len(sm.voices[target_v].entries),
							gap,
						)
						cur_v_end = cursor
					}

					// Clamp entry so it doesn't exceed extreme bar bounds if malformed, while preserving valid pickup/anacrusis
					if len(sm.voices[target_v].entries) < MAX_VOICE_ENTRIES &&
					   dur.num > 0 &&
					   dur.den > 0 {
						ne := theory.Entry {
							duration     = dur,
							articulation = has_pitch ? entry_artic : .None,
						}
						if has_pitch {
							append(&ne.notes, note_val)
						}
						append(&sm.voices[target_v].entries, ne)
						last_entry[st_i][target_v] = {
							valid     = true,
							entry_idx = len(sm.voices[target_v].entries) - 1,
						}
					}
					cursor = theory.rational_add(cursor, dur)
				}
			}

			// Fix trailing `.Next` grace notes at end of bar (after the final regular note -> `.Prev`)
			for st_i in 0 ..< num_staves {
				sm := &part.staves[st_i].measures[m_idx]
				for &v in sm.voices {
					for e_i := len(v.entries) - 1; e_i >= 0; e_i -= 1 {
						if !v.entries[e_i].is_grace {
							break
						}
						if v.entries[e_i].grace_anchor == .Next {
							has_prev_note := false
							for k := e_i - 1; k >= 0; k -= 1 {
								if !v.entries[k].is_grace {
									has_prev_note = len(v.entries[k].notes) > 0
									break
								}
							}
							if has_prev_note {
								v.entries[e_i].grace_anchor = .Prev
							}
						}
					}
				}
			}
		}

		// Close any unclosed hairpins at the end of the part
		last_m := max(0, len(ps.measures) - 1)
		for st_i in 0 ..< num_staves {
			for &ow in wedges[st_i] {
				if ow.active && last_m < len(part.staves[st_i].measures) {
					cap := theory.measure_capacity(part.staves[st_i].measures[last_m].meta)
					append(
						&part.staves[st_i].dynamics,
						theory.Dynamic_Mark {
							kind = ow.kind,
							start_measure = ow.m_idx,
							start_beat = ow.beat,
							end_measure = last_m,
							end_beat = cap,
						},
					)
					ow.active = false
				}
			}
		}

		append(&s.parts, part)
	}

	if len(s.parts) == 0 || total_measures <= 0 {
		destroy(&s)
		return {}, false
	}

	// Synchronize measure counts, time signatures, concert key signatures, and tempos across all staves
	run_ts := theory.Rational{4, 4}
	run_key: i8 = 0
	run_bpm: f32 = 0.0
	for m_idx in 0 ..< total_measures {
		if global_meta_set[m_idx] {
			run_ts = global_ts[m_idx]
			run_key = global_key[m_idx]
		}
		else {
			for &part in s.parts {
				if len(part.staves) > 0 && m_idx < len(part.staves[0].measures) {
					m_meta := part.staves[0].measures[m_idx].meta
					if m_meta.time_sig.num > 0 && m_meta.time_sig.den > 0 {
						run_ts = m_meta.time_sig
						run_key = m_meta.key_sig
						break
					}
				}
			}
		}
		if global_tempos[m_idx] > 0.0 {
			run_bpm = global_tempos[m_idx]
		}
		for &part in s.parts {
			for &staff in part.staves {
				ensure_staff_measure(&staff, m_idx, run_ts.num, run_ts.den, run_key, run_bpm)
			}
		}
	}

	for &part in s.parts {
		for &staff in part.staves {
			sanitize_staff_ties(&staff)
			sort_staff_dynamics(staff.dynamics[:])
			sort_staff_phrases(staff.phrases[:])
			sort_staff_texts(staff.texts[:])
		}
	}

	return s, true
}

// ---------------------------------------------------------------------------
// MusicXML 4.0 Export
// ---------------------------------------------------------------------------

@(private = "file")
write_xml_escaped :: proc(b: ^strings.Builder, s: string) {
	for i in 0 ..< len(s) {
		switch s[i] {
		case '&':
			strings.write_string(b, "&amp;")
		case '<':
			strings.write_string(b, "&lt;")
		case '>':
			strings.write_string(b, "&gt;")
		case '"':
			strings.write_string(b, "&quot;")
		case '\'':
			strings.write_string(b, "&apos;")
		case:
			strings.write_byte(b, s[i])
		}
	}
}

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
	strings.write_string(b, "          <articulations>\n")
	switch kind {
	case .None:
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
		abbr := theory.abbreviate_part_name(pname, abbr_buf[:])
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
								strings.write_string(&b, "        <pitch>\n")
								fmt.sbprintf(&b, "          <step>%s</step>\n", step_letters[wp.step])
								if wp.alter != 0 {
									fmt.sbprintf(&b, "          <alter>%d</alter>\n", wp.alter)
								}
								fmt.sbprintf(&b, "          <octave>%d</octave>\n", wp.octave)
								strings.write_string(&b, "        </pitch>\n")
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
								if has_multi_staves {
									fmt.sbprintf(&b, "        <staff>%d</staff>\n", staff_num)
								}

								// Collect notations (tied, slurs/glissando on primary note of voice 0, articulations)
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
								if note.tie_start || note.tie_end || has_phrase_not || has_art_not {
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
									strings.write_string(&b, "        </notations>\n")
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
