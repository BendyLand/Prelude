package score

import "../theory"

lookup_staff_text :: proc(
	s: ^Score,
	part_idx, staff_idx, text_idx: int,
) -> (
	^Staff_Text,
	bool,
) {
	if part_idx < 0 || part_idx >= len(s.parts) {
		return nil, false
	}
	part := &s.parts[part_idx]
	if staff_idx < 0 || staff_idx >= len(part.staves) {
		return nil, false
	}
	staff := &part.staves[staff_idx]
	if text_idx < 0 || text_idx >= len(staff.texts) || len(staff.texts[text_idx].text) == 0 {
		return nil, false
	}
	return &staff.texts[text_idx], true
}

lookup_page_text :: proc(s: ^Score, text_idx: int) -> (^Page_Text, bool) {
	if text_idx < 0 || text_idx >= len(s.page_texts) || len(s.page_texts[text_idx].text) == 0 {
		return nil, false
	}
	return &s.page_texts[text_idx], true
}

get_text_layout_offset :: proc(s: ^Score, target: Layout_Target) -> ([2]f32, bool) {
	#partial switch target.kind {
	case .Title_Text:
		if len(s.title) == 0 {
			return {}, false
		}
		return s.title_offset, true
	case .Subtitle_Text:
		if len(s.subtitle) == 0 {
			return {}, false
		}
		return s.subtitle_offset, true
	case .Composer_Text:
		if len(s.composer) == 0 {
			return {}, false
		}
		return s.composer_offset, true
	case .Part_Header_Text:
		iso_idx, is_iso := isolated_part_index(s)
		if !is_iso || target.part_idx != iso_idx || len(s.parts[iso_idx].name) == 0 {
			return {}, false
		}
		return s.parts[iso_idx].header_offset, true
	case .Part_Label_Text:
		_, is_iso := isolated_part_index(s)
		if is_iso ||
		   target.part_idx < 0 ||
		   target.part_idx >= len(s.parts) ||
		   target.sys_idx < 0 ||
		   target.sys_idx >= MAX_SYSTEMS ||
		   len(s.parts[target.part_idx].name) == 0 {
			return {}, false
		}
		return part_label_offset_at(&s.parts[target.part_idx], target.sys_idx), true
	case .Tempo_Mark:
		if !measure_has_visible_tempo_mark(s, target.measure_idx) {
			return {}, false
		}
		return active_tempo_offset_at(s, target.measure_idx), true
	case .Staff_Text_Mark:
		if st_ptr, ok := lookup_staff_text(s, target.part_idx, target.staff_idx, target.text_idx);
		   ok {
			return st_ptr.offset, true
		}
		return {}, false
	case .Page_Text_Mark:
		if pt_ptr, ok := lookup_page_text(s, target.text_idx); ok {
			return pt_ptr.offset, true
		}
		return {}, false
	case .Lyric_Mark:
		if entry_ptr, ok := lookup_entry(
			s,
			target.part_idx,
			target.staff_idx,
			target.measure_idx,
			target.voice_idx,
			target.entry_idx,
		); ok && len(entry_ptr.notes) > 0 {
			if syl_ptr, s_ok := theory.entry_lyric_for_verse(entry_ptr, target.verse_idx); s_ok {
				return syl_ptr.offset, true
			}
		}
		return {}, false
	case .Measure_Number:
		if !system_has_visible_measure_number(s, target.sys_idx, target.measure_idx) {
			return {}, false
		}
		return active_measure_num_offset_at(s, target.sys_idx), true
	case .Rehearsal_Mark:
		if _, ok := lookup_rehearsal_mark(s, target.text_idx); !ok {
			return {}, false
		}
		return active_rehearsal_offset_at(s, target.text_idx), true
	}
	return {}, false
}

