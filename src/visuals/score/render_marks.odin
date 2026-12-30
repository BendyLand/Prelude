package score

import "../layer"
import "../theory"
import "core:fmt"

@(private)
draw_dynamic_mark_on_system :: proc(
	l: ^layer.Layer,
	s: ^Score,
	layout: ^Score_Layout,
	fonts: ^layer.Fonts,
	part_idx, staff_idx, sys_idx: int,
	staff_y: f32,
	dm: theory.Dynamic_Mark,
	all_marks: []theory.Dynamic_Mark,
	color: [4]f32,
) {
	music_atlas := &fonts.music
	italic_atlas := &fonts.italic
	dg := compute_dynamic_system_geometry(
		s,
		layout,
		music_atlas,
		part_idx,
		staff_idx,
		sys_idx,
		staff_y,
		dm,
		all_marks,
	)
	if !dg.visible {
		return
	}

	space := layout.space
	dyn_em := space * 3.55
	italic_em := space * 1.92
	sys := layout.systems[sys_idx]

	if !theory.dynamic_is_spanner(dm.kind) {
		if cp, ok := theory.dynamic_glyph(dm.kind); ok {
			gw := layer.glyph_advance(music_atlas, cp, dyn_em)
			layer.draw_glyph(
				l,
				music_atlas,
				cp,
				dg.x0 - gw * 0.5,
				dg.cy + space * 0.35,
				dyn_em,
				color,
			)
		}
		return
	}

	if theory.dynamic_is_hairpin(dm.kind) {
		half_open := space * 0.66
		hair_thick := max(0.75, space * 0.145)
		if dm.kind == .Hairpin_Cresc {
			l_open := dg.starts_on_sys ? f32(0.0) : half_open * 0.36
			r_open := dg.ends_on_sys ? half_open : half_open * 0.72
			layer.draw_hairpin(l, false, dg.x0, dg.x1, dg.cy, l_open, r_open, hair_thick, color)
		}
		else {
			l_open := dg.ends_on_sys ? f32(0.0) : half_open * 0.36
			r_open := dg.starts_on_sys ? half_open : half_open * 0.72
			layer.draw_hairpin(l, true, dg.x0, dg.x1, dg.cy, l_open, r_open, hair_thick, color)
		}
		return
	}

	label := theory.dynamic_written_text(dm.kind)
	if len(label) > 0 {
		dash_start_x := dg.x0
		if dg.starts_on_sys {
			tw := layer.measure_text(italic_atlas, label, italic_em)
			tx := max(sys.x, min(dg.x0, sys.music_x0) == dg.x0 ? dg.x0 : (dg.x0 - space * 0.35))
			layer.draw_text(l, italic_atlas, label, tx, dg.cy + space * 0.35, italic_em, color)
			dash_start_x = tx + tw + space * 0.55
		}
		if dg.x1 > dash_start_x + space * 0.9 {
			layer.draw_dashed_hline(
				l,
				dash_start_x,
				dg.x1,
				dg.cy + space * 0.12,
				max(0.7, space * 0.13),
				space * 0.75,
				space * 0.65,
				color,
			)
		}
	}
}

@(private)
draw_phrase_mark_on_system :: proc(
	l: ^layer.Layer,
	s: ^Score,
	layout: ^Score_Layout,
	fonts: ^layer.Fonts,
	part_idx, staff_idx, sys_idx: int,
	staff_y: f32,
	pm: theory.Phrase_Mark,
	color: [4]f32,
) {
	pg := compute_phrase_system_geometry(
		s,
		layout,
		&fonts.music,
		part_idx,
		staff_idx,
		sys_idx,
		staff_y,
		pm,
	)
	if !pg.visible {
		return
	}
	space := layout.space
	if pg.is_portamento {
		thick := max(0.85, space * 0.16)
		for i in 0 ..< pg.port_seg_cnt {
			seg := pg.port_segs[i]
			layer.draw_line(l, seg.x0, seg.y0, seg.x1, seg.y1, thick, color)
		}
		return
	}
	layer.draw_curved_ribbon(
		l,
		pg.x0,
		pg.y0,
		pg.x1,
		pg.y1,
		pg.above,
		pg.arch_h,
		max(0.32, space * 0.065),
		max(0.95, space * 0.24),
		color,
	)
}

@(private)
draw_voice_measure_ties :: proc(
	l: ^layer.Layer,
	s: ^Score,
	layout: ^Score_Layout,
	atlas: ^layer.Glyph_Atlas,
	part_idx, staff_idx, sys_idx, m_idx, v_idx: int,
	mf: Staff_Measure_Frame,
	spans: []Entry_Span,
	beam_stems: []Entry_Beam_Stem,
	top_center_y: f32,
	color: [4]f32,
) {
	space := layout.space
	tip_thick := max(0.32, space * 0.065)
	mid_thick := max(0.92, space * 0.22)
	arcs: [MAX_MEASURE_TIE_ARCS]Tie_Arc_Geometry
	arc_cnt := collect_voice_measure_tie_arcs(
		s,
		layout,
		atlas,
		part_idx,
		staff_idx,
		sys_idx,
		m_idx,
		v_idx,
		mf,
		spans,
		beam_stems,
		top_center_y,
		arcs[:],
	)
	for i in 0 ..< arc_cnt {
		arc := arcs[i]
		layer.draw_curved_ribbon(
			l,
			arc.x0,
			arc.y0,
			arc.x1,
			arc.y1,
			arc.above,
			arc.arch_h,
			tip_thick,
			mid_thick,
			color,
		)
	}
}

@(private)
draw_system_tempo_marks :: proc(
	l: ^layer.Layer,
	s: ^Score,
	layout: ^Score_Layout,
	fonts: ^layer.Fonts,
	sys_idx: int,
	color: [4]f32,
) {
	sys := layout.systems[sys_idx]
	space := layout.space
	music_atlas := &fonts.music
	text_atlas := &fonts.text
	text_em := max(8.5, space * 1.65)
	note_em := space * 2.75

	for m_idx in sys.start_measure ..< min(sys.end_measure, layout.total_measures) {
		tg := compute_tempo_mark_geometry(s, layout, music_atlas, text_atlas, sys_idx, m_idx)
		if !tg.visible {
			continue
		}
		meta := measure_meta_at(s, m_idx)
		tx := tg.draw_x
		mark_y := tg.draw_y
		bpm_int := int(theory.clamp_tempo_bpm(meta.tempo_bpm) + 0.5)
		lbl_buf: [24]u8
		lbl := fmt.bprintf(lbl_buf[:], " = %d", bpm_int)

		if _, has_met := music_atlas.glyphs[theory.SMUFL_METRONOME_QUARTER_UP]; has_met {
			nw := layer.glyph_advance(music_atlas, theory.SMUFL_METRONOME_QUARTER_UP, note_em)
			layer.draw_glyph(
				l,
				music_atlas,
				theory.SMUFL_METRONOME_QUARTER_UP,
				tx,
				mark_y,
				note_em,
				color,
			)
			layer.draw_text(l, text_atlas, lbl, tx + nw, mark_y, text_em, color)
		}
		else {
			mini_sp := space * 0.58
			layer.draw_note_symbol(
				l,
				music_atlas,
				.Quarter,
				true,
				tx + mini_sp * 0.7,
				mark_y - mini_sp * 0.35,
				mini_sp,
				color,
			)
			layer.draw_text(l, text_atlas, lbl, tx + mini_sp * 1.45, mark_y, text_em, color)
		}
	}
}
