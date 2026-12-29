package score

import "../../shared"
import "../layer"
import "../theory"
import "core:encoding/xml"
import "core:fmt"
import "core:strings"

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
				append(&part_specs[spec_idx].measures, u32(m_el))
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
					append(&part_specs[spec_idx].measures, u32(p_el))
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

	for &ps in part_specs {
		m_cnt := import_musicxml_part(&s, doc, &ps, &global_tempos, &global_ts, &global_key, &global_meta_set)
		total_measures = max(total_measures, m_cnt)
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
