package score

import "../layer"
import "../theory"

@(private = "file")
check_text_handle_box :: proc(
	world_pos: [2]f32,
	box_tol: f32,
	kind: Layout_Target_Kind,
	sys_idx, part_idx, measure_idx: int,
	tg: Text_Element_Geometry,
	best_dist_sq: ^f32,
	best_target: ^Layout_Target,
) {
	if !tg.visible {
		return
	}
	dx := abs(world_pos.x - tg.handle_x)
	dy := abs(world_pos.y - tg.handle_y)
	if dx <= box_tol && dy <= box_tol {
		dist_sq := dx * dx + dy * dy
		if dist_sq < best_dist_sq^ {
			best_dist_sq^ = dist_sq
			best_target^ = make_text_layout_target(
				kind,
				sys_idx,
				part_idx,
				measure_idx,
				tg,
				{tg.handle_x, tg.handle_y},
			)
		}
	}
}

@(private)
make_note_mark_layout_target :: proc(
	kind: Layout_Target_Kind,
	sys_idx, part_idx, staff_idx, measure_idx, voice_idx, entry_idx, note_idx: int,
	tg: Text_Element_Geometry,
	anchor: [2]f32,
) -> Layout_Target {
	cur_dx_pt := tg.draw_x - tg.base_x
	cur_dy_pt := tg.draw_y - tg.base_y
	return Layout_Target {
		kind        = kind,
		sys_idx     = sys_idx,
		part_idx    = part_idx,
		staff_idx   = staff_idx,
		measure_idx = measure_idx,
		voice_idx   = voice_idx,
		entry_idx   = entry_idx,
		note_idx    = note_idx,
		x           = anchor.x,
		y           = anchor.y,
		min_x       = anchor.x + (tg.min_dx - cur_dx_pt),
		max_x       = anchor.x + (tg.max_dx - cur_dx_pt),
		min_y       = anchor.y + (tg.min_dy - cur_dy_pt),
		max_y       = anchor.y + (tg.max_dy - cur_dy_pt),
	}
}

