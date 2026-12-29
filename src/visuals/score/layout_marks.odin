package score

import "../layer"
import "../theory"
import "core:math"

staff_dynamic_y :: proc(
	staff: ^Staff,
	m_lo, m_hi: int,
	staff_y, staff_h, line_thick, space: f32,
	tr_diatonic, tr_chromatic: i8,
	display_transposed: bool,
) -> f32 {
	base_y := staff_y + staff_h + space * 2.05
	max_y := staff_y + staff_h + space * 3.75
	top_center_y := staff_y + line_thick * 0.5
	tr := theory.Transposition {
		diatonic  = tr_diatonic,
		chromatic = tr_chromatic,
	}
	lo := clamp(m_lo, 0, len(staff.measures))
	hi := clamp(m_hi + 1, lo, len(staff.measures))

	low_obstruction := staff_y + staff_h
	for m_idx in lo ..< hi {
		sm := &staff.measures[m_idx]
		d_to_w, c_to_w, _ := theory.effective_transposition(
			tr,
			sm.meta.key_sig,
			display_transposed,
		)
		for &voice in sm.voices {
			for &entry in voice.entries {
				if len(entry.notes) == 0 {
					continue
				}
				min_step := max(int)
				max_step := min(int)
				for note in entry.notes {
					wp := theory.transpose_pitch(note.pitch, d_to_w, c_to_w)
					st := theory.pitch_to_staff_step(wp, staff.clef)
					min_step = min(min_step, st)
					max_step = max(max_step, st)
				}
				eff_sp := space * layer.entry_scale(entry.is_grace)
				low_note_y := top_center_y + f32(max_step) * (space * 0.5) + eff_sp * 0.55
				low_obstruction = max(low_obstruction, low_note_y)
				kind, _ := theory.classify_duration(entry.duration)
				stem_up := entry.is_grace ? true : ((max_step - 4) > (4 - min_step))
				if kind != .Whole {
					s_up, _, _, stem_bot, _ := layer.stem_geometry(
						min_step,
						max_step,
						0.0,
						eff_sp,
						top_center_y,
						space,
						entry.is_grace,
					)
					stem_up = s_up
					if !stem_up {
						low_obstruction = max(low_obstruction, stem_bot)
					}
				}
				if entry.articulation != .None && stem_up {
					if _, _, _, _, art_bot, ok := layer.articulation_placement(
						nil,
						entry.articulation,
						min_step,
						max_step,
						stem_up,
						0.0,
						top_center_y,
						space,
						eff_sp * 4.0,
					); ok {
						low_obstruction = max(
							low_obstruction,
							art_bot + entry.artic_offset.y * space,
						)
					}
				}
			}
		}
	}
	return clamp(max(base_y, low_obstruction + space * 1.15), base_y, max_y)
}

point_dynamic_half_width :: proc(
	atlas: ^layer.Glyph_Atlas,
	kind: theory.Dynamic_Kind,
	dyn_em, space: f32,
) -> f32 {
	if cp, ok := theory.dynamic_glyph(kind); ok {
		return max(space * 0.5, layer.glyph_advance(atlas, cp, dyn_em) * 0.5)
	}
	return 0.0
}

