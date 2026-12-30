package score

import "../layer"
import "../theory"

draw_overlay :: proc(
	l: ^layer.Layer,
	s: ^Score,
	layout: ^Score_Layout,
	sel: Selection,
	atlas: ^layer.Glyph_Atlas = nil,
	fonts: ^layer.Fonts = nil,
) {
	if s.measure_numbers == .Editor_Only {
		guide_col := [4]f32{0.30, 0.48, 0.72, 0.82}
		for sys_idx in 1 ..< layout.system_count {
			draw_system_measure_number(l, s, layout, fonts, sys_idx, guide_col, true)
		}
	}
	if layout.view_mode != .Scroll {
		breaks := active_breaks(s)
		locked_sys: [MAX_SYSTEMS]bool
		for sys_idx in 0 ..< layout.system_count {
			sys := layout.systems[sys_idx]
			if is_system_range_locked(
				breaks,
				sys.start_measure,
				sys.end_measure,
				layout.total_measures,
			) {
				locked_sys[sys_idx] = true
				lx := sys.x + sys.staff_w + 8.0
				ly := sys.y + 2.0
				col := [4]f32{0.92, 0.66, 0.20, 0.92}
				layer.draw_rect_outline(l, lx + 1.5, ly, 6.0, 4.5, 1.4, col)
				layer.draw_rect(l, lx, ly + 3.5, 9.0, 5.5, col)
			}
		}
		for sys_idx in 0 ..< layout.system_count {
			sys := layout.systems[sys_idx]
			for m_idx in sys.start_measure ..< min(len(breaks), sys.end_measure) {
				if m_idx <= 0 {
					continue
				}
				brk := breaks[m_idx]
				if brk == .Auto {
					continue
				}
				if locked_sys[sys_idx] {
					continue
				}
				if brk == .Force_Next && sys_idx > 0 && locked_sys[sys_idx - 1] {
					continue
				}
				bx, _ := measure_x_and_w(layout, m_idx)
				by := sys.y - layout.space * 2.2
				if brk == .Force_Next {
					col := [4]f32{0.22, 0.54, 0.96, 0.90}
					layer.draw_rect(l, bx, by, 8.0, 2.0, col)
					layer.draw_rect(l, bx + 6.0, by, 2.0, 6.5, col)
					layer.draw_rect(l, bx + 4.0, by + 4.5, 6.0, 1.5, col)
				}
				else if brk == .Lock_Prev {
					col := [4]f32{0.92, 0.66, 0.20, 0.92}
					layer.draw_rect(l, bx - 4.5, by + 2.5, 9.0, 4.5, col)
					layer.draw_rect_outline(l, bx - 3.0, by - 1.0, 6.0, 4.5, 1.4, col)
				}
			}
		}
	}
	if !sel.active {
		return
	}
	staves := total_staff_count(s)
	if staves <= 0 || layout.total_measures <= 0 {
		return
	}
	s_lo := clamp(sel.start_staff, 0, staves - 1)
	s_hi := clamp(sel.end_staff, s_lo, staves - 1)
	for sys_idx in 0 ..< layout.system_count {
		x0, x1, ok := selection_system_x_span(s, layout, atlas, sys_idx, sel)
		if !ok {
			continue
		}
		y0 := staff_y_in_system(layout, sys_idx, s_lo) - 4.0
		y1 := staff_y_in_system(layout, sys_idx, s_hi) + layout.staff_h + 4.0
		layer.draw_rect(l, x0, y0, max(1.0, x1 - x0), y1 - y0, {0.20, 0.50, 0.95, 0.22})
	}
}

