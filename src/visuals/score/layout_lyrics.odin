package score

import "../layer"
import "../theory"

lyric_verse_step_pt :: proc "contextless" (space, em_size: f32) -> f32 {
	return max(em_size * 1.30, space * 2.25)
}

compute_staff_system_lyric_base_y :: proc(
	s: ^Score,
	layout: ^Score_Layout,
	part_idx, staff_idx, sys_idx: int,
	staff_y: f32,
	em_size: f32 = 0.0,
) -> f32 {
	space := layout.space
	eff_em := em_size > 0.0 ? em_size : theory.DEFAULT_LYRIC_TEXT_SIZE_PT
	default_y := staff_y + layout.staff_h + max(space * 2.65, eff_em * 1.40)
	if part_idx < 0 ||
	   part_idx >= len(s.parts) ||
	   staff_idx < 0 ||
	   staff_idx >= len(s.parts[part_idx].staves) ||
	   sys_idx < 0 ||
	   sys_idx >= layout.system_count {
		return default_y
	}
	part := &s.parts[part_idx]
	staff := &part.staves[staff_idx]
	sys := layout.systems[sys_idx]
	top_center_y := staff_y + layout.line_thick * 0.5
	disp_transposed := !s.concert_pitch

	low_obstruction := staff_y + layout.staff_h
	m_hi := min(sys.end_measure, len(staff.measures))
	for m_idx in sys.start_measure ..< m_hi {
		sm := &staff.measures[m_idx]
		d_to_w, c_to_w, _ := theory.effective_transposition(
			part.transpose,
			sm.meta.key_sig,
			disp_transposed,
		)
		for &voice in sm.voices {
			vn := min(len(voice.entries), MAX_VOICE_ENTRIES)
			beam_groups: [MAX_VOICE_ENTRIES]int
			beam_beamed: [MAX_VOICE_ENTRIES]bool
			beam_up: [MAX_VOICE_ENTRIES]bool
			if vn > 1 {
				theory.compute_entry_beam_groups(voice.entries[:vn], sm.meta.time_sig, beam_groups[:vn])
				compute_beam_group_stem_dirs(
					voice.entries[:vn],
					beam_groups[:vn],
					staff.clef,
					d_to_w,
					c_to_w,
					beam_beamed[:vn],
					beam_up[:vn],
				)
			}
			for &entry, e_i in voice.entries[:vn] {
				if len(entry.notes) == 0 {
					continue
				}
				min_step := max(int)
				max_step := min(int)
				for note in entry.notes {
					wp := theory.transpose_pitch(note.pitch, d_to_w, c_to_w)
					st := theory.pitch_to_staff_step(wp, staff.clef)
					min_step = min(min_step, st)
					max_step = max(max_step, st)
				}
				eff_sp := space * layer.entry_scale(entry.is_grace)
				low_y := top_center_y + f32(max_step) * (space * 0.5)
				low_obstruction = max(low_obstruction, low_y + eff_sp * 0.55)
				kind, _ := theory.classify_duration(entry.duration)
				if kind != .Whole {
					if beam_beamed[e_i] {
						if !beam_up[e_i] {
							reach_y := top_center_y + (entry.is_grace ? 1.65 : 2.0) * space
							min_len := entry.is_grace ? space * 2.15 : space * 3.35
							low_obstruction = max(low_obstruction, max(low_y + min_len, reach_y))
						}
					}
					else {
						s_up, _, _, stem_bot, _ := layer.stem_geometry(
							min_step,
							max_step,
							0.0,
							eff_sp,
							top_center_y,
							space,
							entry.is_grace,
						)
						if !s_up {
							low_obstruction = max(low_obstruction, stem_bot)
						}
					}
				}
			}
		}
	}

	base_y := max(default_y, low_obstruction + max(space * 1.85, eff_em * 1.05))

	// Clear any staff dynamics rendered below this staff on this system
	has_sys_dyn := false
	for dm in staff.dynamics {
		if dm.kind == .None {
			continue
		}
		end_m := theory.dynamic_is_spanner(dm.kind) ? dm.end_measure : dm.start_measure
		if dm.start_measure < sys.end_measure && end_m >= sys.start_measure {
			has_sys_dyn = true
			break
		}
	}
	if has_sys_dyn && sys.end_measure > sys.start_measure {
		dyn_y := staff_dynamic_y(
			staff,
			sys.start_measure,
			sys.end_measure - 1,
			staff_y,
			layout.staff_h,
			layout.line_thick,
			space,
			part.transpose.diatonic,
			part.transpose.chromatic,
			disp_transposed,
		)
		base_y = max(base_y, dyn_y + max(space * 2.35, eff_em * 1.25))
	}
	return base_y
}

