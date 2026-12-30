package score

import "../layer"
import "../theory"

draw_layout_overlay :: proc(
	l: ^layer.Layer,
	s: ^Score,
	layout: ^Score_Layout,
	atlas: ^layer.Glyph_Atlas,
	drag: Layout_Drag,
	hovered: Layout_Target,
	popup_target: Layout_Target = {},
	text_atlas: ^layer.Glyph_Atlas = nil,
	sync_mod: bool = false,
	hover_world: [2]f32 = {-1e9, -1e9},
) {
	space := layout.space
	spans: [MAX_VOICE_ENTRIES]Entry_Span

	border_thick := max(0.85, space * 0.16)
	idle_fill := [4]f32{0.96, 0.98, 1.0, 0.94}
	idle_border := [4]f32{0.18, 0.50, 0.94, 0.94}
	custom_fill := [4]f32{0.86, 0.97, 1.0, 0.96}
	custom_border := [4]f32{0.10, 0.62, 0.78, 0.96}
	hot_fill := [4]f32{0.99, 0.74, 0.18, 1.0}
	hot_border := [4]f32{0.52, 0.30, 0.04, 1.0}

	if drag.active &&
	   drag.target.kind == .Note_Handle &&
	   drag.target.sys_idx >= 0 &&
	   drag.target.sys_idx < layout.system_count {
		d_sys := layout.systems[drag.target.sys_idx]
		d_sys_h := system_height_at(layout, drag.target.sys_idx)
		if drag.sync_all && drag.peer_count > 0 {
			lo_x := drag.shared_min_x
			hi_x := drag.shared_max_x
			if hi_x >= lo_x {
				layer.draw_rect(
					l,
					lo_x,
					d_sys.y - space * 0.4,
					max(0.5, hi_x - lo_x),
					d_sys_h + space * 0.8,
					{0.20, 0.54, 0.96, 0.07},
				)
				tick_w := max(0.9, space * 0.16)
				tick_col := [4]f32{0.20, 0.54, 0.96, 0.48}
				layer.draw_rect(
					l,
					lo_x - tick_w * 0.5,
					d_sys.y - space * 0.75,
					tick_w,
					d_sys_h + space * 1.5,
					tick_col,
				)
				layer.draw_rect(
					l,
					hi_x - tick_w * 0.5,
					d_sys.y - space * 0.75,
					tick_w,
					d_sys_h + space * 1.5,
					tick_col,
				)
			}
			guide_w := max(1.1, space * 0.20)
			layer.draw_rect(
				l,
				drag.cur_x - guide_w * 0.5,
				d_sys.y - space * 1.1,
				guide_w,
				d_sys_h + space * 1.9,
				{0.96, 0.68, 0.12, 0.62},
			)
		}
		else if flat_s, found_staff := staff_flat_index(
			s,
			drag.target.part_idx,
			drag.target.staff_idx,
		); found_staff {
			sy := staff_y_in_system(layout, drag.target.sys_idx, flat_s)
			lo_x := drag.target.min_x
			hi_x := drag.target.max_x
			if hi_x >= lo_x {
				layer.draw_rect(
					l,
					lo_x,
					sy - space * 0.4,
					max(0.5, hi_x - lo_x),
					layout.staff_h + space * 0.8,
					{0.20, 0.54, 0.96, 0.09},
				)
				tick_w := max(0.9, space * 0.16)
				tick_col := [4]f32{0.20, 0.54, 0.96, 0.55}
				layer.draw_rect(
					l,
					lo_x - tick_w * 0.5,
					sy - space * 0.75,
					tick_w,
					layout.staff_h + space * 1.5,
					tick_col,
				)
				layer.draw_rect(
					l,
					hi_x - tick_w * 0.5,
					sy - space * 0.75,
					tick_w,
					layout.staff_h + space * 1.5,
					tick_col,
				)
			}
		}
	}

	weights := active_measure_weights(s)
	sys_widths := active_sys_widths(s)
	for sys_idx in 0 ..< layout.system_count {
		sys := layout.systems[sys_idx]
		sys_h := system_height_at(layout, sys_idx)
		sys_right_x := sys.x + sys.staff_w
		handle_y := barline_handle_y(sys.y, space)
		if sys_idx == 0 {
			open_style, has_open := system_opening_barline(s, 0)
			open_lx, open_rx, open_cx := barline_geometry(
				has_open ? open_style : .Single_Thin,
				sys.music_x0 + space * 0.25,
				sys_right_x,
				space,
				false,
				true,
			)
			is_popup_open := popup_target.kind == .Barline && popup_target.measure_idx == -1
			is_hovered_open :=
				!drag.active && hovered.kind == .Barline && hovered.measure_idx == -1
			highlight_open := is_hovered_open || is_popup_open
			is_custom_open := s.start_barline != .Single_Thin
			open_span := max(space * 0.24, open_rx - open_lx)
			open_strip_w :=
				highlight_open ? max(2.2, open_span + space * 0.16) : max(1.4, open_span)
			open_strip_col :=
				highlight_open ? [4]f32{0.98, 0.70, 0.14, 0.65} : [4]f32{0.20, 0.52, 0.95, 0.18}
			layer.draw_rect(
				l,
				open_cx - open_strip_w * 0.5,
				sys.y,
				open_strip_w,
				sys_h,
				open_strip_col,
			)
			open_stem_col :=
				highlight_open ? hot_border : (is_custom_open ? custom_border : idle_border)
			layer.draw_rect(l, open_cx - 0.6, handle_y, 1.2, sys.y - handle_y, open_stem_col)
			open_sz := highlight_open ? space * 0.48 : space * 0.38
			open_fill := highlight_open ? hot_fill : (is_custom_open ? custom_fill : idle_fill)
			draw_handle_box(l, open_cx, handle_y, open_sz, border_thick, open_fill, open_stem_col)
		}
		for m_idx in sys.start_measure ..< sys.end_measure {
			bx, bw := measure_x_and_w(layout, m_idx)
			is_sys_end := m_idx == sys.end_measure - 1
			b_style := barline_style_at(s, m_idx)
			eff_style := effective_right_barline(s, m_idx, is_sys_end)
			bar_left_x, bar_right_x, line_cx := barline_geometry(
				eff_style,
				bx + bw,
				sys_right_x,
				space,
				is_sys_end,
			)

			is_dragged :=
				drag.active &&
				drag.target.kind == .Barline &&
				drag.target.sys_idx == sys_idx &&
				drag.target.measure_idx == m_idx
			is_popup :=
				popup_target.kind == .Barline &&
				popup_target.sys_idx == sys_idx &&
				popup_target.measure_idx == m_idx
			is_hovered :=
				!drag.active &&
				hovered.kind == .Barline &&
				hovered.sys_idx == sys_idx &&
				hovered.measure_idx == m_idx
			has_custom_style :=
				b_style != .Single_Thin &&
				!(m_idx == layout.total_measures - 1 && b_style == .Final)
			is_custom :=
				has_custom_style ||
				(m_idx < len(weights) &&
						weights[m_idx] > 0.0 &&
						abs(weights[m_idx] - 1.0) >= 0.0005) ||
				(m_idx == sys.end_measure - 1 &&
						sys_idx < len(sys_widths) &&
						sys_widths[sys_idx] > 0.0 &&
						abs(sys_widths[sys_idx] - 1.0) >= 0.0005)

			highlight := is_hovered || is_popup
			base_span := max(space * 0.24, bar_right_x - bar_left_x)
			strip_w := highlight ? max(2.2, base_span + space * 0.16) : max(1.4, base_span)
			strip_col :=
				highlight ? [4]f32{0.98, 0.70, 0.14, 0.65} : (is_dragged ? [4]f32{0.20, 0.52, 0.95, 0.28} : (b_style == .Invisible ? [4]f32{0.10, 0.62, 0.78, 0.34} : [4]f32{0.20, 0.52, 0.95, 0.18}))
			layer.draw_rect(l, line_cx - strip_w * 0.5, sys.y, strip_w, sys_h, strip_col)

			stem_col := highlight ? hot_border : (is_custom ? custom_border : idle_border)
			layer.draw_rect(l, line_cx - 0.6, handle_y, 1.2, sys.y - handle_y, stem_col)

			if !is_dragged {
				h_sz := highlight ? space * 0.48 : space * 0.38
				fill := highlight ? hot_fill : (is_custom ? custom_fill : idle_fill)
				bord := highlight ? hot_border : (is_custom ? custom_border : idle_border)
				draw_handle_box(l, line_cx, handle_y, h_sz, border_thick, fill, bord)
			}
		}
	}

	if drag.active &&
	   drag.target.kind == .Barline &&
	   drag.target.sys_idx >= 0 &&
	   drag.target.sys_idx < layout.system_count {
		d_sys := layout.systems[drag.target.sys_idx]
		d_sys_h := system_height_at(layout, drag.target.sys_idx)
		handle_y := barline_handle_y(d_sys.y, space)
		lo_x := drag.target.min_x
		hi_x := drag.target.max_x
		if hi_x >= lo_x {
			layer.draw_rect(
				l,
				lo_x,
				handle_y - 1.0,
				max(0.5, hi_x - lo_x),
				2.0,
				{0.20, 0.52, 0.95, 0.35},
			)
			tick_col := [4]f32{0.20, 0.52, 0.95, 0.50}
			layer.draw_rect(l, lo_x - 0.6, handle_y - space * 0.4, 1.2, space * 0.8, tick_col)
			layer.draw_rect(l, hi_x - 0.6, handle_y - space * 0.4, 1.2, space * 0.8, tick_col)
		}
		preview_w := max(1.8, space * 0.32)
		layer.draw_rect(
			l,
			drag.cur_x - preview_w * 0.5,
			handle_y,
			preview_w,
			(d_sys.y + d_sys_h) - handle_y,
			{0.96, 0.68, 0.12, 0.92},
		)
		draw_handle_box(l, drag.cur_x, handle_y, space * 0.50, border_thick, hot_fill, hot_border)
	}

	// Page margin guide rails and drag handles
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
		for m_kind in margin_kinds {
			mt, m_ok := compute_page_margin_target(s, layout, m_kind, p_idx)
			if !m_ok {
				continue
			}
			m_active :=
				(drag.active && drag.target.kind == m_kind) ||
				(popup_target.kind == m_kind && popup_target.page_idx == p_idx) ||
				(!drag.active && hovered.kind == m_kind && hovered.page_idx == p_idx)
			m_custom := page_margin_is_custom(s, layout, m_kind)
			rail_col :=
				m_active ? [4]f32{0.96, 0.68, 0.12, 0.78} : (m_custom ? [4]f32{0.10, 0.62, 0.78, 0.34} : [4]f32{0.20, 0.52, 0.95, 0.18})
			rail_thick: f32 = m_active ? max(1.3, space * 0.22) : max(0.85, space * 0.14)
			if m_kind == .Margin_Left || m_kind == .Margin_Right {
				layer.draw_rect(
					l,
					mt.x - rail_thick * 0.5,
					py + 6.0,
					rail_thick,
					max(1.0, ph - 12.0),
					rail_col,
				)
			}
			else {
				layer.draw_dashed_hline(
					l,
					px + 6.0,
					px + pw - 6.0,
					mt.y,
					rail_thick,
					space * 1.1,
					space * 0.75,
					rail_col,
				)
			}
			h_sz := m_active ? space * 0.46 : space * 0.36
			fill := m_active ? hot_fill : (m_custom ? custom_fill : idle_fill)
			bord := m_active ? hot_border : (m_custom ? custom_border : idle_border)
			chev_col :=
				m_active ? [4]f32{0.96, 0.62, 0.08, 0.95} : (m_custom ? custom_border : idle_border)
			if m_kind == .Margin_Left || m_kind == .Margin_Right {
				draw_horizontal_drag_handle(
					l,
					mt.x,
					mt.y,
					h_sz,
					space,
					border_thick,
					fill,
					bord,
					chev_col,
				)
			}
			else {
				draw_vertical_drag_handle(
					l,
					mt.x,
					mt.y,
					h_sz,
					space,
					border_thick,
					fill,
					bord,
					chev_col,
				)
			}
		}
	}

	p_lo, p_hi := visible_part_range(s)
	for sys_idx in 0 ..< layout.system_count {
		sys := layout.systems[sys_idx]
		flat_s := 0
		for p_idx in p_lo ..< p_hi {
			part := &s.parts[p_idx]
			for &staff, s_idx in part.staves {
				staff_y := staff_y_in_system(layout, sys_idx, flat_s)
				if st_target, st_ok := compute_staff_position_target(s, layout, sys_idx, flat_s);
				   st_ok {
					st_active: bool
					st_custom: bool
					if flat_s == 0 {
						st_active =
							(drag.active &&
								drag.target.kind == .System_Pos &&
								drag.target.sys_idx == sys_idx) ||
							(popup_target.kind == .System_Pos &&
									popup_target.sys_idx == sys_idx) ||
							(!drag.active &&
									hovered.kind == .System_Pos &&
									hovered.sys_idx == sys_idx)
						st_custom = has_f32_offset(active_sys_y_offset_at(s, sys_idx))
					}
					else {
						st_active =
							(drag.active &&
								drag.target.kind == .Staff_Spacing &&
								drag.target.flat_staff == flat_s &&
								(drag.sync_all || drag.target.sys_idx == sys_idx)) ||
							(popup_target.kind == .Staff_Spacing &&
									popup_target.flat_staff == flat_s &&
									(sync_mod || popup_target.sys_idx == sys_idx)) ||
							(!drag.active &&
									hovered.kind == .Staff_Spacing &&
									hovered.flat_staff == flat_s &&
									(sync_mod || hovered.sys_idx == sys_idx))
						st_custom = has_f32_offset(effective_staff_gap_at(s, sys_idx, flat_s))
					}
					if st_active {
						layer.draw_rect(
							l,
							sys.x,
							staff_y - space * 0.25,
							sys.staff_w,
							layout.staff_h + space * 0.5,
							{0.98, 0.72, 0.16, 0.10},
						)
						if flat_s > 0 {
							prev_bot :=
								staff_y_in_system(layout, sys_idx, flat_s - 1) + layout.staff_h
							if staff_y > prev_bot {
								layer.draw_rect(
									l,
									sys.x,
									prev_bot,
									space * 1.4,
									staff_y - prev_bot,
									{0.98, 0.72, 0.16, 0.22},
								)
							}
						}
					}
					sh_sz := st_active ? space * 0.46 : space * 0.36
					s_fill := st_active ? hot_fill : (st_custom ? custom_fill : idle_fill)
					s_bord := st_active ? hot_border : (st_custom ? custom_border : idle_border)
					s_chev :=
						st_active ? [4]f32{0.96, 0.62, 0.08, 0.95} : (st_custom ? custom_border : idle_border)
					draw_vertical_drag_handle(
						l,
						st_target.x,
						st_target.y,
						sh_sz,
						space,
						border_thick,
						s_fill,
						s_bord,
						s_chev,
					)
				}
				for m_idx in sys.start_measure ..< min(len(staff.measures), sys.end_measure) {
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
						if len(voice.entries) == 0 {
							continue
						}
						span_n := compute_voice_entry_spans(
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
						beam_seg_n := compute_voice_beams(
							voice.entries[:span_n],
							spans[:span_n],
							sm.meta.time_sig,
							staff.clef,
							top_center_y,
							space,
							mf.d_to_written,
							mf.c_to_written,
							atlas,
							beam_stems[:span_n],
							beam_segs[:],
						)
						bar_acc := theory.bar_accidentals_init(mf.written_key)
						for e_idx in 0 ..< span_n {
							entry := &voice.entries[e_idx]
							cx := spans[e_idx].cx
							hy, note_top_y := entry_handle_geometry(
								entry,
								staff.clef,
								staff_y,
								layout.line_thick,
								space,
								mf.d_to_written,
								mf.c_to_written,
								beam_stems[e_idx],
							)
							is_dragged :=
								drag.active &&
								drag.target.kind == .Note_Handle &&
								drag.target.part_idx == p_idx &&
								drag.target.staff_idx == s_idx &&
								drag.target.measure_idx == m_idx &&
								drag.target.voice_idx == v_idx &&
								drag.target.entry_idx == e_idx
							is_popup :=
								popup_target.kind == .Note_Handle &&
								popup_target.part_idx == p_idx &&
								popup_target.staff_idx == s_idx &&
								popup_target.measure_idx == m_idx &&
								popup_target.voice_idx == v_idx &&
								popup_target.entry_idx == e_idx
							is_hovered :=
								!drag.active &&
								hovered.kind == .Note_Handle &&
								hovered.part_idx == p_idx &&
								hovered.staff_idx == s_idx &&
								hovered.measure_idx == m_idx &&
								hovered.voice_idx == v_idx &&
								hovered.entry_idx == e_idx
							is_synced_peer := false
							if drag.active &&
							   drag.target.kind == .Note_Handle &&
							   drag.sync_all &&
							   drag.target.measure_idx == m_idx {
								if _, ref_ok := lookup_entry(
									s,
									drag.target.part_idx,
									drag.target.staff_idx,
									drag.target.measure_idx,
									drag.target.voice_idx,
									drag.target.entry_idx,
								); ref_ok {
									ref_v :=
										&s.parts[drag.target.part_idx].staves[drag.target.staff_idx].measures[drag.target.measure_idx].voices[drag.target.voice_idx]
									is_synced_peer = entry_matches_beat_peer(
										ref_v.entries[:],
										drag.target.entry_idx,
										voice.entries[:],
										e_idx,
									)
								}
							}
							else if !drag.active &&
							   sync_mod &&
							   hovered.kind == .Note_Handle &&
							   hovered.measure_idx == m_idx {
								if _, ref_ok := lookup_entry(
									s,
									hovered.part_idx,
									hovered.staff_idx,
									hovered.measure_idx,
									hovered.voice_idx,
									hovered.entry_idx,
								); ref_ok {
									ref_v :=
										&s.parts[hovered.part_idx].staves[hovered.staff_idx].measures[hovered.measure_idx].voices[hovered.voice_idx]
									is_synced_peer = entry_matches_beat_peer(
										ref_v.entries[:],
										hovered.entry_idx,
										voice.entries[:],
										e_idx,
									)
								}
							}
							is_custom := abs(entry.x_offset) >= 0.0005

							active := is_dragged || is_hovered || is_popup || is_synced_peer
							h_sz := active ? space * 0.44 : space * 0.34
							fill := active ? hot_fill : (is_custom ? custom_fill : idle_fill)
							bord := active ? hot_border : (is_custom ? custom_border : idle_border)

							stem_end_y :=
								active ? (note_top_y - space * 0.15) : min(staff_y, note_top_y - space * 0.15)
							if stem_end_y > hy + h_sz {
								stem_col :=
									active ? [4]f32{0.96, 0.68, 0.12, 0.72} : (is_custom ? [4]f32{0.10, 0.62, 0.78, 0.45} : [4]f32{0.20, 0.52, 0.95, 0.35})
								layer.draw_rect(
									l,
									cx - 0.5,
									hy + h_sz,
									1.0,
									stem_end_y - (hy + h_sz),
									stem_col,
								)
							}

							draw_handle_box(l, cx, hy, h_sz, border_thick, fill, bord)

							// Accidental reposition handles on pitched notes in this entry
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
								note := entry.notes[n_idx]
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
								if !ag.visible {
									continue
								}
								acc_active :=
									(drag.active &&
										drag.target.kind == .Accidental &&
										drag.target.part_idx == p_idx &&
										drag.target.staff_idx == s_idx &&
										drag.target.measure_idx == m_idx &&
										drag.target.voice_idx == v_idx &&
										drag.target.entry_idx == e_idx &&
										drag.target.note_idx == n_idx) ||
									(popup_target.kind == .Accidental &&
											popup_target.part_idx == p_idx &&
											popup_target.staff_idx == s_idx &&
											popup_target.measure_idx == m_idx &&
											popup_target.voice_idx == v_idx &&
											popup_target.entry_idx == e_idx &&
											popup_target.note_idx == n_idx) ||
									(!drag.active &&
											hovered.kind == .Accidental &&
											hovered.part_idx == p_idx &&
											hovered.staff_idx == s_idx &&
											hovered.measure_idx == m_idx &&
											hovered.voice_idx == v_idx &&
											hovered.entry_idx == e_idx &&
											hovered.note_idx == n_idx)
								draw_text_layout_handle(
									l,
									ag,
									space * 0.86,
									border_thick,
									acc_active,
									has_vec2_offset(note.acc_offset),
									idle_fill,
									idle_border,
									custom_fill,
									custom_border,
									hot_fill,
									hot_border,
								)
							}

							// Style / articulation mark reposition handle on this entry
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
									art_active :=
										(drag.active &&
											drag.target.kind == .Articulation_Mark &&
											drag.target.part_idx == p_idx &&
											drag.target.staff_idx == s_idx &&
											drag.target.measure_idx == m_idx &&
											drag.target.voice_idx == v_idx &&
											drag.target.entry_idx == e_idx) ||
										(popup_target.kind == .Articulation_Mark &&
												popup_target.part_idx == p_idx &&
												popup_target.staff_idx == s_idx &&
												popup_target.measure_idx == m_idx &&
												popup_target.voice_idx == v_idx &&
												popup_target.entry_idx == e_idx) ||
										(!drag.active &&
												hovered.kind == .Articulation_Mark &&
												hovered.part_idx == p_idx &&
												hovered.staff_idx == s_idx &&
												hovered.measure_idx == m_idx &&
												hovered.voice_idx == v_idx &&
												hovered.entry_idx == e_idx)
									draw_text_layout_handle(
										l,
										art_g,
										space * 0.86,
										border_thick,
										art_active,
										has_vec2_offset(entry.artic_offset),
										idle_fill,
										idle_border,
										custom_fill,
										custom_border,
										hot_fill,
										hot_border,
									)
								}
							}
						}

						// Primary beam flip handles for this voice in this measure
						for b_i in 0 ..< beam_seg_n {
							seg := beam_segs[b_i]
							if !seg.is_primary {
								continue
							}
							hp := primary_beam_handle_pos(seg, space)
							b_hov :=
								!drag.active &&
								hovered.kind == .None &&
								abs(hover_world.x - hp.x) <= space * 0.72 &&
								abs(hover_world.y - hp.y) <= space * 0.72
							bh_sz := b_hov ? space * 0.42 : space * 0.32
							b_fill := b_hov ? hot_fill : (seg.is_custom ? custom_fill : idle_fill)
							b_bord := b_hov ? hot_border : (seg.is_custom ? custom_border : idle_border)
							draw_handle_box(l, hp.x, hp.y, bh_sz, border_thick, b_fill, b_bord)
						}

						// Tie curve peak handles for this voice in this measure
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
							spans[:span_n],
							beam_stems[:span_n],
							top_center_y,
							tie_arcs[:],
						)
						for t_i in 0 ..< tie_arc_n {
							arc := tie_arcs[t_i]
							match_tie :: proc(t: Layout_Target, a: Tie_Arc_Geometry) -> bool {
								return(
									t.kind == .Tie_Peak &&
									t.part_idx == a.part_idx &&
									t.staff_idx == a.staff_idx &&
									t.measure_idx == a.measure_idx &&
									t.voice_idx == a.voice_idx &&
									t.entry_idx == a.entry_idx &&
									t.note_idx == a.note_idx \
								)
							}
							t_active :=
								(drag.active && match_tie(drag.target, arc)) ||
								match_tie(popup_target, arc) ||
								(!drag.active && match_tie(hovered, arc))
							mid_x := (arc.x0 + arc.x1) * 0.5
							mid_y := (arc.y0 + arc.y1) * 0.5
							t_guide :=
								t_active ? [4]f32{0.96, 0.68, 0.12, 0.55} : (arc.is_custom ? [4]f32{0.10, 0.62, 0.78, 0.36} : [4]f32{0.20, 0.52, 0.95, 0.24})
							layer.draw_line(l, arc.x0, arc.y0, arc.x1, arc.y1, 0.9, t_guide)
							layer.draw_line(l, mid_x, mid_y, arc.peak_x, arc.peak_y, 0.9, t_guide)
							th_sz := t_active ? space * 0.42 : space * 0.32
							t_fill :=
								t_active ? hot_fill : (arc.is_custom ? custom_fill : idle_fill)
							t_bord :=
								t_active ? hot_border : (arc.is_custom ? custom_border : idle_border)
							draw_handle_box(
								l,
								arc.peak_x,
								arc.peak_y,
								th_sz,
								border_thick,
								t_fill,
								t_bord,
							)
						}
					}
				}

				draw_staff_mark_layout_handles(
					l,
					s,
					layout,
					atlas,
					text_atlas,
					drag,
					hovered,
					popup_target,
					p_idx,
					s_idx,
					sys_idx,
					&staff,
					staff_y,
					space,
					border_thick,
					idle_fill,
					idle_border,
					custom_fill,
					custom_border,
					hot_fill,
					hot_border,
				)
				flat_s += 1
			}

			// System part name label handle in full-score view
			if tg := compute_part_label_geometry(s, layout, text_atlas, sys_idx, p_idx);
			   tg.visible {
				active :=
					(drag.active &&
						drag.target.kind == .Part_Label_Text &&
						drag.target.sys_idx == sys_idx &&
						drag.target.part_idx == p_idx) ||
					(popup_target.kind == .Part_Label_Text &&
							popup_target.sys_idx == sys_idx &&
							popup_target.part_idx == p_idx) ||
					(!drag.active &&
							hovered.kind == .Part_Label_Text &&
							hovered.sys_idx == sys_idx &&
							hovered.part_idx == p_idx)
				is_custom := has_vec2_offset(part_label_offset_at(part, sys_idx))
				draw_text_layout_handle(
					l,
					tg,
					space,
					border_thick,
					active,
					is_custom,
					idle_fill,
					idle_border,
					custom_fill,
					custom_border,
					hot_fill,
					hot_border,
				)
			}
		}

		// Tempo mark handles on this system
		draw_system_rehearsal_and_measure_num_handles(
			l,
			s,
			layout,
			text_atlas,
			drag,
			hovered,
			popup_target,
			sys_idx,
			space,
			border_thick,
			idle_fill,
			idle_border,
			custom_fill,
			custom_border,
			hot_fill,
			hot_border,
		)
		for m_idx in sys.start_measure ..< min(sys.end_measure, layout.total_measures) {
			if tg := compute_tempo_mark_geometry(s, layout, atlas, text_atlas, sys_idx, m_idx);
			   tg.visible {
				active :=
					(drag.active &&
						drag.target.kind == .Tempo_Mark &&
						drag.target.measure_idx == m_idx) ||
					(popup_target.kind == .Tempo_Mark && popup_target.measure_idx == m_idx) ||
					(!drag.active &&
							hovered.kind == .Tempo_Mark &&
							hovered.measure_idx == m_idx)
				is_custom := has_vec2_offset(active_tempo_offset_at(s, m_idx))
				draw_text_layout_handle(
					l,
					tg,
					space,
					border_thick,
					active,
					is_custom,
					idle_fill,
					idle_border,
					custom_fill,
					custom_border,
					hot_fill,
					hot_border,
				)
			}
		}
	}

	draw_score_header_and_page_text_handles(
		l,
		s,
		layout,
		text_atlas,
		drag,
		hovered,
		popup_target,
		space,
		border_thick,
		idle_fill,
		idle_border,
		custom_fill,
		custom_border,
		hot_fill,
		hot_border,
	)
}