compute_dynamic_system_geometry :: proc(
	s: ^Score,
	layout: ^Score_Layout,
	music_atlas: ^layer.Glyph_Atlas,
	part_idx, staff_idx, sys_idx: int,
	staff_y: f32,
	dm: theory.Dynamic_Mark,
	all_marks: []theory.Dynamic_Mark,
) -> Dynamic_Sys_Geometry {
	if dm.kind == .None ||
	   sys_idx < 0 ||
	   sys_idx >= layout.system_count ||
	   part_idx < 0 ||
	   part_idx >= len(s.parts) ||
	   staff_idx < 0 ||
	   staff_idx >= len(s.parts[part_idx].staves) {
		return {}
	}
	sys := layout.systems[sys_idx]
	if dm.end_measure < sys.start_measure || dm.start_measure >= sys.end_measure {
		return {}
	}

	space := layout.space
	dyn_em := space * 3.55
	part := &s.parts[part_idx]
	staff := &part.staves[staff_idx]
	disp_transposed := !s.concert_pitch

	seg_m0 := max(dm.start_measure, sys.start_measure)
	seg_m1 := min(dm.end_measure, sys.end_measure - 1)
	base_cy := staff_dynamic_y(
		staff,
		seg_m0,
		seg_m1,
		staff_y,
		layout.staff_h,
		layout.line_thick,
		space,
		part.transpose.diatonic,
		part.transpose.chromatic,
		disp_transposed,
	)
	min_y := staff_y - space * 6.5
	max_y := staff_y + layout.staff_h + space * 8.5
	cy := clamp(base_cy + dm.dy * space, min_y, max_y)

	if !theory.dynamic_is_spanner(dm.kind) {
		base_cx := staff_beat_to_world_x(
			s,
			layout,
			music_atlas,
			part_idx,
			staff_idx,
			sys_idx,
			dm.start_measure,
			dm.start_beat,
			false,
		)
		hw := point_dynamic_half_width(music_atlas, dm.kind, dyn_em, space)
		cx := base_cx + dm.start_dx * space
		return Dynamic_Sys_Geometry {
			visible = true,
			starts_on_sys = true,
			ends_on_sys = true,
			base_x0 = base_cx,
			base_x1 = base_cx,
			base_cy = base_cy,
			x0 = cx,
			x1 = cx,
			cy = cy,
			half_w = hw,
			handle_y = cy + space * 1.18,
			min_y = min_y,
			max_y = max_y,
		}
	}

	starts_on_sys := dm.start_measure >= sys.start_measure
	ends_on_sys := dm.end_measure < sys.end_measure
	sys_right_x := sys.x + sys.staff_w

	base_x0: f32
	if starts_on_sys {
		base_x0 = staff_beat_to_world_x(
			s,
			layout,
			music_atlas,
			part_idx,
			staff_idx,
			sys_idx,
			dm.start_measure,
			dm.start_beat,
			false,
		)
		for other in all_marks {
			if !theory.dynamic_is_spanner(other.kind) &&
			   other.start_measure == dm.start_measure &&
			   theory.rational_cmp(other.start_beat, dm.start_beat) == 0 &&
			   abs(other.dy - dm.dy) <= 1.25 {
				other_cx := base_x0 + other.start_dx * space
				base_x0 = max(
					base_x0,
					other_cx +
					point_dynamic_half_width(music_atlas, other.kind, dyn_em, space) +
					space * 0.55,
				)
				break
			}
		}
	}
	else {
		base_x0 = sys.music_x0 + space * 0.45
	}

	base_x1: f32
	if ends_on_sys {
		base_x1 = staff_beat_to_world_x(
			s,
			layout,
			music_atlas,
			part_idx,
			staff_idx,
			sys_idx,
			dm.end_measure,
			dm.end_beat,
			true,
		)
		end_cap :=
			dm.end_measure < len(staff.measures) ? theory.measure_capacity(staff.measures[dm.end_measure].meta) : theory.Rational{4, 4}
		at_bar_end := theory.rational_cmp(dm.end_beat, end_cap) >= 0
		for other in all_marks {
			if theory.dynamic_is_spanner(other.kind) || abs(other.dy - dm.dy) > 1.25 {
				continue
			}
			same_end :=
				other.start_measure == dm.end_measure &&
				theory.rational_cmp(other.start_beat, dm.end_beat) == 0
			next_bar_downbeat :=
				at_bar_end &&
				dm.end_measure + 1 < sys.end_measure &&
				other.start_measure == dm.end_measure + 1 &&
				other.start_beat.num == 0
			if same_end {
				other_base := staff_beat_to_world_x(
					s,
					layout,
					music_atlas,
					part_idx,
					staff_idx,
					sys_idx,
					other.start_measure,
					other.start_beat,
					false,
				)
				other_cx := other_base + other.start_dx * space
				base_x1 = min(
					base_x1,
					other_cx -
					point_dynamic_half_width(music_atlas, other.kind, dyn_em, space) -
					space * 0.55,
				)
				break
			}
			if next_bar_downbeat {
				next_base := staff_beat_to_world_x(
					s,
					layout,
					music_atlas,
					part_idx,
					staff_idx,
					sys_idx,
					other.start_measure,
					other.start_beat,
					false,
				)
				next_cx := next_base + other.start_dx * space
				base_x1 = min(
					base_x1,
					next_cx -
					point_dynamic_half_width(music_atlas, other.kind, dyn_em, space) -
					space * 0.65,
				)
				break
			}
		}
	}
	else {
		base_x1 = sys_right_x - space * 0.55
	}

	if base_x1 <= base_x0 + space * 0.8 {
		base_x1 = base_x0 + space * 1.4
	}

	x0 := starts_on_sys ? (base_x0 + dm.start_dx * space) : base_x0
	x1 := ends_on_sys ? (base_x1 + dm.end_dx * space) : base_x1
	if x1 < x0 + space * 1.1 {
		x1 = x0 + space * 1.1
	}

	return Dynamic_Sys_Geometry {
		visible = true,
		starts_on_sys = starts_on_sys,
		ends_on_sys = ends_on_sys,
		base_x0 = base_x0,
		base_x1 = base_x1,
		base_cy = base_cy,
		x0 = x0,
		x1 = x1,
		cy = cy,
		half_w = (x1 - x0) * 0.5,
		handle_y = cy,
		min_y = min_y,
		max_y = max_y,
	}
}

compute_ribbon_arch_and_peak :: proc(
	x0, y0, x1, y1: f32,
	default_above: bool,
	default_arch_h: f32,
	arch_offset_sp: f32,
	space, min_arch_pt, max_arch_pt: f32,
) -> (
	eff_above: bool,
	eff_arch_h: f32,
	peak_x, peak_y: f32,
	down_nx, down_ny: f32,
	min_delta_pt, max_delta_pt: f32,
) {
	dx := x1 - x0
	dy := y1 - y0
	span := math.sqrt_f32(dx * dx + dy * dy)
	if span <= 0.001 {
		down_nx = 0.0
		down_ny = 1.0
	}
	else {
		down_nx = -dy / span
		down_ny = dx / span
	}
	default_signed := default_above ? (-default_arch_h) : default_arch_h
	signed_pt := clamp(default_signed + arch_offset_sp * space, -max_arch_pt, max_arch_pt)
	if signed_pt <= 0.0 {
		eff_above = true
		eff_arch_h = max(min_arch_pt, -signed_pt)
	}
	else {
		eff_above = false
		eff_arch_h = max(min_arch_pt, signed_pt)
	}
	out_nx := eff_above ? (-down_nx) : down_nx
	out_ny := eff_above ? (-down_ny) : down_ny
	mid_x := (x0 + x1) * 0.5
	mid_y := (y0 + y1) * 0.5
	peak_x = mid_x + out_nx * eff_arch_h
	peak_y = mid_y + out_ny * eff_arch_h
	min_delta_pt = -max_arch_pt - default_signed
	max_delta_pt = max_arch_pt - default_signed
	return
}

