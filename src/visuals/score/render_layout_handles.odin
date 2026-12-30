package score

import "../layer"
import "../theory"

@(private = "package")
draw_handle_box :: proc(
	l: ^layer.Layer,
	cx, cy, half_sz, border_thick: f32,
	fill_col, border_col: [4]f32,
) {
	r := layer.Rect {
		x = cx - half_sz,
		y = cy - half_sz,
		w = half_sz * 2.0,
		h = half_sz * 2.0,
	}
	layer.draw_rect(l, r, fill_col)
	layer.draw_rect_outline(l, r, border_thick, border_col)
}

@(private = "package")
draw_text_layout_handle :: proc(
	l: ^layer.Layer,
	tg: Text_Element_Geometry,
	space, border_thick: f32,
	active, is_custom: bool,
	idle_fill, idle_border, custom_fill, custom_border, hot_fill, hot_border: [4]f32,
) {
	if !tg.visible {
		return
	}
	pad := space * 0.28
	frame := layer.Rect {
		x = tg.box.x - pad,
		y = tg.box.y - pad,
		w = tg.box.w + pad * 2.0,
		h = tg.box.h + pad * 2.0,
	}
	if active {
		layer.draw_rect(l, frame, {0.98, 0.74, 0.18, 0.14})
	}
	frame_col :=
		active ? [4]f32{0.96, 0.68, 0.12, 0.85} : (is_custom ? [4]f32{0.10, 0.62, 0.78, 0.42} : [4]f32{0.20, 0.52, 0.95, 0.28})
	layer.draw_rect_outline(l, frame, max(0.75, space * 0.13), frame_col)

	h_sz := active ? space * 0.44 : space * 0.34
	fill := active ? hot_fill : (is_custom ? custom_fill : idle_fill)
	bord := active ? hot_border : (is_custom ? custom_border : idle_border)
	stem_col :=
		active ? [4]f32{0.96, 0.68, 0.12, 0.75} : (is_custom ? [4]f32{0.10, 0.62, 0.78, 0.48} : [4]f32{0.20, 0.52, 0.95, 0.36})

	if tg.handle_y < frame.y {
		y0 := tg.handle_y + h_sz
		if frame.y > y0 {
			layer.draw_rect(l, tg.handle_x - 0.5, y0, 1.0, frame.y - y0, stem_col)
		}
	}
	else if tg.handle_y > frame.y + frame.h {
		y0 := frame.y + frame.h
		y1 := tg.handle_y - h_sz
		if y1 > y0 {
			layer.draw_rect(l, tg.handle_x - 0.5, y0, 1.0, y1 - y0, stem_col)
		}
	}
	else if tg.handle_x < frame.x {
		x0 := tg.handle_x + h_sz
		if frame.x > x0 {
			layer.draw_rect(l, x0, tg.handle_y - 0.5, frame.x - x0, 1.0, stem_col)
		}
	}
	else if tg.handle_x > frame.x + frame.w {
		x0 := frame.x + frame.w
		x1 := tg.handle_x - h_sz
		if x1 > x0 {
			layer.draw_rect(l, x0, tg.handle_y - 0.5, x1 - x0, 1.0, stem_col)
		}
	}
	draw_handle_box(l, tg.handle_x, tg.handle_y, h_sz, border_thick, fill, bord)
}

@(private = "package")
draw_vertical_drag_handle :: proc(
	l: ^layer.Layer,
	cx, cy, h_sz, space, border_thick: f32,
	fill, bord, chev_col: [4]f32,
) {
	draw_handle_box(l, cx, cy, h_sz, border_thick, fill, bord)
	th := max(0.8, space * 0.14)
	up_y := cy - h_sz - space * 0.42
	dn_y := cy + h_sz + space * 0.18
	layer.draw_rect(l, cx - space * 0.11, up_y, space * 0.22, th, chev_col)
	layer.draw_rect(l, cx - space * 0.24, up_y + th, space * 0.48, th, chev_col)
	layer.draw_rect(l, cx - space * 0.24, dn_y, space * 0.48, th, chev_col)
	layer.draw_rect(l, cx - space * 0.11, dn_y + th, space * 0.22, th, chev_col)
}

