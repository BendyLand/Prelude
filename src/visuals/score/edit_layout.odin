package score

import "../layer"
import "../theory"

set_entry_world_x :: proc(
	s: ^Score,
	layout: ^Score_Layout,
	atlas: ^layer.Glyph_Atlas,
	part_idx, staff_idx, measure_idx, voice_idx, entry_idx: int,
	clamped_x: f32,
) -> bool {
	_, entry_ok := lookup_entry(s, part_idx, staff_idx, measure_idx, voice_idx, entry_idx)
	if !entry_ok {
		return false
	}
	sys_idx, sys_ok := find_system_index_for_measure(layout, measure_idx)
	if !sys_ok {
		return false
	}
	staff := &s.parts[part_idx].staves[staff_idx]
	sm := &staff.measures[measure_idx]
	voice := &sm.voices[voice_idx]
	mf := compute_staff_measure_frame(s, layout, atlas, part_idx, staff_idx, sys_idx, measure_idx)
	def_spans: [MAX_VOICE_ENTRIES]Entry_Span
	span_n := compute_voice_entry_spans(
		voice.entries[:],
		mf.notes_x0,
		mf.usable_w,
		layout.space,
		mf.cap,
		staff.clef,
		mf.written_key,
		mf.d_to_written,
		mf.c_to_written,
		atlas,
		def_spans[:],
		entry_idx,
	)
	if entry_idx < 0 || entry_idx >= span_n {
		return false
	}
	def_u := measure_x_to_u(mf.notes_x0, mf.usable_w, layout.space, def_spans[entry_idx].cx)
	target_u := measure_x_to_u(mf.notes_x0, mf.usable_w, layout.space, clamped_x)
	voice.entries[entry_idx].x_offset = target_u - def_u
	return true
}

apply_barline_drag :: proc(
	s: ^Score,
	layout: ^Score_Layout,
	sys_idx, measure_idx: int,
	clamped_x: f32,
) -> bool {
	if sys_idx < 0 || sys_idx >= layout.system_count {
		return false
	}
	sys := layout.systems[sys_idx]
	if measure_idx < sys.start_measure || measure_idx >= sys.end_measure {
		return false
	}
	ensure_active_weights_len(s, layout.total_measures)
	m_weights := active_measure_weights_ptr(s)
	if layout.view_mode == .Scroll {
		if measure_idx < 0 || measure_idx >= len(m_weights^) {
			return false
		}
		bx, _ := measure_x_and_w(layout, measure_idx)
		new_w := max(layout.space * 2.0, clamped_x - bx)
		m_weights[measure_idx] = clamp(new_w / max(1.0, layout.base_bar_w), 0.05, 16.0)
		return true
	}
	sys_widths := active_sys_widths_ptr(s)

	cur_w: [MAX_MEASURES]f32
	for m in sys.start_measure ..< min(sys.end_measure, MAX_MEASURES) {
		_, bw := measure_x_and_w(layout, m)
		cur_w[m] = bw
	}

	if measure_idx + 1 < sys.end_measure {
		bx, bw := measure_x_and_w(layout, measure_idx)
		_, next_w := measure_x_and_w(layout, measure_idx + 1)
		pair_right_x := bx + bw + next_w
		cur_w[measure_idx] = max(layout.space * 2.0, clamped_x - bx)
		cur_w[measure_idx + 1] = max(layout.space * 2.0, pair_right_x - clamped_x)
	}
	else {
		bx, _ := measure_x_and_w(layout, measure_idx)
		cur_w[measure_idx] = max(layout.space * 2.0, clamped_x - bx)
		new_sys_w := clamp(
			clamped_x - sys.x,
			sys.header_w + f32(sys.end_measure - sys.start_measure) * layout.space * 4.0,
			layout.staff_w,
		)
		for len(sys_widths^) <= sys_idx {
			append(sys_widths, 1.0)
		}
		sys_widths[sys_idx] = new_sys_w / layout.staff_w
	}

	total_w: f32 = 0.0
	for m in sys.start_measure ..< min(sys.end_measure, MAX_MEASURES) {
		total_w += cur_w[m]
	}
	bars_in_sys := f32(max(1, sys.end_measure - sys.start_measure))
	avg_w := total_w > 0.0 ? (total_w / bars_in_sys) : 1.0
	for m in sys.start_measure ..< min(sys.end_measure, MAX_MEASURES) {
		m_weights[m] = cur_w[m] / avg_w
	}
	return true
}

grace_cluster_rank_in_voice :: proc(entries: []theory.Entry, e_idx: int) -> int {
	if e_idx < 0 || e_idx >= len(entries) || !entries[e_idx].is_grace {
		return 0
	}
	if entries[e_idx].grace_anchor == .Prev {
		rank := 0
		k := e_idx - 1
		for k >= 0 && entries[k].is_grace && entries[k].grace_anchor == .Prev {
			rank += 1
			k -= 1
		}
		return rank
	}
	gb := voice_entry_effective_beat(entries, e_idx)
	rank := 0
	k := e_idx + 1
	for k < len(entries) &&
	    entries[k].is_grace &&
	    entries[k].grace_anchor != .Prev &&
	    theory.rational_cmp(voice_entry_effective_beat(entries, k), gb) == 0 {
		rank += 1
		k += 1
	}
	return rank
}