compute_phrase_system_geometry :: proc(
	s: ^Score,
	layout: ^Score_Layout,
	music_atlas: ^layer.Glyph_Atlas,
	part_idx, staff_idx, sys_idx: int,
	staff_y: f32,
	pm: theory.Phrase_Mark,
) -> Phrase_Sys_Geometry {
	if pm.kind == .None ||
	   sys_idx < 0 ||
	   sys_idx >= layout.system_count ||
	   part_idx < 0 ||
	   part_idx >= len(s.parts) ||
	   staff_idx < 0 ||
	   staff_idx >= len(s.parts[part_idx].staves) {
		return {}
	}
	sys := layout.systems[sys_idx]
	if pm.end_measure < sys.start_measure || pm.start_measure >= sys.end_measure {
		return {}
	}

	space := layout.space
	em_size := space * 4.0
	staff := &s.parts[part_idx].staves[staff_idx]
	top_center_y := staff_y + layout.line_thick * 0.5
	half_space := space * 0.5
	starts_on_sys := pm.start_measure >= sys.start_measure
	ends_on_sys := pm.end_measure < sys.end_measure
	sys_right_x := sys.x + sys.staff_w

	anchors: [MAX_PHRASE_ANCHORS]Phrase_Note_Anchor
	anchor_cnt := 0
	stem_up_votes := 0
	stem_down_votes := 0
	highest_y := staff_y + layout.staff_h * 0.5
	lowest_y := staff_y + layout.staff_h * 0.5
	spans: [MAX_VOICE_ENTRIES]Entry_Span
	beam_stems: [MAX_VOICE_ENTRIES]Entry_Beam_Stem
	beam_segs: [MAX_BEAM_SEGMENTS]Beam_Segment

	m0 := max(sys.start_measure, pm.start_measure)
	m1 := min(sys.end_measure - 1, pm.end_measure, len(staff.measures) - 1)
	for m_idx in m0 ..= m1 {
		sm := &staff.measures[m_idx]
		if len(sm.voices) == 0 || len(sm.voices[0].entries) == 0 {
			continue
		}
		mf := compute_staff_measure_frame(
			s,
			layout,
			music_atlas,
			part_idx,
			staff_idx,
			sys_idx,
			m_idx,
		)
		entries := sm.voices[0].entries[:]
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
		compute_voice_beams(
			entries[:span_n],
			spans[:span_n],
			sm.meta.time_sig,
			staff.clef,
			top_center_y,
			space,
			mf.d_to_written,
			mf.c_to_written,
			music_atlas,
			beam_stems[:span_n],
			beam_segs[:],
		)
		cur_off := theory.Rational{0, 1}
		for e_idx in 0 ..< span_n {
			entry := &entries[e_idx]
			if entry.is_grace {
				continue
			}
			if len(entry.notes) > 0 &&
			   compare_dynamic_pos(m_idx, cur_off, pm.start_measure, pm.start_beat) >= 0 &&
			   compare_dynamic_pos(m_idx, cur_off, pm.end_measure, pm.end_beat) <= 0 {
				min_step := max(int)
				max_step := min(int)
				for note in entry.notes {
					wp := theory.transpose_pitch(note.pitch, mf.d_to_written, mf.c_to_written)
					st := theory.pitch_to_staff_step(wp, staff.clef)
					min_step = min(min_step, st)
					max_step = max(max_step, st)
				}
				kind, _ := theory.classify_duration(entry.duration)
				head_w := max(
					space * 1.1,
					layer.glyph_advance(music_atlas, theory.notehead_glyph(kind), em_size),
				)
				eff_stem_up := (max_step - 4) > (4 - min_step)
				if kind != .Whole {
					if beam_stems[e_idx].beamed {
						eff_stem_up = beam_stems[e_idx].stem_up
					}
					else {
						eff_stem_up, _, _, _, _ = layer.stem_geometry(
							min_step,
							max_step,
							0.0,
							head_w,
							top_center_y,
							space,
						)
					}
				}
				if eff_stem_up {
					stem_up_votes += 1
				}
				else {
					stem_down_votes += 1
				}
				ny_top := top_center_y + f32(min_step) * half_space
				ny_bot := top_center_y + f32(max_step) * half_space
				if anchor_cnt == 0 {
					highest_y = ny_top
					lowest_y = ny_bot
				}
				else {
					highest_y = min(highest_y, ny_top)
					lowest_y = max(lowest_y, ny_bot)
				}
				if anchor_cnt < MAX_PHRASE_ANCHORS {
					anchors[anchor_cnt] = Phrase_Note_Anchor {
						cx      = spans[e_idx].cx,
						head_w  = head_w,
						top_y   = ny_top,
						bot_y   = ny_bot,
						mid_y   = (ny_top + ny_bot) * 0.5,
						stem_up = eff_stem_up,
					}
					anchor_cnt += 1
				}
			}
			cur_off = theory.rational_add(cur_off, entry.duration)
		}
	}

	above := true
	switch pm.kind {
	case .None:
		return {}
	case .Slur_Above, .Portamento:
		above = true
	case .Slur_Below:
		above = false
	case .Slur:
		// Standard engraving: curve opposite uniform stems; curve above when stem directions mix
		if stem_up_votes > 0 && stem_down_votes == 0 {
			above = false
		}
		else {
			above = true
		}
	}

	base_x0: f32
	base_y0: f32
	if starts_on_sys {
		if anchor_cnt > 0 {
			a0 := anchors[0]
			base_x0 = a0.cx + space * 0.10
			if pm.kind == .Portamento {
				base_y0 = a0.mid_y
			}
			else if above {
				clear_y := a0.top_y - (a0.stem_up ? space * 1.35 : space * 0.85)
				base_y0 = min(staff_y - space * 0.35, clear_y)
			}
			else {
				clear_y := a0.bot_y + (!a0.stem_up ? space * 1.35 : space * 0.85)
				base_y0 = max(staff_y + layout.staff_h + space * 0.35, clear_y)
			}
		}
		else {
			base_x0 = staff_beat_to_world_x(
				s,
				layout,
				music_atlas,
				part_idx,
				staff_idx,
				sys_idx,
				pm.start_measure,
				pm.start_beat,
				false,
			)
			base_y0 = above ? (staff_y - space * 0.65) : (staff_y + layout.staff_h + space * 0.65)
		}
	}
	else {
		base_x0 = sys.music_x0 + space * 0.45
		base_y0 =
			above ? min(staff_y - space * 0.55, highest_y - space * 0.85) : max(staff_y + layout.staff_h + space * 0.55, lowest_y + space * 0.85)
	}

	base_x1: f32
	base_y1: f32
	if ends_on_sys {
		if anchor_cnt >= 2 || (!starts_on_sys && anchor_cnt >= 1) {
			a1 := anchors[anchor_cnt - 1]
			base_x1 = a1.cx - space * 0.08
			if pm.kind == .Portamento {
				base_y1 = a1.mid_y
			}
			else if above {
				clear_y := a1.top_y - (a1.stem_up ? space * 1.35 : space * 0.85)
				base_y1 = min(staff_y - space * 0.35, clear_y)
			}
			else {
				clear_y := a1.bot_y + (!a1.stem_up ? space * 1.35 : space * 0.85)
				base_y1 = max(staff_y + layout.staff_h + space * 0.35, clear_y)
			}
		}
		else {
			base_x1 = staff_beat_to_world_x(
				s,
				layout,
				music_atlas,
				part_idx,
				staff_idx,
				sys_idx,
				pm.end_measure,
				pm.end_beat,
				true,
			)
			base_y1 = base_y0
		}
	}
	else {
		base_x1 = sys_right_x - space * 0.55
		base_y1 =
			above ? min(staff_y - space * 0.55, highest_y - space * 0.85) : max(staff_y + layout.staff_h + space * 0.55, lowest_y + space * 0.85)
	}

	if base_x1 <= base_x0 + space * 0.9 {
		base_x1 = base_x0 + space * 1.6
	}

	min_y := staff_y - space * 7.5
	max_y := staff_y + layout.staff_h + space * 7.5
	dy_pt := pm.dy * space
	x0 := starts_on_sys ? (base_x0 + pm.start_dx * space) : base_x0
	x1 := ends_on_sys ? (base_x1 + pm.end_dx * space) : base_x1
	if x1 < x0 + space * 1.1 {
		x1 = x0 + space * 1.1
	}
	y0 := clamp(base_y0 + dy_pt, min_y, max_y)
	y1 := clamp(base_y1 + dy_pt, min_y, max_y)

	span_x := x1 - x0
	default_arch_h := clamp(space * 0.85 + span_x * 0.055, space * 0.90, space * 2.75)
	if anchor_cnt > 0 && pm.kind != .Portamento {
		mid_y := (y0 + y1) * 0.5
		if above {
			need := (mid_y - (highest_y + dy_pt - space * 0.75))
			if need > default_arch_h {
				default_arch_h = min(space * 3.8, need)
			}
		}
		else {
			need := ((lowest_y + dy_pt + space * 0.75) - mid_y)
			if need > default_arch_h {
				default_arch_h = min(space * 3.8, need)
			}
		}
	}

	eff_above := above
	eff_arch_h := default_arch_h
	peak_x := (x0 + x1) * 0.5
	peak_y := (y0 + y1) * 0.5
	down_nx: f32 = 0.0
	down_ny: f32 = 1.0
	min_arch_d: f32 = 0.0
	max_arch_d: f32 = 0.0
	if pm.kind != .Portamento {
		mid_thick := max(0.95, space * 0.24)
		eff_above, eff_arch_h, peak_x, peak_y, down_nx, down_ny, min_arch_d, max_arch_d =
			compute_ribbon_arch_and_peak(
				x0,
				y0,
				x1,
				y1,
				above,
				default_arch_h,
				pm.arch,
				space,
				mid_thick * 0.55,
				space * 8.0,
			)
	}

	pg := Phrase_Sys_Geometry {
		visible           = true,
		starts_on_sys     = starts_on_sys,
		ends_on_sys       = ends_on_sys,
		above             = eff_above,
		default_above     = above,
		is_portamento     = pm.kind == .Portamento,
		base_x0           = base_x0,
		base_x1           = base_x1,
		base_y0           = base_y0,
		base_y1           = base_y1,
		x0                = x0,
		y0                = y0,
		x1                = x1,
		y1                = y1,
		default_arch_h    = default_arch_h,
		arch_h            = eff_arch_h,
		peak_x            = peak_x,
		peak_y            = peak_y,
		down_nx           = down_nx,
		down_ny           = down_ny,
		min_arch_delta_pt = min_arch_d,
		max_arch_delta_pt = max_arch_d,
		min_y             = min_y,
		max_y             = max_y,
	}

	if pm.kind == .Portamento {
		if anchor_cnt >= 2 {
			for i in 0 ..< min(anchor_cnt - 1, MAX_PHRASE_PORT_SEGS) {
				a := anchors[i]
				b := anchors[i + 1]
				sx0 := a.cx + a.head_w * 0.5 + space * 0.25 + (i == 0 ? pm.start_dx * space : 0.0)
				sx1 :=
					b.cx -
					b.head_w * 0.5 -
					space * 0.25 +
					(i == anchor_cnt - 2 ? pm.end_dx * space : 0.0)
				if sx1 > sx0 + space * 0.35 {
					pg.port_segs[pg.port_seg_cnt] = Phrase_Port_Seg {
						x0 = sx0,
						y0 = a.mid_y + dy_pt,
						x1 = sx1,
						y1 = b.mid_y + dy_pt,
					}
					pg.port_seg_cnt += 1
				}
			}
		}
		if pg.port_seg_cnt == 0 {
			pg.port_segs[0] = Phrase_Port_Seg {
				x0 = x0 + space * 0.35,
				y0 = y0,
				x1 = max(x0 + space * 0.95, x1 - space * 0.35),
				y1 = y1,
			}
			pg.port_seg_cnt = 1
		}
	}

	return pg
}

