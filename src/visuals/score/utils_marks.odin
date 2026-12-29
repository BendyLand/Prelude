package score

import "../theory"

DEFAULT_TITLE_STYLE :: theory.Text_Style {
	font  = .Mono,
	align = .Center,
	size  = 20.0,
}

DEFAULT_SUBTITLE_STYLE :: theory.Text_Style {
	font  = .Mono,
	align = .Center,
	size  = 11.5,
}

DEFAULT_COMPOSER_STYLE :: theory.Text_Style {
	font  = .Mono,
	align = .Right,
	size  = 10.5,
}

DEFAULT_PART_HEADER_STYLE :: theory.Text_Style {
	font  = .Mono,
	align = .Left,
	size  = 11.0,
}

DEFAULT_PART_LABEL_STYLE :: theory.Text_Style {
	font  = .Mono,
	align = .Right,
	size  = 8.5,
}

selected_note_info :: proc(
	s: ^Score,
	sn: Selected_Note,
) -> (
	concert_pitch: theory.Pitch,
	written_pitch: theory.Pitch,
	active_alter: i8,
	duration: theory.Rational,
	beat_offset: theory.Rational,
	ok: bool,
) {
	if !sn.active {
		return {}, {}, 0, {}, {}, false
	}
	entry_ptr, note_ptr, n_ok := lookup_note(
		s,
		sn.part_idx,
		sn.staff_idx,
		sn.measure_idx,
		sn.voice_idx,
		sn.entry_idx,
		sn.note_idx,
	)
	if !n_ok {
		return {}, {}, 0, {}, {}, false
	}
	part := &s.parts[sn.part_idx]
	sm := &part.staves[sn.staff_idx].measures[sn.measure_idx]
	entries := sm.voices[sn.voice_idx].entries[:]
	d_to_w, c_to_w, written_key := theory.effective_transposition(
		part.transpose,
		sm.meta.key_sig,
		!s.concert_pitch,
	)
	bar_acc := theory.accidental_state_before(written_key, entries, sn.entry_idx, d_to_w, c_to_w)
	wp := theory.transpose_pitch(note_ptr.pitch, d_to_w, c_to_w)
	oct := clamp(int(wp.octave), 0, len(bar_acc.active) - 1)
	act := bar_acc.active[oct][wp.step]
	beat := voice_entry_effective_beat(entries, sn.entry_idx)
	return note_ptr.pitch, wp, act, entry_ptr.duration, beat, true
}

selected_note_grace_state :: proc(
	s: ^Score,
	sn: Selected_Note,
) -> (
	is_grace: bool,
	anchor: theory.Grace_Anchor,
) {
	if !sn.active {
		return false, .None
	}
	if entry_ptr, ok := lookup_entry(
		s,
		sn.part_idx,
		sn.staff_idx,
		sn.measure_idx,
		sn.voice_idx,
		sn.entry_idx,
	); ok && entry_ptr.is_grace {
		return true, entry_ptr.grace_anchor
	}
	return false, .None
}

find_grace_anchor_target_entry :: proc(
	entries: []theory.Entry,
	g_idx: int,
) -> (
	anchor_idx: int,
	ok: bool,
) {
	if g_idx < 0 || g_idx >= len(entries) || !entries[g_idx].is_grace {
		return -1, false
	}
	switch entries[g_idx].grace_anchor {
	case .None:
		return -1, false
	case .Next:
		for k in g_idx + 1 ..< len(entries) {
			if entries[k].is_grace {
				if entries[k].grace_anchor == .Next {
					continue
				}
				return -1, false
			}
			if len(entries[k].notes) > 0 {
				return k, true
			}
			return -1, false
		}
	case .Prev:
		for k := g_idx - 1; k >= 0; k -= 1 {
			if entries[k].is_grace {
				if entries[k].grace_anchor == .Prev {
					continue
				}
				return -1, false
			}
			if len(entries[k].notes) > 0 {
				return k, true
			}
			return -1, false
		}
	}
	return -1, false
}