entry_matches_beat_peer :: proc(
	dragged_entries: []theory.Entry,
	dragged_idx: int,
	cand_entries: []theory.Entry,
	cand_idx: int,
) -> bool {
	if dragged_idx < 0 ||
	   dragged_idx >= len(dragged_entries) ||
	   cand_idx < 0 ||
	   cand_idx >= len(cand_entries) {
		return false
	}
	de := &dragged_entries[dragged_idx]
	ce := &cand_entries[cand_idx]
	if de.is_grace != ce.is_grace {
		return false
	}
	db := voice_entry_effective_beat(dragged_entries, dragged_idx)
	cb := voice_entry_effective_beat(cand_entries, cand_idx)
	if theory.rational_cmp(db, cb) != 0 {
		return false
	}
	if de.is_grace {
		if (de.grace_anchor == .Prev) != (ce.grace_anchor == .Prev) {
			return false
		}
		return(
			grace_cluster_rank_in_voice(dragged_entries, dragged_idx) ==
			grace_cluster_rank_in_voice(cand_entries, cand_idx) \
		)
	}
	return true
}

@(private = "file")
restore_note_drag_peers_baseline :: proc(s: ^Score, ld: ^Layout_Drag) {
	for i in 0 ..< ld.peer_count {
		p := ld.peers[i]
		if ep, ok := lookup_entry(
			s,
			int(p.part_idx),
			int(p.staff_idx),
			ld.target.measure_idx,
			int(p.voice_idx),
			int(p.entry_idx),
		); ok {
			ep.x_offset = p.orig_x_offset
		}
	}
}

@(private = "file")
restore_staff_spacing_drag_baseline :: proc(s: ^Score, ld: ^Layout_Drag) {
	fs := ld.target.flat_staff
	if fs <= 0 || fs >= MAX_STAVES {
		return
	}
	gaps := active_staff_gaps_ptr(s)
	if fs < len(gaps^) || has_f32_offset(ld.orig_x_offset) {
		ensure_zero_f32_slice_len(gaps, fs + 1)
		gaps[fs] = ld.orig_x_offset
	}
	clear_active_sys_staff_gaps_for_staff(s, fs)
	for sys_k in 0 ..< MAX_SYSTEMS {
		if ld.orig_has_sys_gap[sys_k] {
			set_active_sys_staff_gap_at(s, sys_k, fs, ld.orig_sys_gaps[sys_k])
		}
	}
}

begin_layout_drag :: proc(s: ^Score, target: Layout_Target) -> Layout_Drag {
	if target.kind == .None {
		return {}
	}
	ld := Layout_Drag {
		active         = true,
		target         = target,
		cur_x          = target.x,
		cur_y          = target.y,
		last_world_pos = {target.x, target.y},
		shared_min_x   = target.min_x,
		shared_max_x   = target.max_x,
	}
	if target.kind == .Note_Handle {
		if entry_ptr, ok := lookup_entry(
			s,
			target.part_idx,
			target.staff_idx,
			target.measure_idx,
			target.voice_idx,
			target.entry_idx,
		); ok {
			ld.orig_x_offset = entry_ptr.x_offset
			dragged_voice :=
				&s.parts[target.part_idx].staves[target.staff_idx].measures[target.measure_idx].voices[target.voice_idx]
			p_lo, p_hi := visible_part_range(s)
			for p_i in p_lo ..< p_hi {
				part := &s.parts[p_i]
				for &st, st_i in part.staves {
					if target.measure_idx < 0 || target.measure_idx >= len(st.measures) {
						continue
					}
					sm := &st.measures[target.measure_idx]
					for &v, v_i in sm.voices {
						for e_i in 0 ..< len(v.entries) {
							if p_i == target.part_idx &&
							   st_i == target.staff_idx &&
							   v_i == target.voice_idx &&
							   e_i == target.entry_idx {
								continue
							}
							if !entry_matches_beat_peer(
								dragged_voice.entries[:],
								target.entry_idx,
								v.entries[:],
								e_i,
							) {
								continue
							}
							if ld.peer_count < MAX_LAYOUT_SYNC_PEERS {
								ld.peers[ld.peer_count] = Layout_Note_Peer {
									part_idx      = i16(p_i),
									staff_idx     = i16(st_i),
									voice_idx     = i16(v_i),
									entry_idx     = i16(e_i),
									orig_x_offset = v.entries[e_i].x_offset,
								}
								ld.peer_count += 1
							}
						}
					}
				}
			}
		}
	}
	else if is_dynamic_layout_kind(target.kind) {
		if dm_ptr, ok := lookup_dynamic(s, target.part_idx, target.staff_idx, target.dynamic_idx);
		   ok {
			ld.orig_start_dx = dm_ptr.start_dx
			ld.orig_end_dx = dm_ptr.end_dx
			ld.orig_dy = dm_ptr.dy
		}
	}
	else if target.kind == .Phrase_Peak {
		if pm_ptr, ok := lookup_phrase(s, target.part_idx, target.staff_idx, target.phrase_idx);
		   ok {
			ld.orig_dy = pm_ptr.arch
		}
	}
	else if target.kind == .Tie_Peak {
		if _, note_ptr, ok := lookup_note(
			s,
			target.part_idx,
			target.staff_idx,
			target.measure_idx,
			target.voice_idx,
			target.entry_idx,
			target.note_idx,
		); ok {
			ld.orig_dy = note_ptr.tie_arch
		}
	}
	else if is_phrase_layout_kind(target.kind) {
		if pm_ptr, ok := lookup_phrase(s, target.part_idx, target.staff_idx, target.phrase_idx);
		   ok {
			ld.orig_start_dx = pm_ptr.start_dx
			ld.orig_end_dx = pm_ptr.end_dx
			ld.orig_dy = pm_ptr.dy
		}
	}
	else if is_text_layout_kind(target.kind) {
		if off, ok := get_text_layout_offset(s, target); ok {
			ld.orig_start_dx = off.x
			ld.orig_dy = off.y
		}
	}
	else if is_note_mark_layout_kind(target.kind) {
		if off, ok := get_note_mark_layout_offset(s, target); ok {
			ld.orig_start_dx = off.x
			ld.orig_dy = off.y
		}
	}
	else if is_page_margin_layout_kind(target.kind) {
		#partial switch target.kind {
		case .Margin_Left:
			ld.orig_x_offset = s.page.margin_left
		case .Margin_Right:
			ld.orig_x_offset = s.page.margin_right
		case .Margin_Top:
			ld.orig_dy = s.page.margin_top
		case .Margin_Bottom:
			ld.orig_dy = s.page.margin_bottom
		}
	}
	else if target.kind == .System_Pos {
		raw_sp := active_sys_y_offset_at(s, target.sys_idx)
		ld.orig_x_offset = raw_sp
		ld.orig_dy = raw_sp
	}
	else if target.kind == .Staff_Spacing {
		ld.orig_x_offset = active_staff_gap_at(s, target.flat_staff)
		for sys_k in 0 ..< MAX_SYSTEMS {
			if g, has_g := active_sys_staff_gap_at(s, sys_k, target.flat_staff); has_g {
				ld.orig_sys_gaps[sys_k] = g
				ld.orig_has_sys_gap[sys_k] = true
			}
		}
		raw_sp := effective_staff_gap_at(s, target.sys_idx, target.flat_staff)
		ld.orig_dy =
			clamp(
				DEFAULT_STAFF_GAP_SPACES + raw_sp,
				MIN_STAFF_GAP_SPACES,
				MAX_STAFF_GAP_SPACES,
			) -
			DEFAULT_STAFF_GAP_SPACES
		same_page_before := max(0, int(target.norm_y + 0.5) - 1)
		first_on_page := max(0, target.sys_idx - same_page_before)
		prev_sum: f32 = 0.0
		for sys_k in first_on_page ..< target.sys_idx {
			rk := effective_staff_gap_at(s, sys_k, target.flat_staff)
			ek :=
				clamp(
					DEFAULT_STAFF_GAP_SPACES + rk,
					MIN_STAFF_GAP_SPACES,
					MAX_STAFF_GAP_SPACES,
				) -
				DEFAULT_STAFF_GAP_SPACES
			prev_sum += ek
		}
		ld.orig_prev_page_eff_sum = prev_sum
	}
	return ld
}

