package score

import "../layer"
import "../theory"

primary_beam_handle_pos :: proc "contextless" (seg: Beam_Segment, space: f32) -> [2]f32 {
	mid_x := (seg.x0 + seg.x1) * 0.5
	mid_top_y := (seg.y0 + seg.y1) * 0.5
	hy := seg.stem_up ? (mid_top_y - space * 0.46) : (mid_top_y + seg.thick + space * 0.46)
	return {mid_x, hy}
}

compute_voice_beams :: proc(
	entries: []theory.Entry,
	spans: []Entry_Span,
	time_sig: theory.Rational,
	clef: theory.Clef,
	top_center_y, space: f32,
	d_to_written, c_to_written: int,
	atlas: ^layer.Glyph_Atlas,
	out_stems: []Entry_Beam_Stem,
	out_segments: []Beam_Segment,
) -> int {
	n := min(len(entries), len(spans), len(out_stems), MAX_VOICE_ENTRIES)
	for i in 0 ..< n {
		out_stems[i] = {}
	}
	if n < 2 {
		return 0
	}

	group_ids: [MAX_VOICE_ENTRIES]int
	group_cnt := theory.compute_entry_beam_groups(entries[:n], time_sig, group_ids[:n])
	if group_cnt <= 0 {
		return 0
	}

	onsets: [MAX_VOICE_ENTRIES]theory.Rational
	cur_off := theory.Rational{0, 1}
	for i in 0 ..< n {
		onsets[i] = cur_off
		if !entries[i].is_grace {
			cur_off = theory.rational_add(cur_off, entries[i].duration)
		}
	}

	mid_y := top_center_y + 2.0 * space

	visited_gid: [MAX_VOICE_ENTRIES]bool
	members: [MAX_VOICE_ENTRIES]int
	lvl: [MAX_VOICE_ENTRIES]int
	stem_x: [MAX_VOICE_ENTRIES]f32
	high_y: [MAX_VOICE_ENTRIES]f32
	low_y: [MAX_VOICE_ENTRIES]f32

	seg_cnt := 0
	for start_i in 0 ..< n {
		gid := group_ids[start_i]
		if gid < 0 || gid >= MAX_VOICE_ENTRIES || visited_gid[gid] {
			continue
		}
		visited_gid[gid] = true
		m := 0
		for scan_i in start_i ..< n {
			if group_ids[scan_i] == gid && m < len(members) {
				members[m] = scan_i
				m += 1
			}
		}
		if m < 2 {
			continue
		}

		group_is_grace := entries[members[0]].is_grace
		scale := layer.entry_scale(group_is_grace)
		eff_space := space * scale
		em_size := eff_space * 4.0
		stem_thick := group_is_grace ? max(0.58, space * 0.095) : max(0.7, space * 0.12)
		beam_thick := eff_space * 0.50
		beam_gap := eff_space * 0.25
		beam_stride := beam_thick + beam_gap

		max_lvl := 1
		up_dist := min(int)
		down_dist := min(int)
		step_sum := 0

		for k in 0 ..< m {
			e := &entries[members[k]]
			kind, _ := theory.classify_duration(e.duration)
			lk := max(1, theory.beam_level(kind))
			lvl[k] = lk
			max_lvl = max(max_lvl, lk)

			min_st := max(int)
			max_st := min(int)
			for note in e.notes {
				wp := theory.transpose_pitch(note.pitch, d_to_written, c_to_written)
				st := theory.pitch_to_staff_step(wp, clef)
				min_st = min(min_st, st)
				max_st = max(max_st, st)
				step_sum += (st - 4)
			}
			up_dist = max(up_dist, 4 - min_st)
			down_dist = max(down_dist, max_st - 4)
			high_y[k] = top_center_y + f32(min_st) * (space * 0.5)
			low_y[k] = top_center_y + f32(max_st) * (space * 0.5)
		}

		stem_up, is_overridden := resolve_beam_group_stem_up(
			entries[:n],
			members[:m],
			group_is_grace,
			up_dist,
			down_dist,
			step_sum,
		)

		for k in 0 ..< m {
			i := members[k]
			kind, _ := theory.classify_duration(entries[i].duration)
			head_w := layer.glyph_advance(atlas, theory.notehead_glyph(kind), em_size)
			head_x := spans[i].cx - head_w * 0.5
			stem_x[k] = stem_up ? (head_x + head_w - stem_thick) : head_x
		}

		span_dx := max(0.001, stem_x[m - 1] - stem_x[0])
		anchor_0 := stem_up ? high_y[0] : low_y[0]
		anchor_last := stem_up ? high_y[m - 1] : low_y[m - 1]
		raw_dy := (anchor_last - anchor_0) * 0.5

		if m >= 3 {
			lo_end := min(anchor_0, anchor_last)
			hi_end := max(anchor_0, anchor_last)
			for k in 1 ..< m - 1 {
				ak := stem_up ? high_y[k] : low_y[k]
				if ak < lo_end - 0.01 || ak > hi_end + 0.01 {
					raw_dy = 0.0
					break
				}
			}
		}

		max_dy := min(m == 2 ? eff_space * 1.15 : eff_space * 1.45, span_dx * 0.20)
		slope_dy := clamp(raw_dy, -max_dy, max_dy)
		slope_per_pt := slope_dy / span_dx

		stack_h := beam_thick + f32(max_lvl - 1) * beam_stride
		min_outer_len :=
			group_is_grace ? max(space * 2.15, stack_h + space * 1.25) : max(space * 3.35, stack_h + space * 1.85)
		stem_reach_y := group_is_grace ? (top_center_y + 2.35 * space) : mid_y
		stem_reach_down_y := group_is_grace ? (top_center_y + 1.65 * space) : mid_y

		y0_outer: f32
		if stem_up {
			y0_outer = max(f32)
			for k in 0 ..< m {
				req_top := min(high_y[k] - min_outer_len, stem_reach_y)
				y0_outer = min(y0_outer, req_top - (stem_x[k] - stem_x[0]) * slope_per_pt)
			}
		}
		else {
			y0_outer = -max(f32)
			for k in 0 ..< m {
				req_bot := max(low_y[k] + min_outer_len, stem_reach_down_y)
				y0_outer = max(y0_outer, req_bot - (stem_x[k] - stem_x[0]) * slope_per_pt)
			}
		}

		for k in 0 ..< m {
			i := members[k]
			sx := stem_x[k]
			yo_edge := y0_outer + (sx - stem_x[0]) * slope_per_pt
			yo_mid := y0_outer + ((sx + stem_thick * 0.5) - stem_x[0]) * slope_per_pt
			s_top, s_bot: f32
			if stem_up {
				s_top = yo_mid + beam_thick * 0.5
				s_bot = low_y[k] - eff_space * 0.14
			}
			else {
				s_top = high_y[k] + eff_space * 0.14
				s_bot = yo_mid - beam_thick * 0.5
			}
			out_stems[i] = Entry_Beam_Stem {
				beamed     = true,
				stem_up    = stem_up,
				stem_x     = sx,
				stem_top   = s_top,
				stem_bot   = s_bot,
				stem_thick = stem_thick,
				overhead_y = yo_edge,
			}
		}

		level_top_y :: proc(
			x, x0, y0_out, slope: f32,
			is_up: bool,
			level: int,
			b_thick, b_stride: f32,
		) -> f32 {
			yo := y0_out + (x - x0) * slope
			if is_up {
				return yo + f32(level - 1) * b_stride
			}
			return (yo - b_thick) - f32(level - 1) * b_stride
		}

		first_e_i16 := i16(members[0])
		p_x0 := stem_x[0]
		p_x1 := stem_x[m - 1] + stem_thick
		if p_x1 > p_x0 + 0.1 && seg_cnt < len(out_segments) {
			out_segments[seg_cnt] = Beam_Segment {
				x0         = p_x0,
				y0         = level_top_y(
					p_x0,
					stem_x[0],
					y0_outer,
					slope_per_pt,
					stem_up,
					1,
					beam_thick,
					beam_stride,
				),
				x1         = p_x1,
				y1         = level_top_y(
					p_x1,
					stem_x[0],
					y0_outer,
					slope_per_pt,
					stem_up,
					1,
					beam_thick,
					beam_stride,
				),
				thick      = beam_thick,
				entry_idx  = first_e_i16,
				is_primary = true,
				is_custom  = is_overridden,
				stem_up    = stem_up,
			}
			seg_cnt += 1
		}

		for level in 2 ..= max_lvl {
			k := 0
			for k < m {
				if lvl[k] < level {
					k += 1
					continue
				}
				r_end := k
				for r_end + 1 < m &&
				    lvl[r_end + 1] >= level &&
				    (group_is_grace ||
						    !theory.beam_breaks_sublevel(level, onsets[members[r_end + 1]])) {
					r_end += 1
				}
				if r_end > k {
					bx0 := stem_x[k]
					bx1 := stem_x[r_end] + stem_thick
					if bx1 > bx0 + 0.1 && seg_cnt < len(out_segments) {
						out_segments[seg_cnt] = Beam_Segment {
							x0        = bx0,
							y0        = level_top_y(
								bx0,
								stem_x[0],
								y0_outer,
								slope_per_pt,
								stem_up,
								level,
								beam_thick,
								beam_stride,
							),
							x1        = bx1,
							y1        = level_top_y(
								bx1,
								stem_x[0],
								y0_outer,
								slope_per_pt,
								stem_up,
								level,
								beam_thick,
								beam_stride,
							),
							thick     = beam_thick,
							entry_idx = first_e_i16,
							is_custom = is_overridden,
							stem_up   = stem_up,
						}
						seg_cnt += 1
					}
					k = r_end + 1
				}
				else {
					points_right := theory.isolated_beamlet_points_right(
						k,
						m,
						onsets[members[k]],
						level,
					)
					bx0, bx1: f32
					if points_right {
						gap :=
							(k + 1 < m) ? max(eff_space * 0.5, stem_x[k + 1] - stem_x[k]) : eff_space * 2.4
						stub_w := min(eff_space * 1.15, gap * 0.46)
						bx0 = stem_x[k]
						bx1 = stem_x[k] + stem_thick + stub_w
					}
					else {
						gap :=
							(k > 0) ? max(eff_space * 0.5, stem_x[k] - (stem_x[k - 1] + stem_thick)) : eff_space * 2.4
						stub_w := min(eff_space * 1.15, gap * 0.46)
						bx0 = stem_x[k] - stub_w
						bx1 = stem_x[k] + stem_thick
					}
					if bx1 > bx0 + 0.1 && seg_cnt < len(out_segments) {
						out_segments[seg_cnt] = Beam_Segment {
							x0        = bx0,
							y0        = level_top_y(
								bx0,
								stem_x[0],
								y0_outer,
								slope_per_pt,
								stem_up,
								level,
								beam_thick,
								beam_stride,
							),
							x1        = bx1,
							y1        = level_top_y(
								bx1,
								stem_x[0],
								y0_outer,
								slope_per_pt,
								stem_up,
								level,
								beam_thick,
								beam_stride,
							),
							thick     = beam_thick,
							entry_idx = first_e_i16,
							is_custom = is_overridden,
							stem_up   = stem_up,
						}
						seg_cnt += 1
					}
					k += 1
				}
			}
		}
	}

	return seg_cnt
}
