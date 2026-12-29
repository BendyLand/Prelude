package score

import "../../shared"
import "../theory"
import "core:compress/deflate"
import "core:encoding/xml"
import "core:strconv"
import "core:strings"

// ---------------------------------------------------------------------------
// Compressed MusicXML (.mxl) ZIP Extractor
// ---------------------------------------------------------------------------
@(private = "package")
read_u16le :: proc(buf: []u8, off: int) -> (u16, bool) {
	if off < 0 || off + 2 > len(buf) {
		return 0, false
	}
	return u16(buf[off]) | (u16(buf[off + 1]) << 8), true
}

@(private = "package")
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

@(private = "package")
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

@(private = "package")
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

@(private = "package")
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
@(private = "package")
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

@(private = "package")
xml_child_text :: proc(doc: ^xml.Document, parent_id: xml.Element_ID, ident: string) -> (string, bool) {
	if cid, ok := xml.find_child_by_ident(doc, parent_id, ident); ok {
		return xml_elem_text(doc, cid), true
	}
	return "", false
}

@(private = "package")
xml_child_int :: proc(doc: ^xml.Document, parent_id: xml.Element_ID, ident: string) -> (int, bool) {
	if txt, ok := xml_child_text(doc, parent_id, ident); ok && len(txt) > 0 {
		return strconv.parse_int(txt)
	}
	return 0, false
}

@(private = "package")
xml_child_f32 :: proc(doc: ^xml.Document, parent_id: xml.Element_ID, ident: string) -> (f32, bool) {
	if txt, ok := xml_child_text(doc, parent_id, ident); ok && len(txt) > 0 {
		return strconv.parse_f32(txt)
	}
	return 0.0, false
}

@(private = "package")
xml_parse_f32_trimmed :: proc(raw: string) -> (f32, bool) {
	trimmed := strings.trim_space(raw)
	if len(trimmed) == 0 {
		return 0.0, false
	}
	return strconv.parse_f32(trimmed)
}

@(private = "package")
collapse_single_line :: proc(raw: string) -> string {
	trimmed := strings.trim_space(raw)
	if len(trimmed) == 0 {
		return ""
	}
	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	i := 0
	for i < len(trimmed) {
		c := trimmed[i]
		if c == '\r' || c == '\n' || c == '\t' {
			if len(b.buf) > 0 && b.buf[len(b.buf) - 1] != ' ' {
				strings.write_byte(&b, ' ')
			}
			i += 1
			continue
		}
		// Normalize common UTF-8 typographic symbols in MusicXML credits/directions to printable ASCII
		if c == 0xC2 && i + 1 < len(trimmed) {
			c1 := trimmed[i + 1]
			if c1 == 0xA0 {
				if len(b.buf) > 0 && b.buf[len(b.buf) - 1] != ' ' {
					strings.write_byte(&b, ' ')
				}
				i += 2
				continue
			}
			if c1 == 0xA9 {
				strings.write_string(&b, "(c)")
				i += 2
				continue
			}
			if c1 == 0xAE {
				strings.write_string(&b, "(R)")
				i += 2
				continue
			}
		}
		if c == 0xE2 && i + 2 < len(trimmed) && trimmed[i + 1] == 0x80 {
			c2 := trimmed[i + 2]
			if c2 == 0x93 || c2 == 0x94 {
				strings.write_byte(&b, '-')
				i += 3
				continue
			}
			if c2 == 0x98 || c2 == 0x99 {
				strings.write_byte(&b, '\'')
				i += 3
				continue
			}
			if c2 == 0x9C || c2 == 0x9D {
				strings.write_byte(&b, '"')
				i += 3
				continue
			}
			if c2 == 0xA6 {
				strings.write_string(&b, "...")
				i += 3
				continue
			}
		}
		if c >= 0x20 && c <= 0x7E {
			if c == ' ' && len(b.buf) > 0 && b.buf[len(b.buf) - 1] == ' ' {
				i += 1
				continue
			}
			strings.write_byte(&b, c)
		}
		i += 1
	}
	return strings.clone(strings.trim_space(strings.to_string(b)))
}