lookup_text_layout_offset_mut :: proc(s: ^Score, target: Layout_Target) -> (^[2]f32, bool) {
	#partial switch target.kind {
	case .Title_Text:
		if len(s.title) == 0 {
			return nil, false
		}
		return &s.title_offset, true
	case .Subtitle_Text:
		if len(s.subtitle) == 0 {
			return nil, false
		}
		return &s.subtitle_offset, true
	case .Composer_Text:
		if len(s.composer) == 0 {
			return nil, false
		}
		return &s.composer_offset, true
	case .Part_Header_Text:
		iso_idx, is_iso := isolated_part_index(s)
		if !is_iso || target.part_idx != iso_idx || len(s.parts[iso_idx].name) == 0 {
			return nil, false
		}
		return &s.parts[iso_idx].header_offset, true
	case .Part_Label_Text:
		_, is_iso := isolated_part_index(s)
		if is_iso ||
		   target.part_idx < 0 ||
		   target.part_idx >= len(s.parts) ||
		   target.sys_idx < 0 ||
		   target.sys_idx >= MAX_SYSTEMS ||
		   len(s.parts[target.part_idx].name) == 0 {
			return nil, false
		}
		ensure_vec2_slice_len(&s.parts[target.part_idx].label_offsets, target.sys_idx + 1)
		return &s.parts[target.part_idx].label_offsets[target.sys_idx], true
	case .Tempo_Mark:
		if !measure_has_visible_tempo_mark(s, target.measure_idx) {
			return nil, false
		}
		offs := active_tempo_offsets_ptr(s)
		ensure_vec2_slice_len(offs, target.measure_idx + 1)
		return &offs[target.measure_idx], true
	case .Staff_Text_Mark:
		if st_ptr, ok := lookup_staff_text(s, target.part_idx, target.staff_idx, target.text_idx);
		   ok {
			return &st_ptr.offset, true
		}
		return nil, false
	case .Page_Text_Mark:
		if pt_ptr, ok := lookup_page_text(s, target.text_idx); ok {
			return &pt_ptr.offset, true
		}
		return nil, false
	case .Lyric_Mark:
		if entry_ptr, ok := lookup_entry(
			s,
			target.part_idx,
			target.staff_idx,
			target.measure_idx,
			target.voice_idx,
			target.entry_idx,
		); ok && len(entry_ptr.notes) > 0 {
			if syl_ptr, s_ok := theory.entry_lyric_for_verse(entry_ptr, target.verse_idx); s_ok {
				return &syl_ptr.offset, true
			}
		}
		return nil, false
	case .Measure_Number:
		if !system_has_visible_measure_number(s, target.sys_idx, target.measure_idx) ||
		   target.sys_idx < 0 ||
		   target.sys_idx >= MAX_SYSTEMS {
			return nil, false
		}
		offs := active_measure_num_offsets_ptr(s)
		ensure_vec2_slice_len(offs, target.sys_idx + 1)
		return &offs[target.sys_idx], true
	case .Rehearsal_Mark:
		rm_ptr, ok := lookup_rehearsal_mark(s, target.text_idx)
		if !ok || rm_ptr.measure < 0 || rm_ptr.measure >= MAX_MEASURES {
			return nil, false
		}
		if p_idx, is_iso := isolated_part_index(s); is_iso {
			p_offs := &s.parts[p_idx].rehearsal_offsets
			ensure_vec2_slice_len(p_offs, rm_ptr.measure + 1)
			return &p_offs[rm_ptr.measure], true
		}
		return &rm_ptr.offset, true
	}
	return nil, false
}

sort_staff_texts :: proc(marks: []Staff_Text) {
	for i := 1; i < len(marks); i += 1 {
		cur := marks[i]
		j := i - 1
		for j >= 0 {
			prev := marks[j]
			if compare_dynamic_pos(prev.measure, prev.beat, cur.measure, cur.beat) <= 0 {
				break
			}
			marks[j + 1] = marks[j]
			j -= 1
		}
		marks[j + 1] = cur
	}
}

text_edit_target_default_style :: proc "contextless" (kind: Text_Edit_Kind) -> theory.Text_Style {
	switch kind {
	case .None:
		return theory.default_custom_text_style()
	case .Title:
		return DEFAULT_TITLE_STYLE
	case .Subtitle:
		return DEFAULT_SUBTITLE_STYLE
	case .Composer:
		return DEFAULT_COMPOSER_STYLE
	case .Part_Header:
		return DEFAULT_PART_HEADER_STYLE
	case .Part_Label:
		return DEFAULT_PART_LABEL_STYLE
	case .Staff_Text, .Page_Text:
		return theory.default_custom_text_style()
	case .Lyric:
		return theory.default_lyric_text_style()
	}
	return theory.default_custom_text_style()
}