update_layout_drag :: proc(
	s: ^Score,
	layout: ^Score_Layout,
	atlas: ^layer.Glyph_Atlas,
	ld: ^Layout_Drag,
	world_pos: [2]f32,
	sync_all: bool = false,
) -> bool {
	if !ld.active {
		return false
	}
	ld.sync_all = sync_all
	ld.last_world_pos = world_pos
	t := ld.target
	clamped_x := clamp(world_pos.x, t.min_x, t.max_x)
	if abs(clamped_x - t.x) > 0.05 {
		ld.moved = true
	}
	ld.cur_x = clamped_x

	if is_curve_peak_layout_kind(t.kind) {
		nx := t.norm_x
		ny := t.norm_y
		if abs(nx) < 0.001 && abs(ny) < 0.001 {
			ny = 1.0
		}
		raw_proj := (world_pos.x - t.x) * nx + (world_pos.y - t.y) * ny
		clamped_proj := clamp(raw_proj, t.min_y, t.max_y)
		if abs(clamped_proj) > 0.05 {
			ld.moved = true
		}
		ld.cur_x = t.x + nx * clamped_proj
		ld.cur_y = t.y + ny * clamped_proj
		inv_space := 1.0 / max(1.0, layout.space)
		new_arch := ld.orig_dy + clamped_proj * inv_space
		if t.kind == .Phrase_Peak {
			pm_ptr, ok := lookup_phrase(s, t.part_idx, t.staff_idx, t.phrase_idx)
			if !ok {
				return false
			}
			pm_ptr.arch = new_arch
			return true
		}
		_, note_ptr, ok := lookup_note(
			s,
			t.part_idx,
			t.staff_idx,
			t.measure_idx,
			t.voice_idx,
			t.entry_idx,
			t.note_idx,
		)
		if !ok {
			return false
		}
		note_ptr.tie_arch = new_arch
		return true
	}

	if is_dynamic_layout_kind(t.kind) {
		clamped_y := clamp(world_pos.y, t.min_y, t.max_y)
		if abs(clamped_y - t.y) > 0.05 {
			ld.moved = true
		}
		ld.cur_y = clamped_y
		dm_ptr, ok := lookup_dynamic(s, t.part_idx, t.staff_idx, t.dynamic_idx)
		if !ok {
			return false
		}
		inv_space := 1.0 / max(1.0, layout.space)
		dx_sp := (clamped_x - t.x) * inv_space
		dy_sp := (clamped_y - t.y) * inv_space
		#partial switch t.kind {
		case .Dynamic_Point, .Dynamic_Start:
			dm_ptr.start_dx = ld.orig_start_dx + dx_sp
			dm_ptr.dy = ld.orig_dy + dy_sp
		case .Dynamic_End:
			dm_ptr.end_dx = ld.orig_end_dx + dx_sp
			dm_ptr.dy = ld.orig_dy + dy_sp
		case .Dynamic_Body:
			dm_ptr.start_dx = ld.orig_start_dx + dx_sp
			dm_ptr.end_dx = ld.orig_end_dx + dx_sp
			dm_ptr.dy = ld.orig_dy + dy_sp
		}
		return true
	}

	if is_phrase_layout_kind(t.kind) {
		clamped_y := clamp(world_pos.y, t.min_y, t.max_y)
		if abs(clamped_y - t.y) > 0.05 {
			ld.moved = true
		}
		ld.cur_y = clamped_y
		pm_ptr, ok := lookup_phrase(s, t.part_idx, t.staff_idx, t.phrase_idx)
		if !ok {
			return false
		}
		inv_space := 1.0 / max(1.0, layout.space)
		dx_sp := (clamped_x - t.x) * inv_space
		dy_sp := (clamped_y - t.y) * inv_space
		#partial switch t.kind {
		case .Phrase_Start:
			pm_ptr.start_dx = ld.orig_start_dx + dx_sp
			pm_ptr.dy = ld.orig_dy + dy_sp
		case .Phrase_End:
			pm_ptr.end_dx = ld.orig_end_dx + dx_sp
			pm_ptr.dy = ld.orig_dy + dy_sp
		case .Phrase_Body:
			pm_ptr.start_dx = ld.orig_start_dx + dx_sp
			pm_ptr.end_dx = ld.orig_end_dx + dx_sp
			pm_ptr.dy = ld.orig_dy + dy_sp
		}
		return true
	}

	if is_text_layout_kind(t.kind) {
		clamped_y := clamp(world_pos.y, t.min_y, t.max_y)
		if abs(clamped_y - t.y) > 0.05 {
			ld.moved = true
		}
		ld.cur_y = clamped_y
		off_ptr, ok := lookup_text_layout_offset_mut(s, t)
		if !ok {
			return false
		}
		inv_space := 1.0 / max(1.0, layout.space)
		dx_sp := (clamped_x - t.x) * inv_space
		dy_sp := (clamped_y - t.y) * inv_space
		off_ptr.x = ld.orig_start_dx + dx_sp
		off_ptr.y = ld.orig_dy + dy_sp
		return true
	}

	if is_note_mark_layout_kind(t.kind) {
		clamped_y := clamp(world_pos.y, t.min_y, t.max_y)
		if abs(clamped_y - t.y) > 0.05 {
			ld.moved = true
		}
		ld.cur_y = clamped_y
		off_ptr, ok := lookup_note_mark_layout_offset_mut(s, t)
		if !ok {
			return false
		}
		inv_space := 1.0 / max(1.0, layout.space)
		dx_sp := (clamped_x - t.x) * inv_space
		dy_sp := (clamped_y - t.y) * inv_space
		off_ptr.x = ld.orig_start_dx + dx_sp
		off_ptr.y = ld.orig_dy + dy_sp
		return true
	}

	if is_page_margin_layout_kind(t.kind) {
		clamped_y := clamp(world_pos.y, t.min_y, t.max_y)
		if abs(clamped_y - t.y) > 0.05 {
			ld.moved = true
		}
		ld.cur_y = clamped_y
		#partial switch t.kind {
		case .Margin_Left:
			s.page.margin_left = max(MIN_PAGE_MARGIN_PT, ld.orig_x_offset + (clamped_x - t.x))
		case .Margin_Right:
			s.page.margin_right = max(MIN_PAGE_MARGIN_PT, ld.orig_x_offset - (clamped_x - t.x))
		case .Margin_Top:
			s.page.margin_top = max(MIN_PAGE_MARGIN_PT, ld.orig_dy + (clamped_y - t.y))
		case .Margin_Bottom:
			s.page.margin_bottom = max(MIN_PAGE_MARGIN_PT, ld.orig_dy - (clamped_y - t.y))
		}
		return true
	}

	if t.kind == .System_Pos {
		if t.sys_idx < 0 || t.sys_idx >= MAX_SYSTEMS {
			return false
		}
		clamped_y := clamp(world_pos.y, t.min_y, t.max_y)
		if abs(clamped_y - t.y) > 0.05 {
			ld.moved = true
		}
		ld.cur_y = clamped_y
		offs := active_sys_y_offsets_ptr(s)
		ensure_zero_f32_slice_len(offs, t.sys_idx + 1)
		base_sp := ld.orig_dy
		if base_y, _, _, b_ok := compute_system_base_and_bounds_y(s, layout, t.sys_idx); b_ok {
			// Match the pre-drag effective offset at t.y so clamped values never have a deadzone
			orig_sys_y := t.y - layout.space * 2.0
			base_sp = (orig_sys_y - base_y) / max(1.0, layout.space)
		}
		offs[t.sys_idx] = base_sp + (clamped_y - t.y) / max(1.0, layout.space)
		return true
	}

	if t.kind == .Staff_Spacing {
		if t.flat_staff <= 0 || t.flat_staff >= MAX_STAVES {
			return false
		}
		restore_staff_spacing_drag_baseline(s, ld)
		space := max(1.0, layout.space)
		min_delta_sp := MIN_STAFF_GAP_SPACES - DEFAULT_STAFF_GAP_SPACES
		max_delta_sp := MAX_STAFF_GAP_SPACES - DEFAULT_STAFF_GAP_SPACES
		if !sync_all {
			clamped_y := clamp(world_pos.y, t.min_y, t.max_y)
			if abs(clamped_y - t.y) > 0.05 {
				ld.moved = true
			}
			ld.cur_y = clamped_y
			delta_sp := (clamped_y - t.y) / space
			desired_total_gap := clamp(ld.orig_dy + delta_sp, min_delta_sp, max_delta_sp)
			set_active_sys_staff_gap_at(
				s,
				t.sys_idx,
				t.flat_staff,
				desired_total_gap - ld.orig_x_offset,
			)
			return true
		}
		mult := max(1.0, t.norm_y)
		pre_sum_sp := ld.orig_prev_page_eff_sum + ld.orig_dy
		sync_min_y := t.y + (mult * min_delta_sp - pre_sum_sp) * space
		sync_max_y := t.y + (mult * max_delta_sp - pre_sum_sp) * space
		clamped_y := clamp(world_pos.y, sync_min_y, sync_max_y)
		if abs(clamped_y - t.y) > 0.05 {
			ld.moved = true
		}
		ld.cur_y = clamped_y
		new_global_gap := clamp(
			((clamped_y - t.y) / space + pre_sum_sp) / mult,
			min_delta_sp,
			max_delta_sp,
		)
		clear_active_sys_staff_gaps_for_staff(s, t.flat_staff)
		gaps := active_staff_gaps_ptr(s)
		if t.flat_staff < len(gaps^) || has_f32_offset(new_global_gap) {
			ensure_zero_f32_slice_len(gaps, t.flat_staff + 1)
			gaps[t.flat_staff] = new_global_gap
		}
		return true
	}

	if t.kind == .Note_Handle {
		restore_note_drag_peers_baseline(s, ld)
		if !sync_all || ld.peer_count == 0 {
			ld.shared_min_x = t.min_x
			ld.shared_max_x = t.max_x
			return set_entry_world_x(
				s,
				layout,
				atlas,
				t.part_idx,
				t.staff_idx,
				t.measure_idx,
				t.voice_idx,
				t.entry_idx,
				clamped_x,
			)
		}
		sys_idx, sys_ok := find_system_index_for_measure(layout, t.measure_idx)
		s_lo := t.min_x
		s_hi := t.max_x
		spans: [MAX_VOICE_ENTRIES]Entry_Span
		for i in 0 ..< ld.peer_count {
			if !ld.peers[i].bounds_ready && sys_ok {
				p := ld.peers[i]
				p_i := int(p.part_idx)
				st_i := int(p.staff_idx)
				v_i := int(p.voice_idx)
				e_i := int(p.entry_idx)
				if _, e_ok := lookup_entry(s, p_i, st_i, t.measure_idx, v_i, e_i); e_ok {
					staff := &s.parts[p_i].staves[st_i]
					voice := &staff.measures[t.measure_idx].voices[v_i]
					mf := compute_staff_measure_frame(
						s,
						layout,
						atlas,
						p_i,
						st_i,
						sys_idx,
						t.measure_idx,
					)
					span_n := compute_voice_entry_spans(
						voice.entries[:],
						mf.notes_x0,
						mf.usable_w,
						layout.space,
						mf.cap,
						staff.clef,
						mf.written_key,
						mf.d_to_written,
						mf.c_to_written,
						atlas,
						spans[:],
					)
					if e_i < span_n {
						plo, phi := entry_drag_bounds(
							spans[:span_n],
							e_i,
							mf.notes_x0,
							mf.usable_w,
							layout.space,
							voice.entries[:span_n],
						)
						ld.peers[i].min_x = plo
						ld.peers[i].max_x = phi
						ld.peers[i].bounds_ready = true
					}
				}
			}
			if ld.peers[i].bounds_ready {
				s_lo = max(s_lo, ld.peers[i].min_x)
				s_hi = min(s_hi, ld.peers[i].max_x)
			}
		}
		if s_lo <= s_hi {
			ld.shared_min_x = s_lo
			ld.shared_max_x = s_hi
			shared_x := clamp(world_pos.x, s_lo, s_hi)
			if abs(shared_x - t.x) > 0.05 {
				ld.moved = true
			}
			ld.cur_x = shared_x
			ok := set_entry_world_x(
				s,
				layout,
				atlas,
				t.part_idx,
				t.staff_idx,
				t.measure_idx,
				t.voice_idx,
				t.entry_idx,
				shared_x,
			)
			for i in 0 ..< ld.peer_count {
				p := ld.peers[i]
				set_entry_world_x(
					s,
					layout,
					atlas,
					int(p.part_idx),
					int(p.staff_idx),
					t.measure_idx,
					int(p.voice_idx),
					int(p.entry_idx),
					shared_x,
				)
			}
			return ok
		}
		ld.shared_min_x = t.min_x
		ld.shared_max_x = t.max_x
		primary_x := clamped_x
		ok := set_entry_world_x(
			s,
			layout,
			atlas,
			t.part_idx,
			t.staff_idx,
			t.measure_idx,
			t.voice_idx,
			t.entry_idx,
			primary_x,
		)
		for i in 0 ..< ld.peer_count {
			p := ld.peers[i]
			px := p.bounds_ready ? clamp(primary_x, p.min_x, p.max_x) : primary_x
			set_entry_world_x(
				s,
				layout,
				atlas,
				int(p.part_idx),
				int(p.staff_idx),
				t.measure_idx,
				int(p.voice_idx),
				int(p.entry_idx),
				px,
			)
		}
		return ok
	}
	return true
}