@(private = "package")
draw_horizontal_drag_handle :: proc(
	l: ^layer.Layer,
	cx, cy, h_sz, space, border_thick: f32,
	fill, bord, chev_col: [4]f32,
) {
	draw_handle_box(l, cx, cy, h_sz, border_thick, fill, bord)
	th := max(0.8, space * 0.14)
	lx := cx - h_sz - space * 0.42
	rx := cx + h_sz + space * 0.18
	layer.draw_rect(l, lx, cy - space * 0.11, th, space * 0.22, chev_col)
	layer.draw_rect(l, lx + th, cy - space * 0.24, th, space * 0.48, chev_col)
	layer.draw_rect(l, rx, cy - space * 0.24, th, space * 0.48, chev_col)
	layer.draw_rect(l, rx + th, cy - space * 0.11, th, space * 0.22, chev_col)
}

@(private = "package")
draw_staff_mark_layout_handles :: proc(
	l: ^layer.Layer,
	s: ^Score,
	layout: ^Score_Layout,
	atlas: ^layer.Glyph_Atlas,
	text_atlas: ^layer.Glyph_Atlas,
	drag: Layout_Drag,
	hovered: Layout_Target,
	popup_target: Layout_Target,
	p_idx, s_idx, sys_idx: int,
	staff: ^Staff,
	staff_y, space, border_thick: f32,
	idle_fill, idle_border, custom_fill, custom_border, hot_fill, hot_border: [4]f32,
) {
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
					is_custom_dyn := theory.dynamic_has_custom_offset(dm)
					match_dyn :: proc(t: Layout_Target, p_i, s_i, d_i: int) -> bool {
						return(
							is_dynamic_layout_kind(t.kind) &&
							t.part_idx == p_i &&
							t.staff_idx == s_i &&
							t.dynamic_idx == d_i \
						)
					}

					if !theory.dynamic_is_spanner(dm.kind) {
						active :=
							(drag.active && match_dyn(drag.target, p_idx, s_idx, d_idx)) ||
							match_dyn(popup_target, p_idx, s_idx, d_idx) ||
							(!drag.active && match_dyn(hovered, p_idx, s_idx, d_idx))
						h_sz := active ? space * 0.44 : space * 0.34
						fill := active ? hot_fill : (is_custom_dyn ? custom_fill : idle_fill)
						bord := active ? hot_border : (is_custom_dyn ? custom_border : idle_border)
						stem_top := dg.cy + space * 0.42
						if dg.handle_y - h_sz > stem_top {
							stem_col :=
								active ? [4]f32{0.96, 0.68, 0.12, 0.75} : (is_custom_dyn ? [4]f32{0.10, 0.62, 0.78, 0.50} : [4]f32{0.20, 0.52, 0.95, 0.38})
							layer.draw_rect(
								l,
								dg.x0 - 0.5,
								stem_top,
								1.0,
								(dg.handle_y - h_sz) - stem_top,
								stem_col,
							)
						}
						draw_handle_box(l, dg.x0, dg.handle_y, h_sz, border_thick, fill, bord)
					}
					else {
						body_active :=
							(drag.active &&
								drag.target.kind == .Dynamic_Body &&
								match_dyn(drag.target, p_idx, s_idx, d_idx)) ||
							(!drag.active &&
									hovered.kind == .Dynamic_Body &&
									match_dyn(hovered, p_idx, s_idx, d_idx))
						start_active :=
							body_active ||
							(drag.active &&
									drag.target.kind == .Dynamic_Start &&
									match_dyn(drag.target, p_idx, s_idx, d_idx)) ||
							(popup_target.kind == .Dynamic_Start &&
									match_dyn(popup_target, p_idx, s_idx, d_idx)) ||
							(!drag.active &&
									hovered.kind == .Dynamic_Start &&
									match_dyn(hovered, p_idx, s_idx, d_idx))
						end_active :=
							body_active ||
							(drag.active &&
									drag.target.kind == .Dynamic_End &&
									match_dyn(drag.target, p_idx, s_idx, d_idx)) ||
							(popup_target.kind == .Dynamic_End &&
									match_dyn(popup_target, p_idx, s_idx, d_idx)) ||
							(!drag.active &&
									hovered.kind == .Dynamic_End &&
									match_dyn(hovered, p_idx, s_idx, d_idx))

						guide_col :=
							(start_active || end_active) ? [4]f32{0.96, 0.68, 0.12, 0.42} : [4]f32{0.20, 0.52, 0.95, 0.22}
						layer.draw_rect(
							l,
							dg.x0,
							dg.cy - 0.5,
							max(1.0, dg.x1 - dg.x0),
							1.0,
							guide_col,
						)

						if dg.starts_on_sys {
							s_custom := abs(dm.start_dx) >= 0.0005 || abs(dm.dy) >= 0.0005
							h_sz := start_active ? space * 0.44 : space * 0.34
							fill := start_active ? hot_fill : (s_custom ? custom_fill : idle_fill)
							bord :=
								start_active ? hot_border : (s_custom ? custom_border : idle_border)
							draw_handle_box(l, dg.x0, dg.handle_y, h_sz, border_thick, fill, bord)
						}
						if dg.ends_on_sys {
							e_custom := abs(dm.end_dx) >= 0.0005 || abs(dm.dy) >= 0.0005
							h_sz := end_active ? space * 0.44 : space * 0.34
							fill := end_active ? hot_fill : (e_custom ? custom_fill : idle_fill)
							bord :=
								end_active ? hot_border : (e_custom ? custom_border : idle_border)
							draw_handle_box(l, dg.x1, dg.handle_y, h_sz, border_thick, fill, bord)
						}
					}
				}

				// Slur & portamento reposition handles on this staff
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
					match_phr :: proc(t: Layout_Target, p_i, s_i, pr_i: int) -> bool {
						return(
							is_phrase_layout_kind(t.kind) &&
							t.part_idx == p_i &&
							t.staff_idx == s_i &&
							t.phrase_idx == pr_i \
						)
					}
					body_active :=
						(drag.active &&
							drag.target.kind == .Phrase_Body &&
							match_phr(drag.target, p_idx, s_idx, pr_idx)) ||
						(!drag.active &&
								hovered.kind == .Phrase_Body &&
								match_phr(hovered, p_idx, s_idx, pr_idx))
					start_active :=
						body_active ||
						(drag.active &&
								drag.target.kind == .Phrase_Start &&
								match_phr(drag.target, p_idx, s_idx, pr_idx)) ||
						(popup_target.kind == .Phrase_Start &&
								match_phr(popup_target, p_idx, s_idx, pr_idx)) ||
						(!drag.active &&
								hovered.kind == .Phrase_Start &&
								match_phr(hovered, p_idx, s_idx, pr_idx))
					end_active :=
						body_active ||
						(drag.active &&
								drag.target.kind == .Phrase_End &&
								match_phr(drag.target, p_idx, s_idx, pr_idx)) ||
						(popup_target.kind == .Phrase_End &&
								match_phr(popup_target, p_idx, s_idx, pr_idx)) ||
						(!drag.active &&
								hovered.kind == .Phrase_End &&
								match_phr(hovered, p_idx, s_idx, pr_idx))
					peak_active :=
						body_active ||
						(drag.active &&
								drag.target.kind == .Phrase_Peak &&
								match_phr(drag.target, p_idx, s_idx, pr_idx)) ||
						(popup_target.kind == .Phrase_Peak &&
								match_phr(popup_target, p_idx, s_idx, pr_idx)) ||
						(!drag.active &&
								hovered.kind == .Phrase_Peak &&
								match_phr(hovered, p_idx, s_idx, pr_idx))

					guide_col :=
						(start_active || end_active || peak_active) ? [4]f32{0.96, 0.68, 0.12, 0.42} : [4]f32{0.20, 0.52, 0.95, 0.22}
					layer.draw_line(l, pg.x0, pg.y0, pg.x1, pg.y1, 1.0, guide_col)

					if pg.starts_on_sys {
						s_custom := abs(pm.start_dx) >= 0.0005 || abs(pm.dy) >= 0.0005
						h_sz := start_active ? space * 0.44 : space * 0.34
						fill := start_active ? hot_fill : (s_custom ? custom_fill : idle_fill)
						bord :=
							start_active ? hot_border : (s_custom ? custom_border : idle_border)
						draw_handle_box(l, pg.x0, pg.y0, h_sz, border_thick, fill, bord)
					}
					if pg.ends_on_sys {
						e_custom := abs(pm.end_dx) >= 0.0005 || abs(pm.dy) >= 0.0005
						h_sz := end_active ? space * 0.44 : space * 0.34
						fill := end_active ? hot_fill : (e_custom ? custom_fill : idle_fill)
						bord := end_active ? hot_border : (e_custom ? custom_border : idle_border)
						draw_handle_box(l, pg.x1, pg.y1, h_sz, border_thick, fill, bord)
					}
					if !pg.is_portamento {
						mid_x := (pg.x0 + pg.x1) * 0.5
						mid_y := (pg.y0 + pg.y1) * 0.5
						layer.draw_line(l, mid_x, mid_y, pg.peak_x, pg.peak_y, 1.0, guide_col)
						p_custom := abs(pm.arch) >= 0.0005
						h_sz := peak_active ? space * 0.44 : space * 0.34
						fill := peak_active ? hot_fill : (p_custom ? custom_fill : idle_fill)
						bord :=
							peak_active ? hot_border : (p_custom ? custom_border : idle_border)
						draw_handle_box(l, pg.peak_x, pg.peak_y, h_sz, border_thick, fill, bord)
					}
				}
				// Staff-anchored custom text reposition handles
				for st_mark, tx_idx in staff.texts {
					if tg := compute_staff_text_geometry(
						s,
						layout,
						atlas,
						text_atlas,
						p_idx,
						s_idx,
						sys_idx,
						tx_idx,
					); tg.visible {
						st_active :=
							(drag.active &&
								drag.target.kind == .Staff_Text_Mark &&
								drag.target.part_idx == p_idx &&
								drag.target.staff_idx == s_idx &&
								drag.target.text_idx == tx_idx) ||
							(popup_target.kind == .Staff_Text_Mark &&
									popup_target.part_idx == p_idx &&
									popup_target.staff_idx == s_idx &&
									popup_target.text_idx == tx_idx) ||
							(!drag.active &&
									hovered.kind == .Staff_Text_Mark &&
									hovered.part_idx == p_idx &&
									hovered.staff_idx == s_idx &&
									hovered.text_idx == tx_idx)
						draw_text_layout_handle(
							l,
							tg,
							space,
							border_thick,
							st_active,
							has_vec2_offset(st_mark.offset),
							idle_fill,
							idle_border,
							custom_fill,
							custom_border,
							hot_fill,
							hot_border,
						)
					}
				}
				// Rhythm-locked lyric syllable reposition handles
				if staff_has_any_lyrics(staff) {
					sys := layout.systems[sys_idx]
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
									v_num := int(syl.verse)
									if tg := compute_lyric_syllable_geometry(
										s,
										layout,
										atlas,
										text_atlas,
										p_idx,
										s_idx,
										sys_idx,
										m_idx,
										v_idx,
										e_idx,
										v_num,
									); tg.visible {
										match_ly :: proc(
											t: Layout_Target,
											p_i, s_i, m_i, v_i, e_i, vr_i: int,
										) -> bool {
											return(
												t.kind == .Lyric_Mark &&
												t.part_idx == p_i &&
												t.staff_idx == s_i &&
												t.measure_idx == m_i &&
												t.voice_idx == v_i &&
												t.entry_idx == e_i &&
												t.verse_idx == vr_i \
											)
										}
										ly_active :=
											(drag.active &&
												match_ly(
													drag.target,
													p_idx,
													s_idx,
													m_idx,
													v_idx,
													e_idx,
													v_num,
												)) ||
											match_ly(
												popup_target,
												p_idx,
												s_idx,
												m_idx,
												v_idx,
												e_idx,
												v_num,
											) ||
											(!drag.active &&
													match_ly(
														hovered,
														p_idx,
														s_idx,
														m_idx,
														v_idx,
														e_idx,
														v_num,
													))
										draw_text_layout_handle(
											l,
											tg,
											space,
											border_thick,
											ly_active,
											has_vec2_offset(syl.offset),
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
						}
					}
				}
}