inspect_text_edit_target :: proc(
	s: ^Score,
	target: Text_Edit_Target,
	fallback_new_style: theory.Text_Style = {},
) -> (
	cur_text: string,
	eff_style, def_style: theory.Text_Style,
	can_delete: bool,
	ok: bool,
) {
	def_style = text_edit_target_default_style(target.kind)
	switch target.kind {
	case .None:
		return "", def_style, def_style, false, false
	case .Title:
		return s.title,
			theory.resolve_text_style(s.title_style, def_style),
			def_style,
			len(s.title) > 0,
			true
	case .Subtitle:
		return s.subtitle,
			theory.resolve_text_style(s.subtitle_style, def_style),
			def_style,
			len(s.subtitle) > 0,
			true
	case .Composer:
		return s.composer,
			theory.resolve_text_style(s.composer_style, def_style),
			def_style,
			len(s.composer) > 0,
			true
	case .Part_Header:
		if target.part_idx < 0 || target.part_idx >= len(s.parts) {
			return "", def_style, def_style, false, false
		}
		p := &s.parts[target.part_idx]
		return p.name,
			theory.resolve_text_style(p.header_style, def_style),
			def_style,
			len(p.name) > 0,
			true
	case .Part_Label:
		if target.part_idx < 0 || target.part_idx >= len(s.parts) {
			return "", def_style, def_style, false, false
		}
		p := &s.parts[target.part_idx]
		return p.name,
			theory.resolve_text_style(p.label_style, def_style),
			def_style,
			len(p.name) > 0,
			true
	case .Staff_Text:
		if target.is_new {
			init_st := theory.resolve_text_style(fallback_new_style, def_style)
			return "", init_st, def_style, false, true
		}
		st_ptr, st_ok := lookup_staff_text(s, target.part_idx, target.staff_idx, target.text_idx)
		if !st_ok {
			return "", def_style, def_style, false, false
		}
		return st_ptr.text,
			theory.resolve_text_style(st_ptr.style, def_style),
			def_style,
			true,
			true
	case .Page_Text:
		if target.is_new {
			init_st := theory.resolve_text_style(fallback_new_style, def_style)
			return "", init_st, def_style, false, true
		}
		pt_ptr, pt_ok := lookup_page_text(s, target.text_idx)
		if !pt_ok {
			return "", def_style, def_style, false, false
		}
		return pt_ptr.text,
			theory.resolve_text_style(pt_ptr.style, def_style),
			def_style,
			true,
			true
	case .Lyric:
		entry_ptr, e_ok := lookup_entry(
			s,
			target.part_idx,
			target.staff_idx,
			target.measure_idx,
			target.voice_idx,
			target.entry_idx,
		)
		if !e_ok || entry_ptr.is_grace || len(entry_ptr.notes) == 0 {
			return "", def_style, def_style, false, false
		}
		staff := &s.parts[target.part_idx].staves[target.staff_idx]
		eff := theory.resolve_text_style(staff.lyric_style, def_style)
		if syl_ptr, s_ok := theory.entry_lyric_for_verse(entry_ptr, target.verse_idx); s_ok {
			b_txt := syl_ptr.text
			return b_txt, eff, def_style, true, true
		}
		return "", eff, def_style, false, true
	}
	return "", def_style, def_style, false, false
}

lookup_phrase :: proc(
	s: ^Score,
	part_idx, staff_idx, phrase_idx: int,
) -> (
	^theory.Phrase_Mark,
	bool,
) {
	if part_idx < 0 || part_idx >= len(s.parts) {
		return nil, false
	}
	part := &s.parts[part_idx]
	if staff_idx < 0 || staff_idx >= len(part.staves) {
		return nil, false
	}
	staff := &part.staves[staff_idx]
	if phrase_idx < 0 || phrase_idx >= len(staff.phrases) {
		return nil, false
	}
	return &staff.phrases[phrase_idx], true
}

resolve_phrase_drag_mark :: proc(
	s: ^Score,
	pd: Phrase_Drag,
	kind: theory.Phrase_Kind,
) -> (
	pm: theory.Phrase_Mark,
	ok: bool,
) {
	if !pd.active || !pd.start.valid || kind == .None {
		return {}, false
	}
	a := pd.start
	b := pd.cur
	if compare_dynamic_pos(b.measure_idx, b.beat, a.measure_idx, a.beat) < 0 {
		a, b = b, a
	}
	end_m := b.measure_idx
	end_b := b.beat
	// If single-clicked without dragging, advance to the next pitched entry in voice 0 (even into the next measure)
	if end_m == a.measure_idx &&
	   theory.rational_cmp(end_b, a.beat) <= 0 &&
	   a.part_idx >= 0 &&
	   a.part_idx < len(s.parts) &&
	   a.staff_idx >= 0 &&
	   a.staff_idx < len(s.parts[a.part_idx].staves) {
		staff := &s.parts[a.part_idx].staves[a.staff_idx]
		found_next := false
		for m in a.measure_idx ..< min(len(staff.measures), a.measure_idx + 3) {
			sm := &staff.measures[m]
			if len(sm.voices) == 0 {
				continue
			}
			cur := theory.Rational{0, 1}
			for &entry in sm.voices[0].entries {
				if entry.is_grace {
					continue
				}
				if len(entry.notes) > 0 && compare_dynamic_pos(m, cur, a.measure_idx, a.beat) > 0 {
					end_m = m
					end_b = cur
					found_next = true
					break
				}
				cur = theory.rational_add(cur, entry.duration)
			}
			if found_next {
				break
			}
		}
		if !found_next {
			end_b = a.measure_cap
			if theory.rational_cmp(end_b, a.beat) <= 0 {
				end_m = a.measure_idx + 1
				end_b = {0, 1}
			}
		}
	}
	return theory.Phrase_Mark {
			kind = kind,
			start_measure = a.measure_idx,
			start_beat = a.beat,
			end_measure = end_m,
			end_beat = end_b,
		},
		true
}