collect_voice_measure_tie_arcs :: proc(
	s: ^Score,
	layout: ^Score_Layout,
	atlas: ^layer.Glyph_Atlas,
	part_idx, staff_idx, sys_idx, m_idx, v_idx: int,
	mf: Staff_Measure_Frame,
	spans: []Entry_Span,
	beam_stems: []Entry_Beam_Stem,
	top_center_y: f32,
	out_arcs: []Tie_Arc_Geometry,
) -> int {
	staff := &s.parts[part_idx].staves[staff_idx]
	entries := staff.measures[m_idx].voices[v_idx].entries[:]
	span_n := min(len(entries), len(spans), len(beam_stems))
	if span_n <= 0 || len(out_arcs) == 0 {
		return 0
	}
	sys := layout.systems[sys_idx]
	sys_right_x := sys.x + sys.staff_w
	space := layout.space
	em_size := space * 4.0
	half_space := space * 0.5
	mid_thick := max(0.92, space * 0.22)
	min_arch_pt := mid_thick * 0.55
	max_arch_pt := space * 5.0

	has_next_bar_spans := false
	next_mf: Staff_Measure_Frame
	next_spans: [MAX_VOICE_ENTRIES]Entry_Span
	next_beam_stems: [MAX_VOICE_ENTRIES]Entry_Beam_Stem
	next_beam_segs: [MAX_BEAM_SEGMENTS]Beam_Segment
	next_span_n := 0

	arc_cnt := 0
	for e_idx in 0 ..< span_n {
		entry := &entries[e_idx]
		note_cnt := len(entry.notes)
		if note_cnt == 0 {
			continue
		}
		any_tie := false
		for note in entry.notes {
			if note.tie_start || note.tie_end {
				any_tie = true
				break
			}
		}
		if !any_tie {
			continue
		}

		cx := spans[e_idx].cx
		e_scale := layer.entry_scale(entry.is_grace)
		eff_sp := space * e_scale
		_, dots := theory.classify_duration(entry.duration)
		cl := layer.compute_entry_chord_layout(
			atlas,
			entry,
			staff.clef,
			nil,
			cx,
			top_center_y,
			space,
			mf.d_to_written,
			mf.c_to_written,
			beam_stems[e_idx].beamed,
			beam_stems[e_idx].stem_up,
		)
		head_w := max(eff_sp * 1.1, cl.head_w)
		dot_extra := dots > 0 ? (layer.augmentation_dots_span(dots, eff_sp) * 0.45) : 0.0
		eff_stem_up := cl.stem_up

		skip_g := !entry.is_grace
		next_m, next_e, next_entry, has_next := next_voice_entry_coords(
			staff,
			v_idx,
			m_idx,
			e_idx,
			skip_g,
		)
		prev_m, prev_e, prev_entry, has_prev := prev_voice_entry_coords(
			staff,
			v_idx,
			m_idx,
			e_idx,
			skip_g,
		)

		for note, n_idx in entry.notes {
			wp := theory.transpose_pitch(note.pitch, mf.d_to_written, mf.c_to_written)
			st := theory.pitch_to_staff_step(wp, staff.clef)
			cy := top_center_y + f32(st) * half_space
			note_cx := n_idx < cl.note_count ? cl.notes[n_idx].note_cx : cx
			default_above := note_cnt == 1 ? (!eff_stem_up) : (n_idx * 2 >= note_cnt)

			if note.tie_start && arc_cnt < len(out_arcs) {
				matched_next := false
				matched_next_n_idx := 0
				if has_next && len(next_entry.notes) > 0 {
					for nn, nn_i in next_entry.notes {
						if nn.pitch == note.pitch && nn.tie_end {
							matched_next = true
							matched_next_n_idx = nn_i
							break
						}
					}
				}
				x0 := note_cx + head_w * 0.38 + dot_extra
				x1 := x0 + space * 2.0
				if matched_next && next_m < sys.end_measure {
					next_cx := x1
					next_hw := head_w
					if next_m == m_idx && next_e < span_n {
						ncl := layer.compute_entry_chord_layout(
							atlas,
							&entries[next_e],
							staff.clef,
							nil,
							spans[next_e].cx,
							top_center_y,
							space,
							mf.d_to_written,
							mf.c_to_written,
							beam_stems[next_e].beamed,
							beam_stems[next_e].stem_up,
						)
						next_cx =
							matched_next_n_idx < ncl.note_count ? ncl.notes[matched_next_n_idx].note_cx : spans[next_e].cx
						n_scale := layer.entry_scale(entries[next_e].is_grace)
						next_hw = max(space * n_scale * 1.1, ncl.head_w)
					}
					else if next_m == m_idx + 1 && next_m < len(staff.measures) {
						if !has_next_bar_spans {
							next_mf = compute_staff_measure_frame(
								s,
								layout,
								atlas,
								part_idx,
								staff_idx,
								sys_idx,
								next_m,
							)
							if v_idx < len(staff.measures[next_m].voices) {
								next_entries := staff.measures[next_m].voices[v_idx].entries[:]
								next_span_n = compute_voice_entry_spans(
									next_entries,
									next_mf.notes_x0,
									next_mf.usable_w,
									space,
									next_mf.cap,
									staff.clef,
									next_mf.written_key,
									next_mf.d_to_written,
									next_mf.c_to_written,
									atlas,
									next_spans[:],
								)
								compute_voice_beams(
									next_entries[:next_span_n],
									next_spans[:next_span_n],
									staff.measures[next_m].meta.time_sig,
									staff.clef,
									top_center_y,
									space,
									next_mf.d_to_written,
									next_mf.c_to_written,
									atlas,
									next_beam_stems[:next_span_n],
									next_beam_segs[:],
								)
							}
							has_next_bar_spans = true
						}
						if next_e < next_span_n {
							ncl := layer.compute_entry_chord_layout(
								atlas,
								next_entry,
								staff.clef,
								nil,
								next_spans[next_e].cx,
								top_center_y,
								space,
								next_mf.d_to_written,
								next_mf.c_to_written,
								next_beam_stems[next_e].beamed,
								next_beam_stems[next_e].stem_up,
							)
							next_cx =
								matched_next_n_idx < ncl.note_count ? ncl.notes[matched_next_n_idx].note_cx : next_spans[next_e].cx
							n_scale := layer.entry_scale(next_entry.is_grace)
							next_hw = max(space * n_scale * 1.1, ncl.head_w)
						}
					}
					x1 = next_cx - next_hw * 0.38
					if x1 <= x0 + space * 0.55 {
						x0 = note_cx + head_w * 0.18
						x1 = max(x0 + space * 0.65, next_cx - next_hw * 0.18)
					}
				}
				else if matched_next && next_m >= sys.end_measure {
					x1 = max(x0 + space * 1.35, sys_right_x - space * 0.42)
				}
				default_arch := clamp(space * 0.46 + (x1 - x0) * 0.045, space * 0.50, space * 1.65)
				default_signed := default_above ? (-default_arch) : default_arch
				pre_above := (default_signed + note.tie_arch * space) <= 0.0
				tie_y := cy + (pre_above ? (-space * 0.48) : (space * 0.48))
				eff_above, eff_arch, peak_x, peak_y, d_nx, d_ny, min_d, max_d :=
					compute_ribbon_arch_and_peak(
						x0,
						tie_y,
						x1,
						tie_y,
						default_above,
						default_arch,
						note.tie_arch,
						space,
						min_arch_pt,
						max_arch_pt,
					)
				out_arcs[arc_cnt] = Tie_Arc_Geometry {
					part_idx          = part_idx,
					staff_idx         = staff_idx,
					sys_idx           = sys_idx,
					measure_idx       = m_idx,
					voice_idx         = v_idx,
					entry_idx         = e_idx,
					note_idx          = n_idx,
					x0                = x0,
					y0                = tie_y,
					x1                = x1,
					y1                = tie_y,
					above             = eff_above,
					arch_h            = eff_arch,
					peak_x            = peak_x,
					peak_y            = peak_y,
					down_nx           = d_nx,
					down_ny           = d_ny,
					min_arch_delta_pt = min_d,
					max_arch_delta_pt = max_d,
					is_custom         = abs(note.tie_arch) >= 0.0005,
				}
				arc_cnt += 1
			}

			if note.tie_end && arc_cnt < len(out_arcs) {
				matched_prev := false
				prev_n_idx := 0
				if has_prev && len(prev_entry.notes) > 0 {
					for pn, pn_i in prev_entry.notes {
						if pn.pitch == note.pitch && pn.tie_start {
							matched_prev = true
							prev_n_idx = pn_i
							break
						}
					}
				}
				// Draw incoming tie stub only if the tie originated on the previous system (or has no predecessor)
				if !matched_prev || prev_m < sys.start_measure {
					x1 := note_cx - head_w * 0.38
					x0 :=
						(matched_prev && prev_m < sys.start_measure) ? min(x1 - space * 1.4, mf.notes_x0 - space * 0.30) : (x1 - space * 1.8)
					owner_m := matched_prev ? prev_m : m_idx
					owner_e := matched_prev ? prev_e : e_idx
					owner_n := matched_prev ? prev_n_idx : n_idx
					arch_sp := matched_prev ? prev_entry.notes[prev_n_idx].tie_arch : note.tie_arch
					default_arch := clamp(
						space * 0.46 + (x1 - x0) * 0.045,
						space * 0.50,
						space * 1.35,
					)
					default_signed := default_above ? (-default_arch) : default_arch
					pre_above := (default_signed + arch_sp * space) <= 0.0
					tie_y := cy + (pre_above ? (-space * 0.48) : (space * 0.48))
					eff_above, eff_arch, peak_x, peak_y, d_nx, d_ny, min_d, max_d :=
						compute_ribbon_arch_and_peak(
							x0,
							tie_y,
							x1,
							tie_y,
							default_above,
							default_arch,
							arch_sp,
							space,
							min_arch_pt,
							max_arch_pt,
						)
					out_arcs[arc_cnt] = Tie_Arc_Geometry {
						part_idx          = part_idx,
						staff_idx         = staff_idx,
						sys_idx           = sys_idx,
						measure_idx       = owner_m,
						voice_idx         = v_idx,
						entry_idx         = owner_e,
						note_idx          = owner_n,
						x0                = x0,
						y0                = tie_y,
						x1                = x1,
						y1                = tie_y,
						above             = eff_above,
						arch_h            = eff_arch,
						peak_x            = peak_x,
						peak_y            = peak_y,
						down_nx           = d_nx,
						down_ny           = d_ny,
						min_arch_delta_pt = min_d,
						max_arch_delta_pt = max_d,
						is_custom         = abs(arch_sp) >= 0.0005,
					}
					arc_cnt += 1
				}
			}
		}
	}
	return arc_cnt
}

