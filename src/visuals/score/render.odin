package score

import "../layer"
import "../theory"
import "core:fmt"
import "core:strings"

@(private)
draw_dynamic_mark_on_system :: proc(
	l: ^layer.Layer,
	s: ^Score,
	layout: ^Score_Layout,
	fonts: ^layer.Fonts,
	part_idx, staff_idx, sys_idx: int,
	staff_y: f32,
	dm: theory.Dynamic_Mark,
	all_marks: []theory.Dynamic_Mark,
	color: [4]f32,
) {
	music_atlas := &fonts.music
	italic_atlas := &fonts.italic
	dg := compute_dynamic_system_geometry(
		s,
		layout,
		music_atlas,
		part_idx,
		staff_idx,
		sys_idx,
		staff_y,
		dm,
		all_marks,
	)
	if !dg.visible {
		return
	}

	space := layout.space
	dyn_em := space * 3.55
	italic_em := space * 1.92
	sys := layout.systems[sys_idx]

	if !theory.dynamic_is_spanner(dm.kind) {
		if cp, ok := theory.dynamic_glyph(dm.kind); ok {
			gw := layer.glyph_advance(music_atlas, cp, dyn_em)
			layer.draw_glyph(
				l,
				music_atlas,
				cp,
				dg.x0 - gw * 0.5,
				dg.cy + space * 0.35,
				dyn_em,
				color,
			)
		}
		return
	}

	if theory.dynamic_is_hairpin(dm.kind) {
		half_open := space * 0.66
		hair_thick := max(0.75, space * 0.145)
		if dm.kind == .Hairpin_Cresc {
			l_open := dg.starts_on_sys ? f32(0.0) : half_open * 0.36
			r_open := dg.ends_on_sys ? half_open : half_open * 0.72
			layer.draw_hairpin(l, false, dg.x0, dg.x1, dg.cy, l_open, r_open, hair_thick, color)
		}
		else {
			l_open := dg.ends_on_sys ? f32(0.0) : half_open * 0.36
			r_open := dg.starts_on_sys ? half_open : half_open * 0.72
			layer.draw_hairpin(l, true, dg.x0, dg.x1, dg.cy, l_open, r_open, hair_thick, color)
		}
		return
	}

	label := theory.dynamic_written_text(dm.kind)
	if len(label) > 0 {
		dash_start_x := dg.x0
		if dg.starts_on_sys {
			tw := layer.measure_text(italic_atlas, label, italic_em)
			tx := max(sys.x, min(dg.x0, sys.music_x0) == dg.x0 ? dg.x0 : (dg.x0 - space * 0.35))
			layer.draw_text(l, italic_atlas, label, tx, dg.cy + space * 0.35, italic_em, color)
			dash_start_x = tx + tw + space * 0.55
		}
		if dg.x1 > dash_start_x + space * 0.9 {
			layer.draw_dashed_hline(
				l,
				dash_start_x,
				dg.x1,
				dg.cy + space * 0.12,
				max(0.7, space * 0.13),
				space * 0.75,
				space * 0.65,
				color,
			)
		}
	}
}

@(private)
draw_phrase_mark_on_system :: proc(
	l: ^layer.Layer,
	s: ^Score,
	layout: ^Score_Layout,
	fonts: ^layer.Fonts,
	part_idx, staff_idx, sys_idx: int,
	staff_y: f32,
	pm: theory.Phrase_Mark,
	color: [4]f32,
) {
	pg := compute_phrase_system_geometry(
		s,
		layout,
		&fonts.music,
		part_idx,
		staff_idx,
		sys_idx,
		staff_y,
		pm,
	)
	if !pg.visible {
		return
	}
	space := layout.space
	if pg.is_portamento {
		thick := max(0.85, space * 0.16)
		for i in 0 ..< pg.port_seg_cnt {
			seg := pg.port_segs[i]
			layer.draw_line(l, seg.x0, seg.y0, seg.x1, seg.y1, thick, color)
		}
		return
	}
	layer.draw_curved_ribbon(
		l,
		pg.x0,
		pg.y0,
		pg.x1,
		pg.y1,
		pg.above,
		pg.arch_h,
		max(0.32, space * 0.065),
		max(0.95, space * 0.24),
		color,
	)
}