draw_playhead :: proc(
	l: ^layer.Layer,
	s: ^Score,
	layout: ^Score_Layout,
	atlas: ^layer.Glyph_Atlas,
	ph: Playhead,
) {
	if !ph.active {
		return
	}
	sys_idx, ph_x, ok := playhead_world_geometry(s, layout, atlas, ph.measure_idx, ph.beat_frac)
	if !ok {
		return
	}
	sys := layout.systems[sys_idx]
	space := layout.space
	em_size := space * 4.0
	disp_transposed := !s.concert_pitch
	bar_x, bar_w := measure_x_and_w(layout, ph.measure_idx)
	sys_h := system_height_at(layout, sys_idx)
	top_y := sys.y - space * 1.4
	bot_y := sys.y + sys_h + space * 1.4

	layer.draw_rect(
		l,
		bar_x,
		sys.y - space * 0.6,
		bar_w,
		sys_h + space * 1.2,
		{0.15, 0.76, 0.45, 0.06},
	)

	note_glow := [4]f32{0.14, 0.78, 0.46, 0.28}
	spans: [MAX_VOICE_ENTRIES]Entry_Span
	flat_s := 0
	p_lo, p_hi := visible_part_range(s)
	for p_idx in p_lo ..< p_hi {
		part := &s.parts[p_idx]
		for &staff in part.staves {
			staff_y := staff_y_in_system(layout, sys_idx, flat_s)
			if ph.measure_idx < len(staff.measures) {
				sm := &staff.measures[ph.measure_idx]
				cap := theory.measure_capacity(sm.meta)
				cap_f := max(f32(0.03125), theory.rational_to_f32(cap))
				left_inset, right_inset := measure_barline_insets(
					s,
					ph.measure_idx,
					sys.start_measure,
					sys.end_measure,
					space,
				)
				notes_x0, usable_w := staff_measure_notes_bounds(
					&staff,
					ph.measure_idx,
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
				d_to_written, c_to_written, written_key := theory.effective_transposition(
					part.transpose,
					sm.meta.key_sig,
					disp_transposed,
				)
				top_center_y := staff_y + layout.line_thick * 0.5
				half_space := space * 0.5

				for &voice in sm.voices {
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
						written_key,
						d_to_written,
						c_to_written,
						atlas,
						spans[:],
					)
					beam_groups: [MAX_VOICE_ENTRIES]int
					beam_beamed: [MAX_VOICE_ENTRIES]bool
					beam_up: [MAX_VOICE_ENTRIES]bool
					if span_n > 0 {
						theory.compute_entry_beam_groups(
							voice.entries[:span_n],
							cap,
							beam_groups[:span_n],
						)
						compute_beam_group_stem_dirs(
							voice.entries[:span_n],
							beam_groups[:span_n],
							staff.clef,
							d_to_written,
							c_to_written,
							beam_beamed[:span_n],
							beam_up[:span_n],
						)
					}
					cur_off := theory.Rational{0, 1}
					for e_idx in 0 ..< span_n {
						entry := &voice.entries[e_idx]
						f0, f1: f32
						if entry.is_grace {
							eb := voice_entry_effective_beat(voice.entries[:], e_idx)
							f0 = theory.rational_to_f32(eb) / cap_f
							g_win := max(
								0.025,
								min(0.10, theory.rational_to_f32(entry.duration) * 0.30 / cap_f),
							)
							if entry.grace_anchor == .Prev {
								next_reg_off := cur_off
								f0 = max(0.0, theory.rational_to_f32(next_reg_off) / cap_f - g_win)
								f1 = theory.rational_to_f32(next_reg_off) / cap_f
							}
							else {
								f1 = min(1.0, f0 + g_win)
							}
						}
						else {
							next_off := theory.rational_add(cur_off, entry.duration)
							f0 = theory.rational_to_f32(cur_off) / cap_f
							f1 = theory.rational_to_f32(next_off) / cap_f
							cur_off = next_off
						}
						if len(entry.notes) > 0 && ph.beat_frac >= f0 && ph.beat_frac < f1 {
							cx := spans[e_idx].cx
							e_scale := layer.entry_scale(entry.is_grace)
							cl := layer.compute_entry_chord_layout(
								atlas,
								entry,
								staff.clef,
								nil,
								cx,
								top_center_y,
								space,
								d_to_written,
								c_to_written,
								beam_beamed[e_idx],
								beam_up[e_idx],
							)
							pad_x := cl.head_w * 0.72
							pad_y := space * 0.72 * e_scale
							for n_i in 0 ..< cl.note_count {
								np := cl.notes[n_i]
								layer.draw_rect(
									l,
									np.note_cx - pad_x,
									np.cy - pad_y,
									pad_x * 2.0,
									pad_y * 2.0,
									note_glow,
								)
							}
						}
					}
				}
			}
			flat_s += 1
		}
	}

	line_w := max(1.4, space * 0.26)
	ph_col := [4]f32{0.12, 0.74, 0.43, 0.92}
	layer.draw_rect(l, ph_x - line_w * 0.5, top_y, line_w, bot_y - top_y, ph_col)
	cap_r := max(2.8, space * 0.55)
	layer.draw_rect(l, ph_x - cap_r, top_y - cap_r * 0.9, cap_r * 2.0, cap_r * 0.9, ph_col)
	layer.draw_rect(l, ph_x - cap_r * 0.55, top_y, cap_r * 1.1, cap_r * 0.55, ph_col)
}

