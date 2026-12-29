package score

import "../layer"
import "../theory"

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