@(private = "package")
is_numeric_subpart_label :: proc(label: string) -> bool {
	trimmed := strings.trim_space(label)
	if len(trimmed) == 0 {
		return false
	}
	has_alnum := false
	for i in 0 ..< len(trimmed) {
		c := trimmed[i]
		if c >= '0' && c <= '9' {
			has_alnum = true
			continue
		}
		if c == 'I' || c == 'V' || c == 'X' || c == 'i' || c == 'v' || c == 'x' {
			has_alnum = true
			continue
		}
		if c == ' ' || c == ',' || c == '.' || c == '-' || c == '/' || c == '&' {
			continue
		}
		return false
	}
	return has_alnum
}

@(private = "package")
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

@(private = "package")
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

@(private = "package")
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

@(private = "package")
parse_musicxml_clef :: proc(doc: ^xml.Document, clef_id: xml.Element_ID) -> theory.Clef {
	sign, _ := xml_child_text(doc, clef_id, "sign")
	line, has_line := xml_child_int(doc, clef_id, "line")
	oct_chg, _ := xml_child_int(doc, clef_id, "clef-octave-change")
	if shared.equal_ci(sign, "percussion") {
		return .Percussion
	}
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

@(private = "package")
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

@(private = "package")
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

@(private = "package")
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

@(private = "package")
parse_musicxml_technical_bowing :: proc(
	doc: ^xml.Document,
	tech_id: xml.Element_ID,
) -> theory.Articulation_Kind {
	for v in doc.elements[tech_id].value {
		cid, is_el := v.(xml.Element_ID)
		if !is_el || doc.elements[cid].kind != .Element {
			continue
		}
		switch doc.elements[cid].ident {
		case "down-bow":
			return .Down_Bow
		case "up-bow":
			return .Up_Bow
		}
	}
	return .None
}

@(private = "package")
parse_musicxml_ornament_tremolo :: proc(doc: ^xml.Document, orn_id: xml.Element_ID) -> u8 {
	for v in doc.elements[orn_id].value {
		cid, is_el := v.(xml.Element_ID)
		if !is_el || doc.elements[cid].kind != .Element || doc.elements[cid].ident != "tremolo" {
			continue
		}
		ttype, has_tt := xml.find_attribute_val_by_key(doc, cid, "type")
		if has_tt && !shared.equal_ci(ttype, "single") {
			continue
		}
		txt := xml_elem_text(doc, cid)
		if len(txt) == 0 {
			return 3
		}
		if slashes, ok := strconv.parse_int(txt); ok && slashes >= 1 {
			return u8(clamp(slashes, 1, 3))
		}
	}
	return 0
}

@(private = "package")
sound_from_musicxml_hint :: proc(
	inst_sound, part_name: string,
	midi_prog_1based: int,
	is_unpitched_perc: bool = false,
) -> theory.Sound_Kind {
	if is_unpitched_perc ||
	   shared.contains_ci(inst_sound, "drum") ||
	   shared.contains_ci(inst_sound, "cymbal") ||
	   shared.contains_ci(inst_sound, "percussion") ||
	   shared.contains_ci(inst_sound, "timpani") ||
	   shared.contains_ci(part_name, "percussion") ||
	   shared.contains_ci(part_name, "timpani") {
		return .Mallet
	}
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
// MusicXML 4.0 Export
// ---------------------------------------------------------------------------
@(private = "package")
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

MAX_MXML_PART_STAVES :: 4

@(private = "package")
prescan_musicxml_part_staves :: proc(
	doc: ^xml.Document,
	measures: []u32,
	default_tr: theory.Transposition,
) -> (
	num_staves: int,
	staff_clefs: [MAX_MXML_PART_STAVES]theory.Clef,
	part_tr: theory.Transposition,
) {
	num_staves = 1
	staff_clefs = {.Treble, .Bass, .Treble, .Bass}
	clef_assigned: [MAX_MXML_PART_STAVES]bool
	part_tr = default_tr
	found_tr := false
		for m_el_u32 in measures {
			m_el := xml.Element_ID(m_el_u32)
			for mv in doc.elements[m_el].value {
				cid, is_el := mv.(xml.Element_ID)
				if !is_el || doc.elements[cid].kind != .Element {
					continue
				}
				ident := doc.elements[cid].ident
				if ident == "attributes" {
					if st_cnt, ok_st := xml_child_int(doc, cid, "staves"); ok_st {
						num_staves = max(num_staves, clamp(st_cnt, 1, MAX_MXML_PART_STAVES))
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
							num_staves = max(num_staves, clamp(cnum, 1, MAX_MXML_PART_STAVES))
							s_i := clamp(cnum - 1, 0, MAX_MXML_PART_STAVES - 1)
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
						num_staves = max(num_staves, clamp(st_n, 1, MAX_MXML_PART_STAVES))
					}
				}
			}
		}

	return num_staves, staff_clefs, part_tr
}

@(private = "package")
parse_musicxml_note_lyrics :: proc(
	doc: ^xml.Document,
	note_el: xml.Element_ID,
	ne: ^theory.Entry,
	target_v: int,
	open_ext: ^[theory.MAX_LYRIC_VERSES]bool,
) {
	parsed_verse: [theory.MAX_LYRIC_VERSES]bool
	for lnv in doc.elements[note_el].value {
		lid, is_lel := lnv.(xml.Element_ID)
		if !is_lel || doc.elements[lid].kind != .Element || doc.elements[lid].ident != "lyric" {
			continue
		}
		vnum := 1
		if num_str, has_num := xml.find_attribute_val_by_key(doc, lid, "number"); has_num {
			if pn, ok_pn := strconv.parse_int(num_str); ok_pn && pn >= 1 {
				vnum = pn
			}
		}
		verse := clamp(vnum - 1, 0, theory.MAX_LYRIC_VERSES - 1)
		syllabic_str, _ := xml_child_text(doc, lid, "syllabic")
		has_ext := false
		ext_stop := false
		ext_start := false
		tb_lyr := strings.builder_make()
		defer strings.builder_destroy(&tb_lyr)
		first_txt := true
		for lcv in doc.elements[lid].value {
			lcid, is_lcel := lcv.(xml.Element_ID)
			if !is_lcel || doc.elements[lcid].kind != .Element {
				continue
			}
			if doc.elements[lcid].ident == "text" {
				seg := strings.trim_space(xml_elem_text(doc, lcid))
				if len(seg) > 0 {
					if !first_txt {
						strings.write_byte(&tb_lyr, ' ')
					}
					first_txt = false
					strings.write_string(&tb_lyr, seg)
				}
			}
			else if doc.elements[lcid].ident == "extend" {
				has_ext = true
				etype, has_et := xml.find_attribute_val_by_key(doc, lcid, "type")
				if has_et {
					if shared.equal_ci(etype, "stop") {
						ext_stop = true
					}
					else if shared.equal_ci(etype, "start") {
						ext_start = true
					}
				}
			}
		}
		ltxt := strings.to_string(tb_lyr)
		parsed_verse[verse] = true
		if len(ltxt) > 0 {
			lnk := theory.Lyric_Link.None
			if shared.equal_ci(syllabic_str, "begin") || shared.equal_ci(syllabic_str, "middle") {
				lnk = .Hyphen
				open_ext^[verse] = false
			}
			else if has_ext && !ext_stop {
				lnk = .Extender
				open_ext^[verse] = true
			}
			else {
				open_ext^[verse] = false
			}
			theory.set_entry_lyric(ne, verse, ltxt, lnk)
		}
		else if has_ext {
			theory.set_entry_lyric(ne, verse, "", .Melisma)
			if ext_stop {
				open_ext^[verse] = false
			}
			else if ext_start {
				open_ext^[verse] = true
			}
		}
	}
	if target_v == 0 {
		is_tied_cont := len(ne.notes) > 0
		for n in ne.notes {
			if !n.tie_end {
				is_tied_cont = false
				break
			}
		}
		for verse in 0 ..< theory.MAX_LYRIC_VERSES {
			if !parsed_verse[verse] && open_ext^[verse] {
				if is_tied_cont {
					theory.set_entry_lyric(ne, verse, "", .Melisma)
				}
				else {
					open_ext^[verse] = false
				}
			}
		}
	}
}