compute_note_accidental_geometry :: proc(
	atlas: ^layer.Glyph_Atlas,
	entry: ^theory.Entry,
	note_idx: int,
	clef: theory.Clef,
	shows_acc: bool,
	cx, top_center_y, space: f32,
	d_to_written, c_to_written: int,
	bar_x, bar_w: f32,
	cl_override: ^layer.Entry_Chord_Layout = nil,
) -> Text_Element_Geometry {
	if !shows_acc || entry == nil || note_idx < 0 || note_idx >= len(entry.notes) {
		return {}
	}
	note := entry.notes[note_idx]
	disp_p := theory.transpose_pitch(note.pitch, d_to_written, c_to_written)
	e_scale := layer.entry_scale(entry.is_grace)
	eff_space := space * e_scale
	em_size := eff_space * 4.0
	acc_cp := theory.accidental_glyph(disp_p.alter)
	acc_w := max(eff_space * 0.72, layer.glyph_advance(atlas, acc_cp, em_size))
	st := theory.pitch_to_staff_step(disp_p, clef)

	base_x: f32
	if cl_override != nil &&
	   note_idx < cl_override.note_count &&
	   cl_override.notes[note_idx].shows_acc {
		base_x = cl_override.notes[note_idx].acc_base_x
	}
	else {
		local_cl := layer.compute_entry_chord_layout(
			atlas,
			entry,
			clef,
			nil,
			cx,
			top_center_y,
			space,
			d_to_written,
			c_to_written,
		)
		raw_aw := layer.glyph_advance(atlas, acc_cp, em_size)
		eff_aw :=
			raw_aw > 0.0 ? raw_aw : (abs(disp_p.alter) >= 2 ? eff_space * 1.42 : eff_space * 0.92)
		base_x = local_cl.min_head_x - eff_aw - eff_space * 0.25
	}
	base_y := top_center_y + f32(st) * (space * 0.5)
	off := note.acc_offset
	draw_x := base_x + off.x * space
	draw_y := base_y + off.y * space

	bx := draw_x
	bw := acc_w
	by := draw_y - space * 0.95
	bh := space * 1.90
	if atlas != nil {
		if g, has_g := atlas.glyphs[acc_cp]; has_g && g.x1 > g.x0 && g.y1 > g.y0 {
			bx = draw_x + g.x0 * em_size
			bw = max(space * 0.55, (g.x1 - g.x0) * em_size)
			by = draw_y + g.y0 * em_size
			bh = max(space * 0.85, (g.y1 - g.y0) * em_size)
		}
	}
	box := layer.Rect {
		x = bx,
		y = by,
		w = bw,
		h = bh,
	}
	handle_x := box.x - space * 0.52
	handle_y := box.y + box.h * 0.5
	min_dx := min(-space * 8.0, (bar_x - space * 1.5) - base_x)
	max_dx := max(space * 6.0, (bar_x + bar_w) - base_x)
	min_dy := -space * 8.0
	max_dy := space * 8.0
	return Text_Element_Geometry {
		visible  = true,
		base_x   = base_x,
		base_y   = base_y,
		draw_x   = draw_x,
		draw_y   = draw_y,
		box      = box,
		handle_x = handle_x,
		handle_y = handle_y,
		min_dx   = min_dx,
		max_dx   = max_dx,
		min_dy   = min_dy,
		max_dy   = max_dy,
	}
}

