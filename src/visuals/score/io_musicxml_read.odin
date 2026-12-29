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
	raw_rights := ""
	has_print_breaks_support := false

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
			if !is_el || doc.elements[cid].kind != .Element {
				continue
			}
			if doc.elements[cid].ident == "creator" {
				ctype, _ := xml.find_attribute_val_by_key(doc, cid, "type")
				if len(ctype) == 0 || shared.equal_ci(ctype, "composer") {
					txt := xml_elem_text(doc, cid)
					if len(txt) > 0 && len(raw_composer) == 0 {
						raw_composer = txt
					}
				}
			}
			else if doc.elements[cid].ident == "rights" && len(raw_rights) == 0 {
				raw_rights = xml_elem_text(doc, cid)
			}
			else if doc.elements[cid].ident == "encoding" {
				for ev in doc.elements[cid].value {
					sid, is_sel := ev.(xml.Element_ID)
					if !is_sel ||
					   doc.elements[sid].kind != .Element ||
					   doc.elements[sid].ident != "supports" {
						continue
					}
					el_a, _ := xml.find_attribute_val_by_key(doc, sid, "element")
					at_a, _ := xml.find_attribute_val_by_key(doc, sid, "attribute")
					ty_a, _ := xml.find_attribute_val_by_key(doc, sid, "type")
					if shared.equal_ci(el_a, "print") &&
					   (shared.equal_ci(at_a, "new-system") || shared.equal_ci(at_a, "new-page")) &&
					   shared.equal_ci(ty_a, "yes") {
						has_print_breaks_support = true
					}
				}
			}
		}
	}

	// Merge <credit> elements for title / subtitle / composer / copyright footer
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
		else if shared.equal_ci(ctype, "composer") && len(cwords) > len(raw_composer) {
			raw_composer = cwords
		}
		else if shared.equal_ci(ctype, "rights") && len(cwords) > len(raw_rights) {
			raw_rights = cwords
		}
	}

	s.title = len(raw_title) > 0 ? collapse_single_line(raw_title) : stem_to_default_title(path)
	s.subtitle = collapse_single_line(raw_subtitle)
	s.composer = collapse_single_line(raw_composer)

	default_staff_dist_sp: f32 = -1.0

	// Parse <defaults> scaling, page layout, and default staff-distance if present
	if def_id, has_def := xml.find_child_by_ident(doc, root_id, "defaults"); has_def {
		pt_per_tenth: f32 = s.page.staff_space_pt / 10.0
		if sc_id, has_sc := xml.find_child_by_ident(doc, def_id, "scaling"); has_sc {
			mm, ok_mm := xml_child_f32(doc, sc_id, "millimeters")
			tn, ok_tn := xml_child_f32(doc, sc_id, "tenths")
			if ok_mm && ok_tn && mm > 0.0 && tn > 0.0 {
				pt_per_tenth = (mm / tn) * (72.0 / 25.4)
				s.page.staff_space_pt = clamp(pt_per_tenth * 10.0, 2.0, 12.0)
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
					s.page.margin_left = clamp(ml * pt_per_tenth, MIN_PAGE_MARGIN_PT, 220.0)
				}
				if mr, ok_mr := xml_child_f32(doc, mid, "right-margin"); ok_mr && mr >= 0.0 {
					s.page.margin_right = clamp(mr * pt_per_tenth, MIN_PAGE_MARGIN_PT, 220.0)
				}
				if mt, ok_mt := xml_child_f32(doc, mid, "top-margin"); ok_mt && mt >= 0.0 {
					s.page.margin_top = clamp(mt * pt_per_tenth, MIN_PAGE_MARGIN_PT, 220.0)
				}
				if mb, ok_mb := xml_child_f32(doc, mid, "bottom-margin"); ok_mb && mb >= 0.0 {
					s.page.margin_bottom = clamp(mb * pt_per_tenth, MIN_PAGE_MARGIN_PT, 220.0)
				}
				break
			}
		}
		if sl_id, has_sl := xml.find_child_by_ident(doc, def_id, "staff-layout"); has_sl {
			if sd_tenths, ok_sd := xml_child_f32(doc, sl_id, "staff-distance");
			   ok_sd && sd_tenths > 0.0 {
				default_staff_dist_sp = clamp(
					sd_tenths / 10.0,
					MIN_STAFF_GAP_SPACES,
					MAX_STAFF_GAP_SPACES,
				)
			}
		}
	}

	if clean_rights := collapse_single_line(raw_rights); len(clean_rights) > 0 {
		append(
			&s.page_texts,
			Page_Text {
				text     = clean_rights,
				page_idx = 0,
				pos      = {s.page.width_pt * 0.5, s.page.height_pt - max(12.0, s.page.margin_bottom * 0.65)},
				style    = theory.Text_Style{font = .Serif, align = .Center, size = 8.0},
			},
		)
	}

	part_specs: [dynamic]MXML_Part_Spec
	defer {
		for &ps in part_specs {
			delete(ps.name)
			delete(ps.abbr)
			delete(ps.measures)
		}
		delete(part_specs)
	}

	if pl_id, has_pl := xml.find_child_by_ident(doc, root_id, "part-list"); has_pl {
		Active_Group :: struct {
			active: bool,
			order:  int,
			name:   string,
			abbr:   string,
		}
		groups: [8]Active_Group
		group_seq := 0
		defer {
			for &g in groups {
				delete(g.name)
				delete(g.abbr)
			}
		}

		for v in doc.elements[pl_id].value {
			sp_id, is_el := v.(xml.Element_ID)
			if !is_el || doc.elements[sp_id].kind != .Element {
				continue
			}
			if doc.elements[sp_id].ident == "part-group" {
				gtype, _ := xml.find_attribute_val_by_key(doc, sp_id, "type")
				gnum := 1
				if gn_str, has_gn := xml.find_attribute_val_by_key(doc, sp_id, "number"); has_gn {
					for i in 0 ..< len(gn_str) {
						if gn_str[i] >= '1' && gn_str[i] <= '8' {
							gnum = int(gn_str[i] - '0')
							break
						}
					}
				}
				slot := clamp(gnum - 1, 0, 7)
				if shared.equal_ci(gtype, "start") {
					delete(groups[slot].name)
					delete(groups[slot].abbr)
					gn_raw, _ := xml_child_text(doc, sp_id, "group-name")
					ga_raw, _ := xml_child_text(doc, sp_id, "group-abbreviation")
					group_seq += 1
					groups[slot] = Active_Group {
						active = true,
						order  = group_seq,
						name   = collapse_single_line(gn_raw),
						abbr   = collapse_single_line(ga_raw),
					}
				}
				else if shared.equal_ci(gtype, "stop") {
					delete(groups[slot].name)
					delete(groups[slot].abbr)
					groups[slot] = {}
				}
				continue
			}
			if doc.elements[sp_id].ident != "score-part" {
				continue
			}
			if len(part_specs) >= MAX_PARTS {
				break
			}
			pid, _ := xml.find_attribute_val_by_key(doc, sp_id, "id")
			pname_raw, _ := xml_child_text(doc, sp_id, "part-name")
			pabbr_raw, _ := xml_child_text(doc, sp_id, "part-abbreviation")
			inst_sound := ""
			if si_id, has_si := xml.find_child_by_ident(doc, sp_id, "score-instrument"); has_si {
				if len(pname_raw) == 0 {
					pname_raw, _ = xml_child_text(doc, si_id, "instrument-name")
				}
				inst_sound, _ = xml_child_text(doc, si_id, "instrument-sound")
			}
			midi_prog := 0
			midi_chan := 0
			has_midi_unp := false
			if mi_id, has_mi := xml.find_child_by_ident(doc, sp_id, "midi-instrument"); has_mi {
				midi_prog, _ = xml_child_int(doc, mi_id, "midi-program")
				midi_chan, _ = xml_child_int(doc, mi_id, "midi-channel")
				_, has_midi_unp = xml.find_child_by_ident(doc, mi_id, "midi-unpitched")
			}
			clean_name := collapse_single_line(pname_raw)
			clean_abbr := collapse_single_line(pabbr_raw)

			// Prefix numeric sub-part names (e.g. "1 2", "3 4", "1", "2") with their enclosing <part-group> name
			if is_numeric_subpart_label(clean_name) {
				best_g := -1
				best_ord := -1
				for g, gi in groups {
					if g.active &&
					   len(g.name) > 0 &&
					   !is_numeric_subpart_label(g.name) &&
					   g.order > best_ord {
						best_g = gi
						best_ord = g.order
					}
				}
				if best_g >= 0 {
					combined := fmt.aprintf("%s %s", groups[best_g].name, clean_name)
					delete(clean_name)
					clean_name = combined
					if is_numeric_subpart_label(clean_abbr) && len(groups[best_g].abbr) > 0 {
						comb_abbr := fmt.aprintf("%s %s", groups[best_g].abbr, clean_abbr)
						delete(clean_abbr)
						clean_abbr = comb_abbr
					}
				}
			}

			if len(clean_name) == 0 {
				delete(clean_name)
				buf: [24]u8
				clean_name = strings.clone(fmt.bprintf(buf[:], "Part %d", len(part_specs) + 1))
			}
			append(
				&part_specs,
				MXML_Part_Spec {
					id        = pid,
					name      = clean_name,
					abbr      = clean_abbr,
					sound     = sound_from_musicxml_hint(
						inst_sound,
						clean_name,
						midi_prog,
						midi_chan == 10 || has_midi_unp,
					),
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

	// Preserve explicit MusicXML system breaks (locking intra-system bars so 8+ bar systems aren't chopped at 4)
	has_explicit_sys_breaks := has_print_breaks_support
	for brk, b_i in s.breaks {
		if b_i > 0 && brk == .Force_Next {
			has_explicit_sys_breaks = true
			break
		}
	}
	if has_explicit_sys_breaks && total_measures > 1 {
		ensure_breaks_len(&s, total_measures)
		for m_i in 1 ..< total_measures {
			if s.breaks[m_i] == .Auto {
				s.breaks[m_i] = .Lock_Prev
			}
		}
	}

	// Import proportional horizontal measure widths (<measure width="...">) when present
	if is_partwise && len(part_specs) > 0 && total_measures > 1 {
		m_widths: [MAX_MEASURES]f32
		has_any_width := false
		w_sum: f32 = 0.0
		w_cnt := 0
		for m_i in 0 ..< min(total_measures, len(part_specs[0].measures)) {
			m_el := xml.Element_ID(part_specs[0].measures[m_i])
			if w_str, has_w := xml.find_attribute_val_by_key(doc, m_el, "width"); has_w {
				if parsed_w, ok_w := xml_parse_f32_trimmed(w_str); ok_w && parsed_w > 0.0 {
					m_widths[m_i] = parsed_w
					w_sum += parsed_w
					w_cnt += 1
					has_any_width = true
				}
			}
		}
		if has_any_width && w_cnt > 0 {
			avg_w := w_sum / f32(w_cnt)
			if avg_w > 0.1 {
				ensure_zero_f32_slice_len(&s.measure_weights, total_measures)
				for m_i in 0 ..< total_measures {
					s.measure_weights[m_i] =
						m_widths[m_i] > 0.0 ? clamp(m_widths[m_i] / avg_w, 0.25, 4.0) : 1.0
				}
			}
		}
	}

	// Import vertical staff-distance layout (<defaults> & first-system <print><staff-layout>) and fit to page
	all_staves := total_staff_count(&s)
	if all_staves > 1 && all_staves <= MAX_STAVES {
		gap_sp: [MAX_STAVES]f32
		has_custom_gaps := default_staff_dist_sp > 0.0
		init_gap := default_staff_dist_sp > 0.0 ? default_staff_dist_sp : DEFAULT_STAFF_GAP_SPACES
		for fs in 1 ..< all_staves {
			gap_sp[fs] = init_gap
		}
		if is_partwise {
			flat_base := 0
			for &ps, p_i in part_specs {
				if p_i >= len(s.parts) {
					break
				}
				p_staves := len(s.parts[p_i].staves)
				if len(ps.measures) > 0 {
					m0_el := xml.Element_ID(ps.measures[0])
					if pr_id, has_pr := xml.find_child_by_ident(doc, m0_el, "print"); has_pr {
						for pv in doc.elements[pr_id].value {
							sl_id, is_sl := pv.(xml.Element_ID)
							if !is_sl ||
							   doc.elements[sl_id].kind != .Element ||
							   doc.elements[sl_id].ident != "staff-layout" {
								continue
							}
							snum := 1
							if num_s, has_n := xml.find_attribute_val_by_key(
								doc,
								sl_id,
								"number",
							); has_n {
								if num_s == "2" {
									snum = 2
								}
								else if num_s == "3" {
									snum = 3
								}
								else if num_s == "4" {
									snum = 4
								}
							}
							st_local := clamp(snum - 1, 0, max(0, p_staves - 1))
							fs := flat_base + st_local
							if fs >= 1 && fs < all_staves {
								if sd_tenths, ok_sd := xml_child_f32(
									doc,
									sl_id,
									"staff-distance",
								); ok_sd && sd_tenths > 0.0 {
									gap_sp[fs] = clamp(
										sd_tenths / 10.0,
										MIN_STAFF_GAP_SPACES,
										MAX_STAFF_GAP_SPACES,
									)
									has_custom_gaps = true
								}
							}
						}
					}
				}
				flat_base += p_staves
			}
		}

		space := s.page.staff_space_pt
		line_thick := max(f32(0.6), space * 0.12)
		staff_h := 4.0 * space + line_thick
		has_hdr := len(s.title) > 0 || len(s.subtitle) > 0 || len(s.composer) > 0
		first_y := s.page.margin_top + (has_hdr ? f32(60.0) : f32(48.0))
		avail_h := s.page.height_pt - first_y - s.page.margin_bottom
		staves_only_h := f32(all_staves) * staff_h
		gap_sum_sp: f32 = 0.0
		for fs in 1 ..< all_staves {
			gap_sum_sp += gap_sp[fs]
		}
		if gap_sum_sp * space + staves_only_h > avail_h && avail_h > staves_only_h + space * 4.0 {
			max_gap_sum_sp := (avail_h - staves_only_h) / max(0.5, space)
			scale := max_gap_sum_sp / max(0.1, gap_sum_sp)
			for fs in 1 ..< all_staves {
				gap_sp[fs] = clamp(
					gap_sp[fs] * scale,
					MIN_STAFF_GAP_SPACES,
					MAX_STAFF_GAP_SPACES,
				)
			}
			has_custom_gaps = true
		}

		if has_custom_gaps {
			ensure_zero_f32_slice_len(&s.staff_gaps, all_staves)
			for fs in 1 ..< all_staves {
				s.staff_gaps[fs] = gap_sp[fs] - DEFAULT_STAFF_GAP_SPACES
			}
		}
	}

	return s, true
}