@(private = "package")
draw_score_header_and_page_text_handles :: proc(
	l: ^layer.Layer,
	s: ^Score,
	layout: ^Score_Layout,
	text_atlas: ^layer.Glyph_Atlas,
	drag: Layout_Drag,
	hovered: Layout_Target,
	popup_target: Layout_Target,
	space, border_thick: f32,
	idle_fill, idle_border, custom_fill, custom_border, hot_fill, hot_border: [4]f32,
) {
	if tg := compute_title_geometry(s, layout, text_atlas); tg.visible {
		active :=
			(drag.active && drag.target.kind == .Title_Text) ||
			popup_target.kind == .Title_Text ||
			(!drag.active && hovered.kind == .Title_Text)
		draw_text_layout_handle(
			l,
			tg,
			space,
			border_thick,
			active,
			has_vec2_offset(s.title_offset),
			idle_fill,
			idle_border,
			custom_fill,
			custom_border,
			hot_fill,
			hot_border,
		)
	}
	if tg := compute_subtitle_geometry(s, layout, text_atlas); tg.visible {
		active :=
			(drag.active && drag.target.kind == .Subtitle_Text) ||
			popup_target.kind == .Subtitle_Text ||
			(!drag.active && hovered.kind == .Subtitle_Text)
		draw_text_layout_handle(
			l,
			tg,
			space,
			border_thick,
			active,
			has_vec2_offset(s.subtitle_offset),
			idle_fill,
			idle_border,
			custom_fill,
			custom_border,
			hot_fill,
			hot_border,
		)
	}
	if tg := compute_composer_geometry(s, layout, text_atlas); tg.visible {
		active :=
			(drag.active && drag.target.kind == .Composer_Text) ||
			popup_target.kind == .Composer_Text ||
			(!drag.active && hovered.kind == .Composer_Text)
		draw_text_layout_handle(
			l,
			tg,
			space,
			border_thick,
			active,
			has_vec2_offset(s.composer_offset),
			idle_fill,
			idle_border,
			custom_fill,
			custom_border,
			hot_fill,
			hot_border,
		)
	}
	if iso_idx, is_iso := isolated_part_index(s); is_iso {
		if tg := compute_part_header_geometry(s, layout, text_atlas); tg.visible {
			active :=
				(drag.active && drag.target.kind == .Part_Header_Text) ||
				popup_target.kind == .Part_Header_Text ||
				(!drag.active && hovered.kind == .Part_Header_Text)
			draw_text_layout_handle(
				l,
				tg,
				space,
				border_thick,
				active,
				has_vec2_offset(s.parts[iso_idx].header_offset),
				idle_fill,
				idle_border,
				custom_fill,
				custom_border,
				hot_fill,
				hot_border,
			)
		}
	}
	for pt_mark, pt_idx in s.page_texts {
		if tg := compute_page_text_geometry(s, layout, text_atlas, pt_idx); tg.visible {
			active :=
				(drag.active &&
					drag.target.kind == .Page_Text_Mark &&
					drag.target.text_idx == pt_idx) ||
				(popup_target.kind == .Page_Text_Mark && popup_target.text_idx == pt_idx) ||
				(!drag.active && hovered.kind == .Page_Text_Mark && hovered.text_idx == pt_idx)
			draw_text_layout_handle(
				l,
				tg,
				space,
				border_thick,
				active,
				has_vec2_offset(pt_mark.offset),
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

@(private = "package")
draw_system_rehearsal_and_measure_num_handles :: proc(
	l: ^layer.Layer,
	s: ^Score,
	layout: ^Score_Layout,
	text_atlas: ^layer.Glyph_Atlas,
	drag: Layout_Drag,
	hovered: Layout_Target,
	popup_target: Layout_Target,
	sys_idx: int,
	space, border_thick: f32,
	idle_fill, idle_border, custom_fill, custom_border, hot_fill, hot_border: [4]f32,
) {
	if tg := compute_system_measure_number_geometry(s, layout, text_atlas, sys_idx); tg.visible {
		active :=
			(drag.active &&
				drag.target.kind == .Measure_Number &&
				drag.target.sys_idx == sys_idx) ||
			(popup_target.kind == .Measure_Number && popup_target.sys_idx == sys_idx) ||
			(!drag.active && hovered.kind == .Measure_Number && hovered.sys_idx == sys_idx)
		draw_text_layout_handle(
			l,
			tg,
			space,
			border_thick,
			active,
			has_vec2_offset(active_measure_num_offset_at(s, sys_idx)),
			idle_fill,
			idle_border,
			custom_fill,
			custom_border,
			hot_fill,
			hot_border,
		)
	}
	sys := layout.systems[sys_idx]
	for rm, rm_idx in s.rehearsal_marks {
		if rm.measure < sys.start_measure || rm.measure >= min(sys.end_measure, layout.total_measures) {
			continue
		}
		if tg := compute_rehearsal_mark_geometry(s, layout, text_atlas, sys_idx, rm_idx);
		   tg.visible {
			active :=
				(drag.active &&
					drag.target.kind == .Rehearsal_Mark &&
					drag.target.text_idx == rm_idx) ||
				(popup_target.kind == .Rehearsal_Mark && popup_target.text_idx == rm_idx) ||
				(!drag.active && hovered.kind == .Rehearsal_Mark && hovered.text_idx == rm_idx)
			draw_text_layout_handle(
				l,
				tg,
				space,
				border_thick,
				active,
				has_vec2_offset(active_rehearsal_offset_at(s, rm_idx)),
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