@(private = "file")
compute_entry_note_anchor_x :: proc(
	s: ^Score,
	layout: ^Score_Layout,
	music_atlas: ^layer.Glyph_Atlas,
	part_idx, staff_idx, sys_idx, measure_idx, voice_idx, entry_idx: int,
	staff_y: f32,
) -> (
	note_cx, head_w, note_bot_y: f32,
	ok: bool,
) {
	entry_ptr, e_ok := lookup_entry(s, part_idx, staff_idx, measure_idx, voice_idx, entry_idx)
	if !e_ok || entry_ptr.is_grace || len(entry_ptr.notes) == 0 {
		return 0, 0, 0, false
	}
	staff := &s.parts[part_idx].staves[staff_idx]
	voice := &staff.measures[measure_idx].voices[voice_idx]
	mf := compute_staff_measure_frame(
		s,
		layout,
		music_atlas,
		part_idx,
		staff_idx,
		sys_idx,
		measure_idx,
	)
	spans: [MAX_VOICE_ENTRIES]Entry_Span
	span_n := compute_voice_entry_spans(
		voice.entries[:],
		mf.notes_x0,
		mf.usable_w,
		layout.space,
		mf.cap,
		staff.clef,
		mf.written_key,
		mf.d_to_written,
		mf.c_to_written,
		music_atlas,
		spans[:],
	)
	if entry_idx < 0 || entry_idx >= span_n {
		return 0, 0, 0, false
	}
	cx := spans[entry_idx].cx
	hw := layout.space * 1.18
	if music_atlas != nil && len(music_atlas.glyphs) > 0 {
		kind, _ := theory.classify_duration(entry_ptr.duration)
		adv := layer.glyph_advance(music_atlas, theory.notehead_glyph(kind), layout.space * 4.0)
		if adv > 0.1 {
			hw = adv
		}
	}
	top_center_y := staff_y + layout.line_thick * 0.5
	max_step := min(int)
	for note in entry_ptr.notes {
		wp := theory.transpose_pitch(note.pitch, mf.d_to_written, mf.c_to_written)
		st := theory.pitch_to_staff_step(wp, staff.clef)
		max_step = max(max_step, st)
	}
	bot_y := top_center_y + f32(max_step) * (layout.space * 0.5) + layout.space * 0.55
	return cx, hw, bot_y, true
}

