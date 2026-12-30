package score

import "../layer"

hit_test_beam_at_world :: proc(
	s: ^Score,
	layout: ^Score_Layout,
	atlas: ^layer.Glyph_Atlas,
	world_pos: [2]f32,
	include_handle: bool = false,
) -> (
	part_idx, staff_idx, measure_idx, voice_idx, entry_idx: int,
	ok: bool,
) {
	if s == nil || layout == nil || layout.system_count <= 0 {
		return 0, 0, 0, 0, 0, false
	}
	space := layout.space
	bar_pad_x := space * 0.35
	bar_pad_y := space * 0.45
	handle_tol := space * 0.72
	best_dist_sq := max(f32)

	spans: [MAX_VOICE_ENTRIES]Entry_Span
	beam_stems: [MAX_VOICE_ENTRIES]Entry_Beam_Stem
	beam_segs: [MAX_BEAM_SEGMENTS]Beam_Segment

	p_lo, p_hi := visible_part_range(s)
	for sys_idx in 0 ..< layout.system_count {
		sys := layout.systems[sys_idx]
		sys_h := system_height_at(layout, sys_idx)
		if world_pos.x < sys.x - space * 2.0 ||
		   world_pos.x > sys.x + sys.staff_w + space * 2.0 ||
		   world_pos.y < sys.y - space * 6.0 ||
		   world_pos.y > sys.y + sys_h + space * 6.0 {
			continue
		}

		flat_s := 0
		for p_i in p_lo ..< p_hi {
			part := &s.parts[p_i]
			for &staff, st_i in part.staves {
				staff_y := staff_y_in_system(layout, sys_idx, flat_s)
				flat_s += 1
				if world_pos.y < staff_y - space * 5.5 ||
				   world_pos.y > staff_y + layout.staff_h + space * 5.5 {
					continue
				}
				top_center_y := staff_y + layout.line_thick * 0.5
				m_hi := min(sys.end_measure, len(staff.measures))
				for m_i in sys.start_measure ..< m_hi {
					bx, bw := measure_x_and_w(layout, m_i)
					if world_pos.x < bx - space || world_pos.x > bx + bw + space {
						continue
					}
					sm := &staff.measures[m_i]
					mf := compute_staff_measure_frame(s, layout, atlas, p_i, st_i, sys_idx, m_i)
					for &voice, v_i in sm.voices {
						if len(voice.entries) < 2 {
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
						seg_n := compute_voice_beams(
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
						for k in 0 ..< seg_n {
							seg := beam_segs[k]
							if include_handle && seg.is_primary {
								hp := primary_beam_handle_pos(seg, space)
								hdx := abs(world_pos.x - hp.x)
								hdy := abs(world_pos.y - hp.y)
								if hdx <= handle_tol && hdy <= handle_tol {
									d2 := hdx * hdx + hdy * hdy
									if d2 < best_dist_sq {
										best_dist_sq = d2
										part_idx = p_i
										staff_idx = st_i
										measure_idx = m_i
										voice_idx = v_i
										entry_idx = int(seg.entry_idx)
										ok = true
									}
								}
							}
							if world_pos.x < seg.x0 - bar_pad_x ||
							   world_pos.x > seg.x1 + bar_pad_x {
								continue
							}
							t := clamp(
								(world_pos.x - seg.x0) / max(0.001, seg.x1 - seg.x0),
								0.0,
								1.0,
							)
							top_y := seg.y0 + (seg.y1 - seg.y0) * t
							mid_y := top_y + seg.thick * 0.5
							half_h := seg.thick * 0.5 + bar_pad_y
							dy := abs(world_pos.y - mid_y)
							if dy <= half_h {
								dx: f32 = 0.0
								if world_pos.x < seg.x0 {
									dx = seg.x0 - world_pos.x
								}
								else if world_pos.x > seg.x1 {
									dx = world_pos.x - seg.x1
								}
								d2 := dx * dx + dy * dy
								if d2 < best_dist_sq {
									best_dist_sq = d2
									part_idx = p_i
									staff_idx = st_i
									measure_idx = m_i
									voice_idx = v_i
									entry_idx = int(seg.entry_idx)
									ok = true
								}
							}
						}
					}
				}
			}
		}
	}
	return
}
