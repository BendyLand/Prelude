package score

import "../../shared"
import "../theory"
import "core:encoding/xml"
import "core:strconv"
import "core:strings"

MAX_MXML_STAFF_VOICES :: 8

@(private = "package")
import_musicxml_part :: proc(
	s: ^Score,
	doc: ^xml.Document,
	ps: ^MXML_Part_Spec,
	global_tempos: ^[MAX_MEASURES]f32,
	global_ts: ^[MAX_MEASURES]theory.Rational,
	global_key: ^[MAX_MEASURES]i8,
	global_meta_set: ^[MAX_MEASURES]bool,
) -> int {
	if len(ps.measures) == 0 {
		return 0
	}
	num_staves, staff_clefs, part_tr := prescan_musicxml_part_staves(doc, ps.measures[:], ps.transpose)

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

		wedges: [MAX_MXML_PART_STAVES][8]Open_Wedge
		slurs: [MAX_MXML_PART_STAVES][8]Open_Slur
		open_lyric_extend: [MAX_MXML_PART_STAVES][theory.MAX_LYRIC_VERSES]bool

		for m_el_u32, m_idx in ps.measures {
			m_el := xml.Element_ID(m_el_u32)
			// Per-measure voice mapping per staff
			voice_tags: [MAX_MXML_PART_STAVES][MAX_MXML_STAFF_VOICES]string
			voice_tag_cnt: [MAX_MXML_PART_STAVES]int
			last_entry: [MAX_MXML_PART_STAVES][MAX_MXML_STAFF_VOICES]Last_Voice_Entry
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
						ensure_breaks_len(s, m_idx + 1)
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
								ensure_barlines_len(s, m_idx)
								s.barlines[m_idx - 1] = merge_barline_styles(
									s.barlines[m_idx - 1],
									bstyle,
								)
							}
						}
						else {
							ensure_barlines_len(s, m_idx + 1)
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
					if !global_meta_set^[m_idx] {
						global_ts^[m_idx] = cur_ts
						global_key^[m_idx] = c_fifths
						global_meta_set^[m_idx] = true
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
							global_tempos^[m_idx] = cur_bpm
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
									global_tempos^[m_idx] = cur_bpm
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
										if global_tempos^[m_idx] <= 0.0 {
											global_tempos^[m_idx] = cur_bpm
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
						if voice_tag_cnt[st_i] < MAX_MXML_STAFF_VOICES {
							v_idx = voice_tag_cnt[st_i]
							voice_tags[st_i][v_idx] = vtag
							voice_tag_cnt[st_i] += 1
						}
						else {
							v_idx = MAX_MXML_STAFF_VOICES - 1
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
						for cand_v in 0 ..< min(len(sm.voices) + 1, MAX_MXML_STAFF_VOICES) {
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
							parsed_verse: [theory.MAX_LYRIC_VERSES]bool
							for lnv in doc.elements[cid].value {
								lid, is_lel := lnv.(xml.Element_ID)
								if !is_lel ||
								   doc.elements[lid].kind != .Element ||
								   doc.elements[lid].ident != "lyric" {
									continue
								}
								vnum := 1
								if num_str, has_num := xml.find_attribute_val_by_key(
									doc,
									lid,
									"number",
								); has_num {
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
										etype, has_et := xml.find_attribute_val_by_key(
											doc,
											lcid,
											"type",
										)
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
									if shared.equal_ci(syllabic_str, "begin") ||
									   shared.equal_ci(syllabic_str, "middle") {
										lnk = .Hyphen
										open_lyric_extend[st_i][verse] = false
									}
									else if has_ext && !ext_stop {
										lnk = .Extender
										open_lyric_extend[st_i][verse] = true
									}
									else {
										open_lyric_extend[st_i][verse] = false
									}
									theory.set_entry_lyric(&ne, verse, ltxt, lnk)
								}
								else if has_ext {
									theory.set_entry_lyric(&ne, verse, "", .Melisma)
									if ext_stop {
										open_lyric_extend[st_i][verse] = false
									}
									else if ext_start {
										open_lyric_extend[st_i][verse] = true
									}
								}
							}
							if target_v == 0 {
								for verse in 0 ..< theory.MAX_LYRIC_VERSES {
									if !parsed_verse[verse] && open_lyric_extend[st_i][verse] {
										if entry_is_tied_continuation(&ne) {
											theory.set_entry_lyric(&ne, verse, "", .Melisma)
										}
										else {
											open_lyric_extend[st_i][verse] = false
										}
									}
								}
							}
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
	return len(ps.measures)
}
