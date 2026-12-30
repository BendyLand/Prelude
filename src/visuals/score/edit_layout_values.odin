package score

import "../layer"
import "../theory"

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
	     .Page_Text_Mark,
	     .Lyric_Mark,
	     .Measure_Number,
	     .Rehearsal_Mark:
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
