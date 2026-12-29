package score

import "../layer"
import "../theory"
import "core:fmt"

draw_lyrics_tool_overlay :: proc(
	l: ^layer.Layer,
	s: ^Score,
	layout: ^Score_Layout,
	fonts: ^layer.Fonts,
	tool: Editor_Tool,
	hovered_cur: Lyric_Cursor,
	has_hovered: bool,
) {
	space := layout.space
	text_atlas: ^layer.Glyph_Atlas = fonts != nil ? &fonts.text : nil
	p_lo, p_hi := visible_part_range(s)

	guide_idle := [4]f32{0.12, 0.56, 0.52, 0.16}
	guide_active := [4]f32{0.08, 0.58, 0.54, 0.34}
	tag_bg_idle := [4]f32{0.12, 0.52, 0.50, 0.14}
	tag_bg_act := [4]f32{0.08, 0.56, 0.52, 0.88}
	tag_fg_idle := [4]f32{0.10, 0.44, 0.42, 0.78}
	tag_fg_act := [4]f32{0.98, 0.99, 0.99, 1.0}

	active_sys := -1
	if tool.lyric_cur.active {
		if found_sys, ok_sys := find_system_index_for_measure(layout, tool.lyric_cur.measure_idx);
		   ok_sys {
			active_sys = found_sys
		}
	}

	// 1. Verse baseline rails & left-margin V1..Vn pills for staves with lyrics or active/hovered cursor
	for sys_idx in 0 ..< layout.system_count {
		sys := layout.systems[sys_idx]
		flat_s := 0
		for p_idx in p_lo ..< p_hi {
			part := &s.parts[p_idx]
			for &staff, st_idx in part.staves {
				staff_y := staff_y_in_system(layout, sys_idx, flat_s)
				flat_s += 1
				is_cur_staff :=
					tool.lyric_cur.active &&
					tool.lyric_cur.part_idx == p_idx &&
					tool.lyric_cur.staff_idx == st_idx
				is_hov_staff :=
					has_hovered &&
					hovered_cur.active &&
					hovered_cur.part_idx == p_idx &&
					hovered_cur.staff_idx == st_idx
				max_v := staff_max_lyric_verse(&staff)
				if !is_cur_staff && !is_hov_staff && max_v < 0 {
					continue
				}
				if is_cur_staff {
					max_v = max(max_v, tool.lyric_cur.verse)
				}
				if is_hov_staff {
					max_v = max(max_v, hovered_cur.verse)
				}
				max_v = clamp(max_v, 0, theory.MAX_LYRIC_VERSES - 1)

				eff := theory.resolve_text_style(
					staff.lyric_style,
					theory.default_lyric_text_style(),
				)
				v_step := lyric_verse_step_pt(space, eff.size)
				sys_base_y := compute_staff_system_lyric_base_y(
					s,
					layout,
					p_idx,
					st_idx,
					sys_idx,
					staff_y,
					eff.size,
				)
				tag_em := clamp(space * 1.25, 6.5, 9.0)

				for v in 0 ..= max_v {
					vy := sys_base_y + f32(v) * v_step
					is_act_row :=
						is_cur_staff && sys_idx == active_sys && tool.lyric_cur.verse == v
					rail_col := is_act_row ? guide_active : guide_idle
					layer.draw_dashed_hline(
						l,
						sys.music_x0 + space * 0.35,
						sys.x + sys.staff_w - space * 0.35,
						vy + space * 0.14,
						max(0.65, space * 0.11),
						space * 1.1,
						space * 0.9,
						rail_col,
					)
					if text_atlas != nil {
						v_buf: [8]u8
						v_lbl := fmt.bprintf(v_buf[:], "V%d", v + 1)
						tw := layer.measure_text(text_atlas, v_lbl, tag_em)
						pad_x := space * 0.35
						pill_w := tw + pad_x * 2.0
						pill_h := tag_em * 1.28
						pill := layer.Rect {
							x = max(sys.page_x + 4.0, sys.music_x0 - pill_w - space * 0.45),
							y = vy - pill_h * 0.78,
							w = pill_w,
							h = pill_h,
						}
						layer.draw_rect(l, pill, is_act_row ? tag_bg_act : tag_bg_idle)
						layer.draw_text(
							l,
							text_atlas,
							v_lbl,
							pill.x + pad_x,
							vy - space * 0.05,
							tag_em,
							is_act_row ? tag_fg_act : tag_fg_idle,
						)
					}
				}
			}
		}
	}

	// 2. Hovered note target preview (when distinct from active cursor)
	if has_hovered && hovered_cur.active {
		same_as_active :=
			tool.lyric_cur.active &&
			tool.lyric_cur.part_idx == hovered_cur.part_idx &&
			tool.lyric_cur.staff_idx == hovered_cur.staff_idx &&
			tool.lyric_cur.measure_idx == hovered_cur.measure_idx &&
			tool.lyric_cur.voice_idx == hovered_cur.voice_idx &&
			tool.lyric_cur.entry_idx == hovered_cur.entry_idx &&
			tool.lyric_cur.verse == hovered_cur.verse
		if !same_as_active {
			if _, h_ncx, _, h_nbot, _, h_by, _, _, _, h_box, h_ok := compute_lyric_cursor_geometry(
				s,
				layout,
				fonts,
				hovered_cur,
			); h_ok {
				hov_col := [4]f32{0.10, 0.58, 0.54, 0.52}
				hov_fill := [4]f32{0.10, 0.62, 0.56, 0.10}
				pad := space * 0.24
				hr := layer.Rect {
					x = h_box.x - pad,
					y = h_box.y - pad * 0.7,
					w = h_box.w + pad * 2.0,
					h = h_box.h + pad * 1.4,
				}
				layer.draw_rect(l, hr, hov_fill)
				layer.draw_rect_outline(l, hr, max(0.75, space * 0.13), hov_col)
				if hr.y > h_nbot + space * 0.35 {
					layer.draw_line(
						l,
						h_ncx,
						h_nbot + space * 0.28,
						h_ncx,
						hr.y,
						max(0.75, space * 0.13),
						{0.10, 0.58, 0.54, 0.35},
					)
				}
				layer.draw_rect(
					l,
					hr.x,
					h_by + space * 0.14,
					hr.w,
					max(0.9, space * 0.16),
					hov_col,
				)
			}
		}
	}

	// 3. Active Finale-style rhythm-locked lyric cursor
	if !tool.lyric_cur.active {
		return
	}
	_, note_cx, head_w, note_bot_y, _, baseline_y, caret_x, sel_x0, sel_x1, box, ok :=
		compute_lyric_cursor_geometry(s, layout, fonts, tool.lyric_cur)
	if !ok {
		return
	}

	accent := [4]f32{0.06, 0.56, 0.52, 0.96}
	accent_fill := [4]f32{0.10, 0.64, 0.58, 0.13}
	sel_col := [4]f32{0.14, 0.56, 0.92, 0.28}
	caret_col := [4]f32{0.04, 0.44, 0.42, 1.0}

	pad_x := space * 0.34
	pad_y := space * 0.22
	frame := layer.Rect {
		x = box.x - pad_x,
		y = box.y - pad_y,
		w = box.w + pad_x * 2.0,
		h = box.h + pad_y * 2.0,
	}

	// Rhythm-lock anchor tick under the target notehead + vertical tether line
	tick_w := max(space * 1.15, head_w * 1.05)
	tick_y := note_bot_y + space * 0.26
	layer.draw_rect(
		l,
		note_cx - tick_w * 0.5,
		tick_y,
		tick_w,
		max(1.0, space * 0.20),
		accent,
	)
	if frame.y > tick_y + space * 0.25 {
		layer.draw_line(
			l,
			note_cx,
			tick_y + space * 0.15,
			note_cx,
			frame.y,
			max(0.85, space * 0.15),
			{0.06, 0.56, 0.52, 0.52},
		)
	}

	// Active syllable box + baseline rule
	layer.draw_rect(l, frame, accent_fill)
	layer.draw_rect_outline(l, frame, max(0.9, space * 0.16), accent)
	layer.draw_rect(
		l,
		frame.x + space * 0.15,
		baseline_y + space * 0.16,
		max(1.0, frame.w - space * 0.30),
		max(1.0, space * 0.18),
		accent,
	)

	// Text selection highlight inside the active syllable
	if sel_x1 > sel_x0 + 0.2 {
		layer.draw_rect(
			l,
			layer.Rect{x = sel_x0, y = box.y - space * 0.08, w = sel_x1 - sel_x0, h = box.h + space * 0.16},
			sel_col,
		)
	}

	// Crisp I-beam text caret
	beam_top := box.y - space * 0.10
	beam_h := box.h + space * 0.22
	beam_w := max(1.1, space * 0.19)
	serif_w := max(3.4, space * 0.62)
	serif_h := max(0.95, space * 0.15)
	layer.draw_rect(l, caret_x - beam_w * 0.5, beam_top, beam_w, beam_h, caret_col)
	layer.draw_rect(l, caret_x - serif_w * 0.5, beam_top, serif_w, serif_h, caret_col)
	layer.draw_rect(
		l,
		caret_x - serif_w * 0.5,
		beam_top + beam_h - serif_h,
		serif_w,
		serif_h,
		caret_col,
	)
}