@(private = "file")
draw_voice_measure_ties :: proc(
	l: ^layer.Layer,
	s: ^Score,
	layout: ^Score_Layout,
	atlas: ^layer.Glyph_Atlas,
	part_idx, staff_idx, sys_idx, m_idx, v_idx: int,
	mf: Staff_Measure_Frame,
	spans: []Entry_Span,
	beam_stems: []Entry_Beam_Stem,
	top_center_y: f32,
	color: [4]f32,
) {
	space := layout.space
	tip_thick := max(0.32, space * 0.065)
	mid_thick := max(0.92, space * 0.22)
	arcs: [MAX_MEASURE_TIE_ARCS]Tie_Arc_Geometry
	arc_cnt := collect_voice_measure_tie_arcs(
		s,
		layout,
		atlas,
		part_idx,
		staff_idx,
		sys_idx,
		m_idx,
		v_idx,
		mf,
		spans,
		beam_stems,
		top_center_y,
		arcs[:],
	)
	for i in 0 ..< arc_cnt {
		arc := arcs[i]
		layer.draw_curved_ribbon(
			l,
			arc.x0,
			arc.y0,
			arc.x1,
			arc.y1,
			arc.above,
			arc.arch_h,
			tip_thick,
			mid_thick,
			color,
		)
	}
}

@(private = "file")
draw_system_tempo_marks :: proc(
	l: ^layer.Layer,
	s: ^Score,
	layout: ^Score_Layout,
	fonts: ^layer.Fonts,
	sys_idx: int,
	color: [4]f32,
) {
	sys := layout.systems[sys_idx]
	space := layout.space
	music_atlas := &fonts.music
	text_atlas := &fonts.text
	text_em := max(8.5, space * 1.65)
	note_em := space * 2.75

	for m_idx in sys.start_measure ..< min(sys.end_measure, layout.total_measures) {
		tg := compute_tempo_mark_geometry(s, layout, music_atlas, text_atlas, sys_idx, m_idx)
		if !tg.visible {
			continue
		}
		meta := measure_meta_at(s, m_idx)
		tx := tg.draw_x
		mark_y := tg.draw_y
		bpm_int := int(theory.clamp_tempo_bpm(meta.tempo_bpm) + 0.5)
		lbl_buf: [24]u8
		lbl := fmt.bprintf(lbl_buf[:], " = %d", bpm_int)

		if _, has_met := music_atlas.glyphs[theory.SMUFL_METRONOME_QUARTER_UP]; has_met {
			nw := layer.glyph_advance(music_atlas, theory.SMUFL_METRONOME_QUARTER_UP, note_em)
			layer.draw_glyph(
				l,
				music_atlas,
				theory.SMUFL_METRONOME_QUARTER_UP,
				tx,
				mark_y,
				note_em,
				color,
			)
			layer.draw_text(l, text_atlas, lbl, tx + nw, mark_y, text_em, color)
		}
		else {
			mini_sp := space * 0.58
			layer.draw_note_symbol(
				l,
				music_atlas,
				.Quarter,
				true,
				tx + mini_sp * 0.7,
				mark_y - mini_sp * 0.35,
				mini_sp,
				color,
			)
			layer.draw_text(l, text_atlas, lbl, tx + mini_sp * 1.45, mark_y, text_em, color)
		}
	}
}