finish_layout_drag :: proc(s: ^Score, layout: ^Score_Layout, ld: ^Layout_Drag) -> bool {
	if !ld.active {
		return false
	}
	moved := ld.moved
	target := ld.target
	cur_x := ld.cur_x
	ld^ = {}
	if !moved {
		return false
	}
	switch target.kind {
	case .None:
		return false
	case .Note_Handle,
	     .Dynamic_Point,
	     .Dynamic_Start,
	     .Dynamic_End,
	     .Dynamic_Body,
	     .Phrase_Start,
	     .Phrase_End,
	     .Phrase_Body,
	     .Phrase_Peak,
	     .Tie_Peak,
	     .Title_Text,
	     .Subtitle_Text,
	     .Composer_Text,
	     .Part_Header_Text,
	     .Part_Label_Text,
	     .Tempo_Mark,
	     .Staff_Text_Mark,
	     .Page_Text_Mark,
	     .Margin_Left,
	     .Margin_Right,
	     .Margin_Top,
	     .Margin_Bottom,
	     .System_Pos,
	     .Staff_Spacing,
	     .Accidental,
	     .Articulation_Mark:
		return true
	case .Barline:
		return apply_barline_drag(s, layout, target.sys_idx, target.measure_idx, cur_x)
	}
	return false
}