compute_entry_articulation_geometry :: proc(
	atlas: ^layer.Glyph_Atlas,
	entry: ^theory.Entry,
	clef: theory.Clef,
	cx, top_center_y, space: f32,
	d_to_written, c_to_written: int,
	beam_stem: Entry_Beam_Stem,
	bar_x, bar_w: f32,
) -> Text_Element_Geometry {
	if entry == nil || len(entry.notes) == 0 || entry.articulation == .None {
		return {}
	}
	min_step := max(int)
	max_step := min(int)
	for note in entry.notes {
		disp_p := theory.transpose_pitch(note.pitch, d_to_written, c_to_written)
		st := theory.pitch_to_staff_step(disp_p, clef)
		if st < min_step {min_step = st}
		if st > max_step {max_step = st}
	}
	e_scale := layer.entry_scale(entry.is_grace)
	eff_space := space * e_scale
	kind, _ := theory.classify_duration(entry.duration)
	eff_stem_up := entry.is_grace ? true : ((max_step - 4) > (4 - min_step))
	if kind != .Whole {
		if beam_stem.beamed {
			eff_stem_up = beam_stem.stem_up
		}
		else {
			eff_stem_up, _, _, _, _ = layer.stem_geometry(
				min_step,
				max_step,
				0.0,
				eff_space,
				top_center_y,
				space,
				entry.is_grace,
			)
		}
	}
	em_size := eff_space * 4.0
	cp, ox, oy, top_y, bot_y, ok := layer.articulation_placement(
		atlas,
		entry.articulation,
		min_step,
		max_step,
		eff_stem_up,
		cx,
		top_center_y,
		space,
		em_size,
	)
	if !ok {
		return {}
	}
	off := entry.artic_offset
	dx_pt := off.x * space
	dy_pt := off.y * space
	draw_x := ox + dx_pt
	draw_y := oy + dy_pt

	art_w := max(
		space * 0.80,
		atlas != nil ? layer.glyph_advance(atlas, cp, em_size) : space * 0.90,
	)
	bx := cx + dx_pt - art_w * 0.5
	bw := art_w
	by := top_y + dy_pt
	bh := max(space * 0.55, bot_y - top_y)
	if atlas != nil {
		if g, has_g := atlas.glyphs[cp]; has_g && g.x1 > g.x0 && g.y1 > g.y0 {
			bx = draw_x + g.x0 * em_size
			bw = max(space * 0.55, (g.x1 - g.x0) * em_size)
			by = draw_y + g.y0 * em_size
			bh = max(space * 0.50, (g.y1 - g.y0) * em_size)
		}
	}
	box := layer.Rect {
		x = bx,
		y = by,
		w = bw,
		h = bh,
	}
	above := !eff_stem_up
	handle_x := above ? (box.x + box.w + space * 0.52) : (box.x + box.w * 0.5)
	handle_y := above ? (box.y + box.h * 0.5) : (box.y + box.h + space * 0.52)
	min_dx := min(-space * 8.0, (bar_x - space * 1.5) - ox)
	max_dx := max(space * 8.0, (bar_x + bar_w + space * 1.5) - ox)
	min_dy := -space * 10.0
	max_dy := space * 10.0
	return Text_Element_Geometry {
		visible  = true,
		base_x   = ox,
		base_y   = oy,
		draw_x   = draw_x,
		draw_y   = draw_y,
		box      = box,
		handle_x = handle_x,
		handle_y = handle_y,
		min_dx   = min_dx,
		max_dx   = max_dx,
		min_dy   = min_dy,
		max_dy   = max_dy,
	}
}

