package score

import "../layer"
import "../theory"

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
		   world_pos.y > sys.y + system_height_at(layout, sys_idx) + space * 12.0 {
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
								// Direct glyph body hit-test for accidentals and articulations
								hit_mark := false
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
												voice.entries[:n],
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
								e_scale := layer.entry_scale(entry.is_grace)
								hit_rx := max(space * 0.85 * e_scale, cl.head_w * 0.65)
								hit_ry := space * (entry.is_grace ? f32(0.65) : f32(0.85))
								min_dx := max(f32)
								min_dy := max(f32)
								for n_idx in 0 ..< cl.note_count {
									np := cl.notes[n_idx]
									min_dx = min(min_dx, abs(world_pos.x - np.note_cx))
									min_dy = min(min_dy, abs(world_pos.y - np.cy))
								}
								if min_dx > hit_rx {
									continue
								}
								if min_dy <= hit_ry {
									dist_sq := min_dx * min_dx + min_dy * min_dy
									if dist_sq < best_note_dist_sq {
										lo_x, hi_x := entry_drag_bounds(
											spans[:n],
											e_idx,
											mf.notes_x0,
											mf.usable_w,
											space,
											voice.entries[:n],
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
		   world_pos.y > sys.y + system_height_at(layout, sys_idx) + space * 8.5 {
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
		   world_pos.y > sys.y + system_height_at(layout, sys_idx) + space * 28.0 {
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
		check_text_body_hit(
			world_pos,
			txt_pad,
			.Measure_Number,
			sys_idx,
			0,
			sys.start_measure,
			compute_system_measure_number_geometry(s, layout, text_atlas, sys_idx),
			&best_txt_dist_sq,
			&best_txt,
		)
		for rm, rm_idx in s.rehearsal_marks {
			if rm.measure < sys.start_measure ||
			   rm.measure >= min(sys.end_measure, layout.total_measures) {
				continue
			}
			rm_g := compute_rehearsal_mark_geometry(s, layout, text_atlas, sys_idx, rm_idx)
			if rm_g.visible &&
			   world_pos.x >= rm_g.box.x - txt_pad &&
			   world_pos.x <= rm_g.box.x + rm_g.box.w + txt_pad &&
			   world_pos.y >= rm_g.box.y - txt_pad &&
			   world_pos.y <= rm_g.box.y + rm_g.box.h + txt_pad {
				cx := rm_g.box.x + rm_g.box.w * 0.5
				cy := rm_g.box.y + rm_g.box.h * 0.5
				dx := world_pos.x - cx
				dy := world_pos.y - cy
				dist_sq := dx * dx + dy * dy
				if dist_sq < best_txt_dist_sq {
					best_txt_dist_sq = dist_sq
					best_txt = make_custom_text_layout_target(
						.Rehearsal_Mark,
						sys.page_idx,
						sys_idx,
						0,
						0,
						rm.measure,
						rm_idx,
						rm_g,
						world_pos,
					)
				}
			}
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
									if ly_g.visible &&
									   world_pos.x >= ly_g.box.x - txt_pad &&
									   world_pos.x <= ly_g.box.x + ly_g.box.w + txt_pad &&
									   world_pos.y >= ly_g.box.y - txt_pad &&
									   world_pos.y <= ly_g.box.y + ly_g.box.h + txt_pad {
										cx := ly_g.box.x + ly_g.box.w * 0.5
										cy := ly_g.box.y + ly_g.box.h * 0.5
										dx := world_pos.x - cx
										dy := world_pos.y - cy
										dist_sq := dx * dx + dy * dy
										if dist_sq < best_txt_dist_sq {
											best_txt_dist_sq = dist_sq
											best_txt = make_lyric_layout_target(
												sys.page_idx,
												sys_idx,
												p_idx,
												st_idx,
												m_idx,
												v_idx,
												e_idx,
												v_num,
												ly_g,
												world_pos,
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
		if world_pos.y < bhy - space * 0.6 ||
		   world_pos.y > sys.y + system_height_at(layout, sys_idx) + space * 1.0 {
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
