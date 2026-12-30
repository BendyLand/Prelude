package score

import "../layer"
import "../theory"
import "../toml"
import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"

@(private = "package")
save_toml :: proc(s: ^Score, path: string) -> bool {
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
	has_mnum_mode := s.measure_numbers != .Print
	has_title_off := has_vec2_offset(s.title_offset)
	has_sub_off := has_vec2_offset(s.subtitle_offset)
	has_comp_off := has_vec2_offset(s.composer_offset)
	has_title_style := !theory.text_style_matches_default(s.title_style, DEFAULT_TITLE_STYLE)
	has_sub_style := !theory.text_style_matches_default(s.subtitle_style, DEFAULT_SUBTITLE_STYLE)
	has_comp_style := !theory.text_style_matches_default(s.composer_style, DEFAULT_COMPOSER_STYLE)
	has_tempo_offs := has_any_vec2_offsets(s.tempo_offsets[:], total_bars)
	has_mnum_offs := has_any_vec2_offsets(s.measure_num_offsets[:], MAX_SYSTEMS)
	has_rehearsals := has_any_rehearsal_marks(s.rehearsal_marks[:], total_bars)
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
	   has_mnum_mode ||
	   has_title_off ||
	   has_sub_off ||
	   has_comp_off ||
	   has_title_style ||
	   has_sub_style ||
	   has_comp_style ||
	   has_tempo_offs ||
	   has_mnum_offs ||
	   has_rehearsals ||
	   has_staff_gaps ||
	   has_sys_staff_gaps ||
	   has_sys_y_offs {
		strings.write_string(&b, "\n[layout]\n")
		if has_view_mode {
			fmt.sbprintfln(&b, "view = \"%s\"", view_mode_to_string(s.view_mode))
		}
		if has_mnum_mode {
			fmt.sbprintfln(
				&b,
				"measure_numbers = \"%s\"",
				measure_number_mode_to_string(s.measure_numbers),
			)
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
		write_indexed_vec2_offsets(
			&b,
			"measure_num_offsets",
			s.measure_num_offsets[:],
			MAX_SYSTEMS,
		)
		write_rehearsal_marks_line(&b, s.rehearsal_marks[:], total_bars)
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
		if len(part.abbr) > 0 {
			strings.write_string(&b, "abbr = ")
			toml.write_toml_string(&b, part.abbr)
			strings.write_byte(&b, '\n')
		}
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
		write_indexed_vec2_offsets(
			&b,
			"measure_num_offsets",
			part.measure_num_offsets[:],
			MAX_SYSTEMS,
		)
		write_indexed_vec2_offsets(&b, "rehearsal_offsets", part.rehearsal_offsets[:], total_bars)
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
			write_text_style_line(
				&b,
				"lyric_style",
				staff.lyric_style,
				theory.default_lyric_text_style(),
			)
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
			write_staff_lyrics(&b, &staff)
		}
	}
	return os.write_entire_file(path, b.buf[:]) == nil
}

@(private = "package")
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
			raw_abbr := strings.trim_space(toml.get_or(p_tbl, "abbr", ""))
			part_abbr := len(raw_abbr) > 0 ? strings.clone(raw_abbr) : ""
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
				abbr      = part_abbr,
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
			parse_indexed_vec2_offsets(
				toml.get_or(p_tbl, "measure_num_offsets", ""),
				&part.measure_num_offsets,
				MAX_SYSTEMS,
			)
			parse_indexed_vec2_offsets(
				toml.get_or(p_tbl, "rehearsal_offsets", ""),
				&part.rehearsal_offsets,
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
					def_lyr_st := theory.default_lyric_text_style()
					if lyr_st, ok_lst := theory.parse_text_style_spec(
						toml.get_or(st_tbl, "lyric_style", ""),
						def_lyr_st,
					); ok_lst && !theory.text_style_matches_default(lyr_st, def_lyr_st) {
						staff.lyric_style = lyr_st
					}
					if lyrics_tbl, has_lyrics := toml.get_table(st_tbl, "lyrics"); has_lyrics {
						for l_key, l_val in lyrics_tbl.entries {
							v_idx, verse_idx, key_ok := parse_lyric_stream_key(l_key)
							l_str, is_str := l_val.(string)
							if !key_ok || !is_str {
								continue
							}
							parse_staff_lyrics_stream(l_str, &staff, v_idx, verse_idx)
						}
					}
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
		if mnum_val, has_mnum := layout_tbl.entries["measure_numbers"]; has_mnum {
			#partial switch mv in mnum_val {
			case string:
				if mm, ok_mm := string_to_measure_number_mode(mv); ok_mm {
					s.measure_numbers = mm
				}
			case bool:
				s.measure_numbers = mv ? .Print : .Off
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
		parse_indexed_vec2_offsets(
			toml.get_or(layout_tbl, "measure_num_offsets", ""),
			&s.measure_num_offsets,
			MAX_SYSTEMS,
		)
		parse_rehearsal_marks_line(
			toml.get_or(layout_tbl, "rehearsals", ""),
			&s.rehearsal_marks,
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