draw_selected_note_overlay :: proc(
	l: ^layer.Layer,
	s: ^Score,
	layout: ^Score_Layout,
	atlas: ^layer.Glyph_Atlas,
	sn: Selected_Note,
) {
	if !sn.active {
		return
	}
	entry_ptr, note_ptr, ok := lookup_note(
		s,
		sn.part_idx,
		sn.staff_idx,
		sn.measure_idx,
		sn.voice_idx,
		sn.entry_idx,
		sn.note_idx,
	)
	if !ok {
		return
	}
	sys_idx, sys_ok := find_system_index_for_measure(layout, sn.measure_idx)
	if !sys_ok {
		return
	}
	flat_s, flat_ok := staff_flat_index(s, sn.part_idx, sn.staff_idx)
	if !flat_ok {
		return
	}

	space := layout.space
	em_size := space * 4.0
	staff_y := staff_y_in_system(layout, sys_idx, flat_s)
	top_center_y := staff_y + layout.line_thick * 0.5
	staff := &s.parts[sn.part_idx].staves[sn.staff_idx]
	voice := &staff.measures[sn.measure_idx].voices[sn.voice_idx]
	mf := compute_staff_measure_frame(
		s,
		layout,
		atlas,
		sn.part_idx,
		sn.staff_idx,
		sys_idx,
		sn.measure_idx,
	)
	d_to_w, c_to_w, written_key := mf.d_to_written, mf.c_to_written, mf.written_key
	spans: [MAX_VOICE_ENTRIES]Entry_Span
	span_n := compute_voice_entry_spans(
		voice.entries[:],
		mf.notes_x0,
		mf.usable_w,
		space,
		mf.cap,
		staff.clef,
		written_key,
		d_to_w,
		c_to_w,
		atlas,
		spans[:],
	)
	if sn.entry_idx >= span_n {
		return
	}

	cx := spans[sn.entry_idx].cx
	beam_groups: [MAX_VOICE_ENTRIES]int
	beam_beamed: [MAX_VOICE_ENTRIES]bool
	beam_up: [MAX_VOICE_ENTRIES]bool
	theory.compute_entry_beam_groups(voice.entries[:span_n], mf.cap, beam_groups[:span_n])
	compute_beam_group_stem_dirs(
		voice.entries[:span_n],
		beam_groups[:span_n],
		staff.clef,
		d_to_w,
		c_to_w,
		beam_beamed[:span_n],
		beam_up[:span_n],
	)
	bar_acc := theory.accidental_state_before(
		written_key,
		voice.entries[:],
		sn.entry_idx,
		d_to_w,
		c_to_w,
	)
	cl := layer.compute_entry_chord_layout(
		atlas,
		entry_ptr,
		staff.clef,
		&bar_acc,
		cx,
		top_center_y,
		space,
		d_to_w,
		c_to_w,
		beam_beamed[sn.entry_idx],
		beam_up[sn.entry_idx],
	)
	e_scale := cl.scale
	eff_space := cl.eff_space
	eff_em := cl.eff_em
	wp := theory.transpose_pitch(note_ptr.pitch, d_to_w, c_to_w)
	st := theory.pitch_to_staff_step(wp, staff.clef)
	cy := top_center_y + f32(st) * (space * 0.5)
	head_cp := cl.head_cp
	head_w := cl.head_w
	note_cx := sn.note_idx < cl.note_count ? cl.notes[sn.note_idx].note_cx : cx
	head_x := sn.note_idx < cl.note_count ? cl.notes[sn.note_idx].head_x : (cx - head_w * 0.5)
	shows_acc := sn.note_idx < cl.note_count ? cl.notes[sn.note_idx].shows_acc : false
	acc_base_x :=
		sn.note_idx < cl.note_count ? cl.notes[sn.note_idx].acc_base_x : (head_x - eff_space)

	if entry_ptr.is_grace && entry_ptr.grace_anchor != .None {
		if anc_idx, has_anc := find_grace_anchor_target_entry(voice.entries[:], sn.entry_idx);
		   has_anc && anc_idx < span_n && len(voice.entries[anc_idx].notes) > 0 {
			anc_cx := spans[anc_idx].cx
			anc_wp := theory.transpose_pitch(
				voice.entries[anc_idx].notes[0].pitch,
				d_to_w,
				c_to_w,
			)
			anc_st := theory.pitch_to_staff_step(anc_wp, staff.clef)
			anc_cy := top_center_y + f32(anc_st) * (space * 0.5)
			anc_col := [4]f32{0.10, 0.62, 0.86, 0.65}
			ax0 := min(cx, anc_cx) + head_w * 0.25
			ax1 := max(cx, anc_cx) - head_w * 0.25
			ay0 := cx <= anc_cx ? (cy + space * 0.45) : (anc_cy + space * 0.52)
			ay1 := cx <= anc_cx ? (anc_cy + space * 0.52) : (cy + space * 0.45)
			if ax1 > ax0 + space * 0.28 {
				layer.draw_curved_ribbon(
					l,
					ax0,
					ay0,
					ax1,
					ay1,
					false,
					space * 0.46,
					max(0.28, space * 0.05),
					max(0.75, space * 0.16),
					anc_col,
				)
			}
		}
	}

	// Subtle vertical beat lane highlight
	lane_w := max(eff_space * 2.0, (cl.max_head_r - cl.min_head_x) + eff_space * 1.1)
	layer.draw_rect(
		l,
		(cl.min_head_x + cl.max_head_r) * 0.5 - lane_w * 0.5,
		staff_y - space * 0.6,
		lane_w,
		layout.staff_h + space * 1.2,
		{0.16, 0.54, 0.98, 0.08},
	)

	// Highlight box around the selected notehead (and staggered accidental if displayed)
	left_pad := eff_space * 0.52
	if shows_acc && abs(note_ptr.acc_offset.y) < 1.0 {
		acc_draw_x := acc_base_x + note_ptr.acc_offset.x * space
		left_pad += max(0.0, head_x - acc_draw_x)
	}
	right_pad := eff_space * 0.52
	pad_y := eff_space * 0.74
	box := layer.Rect {
		x = head_x - left_pad,
		y = cy - pad_y,
		w = head_w + left_pad + right_pad,
		h = pad_y * 2.0,
	}
	layer.draw_rect(l, box, {0.16, 0.56, 0.98, 0.22})
	layer.draw_rect_outline(l, box, max(1.2, space * 0.20), {0.16, 0.58, 1.0, 0.96})

	// Tint selected notehead (and accidental) so chord selection is unmistakable
	sel_ink := [4]f32{0.08, 0.44, 0.92, 0.95}
	layer.draw_glyph(l, atlas, head_cp, head_x, cy, eff_em, sel_ink)
	if shows_acc {
		acc_cp := theory.accidental_glyph(wp.alter)
		layer.draw_glyph(
			l,
			atlas,
			acc_cp,
			acc_base_x + note_ptr.acc_offset.x * space,
			cy + note_ptr.acc_offset.y * space,
			eff_em,
			sel_ink,
		)
	}

	// Small Up / Down pitch-step chevron indicators above and below the notehead
	chev_col := [4]f32{0.16, 0.58, 1.0, 0.85}
	up_y := box.y - space * 0.52
	dn_y := box.y + box.h + space * 0.30
	th := max(0.8, space * 0.15)
	layer.draw_rect(l, note_cx - space * 0.12, up_y, space * 0.24, th, chev_col)
	layer.draw_rect(l, note_cx - space * 0.28, up_y + th, space * 0.56, th, chev_col)
	layer.draw_rect(l, note_cx - space * 0.28, dn_y, space * 0.56, th, chev_col)
	layer.draw_rect(l, note_cx - space * 0.12, dn_y + th, space * 0.24, th, chev_col)
}