hit_test_layout_box :: proc(
	s: ^Score,
	layout: ^Score_Layout,
	atlas: ^layer.Glyph_Atlas,
	world_pos: [2]f32,
	text_atlas: ^layer.Glyph_Atlas = nil,
) -> Layout_Target {
	space := layout.space
	disp_transposed := !s.concert_pitch
	spans: [MAX_VOICE_ENTRIES]Entry_Span
	box_tol := space * 0.72

	best_target := Layout_Target{}
	best_dist_sq := max(f32)

	check_text_handle_box(
		world_pos,
		box_tol,
		.Title_Text,
		0,
		0,
		0,
		compute_title_geometry(s, layout, text_atlas),
		&best_dist_sq,
		&best_target,
	)
	check_text_handle_box(
		world_pos,
		box_tol,
		.Subtitle_Text,
		0,
		0,
		0,
		compute_subtitle_geometry(s, layout, text_atlas),
		&best_dist_sq,
		&best_target,
	)
	check_text_handle_box(
		world_pos,
		box_tol,
		.Composer_Text,
		0,
		0,
		0,
		compute_composer_geometry(s, layout, text_atlas),
		&best_dist_sq,
		&best_target,
	)
	if iso_idx, is_iso := isolated_part_index(s); is_iso {
		check_text_handle_box(
			world_pos,
			box_tol,
			.Part_Header_Text,
			0,
			iso_idx,
			0,
			compute_part_header_geometry(s, layout, text_atlas),
			&best_dist_sq,
			&best_target,
		)
	}
	for pt_mark, pt_idx in s.page_texts {
		pt_g := compute_page_text_geometry(s, layout, text_atlas, pt_idx)
		if pt_g.visible {
			dx := abs(world_pos.x - pt_g.handle_x)
			dy := abs(world_pos.y - pt_g.handle_y)
			if dx <= box_tol && dy <= box_tol {
				dist_sq := dx * dx + dy * dy
				if dist_sq < best_dist_sq {
					best_dist_sq = dist_sq
					best_target = make_custom_text_layout_target(
						.Page_Text_Mark,
						pt_mark.page_idx,
						0,
						0,
						0,
						0,
						pt_idx,
						pt_g,
						{pt_g.handle_x, pt_g.handle_y},
					)
				}
			}
		}
	}

	margin_kinds := [4]Layout_Target_Kind {
		.Margin_Left,
		.Margin_Right,
		.Margin_Top,
		.Margin_Bottom,
	}
	for p_idx in 0 ..< max(1, layout.page_count) {
		for m_kind in margin_kinds {
			if mt, m_ok := compute_page_margin_target(s, layout, m_kind, p_idx); m_ok {
				dx := abs(world_pos.x - mt.x)
				dy := abs(world_pos.y - mt.y)
				if dx <= box_tol && dy <= box_tol {
					dist_sq := dx * dx + dy * dy
					if dist_sq < best_dist_sq {
						best_dist_sq = dist_sq
						best_target = mt
					}
				}
			}
		}
	}

	for sys_idx in 0 ..< layout.system_count {
		sys := layout.systems[sys_idx]
		if world_pos.y < sys.y - space * 15.0 ||
		   world_pos.y > sys.y + system_height_at(layout, sys_idx) + space * 28.0 {
			continue
		}
		for m_idx in sys.start_measure ..< min(sys.end_measure, layout.total_measures) {
			check_text_handle_box(
				world_pos,
				box_tol,
				.Tempo_Mark,
				sys_idx,
				0,
				m_idx,
				compute_tempo_mark_geometry(s, layout, atlas, text_atlas, sys_idx, m_idx),
				&best_dist_sq,
				&best_target,
			)
		}
		check_text_handle_box(
			world_pos,
			box_tol,
			.Measure_Number,
			sys_idx,
			0,
			sys.start_measure,
			compute_system_measure_number_geometry(s, layout, text_atlas, sys_idx),
			&best_dist_sq,
			&best_target,
		)
		for rm, rm_idx in s.rehearsal_marks {
			if rm.measure < sys.start_measure ||
			   rm.measure >= min(sys.end_measure, layout.total_measures) {
				continue
			}
			rm_g := compute_rehearsal_mark_geometry(s, layout, text_atlas, sys_idx, rm_idx)
			if rm_g.visible {
				dx := abs(world_pos.x - rm_g.handle_x)
				dy := abs(world_pos.y - rm_g.handle_y)
				if dx <= box_tol && dy <= box_tol {
					dist_sq := dx * dx + dy * dy
					if dist_sq < best_dist_sq {
						best_dist_sq = dist_sq
						best_target = make_custom_text_layout_target(
							.Rehearsal_Mark,
							sys.page_idx,
							sys_idx,
							0,
							0,
							rm.measure,
							rm_idx,
							rm_g,
							{rm_g.handle_x, rm_g.handle_y},
						)
					}
				}
			}
		}
				p_lo_lbl, p_hi_lbl := visible_part_range(s)
		for p_idx in p_lo_lbl ..< p_hi_lbl {
			check_text_handle_box(
				world_pos,
				box_tol,
				.Part_Label_Text,
				sys_idx,
				p_idx,
				0,
				compute_part_label_geometry(s, layout, text_atlas, sys_idx, p_idx),
				&best_dist_sq,
				&best_target,
			)
			for &st_staff, st_idx in s.parts[p_idx].staves {
				for st_mark, tx_idx in st_staff.texts {
					st_g := compute_staff_text_geometry(
						s,
						layout,
						atlas,
						text_atlas,
						p_idx,
						st_idx,
						sys_idx,
						tx_idx,
					)
					if st_g.visible {
						dx := abs(world_pos.x - st_g.handle_x)
						dy := abs(world_pos.y - st_g.handle_y)
						if dx <= box_tol && dy <= box_tol {
							dist_sq := dx * dx + dy * dy
							if dist_sq < best_dist_sq {
								best_dist_sq = dist_sq
								best_target = make_custom_text_layout_target(
									.Staff_Text_Mark,
									sys.page_idx,
									sys_idx,
									p_idx,
									st_idx,
									st_mark.measure,
									tx_idx,
									st_g,
									{st_g.handle_x, st_g.handle_y},
								)
							}
						}
					}
				}
				if staff_has_any_lyrics(&st_staff) {
					m_hi := min(sys.end_measure, len(st_staff.measures))
					for m_idx in sys.start_measure ..< m_hi {
						sm := &st_staff.measures[m_idx]
						for &voice, v_idx in sm.voices {
							for &entry, e_idx in voice.entries {
								if entry.is_grace || len(entry.notes) == 0 || len(entry.lyrics) == 0 {
									continue
								}
								for syl in entry.lyrics {
									if len(syl.text) == 0 {
										continue
									}
									v_num := int(syl.verse)
									ly_g := compute_lyric_syllable_geometry(
										s,
										layout,
										atlas,
										text_atlas,
										p_idx,
										st_idx,
										sys_idx,
										m_idx,
										v_idx,
										e_idx,
										v_num,
									)
									if ly_g.visible {
										dx := abs(world_pos.x - ly_g.handle_x)
										dy := abs(world_pos.y - ly_g.handle_y)
										if dx <= box_tol && dy <= box_tol {
											dist_sq := dx * dx + dy * dy
											if dist_sq < best_dist_sq {
												best_dist_sq = dist_sq
												best_target = make_lyric_layout_target(
													sys.page_idx,
													sys_idx,
													p_idx,
													st_idx,
													m_idx,
													v_idx,
													e_idx,
													v_num,
													ly_g,
													{ly_g.handle_x, ly_g.handle_y},
												)
											}
										}
									}
								}
							}
						}
					}
				}
			}
		}
		if world_pos.y < sys.y - space * 8.0 ||
		   world_pos.y > sys.y + system_height_at(layout, sys_idx) + space * 10.5 {
			continue
		}
		sys_right_x := sys.x + sys.staff_w
		flat_s := 0
		p_lo, p_hi := visible_part_range(s)
		for p_idx in p_lo ..< p_hi {
			part := &s.parts[p_idx]
			for &staff, s_idx in part.staves {
				staff_y := staff_y_in_system(layout, sys_idx, flat_s)
				if st_target, st_ok := compute_staff_position_target(s, layout, sys_idx, flat_s);
				   st_ok {
					dx := abs(world_pos.x - st_target.x)
					dy := abs(world_pos.y - st_target.y)
					if dx <= box_tol && dy <= box_tol {
						dist_sq := dx * dx + dy * dy
						if dist_sq < best_dist_sq {
							best_dist_sq = dist_sq
							best_target = st_target
						}
					}
				}
				// Dynamic handle boxes on this staff
				for dm, d_idx in staff.dynamics {
					dg := compute_dynamic_system_geometry(
						s,
						layout,
						atlas,
						p_idx,
						s_idx,
						sys_idx,
						staff_y,
						dm,
						staff.dynamics[:],
					)
					if !dg.visible {
						continue
					}
					if !theory.dynamic_is_spanner(dm.kind) {
						dx := abs(world_pos.x - dg.x0)
						dy := abs(world_pos.y - dg.handle_y)
						if dx <= box_tol && dy <= box_tol {
							dist_sq := dx * dx + dy * dy
							if dist_sq < best_dist_sq {
								best_dist_sq = dist_sq
								best_target = Layout_Target {
									kind        = .Dynamic_Point,
									sys_idx     = sys_idx,
									part_idx    = p_idx,
									staff_idx   = s_idx,
									measure_idx = dm.start_measure,
									dynamic_idx = d_idx,
									x           = dg.x0,
									y           = dg.handle_y,
									min_x       = sys.x,
									max_x       = sys_right_x,
									min_y       = dg.min_y + space * 1.18,
									max_y       = dg.max_y + space * 1.18,
								}
							}
						}
					}
					else {
						if dg.starts_on_sys {
							dx := abs(world_pos.x - dg.x0)
							dy := abs(world_pos.y - dg.handle_y)
							if dx <= box_tol && dy <= box_tol {
								dist_sq := dx * dx + dy * dy
								if dist_sq < best_dist_sq {
									best_dist_sq = dist_sq
									hi_x :=
										dg.ends_on_sys ? max(sys.x, dg.x1 - space * 1.4) : (sys_right_x - space * 1.4)
									best_target = Layout_Target {
										kind        = .Dynamic_Start,
										sys_idx     = sys_idx,
										part_idx    = p_idx,
										staff_idx   = s_idx,
										measure_idx = dm.start_measure,
										dynamic_idx = d_idx,
										x           = dg.x0,
										y           = dg.handle_y,
										min_x       = sys.x,
										max_x       = max(sys.x, hi_x),
										min_y       = dg.min_y,
										max_y       = dg.max_y,
									}
								}
							}
						}
						if dg.ends_on_sys {
							dx := abs(world_pos.x - dg.x1)
							dy := abs(world_pos.y - dg.handle_y)
							if dx <= box_tol && dy <= box_tol {
								dist_sq := dx * dx + dy * dy
								if dist_sq < best_dist_sq {
									best_dist_sq = dist_sq
									lo_x :=
										dg.starts_on_sys ? min(sys_right_x, dg.x0 + space * 1.4) : (sys.music_x0 + space * 1.4)
									best_target = Layout_Target {
										kind        = .Dynamic_End,
										sys_idx     = sys_idx,
										part_idx    = p_idx,
										staff_idx   = s_idx,
										measure_idx = dm.end_measure,
										dynamic_idx = d_idx,
										x           = dg.x1,
										y           = dg.handle_y,
										min_x       = lo_x,
										max_x       = max(lo_x, sys_right_x + space * 0.5),
										min_y       = dg.min_y,
										max_y       = dg.max_y,
									}
								}
							}
						}
					}
				}
				// Slur & portamento handle boxes on this staff
				for pm, pr_idx in staff.phrases {
					pg := compute_phrase_system_geometry(
						s,
						layout,
						atlas,
						p_idx,
						s_idx,
						sys_idx,
						staff_y,
						pm,
					)
					if !pg.visible {
						continue
					}
					if pg.starts_on_sys {
						dx := abs(world_pos.x - pg.x0)
						dy := abs(world_pos.y - pg.y0)
						if dx <= box_tol && dy <= box_tol {
							dist_sq := dx * dx + dy * dy
							if dist_sq < best_dist_sq {
								best_dist_sq = dist_sq
								hi_x :=
									pg.ends_on_sys ? max(sys.x, pg.x1 - space * 1.4) : (sys_right_x - space * 1.4)
								best_target = Layout_Target {
									kind        = .Phrase_Start,
									sys_idx     = sys_idx,
									part_idx    = p_idx,
									staff_idx   = s_idx,
									measure_idx = pm.start_measure,
									phrase_idx  = pr_idx,
									x           = pg.x0,
									y           = pg.y0,
									min_x       = sys.x,
									max_x       = max(sys.x, hi_x),
									min_y       = pg.min_y,
									max_y       = pg.max_y,
								}
							}
						}
					}
					if pg.ends_on_sys {
						dx := abs(world_pos.x - pg.x1)
						dy := abs(world_pos.y - pg.y1)
						if dx <= box_tol && dy <= box_tol {
							dist_sq := dx * dx + dy * dy
							if dist_sq < best_dist_sq {
								best_dist_sq = dist_sq
								lo_x :=
									pg.starts_on_sys ? min(sys_right_x, pg.x0 + space * 1.4) : (sys.music_x0 + space * 1.4)
								best_target = Layout_Target {
									kind        = .Phrase_End,
									sys_idx     = sys_idx,
									part_idx    = p_idx,
									staff_idx   = s_idx,
									measure_idx = pm.end_measure,
									phrase_idx  = pr_idx,
									x           = pg.x1,
									y           = pg.y1,
									min_x       = lo_x,
									max_x       = max(lo_x, sys_right_x + space * 0.5),
									min_y       = pg.min_y,
									max_y       = pg.max_y,
								}
							}
						}
					}
					if !pg.is_portamento {
						dx := abs(world_pos.x - pg.peak_x)
						dy := abs(world_pos.y - pg.peak_y)
						if dx <= box_tol && dy <= box_tol {
							dist_sq := dx * dx + dy * dy
							if dist_sq < best_dist_sq {
								best_dist_sq = dist_sq
								cur_arch_pt := pm.arch * space
								best_target = Layout_Target {
									kind        = .Phrase_Peak,
									sys_idx     = sys_idx,
									part_idx    = p_idx,
									staff_idx   = s_idx,
									measure_idx = pm.start_measure,
									phrase_idx  = pr_idx,
									x           = pg.peak_x,
									y           = pg.peak_y,
									min_y       = pg.min_arch_delta_pt - cur_arch_pt,
									max_y       = pg.max_arch_delta_pt - cur_arch_pt,
									norm_x      = pg.down_nx,
									norm_y      = pg.down_ny,
								}
							}
						}
					}
				}
				if world_pos.y >= staff_y - space * 12.0 &&
				   world_pos.y <= staff_y + layout.staff_h + space * 12.0 {
					for m_idx in sys.start_measure ..< min(sys.end_measure, len(staff.measures)) {
						bx, bw := measure_x_and_w(layout, m_idx)
						if world_pos.x < bx - space * 8.5 || world_pos.x > bx + bw + space * 8.5 {
							continue
						}
						sm := &staff.measures[m_idx]
						mf := compute_staff_measure_frame(
							s,
							layout,
							atlas,
							p_idx,
							s_idx,
							sys_idx,
							m_idx,
						)
						beam_stems: [MAX_VOICE_ENTRIES]Entry_Beam_Stem
						beam_segs: [MAX_BEAM_SEGMENTS]Beam_Segment
						top_center_y := staff_y + layout.line_thick * 0.5
						for &voice, v_idx in sm.voices {
							n := compute_voice_entry_spans(
								voice.entries[:],
								mf.notes_x0,
								mf.usable_w,
								space,
								mf.cap,
								staff.clef,
								mf.written_key,
								mf.d_to_written,
								mf.c_to_written,
								atlas,
								spans[:],
							)
							compute_voice_beams(
								voice.entries[:n],
								spans[:n],
								sm.meta.time_sig,
								staff.clef,
								top_center_y,
								space,
								mf.d_to_written,
								mf.c_to_written,
								atlas,
								beam_stems[:n],
								beam_segs[:],
							)
							tie_arcs: [MAX_MEASURE_TIE_ARCS]Tie_Arc_Geometry
							tie_arc_n := collect_voice_measure_tie_arcs(
								s,
								layout,
								atlas,
								p_idx,
								s_idx,
								sys_idx,
								m_idx,
								v_idx,
								mf,
								spans[:n],
								beam_stems[:n],
								top_center_y,
								tie_arcs[:],
							)
							for t_i in 0 ..< tie_arc_n {
								arc := tie_arcs[t_i]
								dx := abs(world_pos.x - arc.peak_x)
								dy := abs(world_pos.y - arc.peak_y)
								if dx <= box_tol && dy <= box_tol {
									dist_sq := dx * dx + dy * dy
									if dist_sq < best_dist_sq {
										cur_arch_pt: f32 = 0.0
										if _, note_ptr, n_ok := lookup_note(
											s,
											arc.part_idx,
											arc.staff_idx,
											arc.measure_idx,
											arc.voice_idx,
											arc.entry_idx,
											arc.note_idx,
										); n_ok {
											cur_arch_pt = note_ptr.tie_arch * space
										}
										best_dist_sq = dist_sq
										best_target = Layout_Target {
											kind        = .Tie_Peak,
											sys_idx     = sys_idx,
											part_idx    = arc.part_idx,
											staff_idx   = arc.staff_idx,
											measure_idx = arc.measure_idx,
											voice_idx   = arc.voice_idx,
											entry_idx   = arc.entry_idx,
											note_idx    = arc.note_idx,
											x           = arc.peak_x,
											y           = arc.peak_y,
											min_y       = arc.min_arch_delta_pt - cur_arch_pt,
											max_y       = arc.max_arch_delta_pt - cur_arch_pt,
											norm_x      = arc.down_nx,
											norm_y      = arc.down_ny,
										}
									}
								}
							}
							bar_acc := theory.bar_accidentals_init(mf.written_key)
							for e_idx in 0 ..< n {
								entry := &voice.entries[e_idx]
								cx := spans[e_idx].cx
								bs := beam_stems[e_idx]
								cl := layer.compute_entry_chord_layout(
									atlas,
									entry,
									staff.clef,
									&bar_acc,
									cx,
									top_center_y,
									space,
									mf.d_to_written,
									mf.c_to_written,
									bs.beamed,
									bs.stem_up,
								)
								for n_idx in 0 ..< cl.note_count {
									if !cl.notes[n_idx].shows_acc {
										continue
									}
									ag := compute_note_accidental_geometry(
										atlas,
										entry,
										n_idx,
										staff.clef,
										true,
										cx,
										top_center_y,
										space,
										mf.d_to_written,
										mf.c_to_written,
										mf.bar_x,
										mf.bar_w,
										&cl,
									)
									if ag.visible {
										dx := abs(world_pos.x - ag.handle_x)
										dy := abs(world_pos.y - ag.handle_y)
										if dx <= box_tol && dy <= box_tol {
											dist_sq := dx * dx + dy * dy
											if dist_sq < best_dist_sq {
												best_dist_sq = dist_sq
												best_target = make_note_mark_layout_target(
													.Accidental,
													sys_idx,
													p_idx,
													s_idx,
													m_idx,
													v_idx,
													e_idx,
													n_idx,
													ag,
													{ag.handle_x, ag.handle_y},
												)
											}
										}
									}
								}
								if entry.articulation != .None && len(entry.notes) > 0 {
									art_g := compute_entry_articulation_geometry(
										atlas,
										entry,
										staff.clef,
										cx,
										top_center_y,
										space,
										mf.d_to_written,
										mf.c_to_written,
										beam_stems[e_idx],
										mf.bar_x,
										mf.bar_w,
									)
									if art_g.visible {
										dx := abs(world_pos.x - art_g.handle_x)
										dy := abs(world_pos.y - art_g.handle_y)
										if dx <= box_tol && dy <= box_tol {
											dist_sq := dx * dx + dy * dy
											if dist_sq < best_dist_sq {
												best_dist_sq = dist_sq
												best_target = make_note_mark_layout_target(
													.Articulation_Mark,
													sys_idx,
													p_idx,
													s_idx,
													m_idx,
													v_idx,
													e_idx,
													0,
													art_g,
													{art_g.handle_x, art_g.handle_y},
												)
											}
										}
									}
								}
							}
							if world_pos.y > staff_y + space * 1.0 {
								continue
							}
							for e_idx in 0 ..< n {
								entry := &voice.entries[e_idx]
								cx := spans[e_idx].cx
								hy := entry_handle_y(
									entry,
									staff.clef,
									staff_y,
									layout.line_thick,
									space,
									mf.d_to_written,
									mf.c_to_written,
									beam_stems[e_idx],
								)
								dx := abs(world_pos.x - cx)
								dy := abs(world_pos.y - hy)
								if dx <= box_tol && dy <= box_tol {
									dist_sq := dx * dx + dy * dy
									if dist_sq < best_dist_sq {
										lo_x, hi_x := entry_drag_bounds(
											spans[:n],
											e_idx,
											mf.notes_x0,
											mf.usable_w,
											space,
											voice.entries[:n],
										)
										best_dist_sq = dist_sq
										best_target = Layout_Target {
											kind        = .Note_Handle,
											sys_idx     = sys_idx,
											part_idx    = p_idx,
											staff_idx   = s_idx,
											measure_idx = m_idx,
											voice_idx   = v_idx,
											entry_idx   = e_idx,
											x           = cx,
											y           = hy,
											min_x       = lo_x,
											max_x       = hi_x,
										}
									}
								}
							}
						}
					}
				}
				flat_s += 1
			}
		}

		bhy := barline_handle_y(sys.y, space)
		if abs(world_pos.y - bhy) <= box_tol {
			sys_right_x := sys.x + sys.staff_w
			if sys_idx == 0 {
				open_style, has_open := system_opening_barline(s, 0)
				_, _, open_cx := barline_geometry(
					has_open ? open_style : .Single_Thin,
					sys.music_x0 + space * 0.25,
					sys_right_x,
					space,
					false,
					true,
				)
				dx := abs(world_pos.x - open_cx)
				dy := abs(world_pos.y - bhy)
				if dx <= box_tol && dy <= box_tol {
					dist_sq := dx * dx + dy * dy
					if dist_sq < best_dist_sq {
						best_dist_sq = dist_sq
						best_target = Layout_Target {
							kind        = .Barline,
							sys_idx     = 0,
							measure_idx = -1,
							x           = open_cx,
							y           = bhy,
							min_x       = open_cx,
							max_x       = open_cx,
						}
					}
				}
			}
			for m_idx in sys.start_measure ..< sys.end_measure {
				bx, bw := measure_x_and_w(layout, m_idx)
				is_sys_end := m_idx == sys.end_measure - 1
				_, _, line_cx := barline_geometry(
					effective_right_barline(s, m_idx, is_sys_end),
					bx + bw,
					sys_right_x,
					space,
					is_sys_end,
				)
				dx := abs(world_pos.x - line_cx)
				dy := abs(world_pos.y - bhy)
				if dx <= box_tol && dy <= box_tol {
					dist_sq := dx * dx + dy * dy
					if dist_sq < best_dist_sq {
						lo_x, hi_x := barline_drag_bounds(s, layout, atlas, sys_idx, m_idx)
						best_dist_sq = dist_sq
						best_target = Layout_Target {
							kind        = .Barline,
							sys_idx     = sys_idx,
							measure_idx = m_idx,
							x           = bx + bw,
							y           = bhy,
							min_x       = lo_x,
							max_x       = hi_x,
						}
					}
				}
			}
		}
	}

	return best_target
}