@(private = "file")
draw_measure_barline_strokes :: proc(
	l: ^layer.Layer,
	style: theory.Barline_Style,
	boundary_x, sys_right_x, top_y, span_h, space: f32,
	is_sys_end: bool,
	is_opening: bool,
	color: [4]f32,
) {
	left_x, _, _ := barline_geometry(style, boundary_x, sys_right_x, space, is_sys_end, is_opening)
	layer.draw_barline_strokes(l, style, left_x, top_y, span_h, space, color)
}

@(private = "file")
draw_measure_barline_dots :: proc(
	l: ^layer.Layer,
	atlas: ^layer.Glyph_Atlas,
	style: theory.Barline_Style,
	boundary_x, sys_right_x, top_center_y, space, em_size: f32,
	is_sys_end: bool,
	is_opening: bool,
	color: [4]f32,
) {
	left_x, _, _ := barline_geometry(style, boundary_x, sys_right_x, space, is_sys_end, is_opening)
	layer.draw_barline_dots(l, atlas, style, left_x, top_center_y, space, em_size, color)
}

@(private = "file")
draw_staff_lyrics_on_system :: proc(
	l: ^layer.Layer,
	s: ^Score,
	layout: ^Score_Layout,
	fonts: ^layer.Fonts,
	part_idx, staff_idx, sys_idx: int,
	color: [4]f32,
) {
	staff := &s.parts[part_idx].staves[staff_idx]
	if !staff_has_any_lyrics(staff) {
		return
	}
	sys := layout.systems[sys_idx]
	music_atlas := &fonts.music
	text_atlas := &fonts.text
	eff := theory.resolve_text_style(staff.lyric_style, theory.default_lyric_text_style())
	lyric_atlas := layer.resolve_style_atlas(fonts, eff)

	m_hi := min(sys.end_measure, len(staff.measures))
	for m_idx in sys.start_measure ..< m_hi {
		sm := &staff.measures[m_idx]
		for &voice, v_idx in sm.voices {
			for &entry, e_idx in voice.entries {
				if entry.is_grace || len(entry.notes) == 0 || len(entry.lyrics) == 0 {
					continue
				}
				for syl in entry.lyrics {
					if len(syl.text) == 0 {
						continue
					}
					if tg := compute_lyric_syllable_geometry(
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
						int(syl.verse),
						fonts,
					); tg.visible {
						layer.draw_text(
							l,
							lyric_atlas,
							syl.text,
							tg.draw_x,
							tg.draw_y,
							eff.size,
							color,
						)
					}
				}
			}
		}
	}

	span_segs: [MAX_SYSTEM_LYRIC_SPANS]Lyric_Span_Seg
	span_n := collect_staff_system_lyric_spans(
		s,
		layout,
		music_atlas,
		text_atlas,
		part_idx,
		staff_idx,
		sys_idx,
		fonts,
		span_segs[:],
	)
	rule_h := max(0.75, min(layout.space * 0.16, eff.size * 0.085))
	for i in 0 ..< span_n {
		seg := span_segs[i]
		switch seg.kind {
		case .Hyphen:
			layer.draw_text(l, lyric_atlas, "-", seg.x0, seg.y, eff.size, color)
		case .Extender:
			layer.draw_rect(
				l,
				seg.x0,
				seg.y - rule_h * 0.85,
				max(1.0, seg.x1 - seg.x0),
				rule_h,
				color,
			)
		}
	}
}

