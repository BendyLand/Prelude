package score

import "../layer"
import "../theory"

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
				if staff_has_any_lyrics(&staff) {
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
									tg_ly := compute_lyric_syllable_geometry(
										s,
										layout,
										music_atlas,
										text_atlas,
										p_idx,
										st_idx,
										sys_idx,
										m_idx,
										v_idx,
										e_idx,
										v_num,
										fonts,
									)
									try_hit(
										world_pos,
										pad,
										tg_ly,
										Text_Edit_Target {
											kind        = .Lyric,
											page_idx    = sys.page_idx,
											sys_idx     = sys_idx,
											part_idx    = p_idx,
											staff_idx   = st_idx,
											measure_idx = m_idx,
											voice_idx   = v_idx,
											entry_idx   = e_idx,
											verse_idx   = v_num,
										},
										make_lyric_layout_target(
											sys.page_idx,
											sys_idx,
											p_idx,
											st_idx,
											m_idx,
											v_idx,
											e_idx,
											v_num,
											tg_ly,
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
			for e_idx in 0 ..< span_n {
				eb := voice_entry_effective_beat(entries, e_idx)
				d := abs(world_pos.x - spans[e_idx].cx)
				if e_idx == 0 || d < best_dx {
					best_dx = d
					best_beat = eb
					best_bx = spans[e_idx].cx
				}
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

hit_test_signature_at_world :: proc(
	s: ^Score,
	layout: ^Score_Layout,
	atlas: ^layer.Glyph_Atlas,
	world_pos: [2]f32,
) -> (
	measure_idx: int,
	flat_staff: int,
	anchor_world: [2]f32,
	ok: bool,
) {
	if s == nil || layout == nil || layout.system_count <= 0 {
		return 0, 0, {}, false
	}
	space := layout.space
	em_size := space * 4.0
	disp_transposed := !s.concert_pitch
	p_lo, p_hi := visible_part_range(s)

	for s_i in 0 ..< layout.system_count {
		sys := layout.systems[s_i]
		if world_pos.x < sys.x || world_pos.x > sys.x + sys.staff_w {
			continue
		}
		flat_s := 0
		for p_idx in p_lo ..< p_hi {
			part := &s.parts[p_idx]
			for &staff in part.staves {
				cur_y := staff_y_in_system(layout, s_i, flat_s)
				if world_pos.y >= cur_y - space * 1.2 &&
				   world_pos.y <= cur_y + layout.staff_h + space * 1.2 {
					clef_w := layer.glyph_advance(atlas, theory.clef_glyph(staff.clef), em_size)
					sig_hdr_x0 := sys.x + space * 0.8 + clef_w + space * 0.4
					if sys.start_measure < len(staff.measures) &&
					   sys.music_x0 > sig_hdr_x0 + space * 0.6 &&
					   world_pos.x >= sig_hdr_x0 &&
					   world_pos.x <= sys.music_x0 {
						return sys.start_measure,
							flat_s,
							{(sig_hdr_x0 + sys.music_x0) * 0.5, cur_y + layout.staff_h},
							true
					}

					for m_idx in (sys.start_measure + 1) ..< min(sys.end_measure, len(staff.measures)) {
						bar_x, bar_w := measure_x_and_w(layout, m_idx)
						if world_pos.x < bar_x || world_pos.x > bar_x + bar_w {
							continue
						}
						left_in, right_in := measure_barline_insets(
							s,
							m_idx,
							sys.start_measure,
							sys.end_measure,
							space,
						)
						nx0, _ := staff_measure_notes_bounds(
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
							right_in,
							left_in,
						)
						if nx0 > bar_x + left_in + space * 0.8 && world_pos.x <= nx0 {
							return m_idx,
								flat_s,
								{(bar_x + nx0) * 0.5, cur_y + layout.staff_h},
								true
						}
						break
					}
				}
				flat_s += 1
			}
		}
	}
	return 0, 0, {}, false
}