cancel_layout_drag :: proc(s: ^Score, ld: ^Layout_Drag) -> bool {
	if !ld.active {
		return false
	}
	t := ld.target
	if t.kind == .Note_Handle {
		if entry_ptr, ok := lookup_entry(
			s,
			t.part_idx,
			t.staff_idx,
			t.measure_idx,
			t.voice_idx,
			t.entry_idx,
		); ok {
			entry_ptr.x_offset = ld.orig_x_offset
		}
		restore_note_drag_peers_baseline(s, ld)
	}
	else if is_dynamic_layout_kind(t.kind) {
		if dm_ptr, ok := lookup_dynamic(s, t.part_idx, t.staff_idx, t.dynamic_idx); ok {
			dm_ptr.start_dx = ld.orig_start_dx
			dm_ptr.end_dx = ld.orig_end_dx
			dm_ptr.dy = ld.orig_dy
		}
	}
	else if t.kind == .Phrase_Peak {
		if pm_ptr, ok := lookup_phrase(s, t.part_idx, t.staff_idx, t.phrase_idx); ok {
			pm_ptr.arch = ld.orig_dy
		}
	}
	else if t.kind == .Tie_Peak {
		if _, note_ptr, ok := lookup_note(
			s,
			t.part_idx,
			t.staff_idx,
			t.measure_idx,
			t.voice_idx,
			t.entry_idx,
			t.note_idx,
		); ok {
			note_ptr.tie_arch = ld.orig_dy
		}
	}
	else if is_phrase_layout_kind(t.kind) {
		if pm_ptr, ok := lookup_phrase(s, t.part_idx, t.staff_idx, t.phrase_idx); ok {
			pm_ptr.start_dx = ld.orig_start_dx
			pm_ptr.end_dx = ld.orig_end_dx
			pm_ptr.dy = ld.orig_dy
		}
	}
	else if is_text_layout_kind(t.kind) {
		if off_ptr, ok := lookup_text_layout_offset_mut(s, t); ok {
			off_ptr.x = ld.orig_start_dx
			off_ptr.y = ld.orig_dy
		}
	}
	else if is_note_mark_layout_kind(t.kind) {
		if off_ptr, ok := lookup_note_mark_layout_offset_mut(s, t); ok {
			off_ptr.x = ld.orig_start_dx
			off_ptr.y = ld.orig_dy
		}
	}
	else if is_page_margin_layout_kind(t.kind) {
		#partial switch t.kind {
		case .Margin_Left:
			s.page.margin_left = ld.orig_x_offset
		case .Margin_Right:
			s.page.margin_right = ld.orig_x_offset
		case .Margin_Top:
			s.page.margin_top = ld.orig_dy
		case .Margin_Bottom:
			s.page.margin_bottom = ld.orig_dy
		}
	}
	else if t.kind == .System_Pos {
		if t.sys_idx >= 0 && t.sys_idx < MAX_SYSTEMS {
			offs := active_sys_y_offsets_ptr(s)
			if t.sys_idx < len(offs^) || has_f32_offset(ld.orig_x_offset) {
				ensure_zero_f32_slice_len(offs, t.sys_idx + 1)
				offs[t.sys_idx] = ld.orig_x_offset
			}
		}
	}
	else if t.kind == .Staff_Spacing {
		restore_staff_spacing_drag_baseline(s, ld)
	}
	ld^ = {}
	return true
}