draw_score :: proc(l: ^layer.Layer, s: ^Score, layout: ^Score_Layout, fonts: ^layer.Fonts) {
	atlas := &fonts.music
	text_atlas := &fonts.text
	page := s.page
	space := layout.space
	em_size := space * 4.0
	line_thick := layout.line_thick
	staff_h := layout.staff_h
	ink := [4]f32{0.08, 0.08, 0.08, 1.0}
	muted_ink := [4]f32{0.22, 0.22, 0.24, 1.0}
	disp_transposed := !s.concert_pitch

	if tg := compute_title_geometry(s, layout, text_atlas, fonts); tg.visible {
		eff := theory.resolve_text_style(s.title_style, DEFAULT_TITLE_STYLE)
		layer.draw_text(
			l,
			layer.resolve_style_atlas(fonts, eff),
			s.title,
			tg.draw_x,
			tg.draw_y,
			eff.size,
			ink,
		)
	}
	if tg := compute_subtitle_geometry(s, layout, text_atlas, fonts); tg.visible {
		eff := theory.resolve_text_style(s.subtitle_style, DEFAULT_SUBTITLE_STYLE)
		layer.draw_text(
			l,
			layer.resolve_style_atlas(fonts, eff),
			s.subtitle,
			tg.draw_x,
			tg.draw_y,
			eff.size,
			muted_ink,
		)
	}
	if tg := compute_composer_geometry(s, layout, text_atlas, fonts); tg.visible {
		eff := theory.resolve_text_style(s.composer_style, DEFAULT_COMPOSER_STYLE)
		layer.draw_text(
			l,
			layer.resolve_style_atlas(fonts, eff),
			s.composer,
			tg.draw_x,
			tg.draw_y,
			eff.size,
			ink,
		)
	}
	iso_idx, is_iso := isolated_part_index(s)
	if tg := compute_part_header_geometry(s, layout, text_atlas, fonts); tg.visible {
		eff := theory.resolve_text_style(s.parts[iso_idx].header_style, DEFAULT_PART_HEADER_STYLE)
		layer.draw_text(
			l,
			layer.resolve_style_atlas(fonts, eff),
			s.parts[iso_idx].name,
			tg.draw_x,
			tg.draw_y,
			eff.size,
			ink,
		)
	}
	def_custom_style := theory.default_custom_text_style()
	for pt, pt_idx in s.page_texts {
		if tg := compute_page_text_geometry(s, layout, text_atlas, pt_idx, fonts); tg.visible {
			eff := theory.resolve_text_style(pt.style, def_custom_style)
			layer.draw_text(
				l,
				layer.resolve_style_atlas(fonts, eff),
				pt.text,
				tg.draw_x,
				tg.draw_y,
				eff.size,
				ink,
			)
		}
	}

	p_lo, p_hi := visible_part_range(s)
	bar_thick := max(1.0, space * 0.18)
	spans: [MAX_VOICE_ENTRIES]Entry_Span
	for sys_idx in 0 ..< layout.system_count {
		sys := layout.systems[sys_idx]
		draw_system_measure_number(l, s, layout, fonts, sys_idx, muted_ink, false)
		draw_system_rehearsal_marks(l, s, layout, fonts, sys_idx, ink)
		draw_system_tempo_marks(l, s, layout, fonts, sys_idx, ink)
		sys_right_x := sys.x + sys.staff_w
		open_style, has_open := system_opening_barline(s, sys.start_measure)
		open_x := sys.music_x0 + space * 0.25
		flat_s := 0
		for p_idx in p_lo ..< p_hi {
			part := &s.parts[p_idx]
			part_first_flat := flat_s
			part_top_y := staff_y_in_system(layout, sys_idx, part_first_flat)
			part_staff_count := len(part.staves)
			for &staff, st_idx in part.staves {
				staff_y := staff_y_in_system(layout, sys_idx, flat_s)
				top_center_y := staff_y + line_thick * 0.5
				for i in 0 ..< 5 {
					y := staff_y + f32(i) * space
					layer.draw_rect(l, sys.x, y, sys.staff_w, line_thick, ink)
				}
				if part_staff_count == 1 {
					layer.draw_rect(l, sys.x, staff_y, bar_thick, staff_h, ink)
				}
				if has_open {
					if part_staff_count == 1 {
						draw_measure_barline_strokes(
							l,
							open_style,
							open_x,
							sys_right_x,
							staff_y,
							staff_h,
							space,
							false,
							true,
							ink,
						)
					}
					draw_measure_barline_dots(
						l,
						atlas,
						open_style,
						open_x,
						sys_right_x,
						top_center_y,
						space,
						em_size,
						false,
						true,
						ink,
					)
				}
				for m_idx in sys.start_measure ..< sys.end_measure {
					bx, bw := measure_x_and_w(layout, m_idx)
					is_sys_end := m_idx == sys.end_measure - 1
					b_style := effective_right_barline(s, m_idx, is_sys_end)
					if part_staff_count == 1 {
						draw_measure_barline_strokes(
							l,
							b_style,
							bx + bw,
							sys_right_x,
							staff_y,
							staff_h,
							space,
							is_sys_end,
							false,
							ink,
						)
					}
					draw_measure_barline_dots(
						l,
						atlas,
						b_style,
						bx + bw,
						sys_right_x,
						top_center_y,
						space,
						em_size,
						is_sys_end,
						false,
						ink,
					)
				}
				cursor_x := sys.x + space * 0.8
				layer.draw_clef(l, atlas, staff.clef, cursor_x, top_center_y, space, em_size, ink)
				cursor_x +=
					layer.glyph_advance(atlas, theory.clef_glyph(staff.clef), em_size) +
					space * 0.9
				if sys.start_measure < len(staff.measures) {
					init_meta := staff.measures[sys.start_measure].meta
					_, _, init_key := theory.effective_transposition(
						part.transpose,
						init_meta.key_sig,
						disp_transposed,
					)
					prev_sys_ts := init_meta.time_sig
					prev_sys_key := init_key
					if sys.start_measure > 0 {
						p_ts, p_ck := staff_measure_end_signatures(&staff.measures[sys.start_measure - 1])
						prev_sys_ts = p_ts
						_, _, prev_sys_key = theory.effective_transposition(
							part.transpose,
							p_ck,
							disp_transposed,
						)
					}
					if sys.start_measure > 0 && init_key == 0 && prev_sys_key != 0 && staff.clef != .Percussion {
						cursor_x = layer.draw_key_sig_change(
							l,
							atlas,
							staff.clef,
							prev_sys_key,
							0,
							cursor_x,
							top_center_y,
							space,
							em_size,
							ink,
						)
						cursor_x += space * 0.6
					}
					else if init_key != 0 {
						cursor_x = layer.draw_key_sig(
							l,
							atlas,
							staff.clef,
							init_key,
							cursor_x,
							top_center_y,
							space,
							em_size,
							ink,
						)
						cursor_x += space * 0.6
					}
					if sys.start_measure == 0 || init_meta.time_sig != prev_sys_ts {
						layer.draw_time_sig(
							l,
							atlas,
							init_meta.time_sig,
							cursor_x,
							top_center_y,
							space,
							em_size,
							ink,
						)
					}
				}
				for m_idx in sys.start_measure ..< min(len(staff.measures), sys.end_measure) {
					bar_x, bar_w := measure_x_and_w(layout, m_idx)
					sm := &staff.measures[m_idx]
					d_to_written, c_to_written, cur_key := theory.effective_transposition(
						part.transpose,
						sm.meta.key_sig,
						disp_transposed,
					)
					left_inset, right_inset := measure_barline_insets(
						s,
						m_idx,
						sys.start_measure,
						sys.end_measure,
						space,
					)
					if m_idx > sys.start_measure {
						prev_ts, prev_ck := staff_measure_end_signatures(&staff.measures[m_idx - 1])
						_, _, prev_key := theory.effective_transposition(
							part.transpose,
							prev_ck,
							disp_transposed,
						)
						key_changed := staff.clef != .Percussion && cur_key != prev_key
						time_changed := sm.meta.time_sig != prev_ts
						if key_changed || time_changed {
							sig_x := bar_x + left_inset + space * 0.6
							if key_changed {
								next_x := layer.draw_key_sig_change(
									l,
									atlas,
									staff.clef,
									prev_key,
									cur_key,
									sig_x,
									top_center_y,
									space,
									em_size,
									ink,
								)
								if next_x > sig_x {
									sig_x = next_x + space * 0.5
								}
							}
							if time_changed {
								layer.draw_time_sig(
									l,
									atlas,
									sm.meta.time_sig,
									sig_x,
									top_center_y,
									space,
									em_size,
									ink,
								)
							}
						}
					}
					notes_x0, usable_w := staff_measure_notes_bounds(
						&staff,
						m_idx,
						sys.start_measure,
						bar_x,
						bar_w,
						space,
						part.transpose.diatonic,
						part.transpose.chromatic,
						disp_transposed,
						atlas,
						right_inset,
						left_inset,
					)
					cap := theory.measure_capacity(sm.meta)
					mf := Staff_Measure_Frame {
						bar_x        = bar_x,
						bar_w        = bar_w,
						left_inset   = left_inset,
						right_inset  = right_inset,
						notes_x0     = notes_x0,
						usable_w     = usable_w,
						d_to_written = d_to_written,
						c_to_written = c_to_written,
						written_key  = cur_key,
						cap          = cap,
					}
					beam_stems: [MAX_VOICE_ENTRIES]Entry_Beam_Stem
					beam_segs: [MAX_BEAM_SEGMENTS]Beam_Segment
					for &voice, v_idx in sm.voices {
						if len(voice.entries) == 0 {
							continue
						}
						span_n := compute_voice_entry_spans(
							voice.entries[:],
							notes_x0,
							usable_w,
							space,
							cap,
							staff.clef,
							cur_key,
							d_to_written,
							c_to_written,
							atlas,
							spans[:],
						)
						beam_seg_n := compute_voice_beams(
							voice.entries[:span_n],
							spans[:span_n],
							sm.meta.time_sig,
							staff.clef,
							top_center_y,
							space,
							d_to_written,
							c_to_written,
							atlas,
							beam_stems[:span_n],
							beam_segs[:],
						)
						bar_acc := theory.bar_accidentals_init(cur_key)
						for e_idx in 0 ..< span_n {
							cx := spans[e_idx].cx
							bs := beam_stems[e_idx]
							layer.draw_entry(
								l,
								atlas,
								&voice.entries[e_idx],
								staff.clef,
								&bar_acc,
								cx,
								top_center_y,
								space,
								line_thick,
								em_size,
								ink,
								d_to_written,
								c_to_written,
								bs.beamed,
								bs.stem_x,
								bs.stem_top,
								bs.stem_bot,
								bs.stem_thick,
								bs.stem_up,
							)
						}
						for b_idx in 0 ..< beam_seg_n {
							seg := beam_segs[b_idx]
							layer.draw_beam_segment(
								l,
								seg.x0,
								seg.y0,
								seg.x1,
								seg.y1,
								seg.thick,
								ink,
							)
						}
						draw_voice_measure_ties(
							l,
							s,
							layout,
							atlas,
							p_idx,
							st_idx,
							sys_idx,
							m_idx,
							v_idx,
							mf,
							spans[:span_n],
							beam_stems[:span_n],
							top_center_y,
							ink,
						)
					}
				}
				for pm in staff.phrases {
					draw_phrase_mark_on_system(
						l,
						s,
						layout,
						fonts,
						p_idx,
						st_idx,
						sys_idx,
						staff_y,
						pm,
						ink,
					)
				}
				for dm in staff.dynamics {
					draw_dynamic_mark_on_system(
						l,
						s,
						layout,
						fonts,
						p_idx,
						st_idx,
						sys_idx,
						staff_y,
						dm,
						staff.dynamics[:],
						ink,
					)
				}
				for st_mark, tx_idx in staff.texts {
					if tg := compute_staff_text_geometry(
						s,
						layout,
						atlas,
						text_atlas,
						p_idx,
						st_idx,
						sys_idx,
						tx_idx,
						fonts,
					); tg.visible {
						eff := theory.resolve_text_style(st_mark.style, def_custom_style)
						layer.draw_text(
							l,
							layer.resolve_style_atlas(fonts, eff),
							st_mark.text,
							tg.draw_x,
							tg.draw_y,
							eff.size,
							ink,
						)
					}
				}
				draw_staff_lyrics_on_system(l, s, layout, fonts, p_idx, st_idx, sys_idx, ink)
				flat_s += 1
			}
			if part_staff_count > 0 {
				part_bot_y :=
					staff_y_in_system(layout, sys_idx, part_first_flat + part_staff_count - 1) +
					staff_h
				if part_staff_count > 1 {
					span_h := part_bot_y - part_top_y
					layer.draw_rect(l, sys.x, part_top_y, bar_thick, span_h, ink)
					layer.draw_rect(l, sys.x - space * 0.65, part_top_y, space * 0.32, span_h, ink)
					if has_open {
						draw_measure_barline_strokes(
							l,
							open_style,
							open_x,
							sys_right_x,
							part_top_y,
							span_h,
							space,
							false,
							true,
							ink,
						)
					}
					for m_idx in sys.start_measure ..< sys.end_measure {
						bx, bw := measure_x_and_w(layout, m_idx)
						is_sys_end := m_idx == sys.end_measure - 1
						draw_measure_barline_strokes(
							l,
							effective_right_barline(s, m_idx, is_sys_end),
							bx + bw,
							sys_right_x,
							part_top_y,
							span_h,
							space,
							is_sys_end,
							false,
							ink,
						)
					}
				}
				if tg := compute_part_label_geometry(s, layout, text_atlas, sys_idx, p_idx, fonts);
				   tg.visible {
					eff := theory.resolve_text_style(part.label_style, DEFAULT_PART_LABEL_STYLE)
					lbl_atlas := layer.resolve_style_atlas(fonts, eff)
					abbr_buf: [32]u8
					label :=
						sys_idx == 0 ? part.name : (len(part.abbr) > 0 ? part.abbr : theory.abbreviate_part_name(part.name, abbr_buf[:]))
					name_em: f32 = sys_idx == 0 ? eff.size : max(6.0, eff.size * (8.0 / 8.5))
					label_col := sys_idx == 0 ? ink : muted_ink
					off := part_label_offset_at(part, sys_idx)
					if has_vec2_offset(off) {
						layer.draw_text(l, lbl_atlas, label, tg.draw_x, tg.draw_y, name_em, label_col)
					}
					else {
						right_edge := sys.x - (part_staff_count > 1 ? space * 1.2 : space * 0.8)
						min_label_x := sys.page_x + 6.0
						layer.draw_text_clipped(
							l,
							lbl_atlas,
							label,
							tg.draw_x,
							tg.draw_y,
							max(0.0, right_edge - min_label_x),
							name_em,
							label_col,
						)
					}
				}
			}
		}
	}
}

export_pdf :: proc(s: ^Score, fonts: ^layer.Fonts, path: string) -> bool {
	if len(fonts.music.font_bytes) == 0 {
		return false
	}
	layout := compute_score_layout_mode(s, &fonts.music, .Page_Vertical)
	cmds: [dynamic]layer.Pdf_Cmd
	defer delete(cmds)

	export_layer := layer.Layer {
		space    = .World,
		visible  = true,
		pdf_cmds = &cmds,
	}
	draw_score(&export_layer, s, &layout, fonts)

	return layer.write_pdf_document(path, s.page, layout.page_count, cmds[:])
}

export_score_pdf :: proc(s: ^Score, fonts: ^layer.Fonts) {
	b := strings.builder_make()
	defer strings.builder_destroy(&b)

	path := score_pdf_filename(&b, s)
	if export_pdf(s, fonts, path) {
		fmt.printfln("Exported %s", path)
	}
	else {
		fmt.eprintfln("Failed to export %s", path)
	}
}