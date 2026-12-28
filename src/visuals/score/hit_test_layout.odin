package score

import "../layer"
import "../theory"

@(private = "file")
make_custom_text_layout_target :: proc(
	kind: Layout_Target_Kind,
	page_idx, sys_idx, part_idx, staff_idx, measure_idx, text_idx: int,
	tg: Text_Element_Geometry,
	anchor: [2]f32,
) -> Layout_Target {
	cur_dx_pt := tg.draw_x - tg.base_x
	cur_dy_pt := tg.draw_y - tg.base_y
	return Layout_Target {
		kind        = kind,
		page_idx    = page_idx,
		sys_idx     = sys_idx,
		part_idx    = part_idx,
		staff_idx   = staff_idx,
		measure_idx = measure_idx,
		text_idx    = text_idx,
		x           = anchor.x,
		y           = anchor.y,
		min_x       = anchor.x + (tg.min_dx - cur_dx_pt),
		max_x       = anchor.x + (tg.max_dx - cur_dx_pt),
		min_y       = anchor.y + (tg.min_dy - cur_dy_pt),
		max_y       = anchor.y + (tg.max_dy - cur_dy_pt),
	}
}

@(private = "file")
make_text_layout_target :: proc(
	kind: Layout_Target_Kind,
	sys_idx, part_idx, measure_idx: int,
	tg: Text_Element_Geometry,
	anchor: [2]f32,
) -> Layout_Target {
	cur_dx_pt := tg.draw_x - tg.base_x
	cur_dy_pt := tg.draw_y - tg.base_y
	return Layout_Target {
		kind        = kind,
		sys_idx     = sys_idx,
		part_idx    = part_idx,
		measure_idx = measure_idx,
		x           = anchor.x,
		y           = anchor.y,
		min_x       = anchor.x + (tg.min_dx - cur_dx_pt),
		max_x       = anchor.x + (tg.max_dx - cur_dx_pt),
		min_y       = anchor.y + (tg.min_dy - cur_dy_pt),
		max_y       = anchor.y + (tg.max_dy - cur_dy_pt),
	}
}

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

@(private = "file")
check_text_body_hit :: proc(
	world_pos: [2]f32,
	pad: f32,
	kind: Layout_Target_Kind,
	sys_idx, part_idx, measure_idx: int,
	tg: Text_Element_Geometry,
	best_dist_sq: ^f32,
	best_target: ^Layout_Target,
) {
	if !tg.visible {
		return
	}
	if world_pos.x < tg.box.x - pad ||
	   world_pos.x > tg.box.x + tg.box.w + pad ||
	   world_pos.y < tg.box.y - pad ||
	   world_pos.y > tg.box.y + tg.box.h + pad {
		return
	}
	cx := tg.box.x + tg.box.w * 0.5
	cy := tg.box.y + tg.box.h * 0.5
	dx := world_pos.x - cx
	dy := world_pos.y - cy
	dist_sq := dx * dx + dy * dy
	if dist_sq < best_dist_sq^ {
		best_dist_sq^ = dist_sq
		best_target^ = make_text_layout_target(kind, sys_idx, part_idx, measure_idx, tg, world_pos)
	}
}