sanitize_staff_grace_anchors :: proc(staff: ^Staff) -> bool {
	if staff == nil {
		return false
	}
	changed := false
	for &sm in staff.measures {
		cap := theory.measure_capacity(sm.meta)
		for &v in sm.voices {
			for i := len(v.entries) - 1; i >= 0; i -= 1 {
				if v.entries[i].is_grace && len(v.entries[i].notes) == 0 {
					theory.destroy_entry(&v.entries[i])
					ordered_remove(&v.entries, i)
					changed = true
				}
			}
			cur_off := theory.Rational{0, 1}
			for i in 0 ..< len(v.entries) {
				e := &v.entries[i]
				if !e.is_grace {
					cur_off = theory.rational_add(cur_off, e.duration)
					continue
				}
				if e.grace_anchor != .None {
					if _, ok := find_grace_anchor_target_entry(v.entries[:], i); !ok {
						clamped_beat := cur_off
						if theory.rational_cmp(clamped_beat, cap) > 0 {
							clamped_beat = cap
						}
						e.grace_anchor = .None
						e.grace_beat = theory.rational_reduce(clamped_beat)
						changed = true
					}
				}
			}
		}
	}
	return changed
}

selected_note_articulation :: proc(s: ^Score, sn: Selected_Note) -> theory.Articulation_Kind {
	if !sn.active {
		return .None
	}
	if entry_ptr, ok := lookup_entry(
		s,
		sn.part_idx,
		sn.staff_idx,
		sn.measure_idx,
		sn.voice_idx,
		sn.entry_idx,
	); ok && len(entry_ptr.notes) > 0 {
		return entry_ptr.articulation
	}
	return .None
}

selected_note_tie_state :: proc(s: ^Score, sn: Selected_Note) -> (tie_start, tie_end: bool) {
	if !sn.active {
		return false, false
	}
	if _, note_ptr, ok := lookup_note(
		s,
		sn.part_idx,
		sn.staff_idx,
		sn.measure_idx,
		sn.voice_idx,
		sn.entry_idx,
		sn.note_idx,
	); ok {
		return note_ptr.tie_start, note_ptr.tie_end
	}
	return false, false
}

get_note_mark_layout_offset :: proc(s: ^Score, target: Layout_Target) -> ([2]f32, bool) {
	#partial switch target.kind {
	case .Accidental:
		_, note_ptr, ok := lookup_note(
			s,
			target.part_idx,
			target.staff_idx,
			target.measure_idx,
			target.voice_idx,
			target.entry_idx,
			target.note_idx,
		)
		if !ok {
			return {}, false
		}
		return note_ptr.acc_offset, true
	case .Articulation_Mark:
		entry_ptr, ok := lookup_entry(
			s,
			target.part_idx,
			target.staff_idx,
			target.measure_idx,
			target.voice_idx,
			target.entry_idx,
		)
		if !ok || len(entry_ptr.notes) == 0 || entry_ptr.articulation == .None {
			return {}, false
		}
		return entry_ptr.artic_offset, true
	}
	return {}, false
}

lookup_note_mark_layout_offset_mut :: proc(s: ^Score, target: Layout_Target) -> (^[2]f32, bool) {
	#partial switch target.kind {
	case .Accidental:
		_, note_ptr, ok := lookup_note(
			s,
			target.part_idx,
			target.staff_idx,
			target.measure_idx,
			target.voice_idx,
			target.entry_idx,
			target.note_idx,
		)
		if !ok {
			return nil, false
		}
		return &note_ptr.acc_offset, true
	case .Articulation_Mark:
		entry_ptr, ok := lookup_entry(
			s,
			target.part_idx,
			target.staff_idx,
			target.measure_idx,
			target.voice_idx,
			target.entry_idx,
		)
		if !ok || len(entry_ptr.notes) == 0 || entry_ptr.articulation == .None {
			return nil, false
		}
		return &entry_ptr.artic_offset, true
	}
	return nil, false
}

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

next_voice_entry_coords :: proc(
	staff: ^Staff,
	voice_idx, m_idx, e_idx: int,
	skip_grace: bool = false,
) -> (
	next_m, next_e: int,
	entry_ptr: ^theory.Entry,
	ok: bool,
) {
	if staff == nil || m_idx < 0 || m_idx >= len(staff.measures) || voice_idx < 0 {
		return 0, 0, nil, false
	}
	cur_m := m_idx
	cur_e := e_idx + 1
	for cur_m < len(staff.measures) {
		sm := &staff.measures[cur_m]
		if voice_idx < len(sm.voices) {
			for cur_e < len(sm.voices[voice_idx].entries) {
				cand := &sm.voices[voice_idx].entries[cur_e]
				if !skip_grace || !cand.is_grace {
					return cur_m, cur_e, cand, true
				}
				cur_e += 1
			}
		}
		if cur_m > m_idx {
			break
		}
		cur_m += 1
		cur_e = 0
	}
	return 0, 0, nil, false
}