compute_lyric_syllable_geometry :: proc(
	s: ^Score,
	layout: ^Score_Layout,
	music_atlas: ^layer.Glyph_Atlas,
	text_atlas: ^layer.Glyph_Atlas,
	part_idx, staff_idx, sys_idx, measure_idx, voice_idx, entry_idx, verse: int,
	fonts: ^layer.Fonts = nil,
) -> Text_Element_Geometry {
	if sys_idx < 0 || sys_idx >= layout.system_count {
		return {}
	}
	sys := layout.systems[sys_idx]
	if measure_idx < sys.start_measure || measure_idx >= sys.end_measure {
		return {}
	}
	syl_ptr, syl_ok := lookup_lyric_syllable(
		s,
		part_idx,
		staff_idx,
		measure_idx,
		voice_idx,
		entry_idx,
		verse,
	)
	if !syl_ok || len(syl_ptr.text) == 0 {
		return {}
	}
	flat_s, flat_ok := staff_flat_index(s, part_idx, staff_idx)
	if !flat_ok {
		return {}
	}
	staff := &s.parts[part_idx].staves[staff_idx]
	staff_y := staff_y_in_system(layout, sys_idx, flat_s)
	note_cx, head_w, _, a_ok := compute_entry_note_anchor_x(
		s,
		layout,
		music_atlas,
		part_idx,
		staff_idx,
		sys_idx,
		measure_idx,
		voice_idx,
		entry_idx,
		staff_y,
	)
	if !a_ok {
		return {}
	}

	eff := theory.resolve_text_style(staff.lyric_style, theory.default_lyric_text_style())
	chosen_atlas := resolve_score_text_atlas(fonts, text_atlas, eff)
	em := eff.size
	tw := measure_text_safe(chosen_atlas, syl_ptr.text, em)

	base_x := note_cx - tw * 0.5
	if syl_ptr.link == .Extender && eff.align == .Center {
		// Standard vocal engraving left-aligns melisma-extended words under the starting notehead
		base_x = note_cx - head_w * 0.5
	}
	else if eff.align == .Left {
		base_x = note_cx - head_w * 0.5
	}
	else if eff.align == .Right {
		base_x = note_cx + head_w * 0.5 - tw
	}

	sys_base_y := compute_staff_system_lyric_base_y(
		s,
		layout,
		part_idx,
		staff_idx,
		sys_idx,
		staff_y,
		em,
	)
	base_y := sys_base_y + f32(verse) * lyric_verse_step_pt(layout.space, em)
	asc, desc := text_ascent_descent_safe(chosen_atlas)
	px := f32(sys.page_idx) * layout.page_step_x
	py := f32(sys.page_idx) * layout.page_step_y
	pw := layout.view_mode == .Scroll ? layout.sheet_w : s.page.width_pt
	ph := layout.view_mode == .Scroll ? layout.sheet_h : s.page.height_pt
	return make_text_element_geometry(
		base_x,
		base_y,
		syl_ptr.offset,
		layout.space,
		tw,
		asc * em,
		-desc * em,
		true,
		px + 4.0,
		px + pw - 4.0,
		py + 4.0,
		py + ph - 4.0,
	)
}