sort_staff_phrases :: proc(marks: []theory.Phrase_Mark) {
	for i := 1; i < len(marks); i += 1 {
		cur := marks[i]
		j := i - 1
		for j >= 0 {
			prev := marks[j]
			cmp := compare_dynamic_pos(
				prev.start_measure,
				prev.start_beat,
				cur.start_measure,
				cur.start_beat,
			)
			if cmp < 0 ||
			   (cmp == 0 &&
					   compare_dynamic_pos(
						   prev.end_measure,
						   prev.end_beat,
						   cur.end_measure,
						   cur.end_beat,
					   ) <=
						   0) {
				break
			}
			marks[j + 1] = marks[j]
			j -= 1
		}
		marks[j + 1] = cur
	}
}

lookup_dynamic :: proc(
	s: ^Score,
	part_idx, staff_idx, dynamic_idx: int,
) -> (
	^theory.Dynamic_Mark,
	bool,
) {
	if part_idx < 0 || part_idx >= len(s.parts) {
		return nil, false
	}
	part := &s.parts[part_idx]
	if staff_idx < 0 || staff_idx >= len(part.staves) {
		return nil, false
	}
	staff := &part.staves[staff_idx]
	if dynamic_idx < 0 || dynamic_idx >= len(staff.dynamics) {
		return nil, false
	}
	return &staff.dynamics[dynamic_idx], true
}

resolve_dynamic_drag_mark :: proc(
	dd: Dynamic_Drag,
	kind: theory.Dynamic_Kind,
) -> (
	dm: theory.Dynamic_Mark,
	ok: bool,
) {
	if !dd.active || !dd.start.valid || kind == .None {
		return {}, false
	}
	if !theory.dynamic_is_spanner(kind) {
		return theory.Dynamic_Mark {
				kind = kind,
				start_measure = dd.start.measure_idx,
				start_beat = dd.start.beat,
				end_measure = dd.start.measure_idx,
				end_beat = dd.start.beat,
			},
			true
	}

	a := dd.start
	b := dd.cur
	if compare_dynamic_pos(b.measure_idx, b.beat, a.measure_idx, a.beat) < 0 {
		a, b = b, a
	}
	end_m := b.measure_idx
	end_b := b.beat
	if end_m == a.measure_idx && theory.rational_cmp(end_b, a.beat) <= 0 {
		end_b = a.measure_cap
		if theory.rational_cmp(end_b, a.beat) <= 0 {
			end_m = a.measure_idx + 1
			end_b = a.measure_cap
		}
	}
	return theory.Dynamic_Mark {
			kind = kind,
			start_measure = a.measure_idx,
			start_beat = a.beat,
			end_measure = end_m,
			end_beat = end_b,
		},
		true
}

sort_staff_dynamics :: proc(marks: []theory.Dynamic_Mark) {
	for i := 1; i < len(marks); i += 1 {
		cur := marks[i]
		j := i - 1
		for j >= 0 {
			prev := marks[j]
			cmp := compare_dynamic_pos(
				prev.start_measure,
				prev.start_beat,
				cur.start_measure,
				cur.start_beat,
			)
			if cmp < 0 ||
			   (cmp == 0 &&
					   !theory.dynamic_is_spanner(prev.kind) &&
					   theory.dynamic_is_spanner(cur.kind)) {
				break
			}
			if cmp == 0 &&
			   theory.dynamic_is_spanner(prev.kind) == theory.dynamic_is_spanner(cur.kind) {
				break
			}
			marks[j + 1] = marks[j]
			j -= 1
		}
		marks[j + 1] = cur
	}
}