draw_text_tool_overlay :: proc(
	l: ^layer.Layer,
	s: ^Score,
	layout: ^Score_Layout,
	fonts: ^layer.Fonts,
	tool: Editor_Tool,
	hovered: Text_Edit_Target,
	drag: Layout_Drag,
	popup_open, has_mouse: bool,
	world_pos: [2]f32,
	hovered_remove: Text_Edit_Target = {},
) {
	space := layout.space
	text_atlas := &fonts.text
	music_atlas := &fonts.music
	pad := space * 0.30
	idle_border := [4]f32{0.20, 0.52, 0.95, 0.36}
	hot_fill := [4]f32{0.98, 0.74, 0.18, 0.16}
	hot_border := [4]f32{0.96, 0.68, 0.12, 0.90}
	rem_fill := [4]f32{0.92, 0.24, 0.22, 0.16}
	rem_border := [4]f32{0.90, 0.22, 0.20, 0.92}

	draw_frame :: proc(
		l: ^layer.Layer,
		box: layer.Rect,
		pad, space: f32,
		hot, rem_hot, show_remove: bool,
		idle_border, hot_fill, hot_border, rem_fill, rem_border: [4]f32,
	) {
		r := layer.Rect {
			x = box.x - pad,
			y = box.y - pad,
			w = box.w + pad * 2.0,
			h = box.h + pad * 2.0,
		}
		if rem_hot {
			layer.draw_rect(l, r, rem_fill)
		}
		else if hot {
			layer.draw_rect(l, r, hot_fill)
		}
		bord := rem_hot ? rem_border : (hot ? hot_border : idle_border)
		layer.draw_rect_outline(l, r, max(0.8, space * 0.14), bord)

		if show_remove {
			br := text_box_remove_badge_rect(box, space)
			bg :=
				rem_hot ? [4]f32{0.84, 0.20, 0.20, 1.0} : (hot ? [4]f32{0.68, 0.20, 0.22, 0.96} : [4]f32{0.34, 0.22, 0.25, 0.85})
			bb :=
				rem_hot ? [4]f32{1.0, 0.60, 0.56, 1.0} : (hot ? [4]f32{0.94, 0.44, 0.42, 0.98} : [4]f32{0.62, 0.36, 0.40, 0.90})
			fg :=
				(rem_hot || hot) ? [4]f32{1.0, 0.99, 0.99, 1.0} : [4]f32{0.94, 0.88, 0.90, 0.95}
			layer.draw_rect(l, br, bg)
			layer.draw_rect_outline(l, br, max(0.75, space * 0.14), bb)
			cx := br.x + br.w * 0.5
			cy := br.y + br.h * 0.5
			arm := br.w * 0.24
			layer.draw_line(l, cx - arm, cy - arm, cx + arm, cy + arm, max(0.95, space * 0.20), fg)
			layer.draw_line(l, cx - arm, cy + arm, cx + arm, cy - arm, max(0.95, space * 0.20), fg)
		}
	}

	// Highlight active non-empty built-in headers (deleted/empty headers leave no box behind)
	header_kinds := [3]Text_Edit_Kind{.Title, .Subtitle, .Composer}
	for hk in header_kinds {
		tg: Text_Element_Geometry
		switch hk {
		case .Title:
			tg = compute_title_geometry(s, layout, text_atlas, fonts)
		case .Subtitle:
			tg = compute_subtitle_geometry(s, layout, text_atlas, fonts)
		case .Composer:
			tg = compute_composer_geometry(s, layout, text_atlas, fonts)
		case .None, .Part_Header, .Part_Label, .Staff_Text, .Page_Text, .Lyric:
		}
		hot := !hovered.is_new && hovered.kind == hk
		rem_hot := hovered_remove.kind == hk
		if tg.visible {
			draw_frame(
				l,
				tg.box,
				pad,
				space,
				hot,
				rem_hot,
				true,
				idle_border,
				hot_fill,
				hot_border,
				rem_fill,
				rem_border,
			)
		}
	}

	if iso_idx, is_iso := isolated_part_index(s); is_iso {
		hot := !hovered.is_new && hovered.kind == .Part_Header && hovered.part_idx == iso_idx
		rem_hot := hovered_remove.kind == .Part_Header && hovered_remove.part_idx == iso_idx
		if tg := compute_part_header_geometry(s, layout, text_atlas, fonts); tg.visible {
			draw_frame(
				l,
				tg.box,
				pad,
				space,
				hot,
				rem_hot,
				true,
				idle_border,
				hot_fill,
				hot_border,
				rem_fill,
				rem_border,
			)
		}
	}

	for _, pt_idx in s.page_texts {
		if tg := compute_page_text_geometry(s, layout, text_atlas, pt_idx, fonts); tg.visible {
			hot := !hovered.is_new && hovered.kind == .Page_Text && hovered.text_idx == pt_idx
			rem_hot := hovered_remove.kind == .Page_Text && hovered_remove.text_idx == pt_idx
			draw_frame(
				l,
				tg.box,
				pad,
				space,
				hot,
				rem_hot,
				true,
				idle_border,
				hot_fill,
				hot_border,
				rem_fill,
				rem_border,
			)
		}
	}

	p_lo, p_hi := visible_part_range(s)
	for sys_idx in 0 ..< layout.system_count {
		for p_idx in p_lo ..< p_hi {
			hot_lbl :=
				!hovered.is_new &&
				hovered.kind == .Part_Label &&
				hovered.sys_idx == sys_idx &&
				hovered.part_idx == p_idx
			rem_lbl :=
				hovered_remove.kind == .Part_Label &&
				hovered_remove.sys_idx == sys_idx &&
				hovered_remove.part_idx == p_idx
			if tg := compute_part_label_geometry(s, layout, text_atlas, sys_idx, p_idx, fonts);
			   tg.visible {
				draw_frame(
					l,
					tg.box,
					pad,
					space,
					hot_lbl,
					rem_lbl,
					true,
					idle_border,
					hot_fill,
					hot_border,
					rem_fill,
					rem_border,
				)
			}
			for &staff, st_idx in s.parts[p_idx].staves {
				for _, tx_idx in staff.texts {
					if tg := compute_staff_text_geometry(
						s,
						layout,
						music_atlas,
						text_atlas,
						p_idx,
						st_idx,
						sys_idx,
						tx_idx,
						fonts,
					); tg.visible {
						hot :=
							!hovered.is_new &&
							hovered.kind == .Staff_Text &&
							hovered.part_idx == p_idx &&
							hovered.staff_idx == st_idx &&
							hovered.text_idx == tx_idx
						rem_hot :=
							hovered_remove.kind == .Staff_Text &&
							hovered_remove.part_idx == p_idx &&
							hovered_remove.staff_idx == st_idx &&
							hovered_remove.text_idx == tx_idx
						draw_frame(
							l,
							tg.box,
							pad,
							space,
							hot,
							rem_hot,
							true,
							idle_border,
							hot_fill,
							hot_border,
							rem_fill,
							rem_border,
						)
					}
				}
			}
		}
	}

	if !has_mouse ||
	   popup_open ||
	   drag.active ||
	   hovered_remove.kind != .None ||
	   (hovered.kind != .None && !hovered.is_new) {
		return
	}

	// Ghost text insertion I-beam + sample preview at cursor
	eff_style := theory.resolve_text_style(tool.text_style, theory.default_custom_text_style())
	prev_atlas := layer.resolve_style_atlas(fonts, eff_style)
	ghost_col := [4]f32{0.18, 0.48, 0.92, 0.65}
	beam_h := max(space * 2.0, eff_style.size * 1.1)
	bx := world_pos.x
	by := world_pos.y
	layer.draw_rect(l, bx - 0.6, by - beam_h * 0.8, 1.2, beam_h, ghost_col)
	layer.draw_rect(l, bx - 2.6, by - beam_h * 0.8, 5.2, 1.1, ghost_col)
	layer.draw_rect(l, bx - 2.6, by + beam_h * 0.2 - 1.1, 5.2, 1.1, ghost_col)
	layer.draw_text(
		l,
		prev_atlas,
		"Text",
		bx + 4.0,
		by,
		eff_style.size,
		{0.18, 0.48, 0.92, 0.48},
	)
}