compute_lyric_cursor_geometry :: proc(
	s: ^Score,
	layout: ^Score_Layout,
	fonts: ^layer.Fonts,
	cur: Lyric_Cursor,
) -> (
	sys_idx: int,
	note_cx, head_w, note_bot_y, draw_x, baseline_y, caret_x, sel_x0, sel_x1: f32,
	box: layer.Rect,
	ok: bool,
) {
	if !cur.active {
		return -1, 0, 0, 0, 0, 0, 0, 0, 0, {}, false
	}
	found_sys, sys_ok := find_system_index_for_measure(layout, cur.measure_idx)
	if !sys_ok {
		return -1, 0, 0, 0, 0, 0, 0, 0, 0, {}, false
	}
	flat_s, flat_ok := staff_flat_index(s, cur.part_idx, cur.staff_idx)
	if !flat_ok {
		return -1, 0, 0, 0, 0, 0, 0, 0, 0, {}, false
	}
	music_atlas: ^layer.Glyph_Atlas = fonts != nil ? &fonts.music : nil
	text_atlas: ^layer.Glyph_Atlas = fonts != nil ? &fonts.text : nil
	staff_y := staff_y_in_system(layout, found_sys, flat_s)
	ncx, hw, nbot, a_ok := compute_entry_note_anchor_x(
		s,
		layout,
		music_atlas,
		cur.part_idx,
		cur.staff_idx,
		found_sys,
		cur.measure_idx,
		cur.voice_idx,
		cur.entry_idx,
		staff_y,
	)
	if !a_ok {
		return -1, 0, 0, 0, 0, 0, 0, 0, 0, {}, false
	}
	staff := &s.parts[cur.part_idx].staves[cur.staff_idx]
	eff := theory.resolve_text_style(staff.lyric_style, theory.default_lyric_text_style())
	chosen_atlas := resolve_score_text_atlas(fonts, text_atlas, eff)
	em := eff.size
	asc, desc := text_ascent_descent_safe(chosen_atlas)
	top_rel := asc * em
	bot_rel := -desc * em

	syl_txt, _, _ := lyric_cursor_active_text(s, cur)
	if len(syl_txt) > 0 {
		tg := compute_lyric_syllable_geometry(
			s,
			layout,
			music_atlas,
			text_atlas,
			cur.part_idx,
			cur.staff_idx,
			found_sys,
			cur.measure_idx,
			cur.voice_idx,
			cur.entry_idx,
			cur.verse,
			fonts,
		)
		if tg.visible {
			c_clamped := clamp(cur.caret, 0, len(syl_txt))
			a_clamped := clamp(cur.sel_anchor, 0, len(syl_txt))
			cx_pt := tg.draw_x + measure_text_safe(chosen_atlas, syl_txt[:c_clamped], em)
			lo := min(c_clamped, a_clamped)
			hi := max(c_clamped, a_clamped)
			sx0 := tg.draw_x + measure_text_safe(chosen_atlas, syl_txt[:lo], em)
			sx1 := tg.draw_x + measure_text_safe(chosen_atlas, syl_txt[:hi], em)
			return found_sys, ncx, hw, nbot, tg.draw_x, tg.draw_y, cx_pt, sx0, sx1, tg.box, true
		}
	}

	sys_base_y := compute_staff_system_lyric_base_y(
		s,
		layout,
		cur.part_idx,
		cur.staff_idx,
		found_sys,
		staff_y,
		em,
	)
	by := sys_base_y + f32(clamp(cur.verse, 0, theory.MAX_LYRIC_VERSES - 1)) * lyric_verse_step_pt(layout.space, em)
	min_w := max(layout.space * 2.2, hw * 1.4)
	empty_box := layer.Rect {
		x = ncx - min_w * 0.5,
		y = by - top_rel,
		w = min_w,
		h = max(layout.space * 0.9, top_rel + bot_rel),
	}
	return found_sys, ncx, hw, nbot, ncx, by, ncx, ncx, ncx, empty_box, true
}