@(private = "file")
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
		   world_pos.y > sys.y + layout.system_h + space * 13.0 {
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
			}
		}
		if world_pos.y < sys.y - space * 8.0 ||
		   world_pos.y > sys.y + layout.system_h + space * 10.5 {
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
								for note, n_idx in entry.notes {
									disp_note := note
									disp_note.pitch = theory.transpose_pitch(
										note.pitch,
										mf.d_to_written,
										mf.c_to_written,
									)
									if !theory.should_draw_accidental(&bar_acc, disp_note) {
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

resolve_layout_target :: proc(
	s: ^Score,
	layout: ^Score_Layout,
	atlas: ^layer.Glyph_Atlas,
	world_pos: [2]f32,
	text_atlas: ^layer.Glyph_Atlas = nil,
) -> Layout_Target {
	if box_hit := hit_test_layout_box(s, layout, atlas, world_pos, text_atlas);
	   box_hit.kind != .None {
		return box_hit
	}

	space := layout.space
	em_size := space * 4.0
	spans: [MAX_VOICE_ENTRIES]Entry_Span

	best_note := Layout_Target{}
	best_note_dist_sq := max(f32)
	for sys_idx in 0 ..< layout.system_count {
		sys := layout.systems[sys_idx]
		if world_pos.y < sys.y - space * 12.0 ||
		   world_pos.y > sys.y + layout.system_h + space * 12.0 {
			continue
		}
		flat_s := 0
		p_lo, p_hi := visible_part_range(s)
		for p_idx in p_lo ..< p_hi {
			part := &s.parts[p_idx]
			for &staff, s_idx in part.staves {
				staff_y := staff_y_in_system(layout, sys_idx, flat_s)
				if world_pos.y >= staff_y - space * 12.0 &&
				   world_pos.y <= staff_y + layout.staff_h + space * 12.0 {
					top_center_y := staff_y + layout.line_thick * 0.5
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
							bar_acc := theory.bar_accidentals_init(mf.written_key)
							mark_pad := space * 0.22
							for e_idx in 0 ..< n {
								entry := &voice.entries[e_idx]
								cx := spans[e_idx].cx
								// Direct glyph body hit-test for accidentals and articulations
								hit_mark := false
								for note, n_idx in entry.notes {
									disp_note := note
									disp_note.pitch = theory.transpose_pitch(
										note.pitch,
										mf.d_to_written,
										mf.c_to_written,
									)
									if !theory.should_draw_accidental(&bar_acc, disp_note) {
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
									)
									if ag.visible &&
									   world_pos.x >= ag.box.x - mark_pad &&
									   world_pos.x <= ag.box.x + ag.box.w + mark_pad &&
									   world_pos.y >= ag.box.y - mark_pad &&
									   world_pos.y <= ag.box.y + ag.box.h + mark_pad {
										mcx := ag.box.x + ag.box.w * 0.5
										mcy := ag.box.y + ag.box.h * 0.5
										mdx := world_pos.x - mcx
										mdy := world_pos.y - mcy
										dist_sq := mdx * mdx + mdy * mdy
										if dist_sq < best_note_dist_sq {
											best_note_dist_sq = dist_sq
											best_note = make_note_mark_layout_target(
												.Accidental,
												sys_idx,
												p_idx,
												s_idx,
												m_idx,
												v_idx,
												e_idx,
												n_idx,
												ag,
												world_pos,
											)
											hit_mark = true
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
									if art_g.visible &&
									   world_pos.x >= art_g.box.x - mark_pad &&
									   world_pos.x <= art_g.box.x + art_g.box.w + mark_pad &&
									   world_pos.y >= art_g.box.y - mark_pad &&
									   world_pos.y <= art_g.box.y + art_g.box.h + mark_pad {
										mcx := art_g.box.x + art_g.box.w * 0.5
										mcy := art_g.box.y + art_g.box.h * 0.5
										mdx := world_pos.x - mcx
										mdy := world_pos.y - mcy
										dist_sq := mdx * mdx + mdy * mdy
										if dist_sq < best_note_dist_sq {
											best_note_dist_sq = dist_sq
											best_note = make_note_mark_layout_target(
												.Articulation_Mark,
												sys_idx,
												p_idx,
												s_idx,
												m_idx,
												v_idx,
												e_idx,
												0,
												art_g,
												world_pos,
											)
											hit_mark = true
										}
									}
								}
								if hit_mark {
									continue
								}
								kind, dots := theory.classify_duration(entry.duration)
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
								if len(entry.notes) == 0 {
									rw := layer.glyph_advance(
										atlas,
										theory.rest_glyph(kind),
										em_size,
									)
									dot_span := layer.augmentation_dots_span(dots, space)
									hit_left := max(space * 0.85, rw * 0.65)
									hit_right := max(space * 0.85, rw * 0.65 + dot_span)
									if world_pos.x < cx - hit_left ||
									   world_pos.x > cx + hit_right {
										continue
									}
									rest_cy :=
										top_center_y +
										(kind == .Whole ? f32(1.25) : (kind == .Half ? f32(1.75) : f32(2.0))) *
											space
									rest_ry :=
										(kind == .Whole || kind == .Half) ? space * 0.95 : space * 1.65
									dx := abs(world_pos.x - cx)
									dy := abs(world_pos.y - rest_cy)
									if dy <= rest_ry {
										dist_sq := dx * dx + dy * dy
										if dist_sq < best_note_dist_sq {
											lo_x, hi_x := entry_drag_bounds(
												spans[:n],
												e_idx,
												mf.notes_x0,
												mf.usable_w,
												space,
											)
											best_note_dist_sq = dist_sq
											best_note = Layout_Target {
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
									continue
								}
								head_w := layer.glyph_advance(
									atlas,
									theory.notehead_glyph(kind),
									em_size,
								)
								hit_rx := max(space * 0.85, head_w * 0.65)
								hit_ry := space * 0.85
								dx := abs(world_pos.x - cx)
								if dx > hit_rx {
									continue
								}
								min_dy := max(f32)
								for note in entry.notes {
									wp := theory.transpose_pitch(
										note.pitch,
										mf.d_to_written,
										mf.c_to_written,
									)
									st := theory.pitch_to_staff_step(wp, staff.clef)
									ncy := top_center_y + f32(st) * (space * 0.5)
									min_dy = min(min_dy, abs(world_pos.y - ncy))
								}
								if min_dy <= hit_ry {
									dist_sq := dx * dx + min_dy * min_dy
									if dist_sq < best_note_dist_sq {
										lo_x, hi_x := entry_drag_bounds(
											spans[:n],
											e_idx,
											mf.notes_x0,
											mf.usable_w,
											space,
										)
										best_note_dist_sq = dist_sq
										best_note = Layout_Target {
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
	}
	if best_note.kind != .None {
		return best_note
	}

	// Hit-test dynamic glyph bodies and hairpin/spanner bodies directly for easy 2D dragging
	best_dyn := Layout_Target{}
	best_dyn_dist_sq := max(f32)
	for sys_idx in 0 ..< layout.system_count {
		sys := layout.systems[sys_idx]
		if world_pos.y < sys.y - space * 7.5 ||
		   world_pos.y > sys.y + layout.system_h + space * 10.5 {
			continue
		}
		sys_right_x := sys.x + sys.staff_w
		flat_s := 0
		p_lo, p_hi := visible_part_range(s)
		for p_idx in p_lo ..< p_hi {
			part := &s.parts[p_idx]
			for &staff, s_idx in part.staves {
				staff_y := staff_y_in_system(layout, sys_idx, flat_s)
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
						dy := abs(world_pos.y - dg.cy)
						if dx <= max(space * 0.9, dg.half_w + space * 0.35) && dy <= space * 1.05 {
							dist_sq := dx * dx + dy * dy
							if dist_sq < best_dyn_dist_sq {
								best_dyn_dist_sq = dist_sq
								best_dyn = Layout_Target {
									kind        = .Dynamic_Point,
									sys_idx     = sys_idx,
									part_idx    = p_idx,
									staff_idx   = s_idx,
									measure_idx = dm.start_measure,
									dynamic_idx = d_idx,
									x           = world_pos.x,
									y           = world_pos.y,
									min_x       = sys.x + (world_pos.x - dg.x0),
									max_x       = sys_right_x + (world_pos.x - dg.x0),
									min_y       = dg.min_y + (world_pos.y - dg.cy),
									max_y       = dg.max_y + (world_pos.y - dg.cy),
								}
							}
						}
					}
					else {
						dy := abs(world_pos.y - dg.cy)
						if world_pos.x >= dg.x0 + space * 0.4 &&
						   world_pos.x <= dg.x1 - space * 0.4 &&
						   dy <= space * 0.95 {
							dist_sq := dy * dy
							if dist_sq < best_dyn_dist_sq {
								best_dyn_dist_sq = dist_sq
								left_room := dg.x0 - sys.x
								right_room := (sys_right_x + space * 0.5) - dg.x1
								best_dyn = Layout_Target {
									kind        = .Dynamic_Body,
									sys_idx     = sys_idx,
									part_idx    = p_idx,
									staff_idx   = s_idx,
									measure_idx = dm.start_measure,
									dynamic_idx = d_idx,
									x           = world_pos.x,
									y           = world_pos.y,
									min_x       = world_pos.x - max(0.0, left_room),
									max_x       = world_pos.x + max(0.0, right_room),
									min_y       = dg.min_y + (world_pos.y - dg.cy),
									max_y       = dg.max_y + (world_pos.y - dg.cy),
								}
							}
						}
					}
				}
				flat_s += 1
			}
		}
	}
	if best_dyn.kind != .None {
		return best_dyn
	}

	// Hit-test slur / portamento bodies directly for 2D dragging
	best_phr := Layout_Target{}
	best_phr_dist_sq := max(f32)
	for sys_idx in 0 ..< layout.system_count {
		sys := layout.systems[sys_idx]
		if world_pos.y < sys.y - space * 8.5 ||
		   world_pos.y > sys.y + layout.system_h + space * 8.5 {
			continue
		}
		sys_right_x := sys.x + sys.staff_w
		flat_s := 0
		p_lo, p_hi := visible_part_range(s)
		for p_idx in p_lo ..< p_hi {
			part := &s.parts[p_idx]
			for &staff, s_idx in part.staves {
				staff_y := staff_y_in_system(layout, sys_idx, flat_s)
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
					if !pg.visible ||
					   world_pos.x < pg.x0 + space * 0.3 ||
					   world_pos.x > pg.x1 - space * 0.3 {
						continue
					}
					u := clamp((world_pos.x - pg.x0) / max(1.0, pg.x1 - pg.x0), 0.0, 1.0)
					chord_y := pg.y0 + (pg.y1 - pg.y0) * u
					arc_y := chord_y
					if !pg.is_portamento {
						bulge := 4.0 * u * (1.0 - u) * pg.arch_h
						arc_y = pg.above ? (chord_y - bulge) : (chord_y + bulge)
					}
					dy := abs(world_pos.y - arc_y)
					if dy <= space * 0.95 {
						dist_sq := dy * dy
						if dist_sq < best_phr_dist_sq {
							best_phr_dist_sq = dist_sq
							left_room := pg.x0 - sys.x
							right_room := (sys_right_x + space * 0.5) - pg.x1
							best_phr = Layout_Target {
								kind        = .Phrase_Body,
								sys_idx     = sys_idx,
								part_idx    = p_idx,
								staff_idx   = s_idx,
								measure_idx = pm.start_measure,
								phrase_idx  = pr_idx,
								x           = world_pos.x,
								y           = world_pos.y,
								min_x       = world_pos.x - max(0.0, left_room),
								max_x       = world_pos.x + max(0.0, right_room),
								min_y       = pg.min_y + (world_pos.y - pg.y0),
								max_y       = pg.max_y + (world_pos.y - pg.y0),
							}
						}
					}
				}
				flat_s += 1
			}
		}
	}
	if best_phr.kind != .None {
		return best_phr
	}

	// Hit-test title, subtitle, composer, part header/label, and tempo mark bodies directly for 2D dragging
	best_txt := Layout_Target{}
	best_txt_dist_sq := max(f32)
	txt_pad := space * 0.32
	check_text_body_hit(
		world_pos,
		txt_pad,
		.Title_Text,
		0,
		0,
		0,
		compute_title_geometry(s, layout, text_atlas),
		&best_txt_dist_sq,
		&best_txt,
	)
	check_text_body_hit(
		world_pos,
		txt_pad,
		.Subtitle_Text,
		0,
		0,
		0,
		compute_subtitle_geometry(s, layout, text_atlas),
		&best_txt_dist_sq,
		&best_txt,
	)
	check_text_body_hit(
		world_pos,
		txt_pad,
		.Composer_Text,
		0,
		0,
		0,
		compute_composer_geometry(s, layout, text_atlas),
		&best_txt_dist_sq,
		&best_txt,
	)
	if iso_idx, is_iso := isolated_part_index(s); is_iso {
		check_text_body_hit(
			world_pos,
			txt_pad,
			.Part_Header_Text,
			0,
			iso_idx,
			0,
			compute_part_header_geometry(s, layout, text_atlas),
			&best_txt_dist_sq,
			&best_txt,
		)
	}
	for sys_idx in 0 ..< layout.system_count {
		sys := layout.systems[sys_idx]
		if world_pos.y < sys.y - space * 15.0 ||
		   world_pos.y > sys.y + layout.system_h + space * 13.0 {
			continue
		}
		for m_idx in sys.start_measure ..< min(sys.end_measure, layout.total_measures) {
			check_text_body_hit(
				world_pos,
				txt_pad,
				.Tempo_Mark,
				sys_idx,
				0,
				m_idx,
				compute_tempo_mark_geometry(s, layout, atlas, text_atlas, sys_idx, m_idx),
				&best_txt_dist_sq,
				&best_txt,
			)
		}
		p_lo_lbl, p_hi_lbl := visible_part_range(s)
		for p_idx in p_lo_lbl ..< p_hi_lbl {
			check_text_body_hit(
				world_pos,
				txt_pad,
				.Part_Label_Text,
				sys_idx,
				p_idx,
				0,
				compute_part_label_geometry(s, layout, text_atlas, sys_idx, p_idx),
				&best_txt_dist_sq,
				&best_txt,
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
					if st_g.visible &&
					   world_pos.x >= st_g.box.x - txt_pad &&
					   world_pos.x <= st_g.box.x + st_g.box.w + txt_pad &&
					   world_pos.y >= st_g.box.y - txt_pad &&
					   world_pos.y <= st_g.box.y + st_g.box.h + txt_pad {
						cx := st_g.box.x + st_g.box.w * 0.5
						cy := st_g.box.y + st_g.box.h * 0.5
						dx := world_pos.x - cx
						dy := world_pos.y - cy
						dist_sq := dx * dx + dy * dy
						if dist_sq < best_txt_dist_sq {
							best_txt_dist_sq = dist_sq
							best_txt = make_custom_text_layout_target(
								.Staff_Text_Mark,
								sys.page_idx,
								sys_idx,
								p_idx,
								st_idx,
								st_mark.measure,
								tx_idx,
								st_g,
								world_pos,
							)
						}
					}
				}
			}
		}
	}
	for pt_mark, pt_idx in s.page_texts {
		pt_g := compute_page_text_geometry(s, layout, text_atlas, pt_idx)
		if pt_g.visible &&
		   world_pos.x >= pt_g.box.x - txt_pad &&
		   world_pos.x <= pt_g.box.x + pt_g.box.w + txt_pad &&
		   world_pos.y >= pt_g.box.y - txt_pad &&
		   world_pos.y <= pt_g.box.y + pt_g.box.h + txt_pad {
			cx := pt_g.box.x + pt_g.box.w * 0.5
			cy := pt_g.box.y + pt_g.box.h * 0.5
			dx := world_pos.x - cx
			dy := world_pos.y - cy
			dist_sq := dx * dx + dy * dy
			if dist_sq < best_txt_dist_sq {
				best_txt_dist_sq = dist_sq
				best_txt = make_custom_text_layout_target(
					.Page_Text_Mark,
					pt_mark.page_idx,
					0,
					0,
					0,
					0,
					pt_idx,
					pt_g,
					world_pos,
				)
			}
		}
	}
	if best_txt.kind != .None {
		return best_txt
	}

	bar_tol := space * 1.15
	for sys_idx in 0 ..< layout.system_count {
		sys := layout.systems[sys_idx]
		bhy := barline_handle_y(sys.y, space)
		if world_pos.y < bhy - space * 0.6 || world_pos.y > sys.y + layout.system_h + space * 1.0 {
			continue
		}
		sys_right_x := sys.x + sys.staff_w
		best_m := -1
		best_dx := max(f32)
		best_bx: f32 = 0.0
		for m_idx in sys.start_measure ..< sys.end_measure {
			bx, bw := measure_x_and_w(layout, m_idx)
			right_x := bx + bw
			is_sys_end := m_idx == sys.end_measure - 1
			_, _, line_cx := barline_geometry(
				effective_right_barline(s, m_idx, is_sys_end),
				right_x,
				sys_right_x,
				space,
				is_sys_end,
			)
			dx := abs(world_pos.x - line_cx)
			if dx <= bar_tol && dx < best_dx {
				best_dx = dx
				best_m = m_idx
				best_bx = right_x
			}
		}
		if best_m >= 0 {
			lo_x, hi_x := barline_drag_bounds(s, layout, atlas, sys_idx, best_m)
			return Layout_Target {
				kind = .Barline,
				sys_idx = sys_idx,
				measure_idx = best_m,
				x = best_bx,
				y = bhy,
				min_x = lo_x,
				max_x = hi_x,
			}
		}
	}

	// Fallback: hit-test page margin guide lines directly so users can drag anywhere along a margin rail
	rail_tol := space * 0.9
	best_margin := Layout_Target{}
	best_margin_dist := max(f32)
	margin_kinds := [4]Layout_Target_Kind {
		.Margin_Left,
		.Margin_Right,
		.Margin_Top,
		.Margin_Bottom,
	}
	for p_idx in 0 ..< max(1, layout.page_count) {
		px := f32(p_idx) * layout.page_step_x
		py := f32(p_idx) * layout.page_step_y
		pw := layout.view_mode == .Scroll ? layout.sheet_w : s.page.width_pt
		ph := layout.view_mode == .Scroll ? layout.sheet_h : s.page.height_pt
		if world_pos.x < px - rail_tol ||
		   world_pos.x > px + pw + rail_tol ||
		   world_pos.y < py - rail_tol ||
		   world_pos.y > py + ph + rail_tol {
			continue
		}
		for m_kind in margin_kinds {
			mt, m_ok := compute_page_margin_target(s, layout, m_kind, p_idx)
			if !m_ok {
				continue
			}
			if m_kind == .Margin_Left || m_kind == .Margin_Right {
				d := abs(world_pos.x - mt.x)
				if d <= rail_tol &&
				   world_pos.y >= py + 6.0 &&
				   world_pos.y <= py + ph - 6.0 &&
				   d < best_margin_dist {
					best_margin_dist = d
					off_x := world_pos.x - mt.x
					mt.x = world_pos.x
					mt.y = world_pos.y
					mt.min_x += off_x
					mt.max_x += off_x
					mt.min_y = world_pos.y
					mt.max_y = world_pos.y
					best_margin = mt
				}
			}
			else {
				d := abs(world_pos.y - mt.y)
				if d <= rail_tol &&
				   world_pos.x >= px + 6.0 &&
				   world_pos.x <= px + pw - 6.0 &&
				   d < best_margin_dist {
					best_margin_dist = d
					off_y := world_pos.y - mt.y
					mt.x = world_pos.x
					mt.y = world_pos.y
					mt.min_x = world_pos.x
					mt.max_x = world_pos.x
					mt.min_y += off_y
					mt.max_y += off_y
					best_margin = mt
				}
			}
		}
	}
	if best_margin.kind != .None {
		return best_margin
	}

	return {}
}

resolve_text_edit_target :: proc(
	s: ^Score,
	layout: ^Score_Layout,
	fonts: ^layer.Fonts,
	world_pos: [2]f32,
	allow_new: bool,
	include_placeholders: bool,
) -> (
	edit_target: Text_Edit_Target,
	layout_target: Layout_Target,
) {
	space := layout.space
	music_atlas: ^layer.Glyph_Atlas = fonts != nil ? &fonts.music : nil
	text_atlas: ^layer.Glyph_Atlas = fonts != nil ? &fonts.text : nil
	pad := space * 0.45

	best_dist_sq := max(f32)
	best_edit := Text_Edit_Target{}
	best_lay := Layout_Target{}

	try_hit :: proc(
		world_pos: [2]f32,
		pad: f32,
		tg: Text_Element_Geometry,
		et: Text_Edit_Target,
		lt: Layout_Target,
		best_dist_sq: ^f32,
		best_edit: ^Text_Edit_Target,
		best_lay: ^Layout_Target,
	) {
		if !tg.visible ||
		   world_pos.x < tg.box.x - pad ||
		   world_pos.x > tg.box.x + tg.box.w + pad ||
		   world_pos.y < tg.box.y - pad ||
		   world_pos.y > tg.box.y + tg.box.h + pad {
			return
		}
		cx := tg.box.x + tg.box.w * 0.5
		cy := tg.box.y + tg.box.h * 0.5
		dx := world_pos.x - cx
		dy := world_pos.y - cy
		dist_sq := dx * dx + dy * dy
		if dist_sq < best_dist_sq^ {
			best_dist_sq^ = dist_sq
			res_et := et
			res_et.box = tg.box
			res_et.world_pos = {cx, tg.box.y + tg.box.h}
			best_edit^ = res_et
			best_lay^ = lt
		}
	}

	// 1. Existing custom staff & page texts and built-in headers / part labels
	for pt_mark, pt_idx in s.page_texts {
		tg := compute_page_text_geometry(s, layout, text_atlas, pt_idx, fonts)
		try_hit(
			world_pos,
			pad,
			tg,
			Text_Edit_Target {
				kind     = .Page_Text,
				page_idx = pt_mark.page_idx,
				text_idx = pt_idx,
			},
			make_custom_text_layout_target(
				.Page_Text_Mark,
				pt_mark.page_idx,
				0,
				0,
				0,
				0,
				pt_idx,
				tg,
				world_pos,
			),
			&best_dist_sq,
			&best_edit,
			&best_lay,
		)
	}

	p_lo, p_hi := visible_part_range(s)
	for sys_idx in 0 ..< layout.system_count {
		sys := layout.systems[sys_idx]
		for p_idx in p_lo ..< p_hi {
			tg_lbl := compute_part_label_geometry(s, layout, text_atlas, sys_idx, p_idx, fonts)
			try_hit(
				world_pos,
				pad,
				tg_lbl,
				Text_Edit_Target{kind = .Part_Label, sys_idx = sys_idx, part_idx = p_idx},
				make_text_layout_target(.Part_Label_Text, sys_idx, p_idx, 0, tg_lbl, world_pos),
				&best_dist_sq,
				&best_edit,
				&best_lay,
			)
			for &staff, st_idx in s.parts[p_idx].staves {
				for st_mark, tx_idx in staff.texts {
					tg_st := compute_staff_text_geometry(
						s,
						layout,
						music_atlas,
						text_atlas,
						p_idx,
						st_idx,
						sys_idx,
						tx_idx,
						fonts,
					)
					try_hit(
						world_pos,
						pad,
						tg_st,
						Text_Edit_Target {
							kind        = .Staff_Text,
							page_idx    = sys.page_idx,
							sys_idx     = sys_idx,
							part_idx    = p_idx,
							staff_idx   = st_idx,
							measure_idx = st_mark.measure,
							text_idx    = tx_idx,
							beat        = st_mark.beat,
						},
						make_custom_text_layout_target(
							.Staff_Text_Mark,
							sys.page_idx,
							sys_idx,
							p_idx,
							st_idx,
							st_mark.measure,
							tx_idx,
							tg_st,
							world_pos,
						),
						&best_dist_sq,
						&best_edit,
						&best_lay,
					)
				}
			}
		}
	}

	tg_title := compute_title_geometry(s, layout, text_atlas, fonts)
	try_hit(
		world_pos,
		pad,
		tg_title,
		Text_Edit_Target{kind = .Title},
		make_text_layout_target(.Title_Text, 0, 0, 0, tg_title, world_pos),
		&best_dist_sq,
		&best_edit,
		&best_lay,
	)
	tg_sub := compute_subtitle_geometry(s, layout, text_atlas, fonts)
	try_hit(
		world_pos,
		pad,
		tg_sub,
		Text_Edit_Target{kind = .Subtitle},
		make_text_layout_target(.Subtitle_Text, 0, 0, 0, tg_sub, world_pos),
		&best_dist_sq,
		&best_edit,
		&best_lay,
	)
	tg_comp := compute_composer_geometry(s, layout, text_atlas, fonts)
	try_hit(
		world_pos,
		pad,
		tg_comp,
		Text_Edit_Target{kind = .Composer},
		make_text_layout_target(.Composer_Text, 0, 0, 0, tg_comp, world_pos),
		&best_dist_sq,
		&best_edit,
		&best_lay,
	)
	if iso_idx, is_iso := isolated_part_index(s); is_iso {
		tg_hdr := compute_part_header_geometry(s, layout, text_atlas, fonts)
		try_hit(
			world_pos,
			pad,
			tg_hdr,
			Text_Edit_Target{kind = .Part_Header, part_idx = iso_idx},
			make_text_layout_target(.Part_Header_Text, 0, iso_idx, 0, tg_hdr, world_pos),
			&best_dist_sq,
			&best_edit,
			&best_lay,
		)
	}

	if best_edit.kind != .None {
		return best_edit, best_lay
	}

	_ = include_placeholders

	if !allow_new {
		return {}, {}
	}

	// 3. New text placement: attach to nearest staff/measure beat when near a staff, otherwise page-anchored
	if sys_idx, p_idx, st_idx, _, m_idx, staff_y, hit_ok := locate_measure_at_world(
		s,
		layout,
		world_pos,
		space * 8.0,
	); hit_ok {
		staff := &s.parts[p_idx].staves[st_idx]
		sm := &staff.measures[m_idx]
		mf := compute_staff_measure_frame(s, layout, music_atlas, p_idx, st_idx, sys_idx, m_idx)
		best_beat := theory.Rational{0, 1}
		best_bx := beat_to_x(mf.notes_x0, mf.usable_w, space, best_beat, mf.cap)
		best_dx := abs(world_pos.x - best_bx)

		if len(sm.voices) > 0 && len(sm.voices[0].entries) > 0 {
			entries := sm.voices[0].entries[:]
			spans: [MAX_VOICE_ENTRIES]Entry_Span
			span_n := compute_voice_entry_spans(
				entries,
				mf.notes_x0,
				mf.usable_w,
				space,
				mf.cap,
				staff.clef,
				mf.written_key,
				mf.d_to_written,
				mf.c_to_written,
				music_atlas,
				spans[:],
			)
			cur_off := theory.Rational{0, 1}
			for e_idx in 0 ..< span_n {
				d := abs(world_pos.x - spans[e_idx].cx)
				if e_idx == 0 || d < best_dx {
					best_dx = d
					best_beat = cur_off
					best_bx = spans[e_idx].cx
				}
				cur_off = theory.rational_add(cur_off, entries[e_idx].duration)
			}
		}
		beat_den := max(i32(1), mf.cap.den)
		beat_cnt := clamp(int(mf.cap.num), 1, 16)
		for b_i in 0 ..< beat_cnt {
			cand_beat := theory.rational_reduce({i32(b_i), beat_den})
			cand_x := staff_beat_to_world_x(
				s,
				layout,
				music_atlas,
				p_idx,
				st_idx,
				sys_idx,
				m_idx,
				cand_beat,
				false,
			)
			d := abs(world_pos.x - cand_x)
			if d + space * 0.25 < best_dx {
				best_dx = d
				best_beat = cand_beat
				best_bx = cand_x
			}
		}
		anchor_x := staff_beat_to_world_x(
			s,
			layout,
			music_atlas,
			p_idx,
			st_idx,
			sys_idx,
			m_idx,
			best_beat,
			false,
		)
		base_y := staff_y - space * 1.6
		inv_space := 1.0 / max(1.0, space)
		init_off := [2]f32{(world_pos.x - anchor_x) * inv_space, (world_pos.y - base_y) * inv_space}
		return Text_Edit_Target {
				kind        = .Staff_Text,
				is_new      = true,
				page_idx    = layout.systems[sys_idx].page_idx,
				sys_idx     = sys_idx,
				part_idx    = p_idx,
				staff_idx   = st_idx,
				measure_idx = m_idx,
				beat        = best_beat,
				pos         = init_off,
				world_pos   = world_pos,
			},
			{}
	}

	page_cnt := max(1, layout.page_count)
	chosen_page := 0
	if layout.view_mode == .Page_Horizontal && layout.page_step_x > 0.0 {
		chosen_page = clamp(int(world_pos.x / layout.page_step_x), 0, page_cnt - 1)
	}
	else if layout.view_mode == .Page_Vertical && layout.page_step_y > 0.0 {
		chosen_page = clamp(int(world_pos.y / layout.page_step_y), 0, page_cnt - 1)
	}
	px := f32(chosen_page) * layout.page_step_x
	py := f32(chosen_page) * layout.page_step_y
	pw := layout.view_mode == .Scroll ? layout.sheet_w : s.page.width_pt
	ph := layout.view_mode == .Scroll ? layout.sheet_h : s.page.height_pt
	if world_pos.x < px || world_pos.x > px + pw || world_pos.y < py || world_pos.y > py + ph {
		return {}, {}
	}
	return Text_Edit_Target {
			kind      = .Page_Text,
			is_new    = true,
			page_idx  = chosen_page,
			pos       = {world_pos.x - px, world_pos.y - py},
			world_pos = world_pos,
		},
		{}
}

resolve_text_remove_badge :: proc(
	s: ^Score,
	layout: ^Score_Layout,
	fonts: ^layer.Fonts,
	world_pos: [2]f32,
) -> Text_Edit_Target {
	space := layout.space
	music_atlas: ^layer.Glyph_Atlas = fonts != nil ? &fonts.music : nil
	text_atlas: ^layer.Glyph_Atlas = fonts != nil ? &fonts.text : nil
	hit_pad := space * 0.25

	best_dist_sq := max(f32)
	best_target := Text_Edit_Target{}

	try_badge :: proc(
		world_pos: [2]f32,
		space, hit_pad: f32,
		tg: Text_Element_Geometry,
		et: Text_Edit_Target,
		best_dist_sq: ^f32,
		best_target: ^Text_Edit_Target,
	) {
		if !tg.visible {
			return
		}
		br := text_box_remove_badge_rect(tg.box, space)
		if world_pos.x < br.x - hit_pad ||
		   world_pos.x > br.x + br.w + hit_pad ||
		   world_pos.y < br.y - hit_pad ||
		   world_pos.y > br.y + br.h + hit_pad {
			return
		}
		cx := br.x + br.w * 0.5
		cy := br.y + br.h * 0.5
		dx := world_pos.x - cx
		dy := world_pos.y - cy
		dist_sq := dx * dx + dy * dy
		if dist_sq < best_dist_sq^ {
			best_dist_sq^ = dist_sq
			res := et
			res.box = tg.box
			res.world_pos = {cx, cy}
			best_target^ = res
		}
	}

	for pt_mark, pt_idx in s.page_texts {
		try_badge(
			world_pos,
			space,
			hit_pad,
			compute_page_text_geometry(s, layout, text_atlas, pt_idx, fonts),
			Text_Edit_Target{kind = .Page_Text, page_idx = pt_mark.page_idx, text_idx = pt_idx},
			&best_dist_sq,
			&best_target,
		)
	}

	p_lo, p_hi := visible_part_range(s)
	for sys_idx in 0 ..< layout.system_count {
		sys := layout.systems[sys_idx]
		for p_idx in p_lo ..< p_hi {
			try_badge(
				world_pos,
				space,
				hit_pad,
				compute_part_label_geometry(s, layout, text_atlas, sys_idx, p_idx, fonts),
				Text_Edit_Target{kind = .Part_Label, sys_idx = sys_idx, part_idx = p_idx},
				&best_dist_sq,
				&best_target,
			)
			for &staff, st_idx in s.parts[p_idx].staves {
				for st_mark, tx_idx in staff.texts {
					try_badge(
						world_pos,
						space,
						hit_pad,
						compute_staff_text_geometry(
							s,
							layout,
							music_atlas,
							text_atlas,
							p_idx,
							st_idx,
							sys_idx,
							tx_idx,
							fonts,
						),
						Text_Edit_Target {
							kind        = .Staff_Text,
							page_idx    = sys.page_idx,
							sys_idx     = sys_idx,
							part_idx    = p_idx,
							staff_idx   = st_idx,
							measure_idx = st_mark.measure,
							text_idx    = tx_idx,
							beat        = st_mark.beat,
						},
						&best_dist_sq,
						&best_target,
					)
				}
			}
		}
	}

	try_badge(
		world_pos,
		space,
		hit_pad,
		compute_title_geometry(s, layout, text_atlas, fonts),
		Text_Edit_Target{kind = .Title},
		&best_dist_sq,
		&best_target,
	)
	try_badge(
		world_pos,
		space,
		hit_pad,
		compute_subtitle_geometry(s, layout, text_atlas, fonts),
		Text_Edit_Target{kind = .Subtitle},
		&best_dist_sq,
		&best_target,
	)
	try_badge(
		world_pos,
		space,
		hit_pad,
		compute_composer_geometry(s, layout, text_atlas, fonts),
		Text_Edit_Target{kind = .Composer},
		&best_dist_sq,
		&best_target,
	)
	if iso_idx, is_iso := isolated_part_index(s); is_iso {
		try_badge(
			world_pos,
			space,
			hit_pad,
			compute_part_header_geometry(s, layout, text_atlas, fonts),
			Text_Edit_Target{kind = .Part_Header, part_idx = iso_idx},
			&best_dist_sq,
			&best_target,
		)
	}

	return best_target
}