apply_layout_target_value :: proc(
	s: ^Score,
	layout: ^Score_Layout,
	atlas: ^layer.Glyph_Atlas,
	target: Layout_Target,
	local_val: f32,
	local_val_y: f32 = 0.0,
	text_atlas: ^layer.Glyph_Atlas = nil,
	sync_all: bool = false,
) -> bool {
	metrics, ok := layout_target_metrics(s, layout, atlas, target, text_atlas)
	if !ok {
		return false
	}
	clamped_local := clamp(local_val, metrics.min_val, metrics.max_val)
	if target.kind == .Phrase_Peak {
		pm_ptr, pm_ok := lookup_phrase(s, target.part_idx, target.staff_idx, target.phrase_idx)
		if !pm_ok {
			return false
		}
		pm_ptr.arch = clamped_local / max(1.0, layout.space)
		return true
	}
	if target.kind == .Tie_Peak {
		_, note_ptr, n_ok := lookup_note(
			s,
			target.part_idx,
			target.staff_idx,
			target.measure_idx,
			target.voice_idx,
			target.entry_idx,
			target.note_idx,
		)
		if !n_ok {
			return false
		}
		note_ptr.tie_arch = clamped_local / max(1.0, layout.space)
		return true
	}
	if is_text_layout_kind(target.kind) {
		off_ptr, off_ok := lookup_text_layout_offset_mut(s, target)
		if !off_ok {
			return false
		}
		inv_space := 1.0 / max(1.0, layout.space)
		clamped_y := clamp(local_val_y, metrics.min_val_y, metrics.max_val_y)
		off_ptr.x = clamped_local * inv_space
		off_ptr.y = clamped_y * inv_space
		return true
	}
	if is_note_mark_layout_kind(target.kind) {
		off_ptr, off_ok := lookup_note_mark_layout_offset_mut(s, target)
		if !off_ok {
			return false
		}
		inv_space := 1.0 / max(1.0, layout.space)
		clamped_y := clamp(local_val_y, metrics.min_val_y, metrics.max_val_y)
		off_ptr.x = clamped_local * inv_space
		off_ptr.y = clamped_y * inv_space
		return true
	}
	if is_page_margin_layout_kind(target.kind) {
		#partial switch target.kind {
		case .Margin_Left:
			s.page.margin_left = clamped_local
		case .Margin_Right:
			s.page.margin_right = clamped_local
		case .Margin_Top:
			s.page.margin_top = clamped_local
		case .Margin_Bottom:
			s.page.margin_bottom = clamped_local
		}
		return true
	}
	if target.kind == .System_Pos {
		if target.sys_idx < 0 || target.sys_idx >= MAX_SYSTEMS {
			return false
		}
		offs := active_sys_y_offsets_ptr(s)
		ensure_zero_f32_slice_len(offs, target.sys_idx + 1)
		offs[target.sys_idx] = clamped_local / max(1.0, layout.space)
		return true
	}
	if target.kind == .Staff_Spacing {
		if target.flat_staff <= 0 || target.flat_staff >= MAX_STAVES {
			return false
		}
		desired_gap := clamp(
			clamped_local / max(1.0, layout.space),
			MIN_STAFF_GAP_SPACES - DEFAULT_STAFF_GAP_SPACES,
			MAX_STAFF_GAP_SPACES - DEFAULT_STAFF_GAP_SPACES,
		)
		if sync_all {
			clear_active_sys_staff_gaps_for_staff(s, target.flat_staff)
			gaps := active_staff_gaps_ptr(s)
			ensure_zero_f32_slice_len(gaps, target.flat_staff + 1)
			gaps[target.flat_staff] = desired_gap
		}
		else {
			base_gap := active_staff_gap_at(s, target.flat_staff)
			set_active_sys_staff_gap_at(
				s,
				target.sys_idx,
				target.flat_staff,
				desired_gap - base_gap,
			)
		}
		return true
	}
	if is_dynamic_layout_kind(target.kind) {
		dm_ptr, dm_ok := lookup_dynamic(s, target.part_idx, target.staff_idx, target.dynamic_idx)
		if !dm_ok {
			return false
		}
		inv_space := 1.0 / max(1.0, layout.space)
		clamped_y := clamp(local_val_y, metrics.min_val_y, metrics.max_val_y)
		if target.kind == .Dynamic_End {
			dm_ptr.end_dx = clamped_local * inv_space
		}
		else if target.kind == .Dynamic_Body {
			delta_dx := clamped_local * inv_space - dm_ptr.start_dx
			dm_ptr.start_dx += delta_dx
			dm_ptr.end_dx += delta_dx
		}
		else {
			dm_ptr.start_dx = clamped_local * inv_space
		}
		dm_ptr.dy = clamped_y * inv_space
		return true
	}
	if is_phrase_layout_kind(target.kind) {
		pm_ptr, pm_ok := lookup_phrase(s, target.part_idx, target.staff_idx, target.phrase_idx)
		if !pm_ok {
			return false
		}
		inv_space := 1.0 / max(1.0, layout.space)
		clamped_y := clamp(local_val_y, metrics.min_val_y, metrics.max_val_y)
		if target.kind == .Phrase_End {
			pm_ptr.end_dx = clamped_local * inv_space
		}
		else if target.kind == .Phrase_Body {
			delta_dx := clamped_local * inv_space - pm_ptr.start_dx
			pm_ptr.start_dx += delta_dx
			pm_ptr.end_dx += delta_dx
		}
		else {
			pm_ptr.start_dx = clamped_local * inv_space
		}
		pm_ptr.dy = clamped_y * inv_space
		return true
	}
	bar_x, _ := measure_x_and_w(layout, target.measure_idx)
	clamped_world_x := bar_x + clamped_local
	#partial switch target.kind {
	case .Note_Handle:
		if !sync_all {
			return set_entry_world_x(
				s,
				layout,
				atlas,
				target.part_idx,
				target.staff_idx,
				target.measure_idx,
				target.voice_idx,
				target.entry_idx,
				clamped_world_x,
			)
		}
		ld := begin_layout_drag(s, target)
		return update_layout_drag(s, layout, atlas, &ld, {clamped_world_x, target.y}, true)
	case .Barline:
		return apply_barline_drag(s, layout, target.sys_idx, target.measure_idx, clamped_world_x)
	}
	return false
}