// Collects centered lyric hyphens (`-`) and melisma extender baseline rules (`___`)
// visible on `sys_idx` for `(part_idx, staff_idx)`.
collect_staff_system_lyric_spans :: proc(
	s: ^Score,
	layout: ^Score_Layout,
	music_atlas: ^layer.Glyph_Atlas,
	text_atlas: ^layer.Glyph_Atlas,
	part_idx, staff_idx, sys_idx: int,
	fonts: ^layer.Fonts,
	out_spans: []Lyric_Span_Seg,
) -> int {
	if sys_idx < 0 ||
	   sys_idx >= layout.system_count ||
	   part_idx < 0 ||
	   part_idx >= len(s.parts) ||
	   staff_idx < 0 ||
	   staff_idx >= len(s.parts[part_idx].staves) ||
	   len(out_spans) == 0 {
		return 0
	}
	flat_s, flat_ok := staff_flat_index(s, part_idx, staff_idx)
	if !flat_ok {
		return 0
	}
	staff := &s.parts[part_idx].staves[staff_idx]
	if !staff_has_any_lyrics(staff) {
		return 0
	}
	sys := layout.systems[sys_idx]
	space := layout.space
	staff_y := staff_y_in_system(layout, sys_idx, flat_s)
	eff := theory.resolve_text_style(staff.lyric_style, theory.default_lyric_text_style())
	chosen_atlas := resolve_score_text_atlas(fonts, text_atlas, eff)
	em := eff.size
	hyphen_w := max(space * 0.65, measure_text_safe(chosen_atlas, "-", em))
	sys_base_y := compute_staff_system_lyric_base_y(
		s,
		layout,
		part_idx,
		staff_idx,
		sys_idx,
		staff_y,
		em,
	)

	max_voices := 0
	for &sm in staff.measures {
		max_voices = max(max_voices, len(sm.voices))
	}
	max_verse := staff_max_lyric_verse(staff)
	if max_voices == 0 || max_verse < 0 {
		return 0
	}

	cnt := 0
	sys_left_x := sys.music_x0 + space * 0.55
	sys_right_x := sys.x + sys.staff_w - space * 0.55

	for v_idx in 0 ..< max_voices {
		for verse in 0 ..= max_verse {
			verse_y := sys_base_y + f32(verse) * lyric_verse_step_pt(space, em)

			// Walk chronological pitched entries across the entire staff so cross-system hyphens and melismas connect seamlessly
			have_open_hyphen := false
			hyph_start_on_sys := false
			hyph_x0: f32 = sys_left_x
			hyph_y: f32 = verse_y

			have_open_ext := false
			ext_x0: f32 = sys_left_x
			ext_last_x1: f32 = -1.0
			ext_y: f32 = verse_y

			flush_ext :: proc(
				out: []Lyric_Span_Seg,
				cnt_ptr: ^int,
				open_ptr: ^bool,
				x0: f32,
				last_x1_ptr: ^f32,
				y, space: f32,
			) {
				if open_ptr^ && last_x1_ptr^ > x0 + space * 0.35 && cnt_ptr^ < len(out) {
					out[cnt_ptr^] = Lyric_Span_Seg {
						kind = .Extender,
						x0   = x0,
						x1   = last_x1_ptr^,
						y    = y,
					}
					cnt_ptr^ += 1
				}
				open_ptr^ = false
				last_x1_ptr^ = -1.0
			}

			for m_idx in 0 ..< len(staff.measures) {
				sm := &staff.measures[m_idx]
				if v_idx >= len(sm.voices) {
					continue
				}
				in_sys := m_idx >= sys.start_measure && m_idx < sys.end_measure
				after_sys := m_idx >= sys.end_measure

				entries := sm.voices[v_idx].entries[:]
				for e_idx in 0 ..< len(entries) {
					e := &entries[e_idx]
					if e.is_grace || len(e.notes) == 0 {
						continue
					}
					syl_ptr, has_syl := theory.entry_lyric_for_verse(e, verse)

					if after_sys {
						// Only need to know if an open hyphen starting on `sys_idx` connects to a real syllable on a later system
						if have_open_hyphen &&
						   hyph_start_on_sys &&
						   has_syl &&
						   len(syl_ptr.text) > 0 {
							if sys_right_x > hyph_x0 + hyphen_w * 0.5 && cnt < len(out_spans) {
								hx := (hyph_x0 + sys_right_x - hyphen_w) * 0.5
								out_spans[cnt] = Lyric_Span_Seg {
									kind = .Hyphen,
									x0   = hx,
									x1   = hx + hyphen_w,
									y    = hyph_y,
								}
								cnt += 1
							}
							have_open_hyphen = false
						}
						if !have_open_hyphen {
							break
						}
						continue
					}

					if !in_sys {
						// Before `sys_idx`: track open hyphen / extender state entering `sys_idx`
						if has_syl && len(syl_ptr.text) > 0 {
							have_open_hyphen = syl_ptr.link == .Hyphen
							hyph_start_on_sys = false
							hyph_x0 = sys_left_x
							hyph_y = verse_y

							have_open_ext = syl_ptr.link == .Extender
							ext_x0 = sys_left_x
							ext_last_x1 = -1.0
							ext_y = verse_y
						}
						else if have_open_ext {
							is_cont :=
								(has_syl && syl_ptr.link == .Melisma) ||
								(!has_syl && entry_is_tied_continuation(e))
							if !is_cont {
								have_open_ext = false
							}
						}
						continue
					}

					// Inside `sys_idx`
					ncx, hw, _, a_ok := compute_entry_note_anchor_x(
						s,
						layout,
						music_atlas,
						part_idx,
						staff_idx,
						sys_idx,
						m_idx,
						v_idx,
						e_idx,
						staff_y,
					)
					if !a_ok {
						continue
					}

					if has_syl && len(syl_ptr.text) > 0 {
						flush_ext(
							out_spans,
							&cnt,
							&have_open_ext,
							ext_x0,
							&ext_last_x1,
							ext_y,
							space,
						)
						tg := compute_lyric_syllable_geometry(
							s,
							layout,
							music_atlas,
							text_atlas,
							part_idx,
							staff_idx,
							sys_idx,
							m_idx,
							v_idx,
							e_idx,
							verse,
							fonts,
						)
						cur_left := tg.visible ? tg.box.x : (ncx - hw * 0.5)
						cur_right := tg.visible ? (tg.box.x + tg.box.w) : (ncx + hw * 0.5)
						cur_y := tg.visible ? tg.draw_y : verse_y

						if have_open_hyphen {
							gap := cur_left - hyph_x0
							mid_y := hyph_start_on_sys ? ((hyph_y + cur_y) * 0.5) : cur_y
							if gap >= hyphen_w * 0.65 {
								num_h := clamp(int(gap / max(1.0, space * 7.5)) + 1, 1, 4)
								if gap < hyphen_w * 2.4 {
									num_h = 1
								}
								step := gap / f32(num_h + 1)
								for h_i in 0 ..< num_h {
									if cnt >= len(out_spans) {
										break
									}
									cx_h := hyph_x0 + step * f32(h_i + 1)
									out_spans[cnt] = Lyric_Span_Seg {
										kind = .Hyphen,
										x0   = cx_h - hyphen_w * 0.5,
										x1   = cx_h + hyphen_w * 0.5,
										y    = mid_y,
									}
									cnt += 1
								}
							}
							have_open_hyphen = false
						}

						if syl_ptr.link == .Hyphen {
							have_open_hyphen = true
							hyph_start_on_sys = true
							hyph_x0 = cur_right
							hyph_y = cur_y
						}
						else if syl_ptr.link == .Extender {
							have_open_ext = true
							ext_x0 = cur_right + space * 0.24
							ext_last_x1 = -1.0
							ext_y = cur_y
						}
					}
					else if have_open_ext {
						is_cont :=
							(has_syl && syl_ptr.link == .Melisma) ||
							(!has_syl && entry_is_tied_continuation(e))
						if is_cont {
							ext_last_x1 = max(ext_last_x1, ncx + hw * 0.52)
						}
						else {
							flush_ext(
								out_spans,
								&cnt,
								&have_open_ext,
								ext_x0,
								&ext_last_x1,
								ext_y,
								space,
							)
						}
					}
				}
				if after_sys && !have_open_hyphen {
					break
				}
			}

			flush_ext(out_spans, &cnt, &have_open_ext, ext_x0, &ext_last_x1, ext_y, space)
		}
	}
	return cnt
}

