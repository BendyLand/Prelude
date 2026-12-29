package score

import "../layer"
import "../theory"

lyric_cursor_caret_at_world_x :: proc(
	s: ^Score,
	layout: ^Score_Layout,
	fonts: ^layer.Fonts,
	cur: Lyric_Cursor,
	world_x: f32,
) -> int {
	syl_txt, _, has_syl := lyric_cursor_active_text(s, cur)
	if !has_syl || len(syl_txt) == 0 {
		return 0
	}
	found_sys, sys_ok := find_system_index_for_measure(layout, cur.measure_idx)
	if !sys_ok {
		return len(syl_txt)
	}
	music_atlas: ^layer.Glyph_Atlas = fonts != nil ? &fonts.music : nil
	text_atlas: ^layer.Glyph_Atlas = fonts != nil ? &fonts.text : nil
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
	if !tg.visible {
		return len(syl_txt)
	}
	staff := &s.parts[cur.part_idx].staves[cur.staff_idx]
	eff := theory.resolve_text_style(staff.lyric_style, theory.default_lyric_text_style())
	chosen_atlas := resolve_score_text_atlas(fonts, text_atlas, eff)
	return layer.caret_from_click(chosen_atlas, syl_txt, tg.draw_x, world_x, eff.size)
}

resolve_lyric_click_target :: proc(
	s: ^Score,
	layout: ^Score_Layout,
	fonts: ^layer.Fonts,
	world_pos: [2]f32,
	cur_verse: int,
) -> (
	cur: Lyric_Cursor,
	caret_clicked: bool,
	ok: bool,
) {
	space := layout.space
	music_atlas: ^layer.Glyph_Atlas = fonts != nil ? &fonts.music : nil
	text_atlas: ^layer.Glyph_Atlas = fonts != nil ? &fonts.text : nil
	pad := space * 0.45
	p_lo, p_hi := visible_part_range(s)

	// 1. Direct hit on an existing rendered lyric syllable box (positions caret at clicked character)
	best_syl_dist_sq := max(f32)
	best_syl_cur := Lyric_Cursor{}
	for sys_idx in 0 ..< layout.system_count {
		sys := layout.systems[sys_idx]
		if world_pos.y < sys.y - space * 6.0 ||
		   world_pos.y > sys.y + system_height_at(layout, sys_idx) + space * 28.0 {
			continue
		}
		flat_s := 0
		for p_idx in p_lo ..< p_hi {
			part := &s.parts[p_idx]
			for &staff, st_idx in part.staves {
				staff_y := staff_y_in_system(layout, sys_idx, flat_s)
				flat_s += 1
				if !staff_has_any_lyrics(&staff) ||
				   world_pos.y < staff_y - space * 6.0 ||
				   world_pos.y > staff_y + layout.staff_h + space * 28.0 {
					continue
				}
				eff := theory.resolve_text_style(
					staff.lyric_style,
					theory.default_lyric_text_style(),
				)
				chosen_atlas := resolve_score_text_atlas(fonts, text_atlas, eff)
				m_hi := min(sys.end_measure, len(staff.measures))
				for m_idx in sys.start_measure ..< m_hi {
					bx, bw := measure_x_and_w(layout, m_idx)
					if world_pos.x < bx - space * 6.0 || world_pos.x > bx + bw + space * 6.0 {
						continue
					}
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
								tg := compute_lyric_syllable_geometry(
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
								if !tg.visible ||
								   world_pos.x < tg.box.x - pad ||
								   world_pos.x > tg.box.x + tg.box.w + pad ||
								   world_pos.y < tg.box.y - pad ||
								   world_pos.y > tg.box.y + tg.box.h + pad {
									continue
								}
								cx := tg.box.x + tg.box.w * 0.5
								cy := tg.box.y + tg.box.h * 0.5
								dx := world_pos.x - cx
								dy := world_pos.y - cy
								dist_sq := dx * dx + dy * dy
								if dist_sq < best_syl_dist_sq {
									best_syl_dist_sq = dist_sq
									c_pos := layer.caret_from_click(
										chosen_atlas,
										syl.text,
										tg.draw_x,
										world_pos.x,
										eff.size,
									)
									best_syl_cur = Lyric_Cursor {
										active      = true,
										part_idx    = p_idx,
										staff_idx   = st_idx,
										measure_idx = m_idx,
										voice_idx   = v_idx,
										entry_idx   = e_idx,
										verse       = v_num,
										caret       = c_pos,
										sel_anchor  = c_pos,
									}
								}
							}
						}
					}
				}
			}
		}
	}
	if best_syl_cur.active {
		return best_syl_cur, true, true
	}

	// 2. Hit-test singable notes (or tied continuations resolving back to their singable attack)
	best_note_dist_sq := max(f32)
	best_p, best_st, best_m, best_v, best_e := -1, -1, -1, -1, -1
	best_verse := clamp(cur_verse, 0, theory.MAX_LYRIC_VERSES - 1)
	spans: [MAX_VOICE_ENTRIES]Entry_Span

	for sys_idx in 0 ..< layout.system_count {
		sys := layout.systems[sys_idx]
		if world_pos.y < sys.y - space * 6.0 ||
		   world_pos.y > sys.y + system_height_at(layout, sys_idx) + space * 28.0 {
			continue
		}
		flat_s := 0
		for p_idx in p_lo ..< p_hi {
			part := &s.parts[p_idx]
			for &staff, st_idx in part.staves {
				staff_y := staff_y_in_system(layout, sys_idx, flat_s)
				flat_s += 1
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
				staff_max_v := staff_max_lyric_verse(&staff)
				max_band_v := min(
					theory.MAX_LYRIC_VERSES - 1,
					max(best_verse, staff_max_v + 1),
				)
				band_bot_y := sys_base_y + f32(max_band_v) * v_step + space * 2.2
				if world_pos.y < staff_y - space * 4.5 || world_pos.y > band_bot_y {
					continue
				}

				cand_verse := clamp(cur_verse, 0, theory.MAX_LYRIC_VERSES - 1)
				if world_pos.y >= sys_base_y - v_step * 0.55 {
					row := int((world_pos.y - (sys_base_y - v_step * 0.5)) / max(1.0, v_step))
					cand_verse = clamp(row, 0, max_band_v)
				}
				verse_line_y := sys_base_y + f32(cand_verse) * v_step - eff.size * 0.35
				top_center_y := staff_y + layout.line_thick * 0.5

				m_hi := min(sys.end_measure, len(staff.measures))
				for m_idx in sys.start_measure ..< m_hi {
					bx, bw := measure_x_and_w(layout, m_idx)
					if world_pos.x < bx - space * 2.0 || world_pos.x > bx + bw + space * 2.0 {
						continue
					}
					sm := &staff.measures[m_idx]
					mf := compute_staff_measure_frame(
						s,
						layout,
						music_atlas,
						p_idx,
						st_idx,
						sys_idx,
						m_idx,
					)
					for &voice, v_idx in sm.voices {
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
							music_atlas,
							spans[:],
						)
						for e_idx in 0 ..< span_n {
							entry := &voice.entries[e_idx]
							if entry.is_grace || len(entry.notes) == 0 {
								continue
							}
							cx := spans[e_idx].cx
							dx := abs(world_pos.x - cx)
							singable := entry_is_singable_for_lyrics(entry)
							max_dx := singable ? space * 3.4 : space * 1.5
							if dx > max_dx {
								continue
							}

							target_m := m_idx
							target_e := e_idx
							if !singable {
								prev_m, prev_e, found_prev := find_singable_lyric_entry_in_voice(
									s,
									p_idx,
									st_idx,
									v_idx,
									m_idx,
									e_idx,
									-1,
								)
								if !found_prev {
									continue
								}
								target_m = prev_m
								target_e = prev_e
							}

							min_dy := min(
								abs(world_pos.y - (top_center_y + space * 2.0)),
								abs(world_pos.y - verse_line_y),
							)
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
							penalty: f32 = singable ? 0.0 : (space * 0.65)
							dist_sq :=
								(dx + penalty) * (dx + penalty) + (min_dy * 0.45) * (min_dy * 0.45)
							if dist_sq < best_note_dist_sq {
								best_note_dist_sq = dist_sq
								best_p = p_idx
								best_st = st_idx
								best_m = target_m
								best_v = v_idx
								best_e = target_e
								best_verse = cand_verse
							}
						}
					}
				}
			}
		}
	}

	if best_p >= 0 {
		if next_cur, c_ok := lyric_cursor_for_note(
			s,
			best_p,
			best_st,
			best_m,
			best_v,
			best_e,
			best_verse,
		); c_ok {
			return next_cur, false, true
		}
	}
	return {}, false, false
}