compute_note_mark_layout_geometry :: proc(
	s: ^Score,
	layout: ^Score_Layout,
	atlas: ^layer.Glyph_Atlas,
	target: Layout_Target,
) -> Text_Element_Geometry {
	entry_ptr, entry_ok := lookup_entry(
		s,
		target.part_idx,
		target.staff_idx,
		target.measure_idx,
		target.voice_idx,
		target.entry_idx,
	)
	if !entry_ok || len(entry_ptr.notes) == 0 {
		return {}
	}
	sys_idx, sys_ok := find_system_index_for_measure(layout, target.measure_idx)
	if !sys_ok {
		return {}
	}
	flat_s, flat_ok := staff_flat_index(s, target.part_idx, target.staff_idx)
	if !flat_ok {
		return {}
	}
	space := layout.space
	staff_y := staff_y_in_system(layout, sys_idx, flat_s)
	top_center_y := staff_y + layout.line_thick * 0.5
	staff := &s.parts[target.part_idx].staves[target.staff_idx]
	sm := &staff.measures[target.measure_idx]
	voice := &sm.voices[target.voice_idx]
	mf := compute_staff_measure_frame(
		s,
		layout,
		atlas,
		target.part_idx,
		target.staff_idx,
		sys_idx,
		target.measure_idx,
	)
	spans: [MAX_VOICE_ENTRIES]Entry_Span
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
	if target.entry_idx >= span_n {
		return {}
	}
	cx := spans[target.entry_idx].cx
	beam_stems: [MAX_VOICE_ENTRIES]Entry_Beam_Stem
	beam_segs: [MAX_BEAM_SEGMENTS]Beam_Segment
	compute_voice_beams(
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
	if target.kind == .Accidental {
		if target.note_idx < 0 || target.note_idx >= len(entry_ptr.notes) {
			return {}
		}
		bar_acc := theory.accidental_state_before(
			mf.written_key,
			voice.entries[:],
			target.entry_idx,
			mf.d_to_written,
			mf.c_to_written,
		)
		bs := beam_stems[target.entry_idx]
		cl := layer.compute_entry_chord_layout(
			atlas,
			entry_ptr,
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
		shows_acc :=
			target.note_idx < cl.note_count ? cl.notes[target.note_idx].shows_acc : false
		return compute_note_accidental_geometry(
			atlas,
			entry_ptr,
			target.note_idx,
			staff.clef,
			shows_acc,
			cx,
			top_center_y,
			space,
			mf.d_to_written,
			mf.c_to_written,
			mf.bar_x,
			mf.bar_w,
			&cl,
		)
	}
	if target.kind == .Articulation_Mark {
		return compute_entry_articulation_geometry(
			atlas,
			entry_ptr,
			staff.clef,
			cx,
			top_center_y,
			space,
			mf.d_to_written,
			mf.c_to_written,
			beam_stems[target.entry_idx],
			mf.bar_x,
			mf.bar_w,
		)
	}
	return {}
}