compute_text_layout_geometry :: proc(
	s: ^Score,
	layout: ^Score_Layout,
	music_atlas: ^layer.Glyph_Atlas,
	text_atlas: ^layer.Glyph_Atlas,
	target: Layout_Target,
	fonts: ^layer.Fonts = nil,
) -> Text_Element_Geometry {
	#partial switch target.kind {
	case .Title_Text:
		return compute_title_geometry(s, layout, text_atlas, fonts)
	case .Subtitle_Text:
		return compute_subtitle_geometry(s, layout, text_atlas, fonts)
	case .Composer_Text:
		return compute_composer_geometry(s, layout, text_atlas, fonts)
	case .Part_Header_Text:
		return compute_part_header_geometry(s, layout, text_atlas, fonts)
	case .Part_Label_Text:
		return compute_part_label_geometry(
			s,
			layout,
			text_atlas,
			target.sys_idx,
			target.part_idx,
			fonts,
		)
	case .Tempo_Mark:
		return compute_tempo_mark_geometry(
			s,
			layout,
			music_atlas,
			text_atlas,
			target.sys_idx,
			target.measure_idx,
		)
	case .Staff_Text_Mark:
		sys_idx := target.sys_idx
		if sys_idx < 0 || sys_idx >= layout.system_count {
			if st_ptr, st_ok := lookup_staff_text(
				s,
				target.part_idx,
				target.staff_idx,
				target.text_idx,
			); st_ok {
				if found_sys, ok_sys := find_system_index_for_measure(layout, st_ptr.measure);
				   ok_sys {
					sys_idx = found_sys
				}
			}
		}
		return compute_staff_text_geometry(
			s,
			layout,
			music_atlas,
			text_atlas,
			target.part_idx,
			target.staff_idx,
			sys_idx,
			target.text_idx,
			fonts,
		)
	case .Page_Text_Mark:
		return compute_page_text_geometry(s, layout, text_atlas, target.text_idx, fonts)
	case .Lyric_Mark:
		sys_idx := target.sys_idx
		if sys_idx < 0 || sys_idx >= layout.system_count {
			if found_sys, ok_sys := find_system_index_for_measure(layout, target.measure_idx);
			   ok_sys {
				sys_idx = found_sys
			}
		}
		return compute_lyric_syllable_geometry(
			s,
			layout,
			music_atlas,
			text_atlas,
			target.part_idx,
			target.staff_idx,
			sys_idx,
			target.measure_idx,
			target.voice_idx,
			target.entry_idx,
			target.verse_idx,
			fonts,
		)
	case .Measure_Number:
		return compute_system_measure_number_geometry(
			s,
			layout,
			text_atlas,
			target.sys_idx,
			fonts,
			false,
		)
	case .Rehearsal_Mark:
		sys_idx := target.sys_idx
		if sys_idx < 0 || sys_idx >= layout.system_count {
			if rm_ptr, rm_ok := lookup_rehearsal_mark(s, target.text_idx); rm_ok {
				if found_sys, ok_sys := find_system_index_for_measure(layout, rm_ptr.measure);
				   ok_sys {
					sys_idx = found_sys
				}
			}
		}
		return compute_rehearsal_mark_geometry(
			s,
			layout,
			text_atlas,
			sys_idx,
			target.text_idx,
			fonts,
		)
	}
	return {}
}

@(private = "package")
make_lyric_layout_target :: proc(
	page_idx, sys_idx, part_idx, staff_idx, measure_idx, voice_idx, entry_idx, verse_idx: int,
	tg: Text_Element_Geometry,
	anchor: [2]f32,
) -> Layout_Target {
	cur_dx_pt := tg.draw_x - tg.base_x
	cur_dy_pt := tg.draw_y - tg.base_y
	return Layout_Target {
		kind        = .Lyric_Mark,
		page_idx    = page_idx,
		sys_idx     = sys_idx,
		part_idx    = part_idx,
		staff_idx   = staff_idx,
		measure_idx = measure_idx,
		voice_idx   = voice_idx,
		entry_idx   = entry_idx,
		verse_idx   = verse_idx,
		x           = anchor.x,
		y           = anchor.y,
		min_x       = anchor.x + (tg.min_dx - cur_dx_pt),
		max_x       = anchor.x + (tg.max_dx - cur_dx_pt),
		min_y       = anchor.y + (tg.min_dy - cur_dy_pt),
		max_y       = anchor.y + (tg.max_dy - cur_dy_pt),
	}
}