prev_voice_entry_coords :: proc(
	staff: ^Staff,
	voice_idx, m_idx, e_idx: int,
	skip_grace: bool = false,
) -> (
	prev_m, prev_e: int,
	entry_ptr: ^theory.Entry,
	ok: bool,
) {
	if staff == nil || m_idx < 0 || m_idx >= len(staff.measures) || voice_idx < 0 {
		return 0, 0, nil, false
	}
	cur_m := m_idx
	cur_e := e_idx - 1
	for cur_m >= 0 {
		sm := &staff.measures[cur_m]
		if voice_idx < len(sm.voices) {
			if cur_e >= len(sm.voices[voice_idx].entries) {
				cur_e = len(sm.voices[voice_idx].entries) - 1
			}
			for cur_e >= 0 {
				cand := &sm.voices[voice_idx].entries[cur_e]
				if !skip_grace || !cand.is_grace {
					return cur_m, cur_e, cand, true
				}
				cur_e -= 1
			}
		}
		if cur_m < m_idx {
			break
		}
		cur_m -= 1
		if cur_m >= 0 && voice_idx < len(staff.measures[cur_m].voices) {
			cur_e = len(staff.measures[cur_m].voices[voice_idx].entries) - 1
		}
	}
	return 0, 0, nil, false
}

sanitize_staff_ties :: proc(staff: ^Staff) -> bool {
	if staff == nil {
		return false
	}
	changed := sanitize_staff_grace_anchors(staff)
	max_v := 0
	for &sm in staff.measures {
		max_v = max(max_v, len(sm.voices))
	}
	for v_idx in 0 ..< max_v {
		for m_idx in 0 ..< len(staff.measures) {
			sm := &staff.measures[m_idx]
			if v_idx >= len(sm.voices) {
				continue
			}
			entries := sm.voices[v_idx].entries[:]
			for &entry, e_idx in entries {
				if len(entry.notes) == 0 {
					continue
				}
				skip_g := !entry.is_grace
				_, _, prev_e, has_prev := prev_voice_entry_coords(
					staff,
					v_idx,
					m_idx,
					e_idx,
					skip_g,
				)
				_, _, next_e, has_next := next_voice_entry_coords(
					staff,
					v_idx,
					m_idx,
					e_idx,
					skip_g,
				)
				for &note in entry.notes {
					if note.tie_end {
						matched_prev := false
						if has_prev && len(prev_e.notes) > 0 {
							for pn in prev_e.notes {
								if pn.pitch == note.pitch && pn.tie_start {
									matched_prev = true
									break
								}
							}
						}
						if !matched_prev {
							note.tie_end = false
							changed = true
						}
					}
					if note.tie_start {
						matched_next := false
						if has_next && len(next_e.notes) > 0 {
							for nn in next_e.notes {
								if nn.pitch == note.pitch && nn.tie_end {
									matched_next = true
									break
								}
							}
						}
						if !matched_next {
							note.tie_start = false
							changed = true
						}
					}
					if !note.tie_start && !note.tie_end && abs(note.tie_arch) >= 0.0005 {
						note.tie_arch = 0.0
						changed = true
					}
				}
			}
		}
	}
	return changed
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

entry_max_resizable_duration :: proc(
	entries: []theory.Entry,
	cap: theory.Rational,
	entry_idx: int,
) -> theory.Rational {
	if entry_idx < 0 || entry_idx >= len(entries) {
		return {0, 1}
	}
	if entries[entry_idx].is_grace {
		return {16, 1}
	}
	avail := entries[entry_idx].duration
	for i in entry_idx + 1 ..< len(entries) {
		if entries[i].is_grace {
			continue
		}
		if len(entries[i].notes) > 0 {
			return avail
		}
		avail = theory.rational_add(avail, entries[i].duration)
	}
	used := theory.voice_duration_sum(entries)
	if theory.rational_cmp(cap, used) > 0 {
		avail = theory.rational_add(avail, theory.rational_sub(cap, used))
	}
	return avail
}

can_resize_entry_duration :: proc(
	entries: []theory.Entry,
	cap: theory.Rational,
	entry_idx: int,
	new_dur: theory.Rational,
) -> bool {
	if entry_idx < 0 || entry_idx >= len(entries) || new_dur.num <= 0 || new_dur.den <= 0 {
		return false
	}
	max_dur := entry_max_resizable_duration(entries, cap, entry_idx)
	return theory.rational_cmp(new_dur, max_dur) <= 0
}