reset_layout_target :: proc(
	s: ^Score,
	layout: ^Score_Layout,
	target: Layout_Target,
	sync_all: bool = false,
) -> bool {
	switch target.kind {
	case .None:
		return false
	case .Dynamic_Point, .Dynamic_Start, .Dynamic_End, .Dynamic_Body:
		dm_ptr, ok := lookup_dynamic(s, target.part_idx, target.staff_idx, target.dynamic_idx)
		if !ok || !theory.dynamic_has_custom_offset(dm_ptr^) {
			return false
		}
		dm_ptr.start_dx = 0.0
		dm_ptr.end_dx = 0.0
		dm_ptr.dy = 0.0
		return true
	case .Phrase_Peak:
		pm_ptr, ok := lookup_phrase(s, target.part_idx, target.staff_idx, target.phrase_idx)
		if !ok || abs(pm_ptr.arch) < 0.0005 {
			return false
		}
		pm_ptr.arch = 0.0
		return true
	case .Tie_Peak:
		_, note_ptr, ok := lookup_note(
			s,
			target.part_idx,
			target.staff_idx,
			target.measure_idx,
			target.voice_idx,
			target.entry_idx,
			target.note_idx,
		)
		if !ok || abs(note_ptr.tie_arch) < 0.0005 {
			return false
		}
		note_ptr.tie_arch = 0.0
		return true
	case .Phrase_Start, .Phrase_End, .Phrase_Body:
		pm_ptr, ok := lookup_phrase(s, target.part_idx, target.staff_idx, target.phrase_idx)
		if !ok || !theory.phrase_has_custom_offset(pm_ptr^) {
			return false
		}
		pm_ptr.start_dx = 0.0
		pm_ptr.end_dx = 0.0
		pm_ptr.dy = 0.0
		if target.kind == .Phrase_Body {
			pm_ptr.arch = 0.0
		}
		return true
	case .Title_Text,
	     .Subtitle_Text,
	     .Composer_Text,
	     .Part_Header_Text,
	     .Part_Label_Text,
	     .Tempo_Mark,
	     .Staff_Text_Mark,
	     .Page_Text_Mark:
		cur_off, ok := get_text_layout_offset(s, target)
		if !ok || !has_vec2_offset(cur_off) {
			return false
		}
		if off_ptr, mut_ok := lookup_text_layout_offset_mut(s, target); mut_ok {
			off_ptr^ = {0.0, 0.0}
			return true
		}
		return false
	case .Margin_Left:
		def := layer.default_page_setup().margin_left
		if abs(s.page.margin_left - def) < 0.01 {
			return false
		}
		s.page.margin_left = def
		return true
	case .Margin_Right:
		def := layer.default_page_setup().margin_right
		if abs(s.page.margin_right - def) < 0.01 {
			return false
		}
		s.page.margin_right = def
		return true
	case .Margin_Top:
		def := layer.default_page_setup().margin_top
		if abs(s.page.margin_top - def) < 0.01 {
			return false
		}
		s.page.margin_top = def
		return true
	case .Margin_Bottom:
		def := layer.default_page_setup().margin_bottom
		if abs(s.page.margin_bottom - def) < 0.01 {
			return false
		}
		s.page.margin_bottom = def
		return true
	case .System_Pos:
		offs := active_sys_y_offsets_ptr(s)
		if target.sys_idx < 0 ||
		   target.sys_idx >= len(offs^) ||
		   !has_f32_offset(offs[target.sys_idx]) {
			return false
		}
		offs[target.sys_idx] = 0.0
		return true
	case .Staff_Spacing:
		if target.flat_staff <= 0 || target.flat_staff >= MAX_STAVES {
			return false
		}
		if sync_all {
			cleared_sys := clear_active_sys_staff_gaps_for_staff(s, target.flat_staff)
			gaps := active_staff_gaps_ptr(s)
			cleared_glob := false
			if target.flat_staff < len(gaps^) && has_f32_offset(gaps[target.flat_staff]) {
				gaps[target.flat_staff] = 0.0
				cleared_glob = true
			}
			return cleared_sys || cleared_glob
		}
		if _, has_sys := active_sys_staff_gap_at(s, target.sys_idx, target.flat_staff); has_sys {
			set_active_sys_staff_gap_at(s, target.sys_idx, target.flat_staff, 0.0)
			return true
		}
		gaps := active_staff_gaps_ptr(s)
		if target.flat_staff < len(gaps^) && has_f32_offset(gaps[target.flat_staff]) {
			gaps[target.flat_staff] = 0.0
			return true
		}
		return false
	case .Accidental, .Articulation_Mark:
		cur_off, ok := get_note_mark_layout_offset(s, target)
		if !ok || !has_vec2_offset(cur_off) {
			return false
		}
		if off_ptr, mut_ok := lookup_note_mark_layout_offset_mut(s, target); mut_ok {
			off_ptr^ = {0.0, 0.0}
			return true
		}
		return false
	case .Note_Handle:
		entry_ptr, ok := lookup_entry(
			s,
			target.part_idx,
			target.staff_idx,
			target.measure_idx,
			target.voice_idx,
			target.entry_idx,
		)
		if !ok {
			return false
		}
		if !sync_all {
			if abs(entry_ptr.x_offset) < 0.0005 {
				return false
			}
			entry_ptr.x_offset = 0.0
			return true
		}
		changed := false
		if abs(entry_ptr.x_offset) >= 0.0005 {
			entry_ptr.x_offset = 0.0
			changed = true
		}
		dragged_voice :=
			&s.parts[target.part_idx].staves[target.staff_idx].measures[target.measure_idx].voices[target.voice_idx]
		p_lo, p_hi := visible_part_range(s)
		for p_i in p_lo ..< p_hi {
			part := &s.parts[p_i]
			for &st in part.staves {
				if target.measure_idx < 0 || target.measure_idx >= len(st.measures) {
					continue
				}
				for &v in st.measures[target.measure_idx].voices {
					for e_i in 0 ..< len(v.entries) {
						if entry_matches_beat_peer(
							dragged_voice.entries[:],
							target.entry_idx,
							v.entries[:],
							e_i,
						) {
							if abs(v.entries[e_i].x_offset) >= 0.0005 {
								v.entries[e_i].x_offset = 0.0
								changed = true
							}
						}
					}
				}
			}
		}
		return changed
	case .Barline:
		if target.measure_idx == -1 {
			return set_measure_barline(s, -1, .Single_Thin)
		}
		if target.sys_idx < 0 || target.sys_idx >= layout.system_count {
			return false
		}
		sys := layout.systems[target.sys_idx]
		changed := false
		def_style: theory.Barline_Style =
			target.measure_idx == layout.total_measures - 1 ? .Final : .Single_Thin
		if set_measure_barline(s, target.measure_idx, def_style) {
			changed = true
		}
		m_weights := active_measure_weights_ptr(s)
		if layout.view_mode == .Scroll {
			if target.measure_idx >= 0 &&
			   target.measure_idx < len(m_weights^) &&
			   abs(m_weights[target.measure_idx] - 1.0) >= 0.0005 {
				m_weights[target.measure_idx] = 1.0
				changed = true
			}
			return changed
		}
		sys_widths := active_sys_widths_ptr(s)
		for m in sys.start_measure ..< min(sys.end_measure, len(m_weights^)) {
			if abs(m_weights[m] - 1.0) >= 0.0005 {
				m_weights[m] = 1.0
				changed = true
			}
		}
		if target.sys_idx < len(sys_widths^) && abs(sys_widths[target.sys_idx] - 1.0) >= 0.0005 {
			sys_widths[target.sys_idx] = 1.0
			changed = true
		}
		return changed
	}
	return false
}
