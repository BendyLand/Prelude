package score

import "../theory"
import "core:strings"

build_score_filename :: proc(b: ^strings.Builder, title: string, ext: string) -> string {
	for i in 0 ..< len(title) {
		c := title[i]
		is_alnum := (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9')
		if is_alnum || c == '-' || c == '_' {
			strings.write_byte(b, c)
		}
		else if c == ' ' || c == '\t' {
			if len(b.buf) > 0 && b.buf[len(b.buf) - 1] != '_' {
				strings.write_byte(b, '_')
			}
		}
	}

	for len(b.buf) > 0 {
		last := b.buf[len(b.buf) - 1]
		if last == '_' || last == '-' {
			pop(&b.buf)
		}
		else {
			break
		}
	}

	if len(b.buf) == 0 {
		strings.write_string(b, "score")
	}
	strings.write_string(b, ext)
	return strings.to_string(b^)
}

isolated_part_index :: proc(s: ^Score) -> (part_idx: int, ok: bool) {
	if s.isolate_part && len(s.parts) > 1 && s.active_part >= 0 && s.active_part < len(s.parts) {
		return s.active_part, true
	}
	return -1, false
}

score_pdf_filename :: proc(b: ^strings.Builder, s: ^Score) -> string {
	strings.builder_reset(b)
	build_score_filename(b, s.title, "")
	if iso_idx, is_iso := isolated_part_index(s); is_iso {
		part_b := strings.builder_make()
		defer strings.builder_destroy(&part_b)
		part_name := s.parts[iso_idx].name
		part_stem := len(part_name) > 0 ? build_score_filename(&part_b, part_name, "") : "part"
		strings.write_byte(b, '_')
		strings.write_string(b, part_stem)
	}
	strings.write_string(b, ".pdf")
	return strings.to_string(b^)
}

ensure_staff_measure :: proc(
	staff: ^Staff,
	bar_idx: int,
	ts_num, ts_den: i32,
	key: i8,
	tempo_bpm: f32 = 0.0,
) {
	for len(staff.measures) <= bar_idx {
		append(&staff.measures, Staff_Measure{})
	}
	staff.measures[bar_idx].meta = theory.Measure_Meta {
		time_sig  = {ts_num, ts_den},
		key_sig   = key,
		tempo_bpm = tempo_bpm,
	}
}

measure_count :: proc(s: ^Score) -> int {
	n := 0
	for &part in s.parts {
		for &staff in part.staves {
			n = max(n, len(staff.measures))
		}
	}
	return n
}

measure_meta_at :: proc(s: ^Score, m_idx: int) -> theory.Measure_Meta {
	if m_idx >= 0 {
		for &part in s.parts {
			for &staff in part.staves {
				if m_idx < len(staff.measures) {
					return staff.measures[m_idx].meta
				}
			}
		}
	}
	return theory.Measure_Meta{time_sig = {4, 4}, key_sig = 0}
}

measure_effective_bpm :: proc(s: ^Score, m_idx: int) -> f32 {
	return theory.effective_tempo_bpm(measure_meta_at(s, m_idx))
}

measure_explicit_bpm :: proc(s: ^Score, m_idx: int) -> (bpm: f32, has_explicit: bool) {
	meta := measure_meta_at(s, m_idx)
	if meta.tempo_bpm > 0.0 {
		return theory.clamp_tempo_bpm(meta.tempo_bpm), true
	}
	return theory.effective_tempo_bpm(meta), false
}

view_mode_to_string :: proc(mode: View_Mode) -> string {
	switch mode {
	case .Page_Vertical:
		return "page_vertical"
	case .Page_Horizontal:
		return "page_horizontal"
	case .Scroll:
		return "scroll"
	}
	return "page_vertical"
}

string_to_view_mode :: proc(str: string) -> (View_Mode, bool) {
	switch str {
	case "page_vertical", "vertical":
		return .Page_Vertical, true
	case "page_horizontal", "horizontal":
		return .Page_Horizontal, true
	case "scroll", "continuous":
		return .Scroll, true
	}
	return .Page_Vertical, false
}

view_mode_label :: proc(mode: View_Mode) -> string {
	switch mode {
	case .Page_Vertical:
		return "Pages V"
	case .Page_Horizontal:
		return "Pages H"
	case .Scroll:
		return "Scroll"
	}
	return "Pages V"
}

visible_part_range :: proc(s: ^Score) -> (p_lo, p_hi: int) {
	if p_idx, ok := isolated_part_index(s); ok {
		return p_idx, p_idx + 1
	}
	return 0, len(s.parts)
}

active_breaks_ptr :: proc(s: ^Score) -> ^[dynamic]Measure_Break {
	if p_idx, ok := isolated_part_index(s); ok {
		return &s.parts[p_idx].breaks
	}
	return &s.breaks
}

active_breaks :: proc(s: ^Score) -> []Measure_Break {
	return active_breaks_ptr(s)[:]
}

active_measure_weights_ptr :: proc(s: ^Score) -> ^[dynamic]f32 {
	if p_idx, ok := isolated_part_index(s); ok {
		return &s.parts[p_idx].measure_weights
	}
	return &s.measure_weights
}

active_measure_weights :: proc(s: ^Score) -> []f32 {
	return active_measure_weights_ptr(s)[:]
}

active_sys_widths_ptr :: proc(s: ^Score) -> ^[dynamic]f32 {
	if p_idx, ok := isolated_part_index(s); ok {
		return &s.parts[p_idx].sys_widths
	}
	return &s.sys_widths
}

active_sys_widths :: proc(s: ^Score) -> []f32 {
	return active_sys_widths_ptr(s)[:]
}

total_staff_count :: proc(s: ^Score) -> int {
	p_lo, p_hi := visible_part_range(s)
	total := 0
	for p_idx in p_lo ..< p_hi {
		total += len(s.parts[p_idx].staves)
	}
	return total
}

staff_at_flat_index :: proc(s: ^Score, flat_idx: int) -> (part_idx, staff_idx: int, ok: bool) {
	if flat_idx < 0 {
		return 0, 0, false
	}
	p_lo, p_hi := visible_part_range(s)
	cur := 0
	for p_idx in p_lo ..< p_hi {
		for _, s_idx in s.parts[p_idx].staves {
			if cur == flat_idx {
				return p_idx, s_idx, true
			}
			cur += 1
		}
	}
	return 0, 0, false
}

staff_flat_index :: proc(s: ^Score, target_part, target_staff: int) -> (flat_idx: int, ok: bool) {
	p_lo, p_hi := visible_part_range(s)
	if target_part < p_lo || target_part >= p_hi {
		return 0, false
	}
	if target_staff < 0 || target_staff >= len(s.parts[target_part].staves) {
		return 0, false
	}
	cur := 0
	for p_idx in p_lo ..< target_part {
		cur += len(s.parts[p_idx].staves)
	}
	return cur + target_staff, true
}

ensure_breaks_slice_len :: proc(breaks: ^[dynamic]Measure_Break, total: int) {
	for len(breaks^) < total {
		append(breaks, Measure_Break.Auto)
	}
}

ensure_breaks_len :: proc(s: ^Score, total: int) {
	ensure_breaks_slice_len(&s.breaks, total)
}

ensure_active_breaks_len :: proc(s: ^Score, total: int) {
	ensure_breaks_slice_len(active_breaks_ptr(s), total)
}

barline_style_at :: proc(s: ^Score, m_idx: int) -> theory.Barline_Style {
	if m_idx == -1 {
		return s.start_barline
	}
	if m_idx >= 0 && m_idx < len(s.barlines) {
		return s.barlines[m_idx]
	}
	return .Single_Thin
}

system_opening_barline :: proc(s: ^Score, sys_start_m: int) -> (theory.Barline_Style, bool) {
	if sys_start_m == 0 {
		if s.start_barline != .Single_Thin && s.start_barline != .Invisible {
			return s.start_barline, true
		}
		return .Single_Thin, false
	}
	if sys_start_m > 0 {
		prev := barline_style_at(s, sys_start_m - 1)
		if prev == .Repeat_Start || prev == .Repeat_Both {
			return .Repeat_Start, true
		}
	}
	return .Single_Thin, false
}

effective_right_barline :: proc(s: ^Score, m_idx: int, is_sys_end: bool) -> theory.Barline_Style {
	raw := barline_style_at(s, m_idx)
	if is_sys_end && m_idx + 1 < measure_count(s) {
		if raw == .Repeat_Start {
			return .Single_Thin
		}
		if raw == .Repeat_Both {
			return .Repeat_End
		}
	}
	return raw
}

ensure_barlines_len :: proc(s: ^Score, total: int) {
	for len(s.barlines) < total {
		append(&s.barlines, theory.Barline_Style.Single_Thin)
	}
}

ensure_weights_slice_len :: proc(weights: ^[dynamic]f32, total: int) {
	for len(weights^) < total {
		append(weights, 1.0)
	}
}

ensure_weights_len :: proc(s: ^Score, total: int) {
	ensure_weights_slice_len(&s.measure_weights, total)
}

ensure_active_weights_len :: proc(s: ^Score, total: int) {
	ensure_weights_slice_len(active_measure_weights_ptr(s), total)
}

lookup_entry :: proc(
	s: ^Score,
	part_idx, staff_idx, measure_idx, voice_idx, entry_idx: int,
) -> (
	^theory.Entry,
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
	if measure_idx < 0 || measure_idx >= len(staff.measures) {
		return nil, false
	}
	sm := &staff.measures[measure_idx]
	if voice_idx < 0 || voice_idx >= len(sm.voices) {
		return nil, false
	}
	voice := &sm.voices[voice_idx]
	if entry_idx < 0 || entry_idx >= len(voice.entries) {
		return nil, false
	}
	return &voice.entries[entry_idx], true
}

lookup_note :: proc(
	s: ^Score,
	part_idx, staff_idx, measure_idx, voice_idx, entry_idx, note_idx: int,
) -> (
	^theory.Entry,
	^theory.Note,
	bool,
) {
	entry_ptr, ok := lookup_entry(s, part_idx, staff_idx, measure_idx, voice_idx, entry_idx)
	if !ok || note_idx < 0 || note_idx >= len(entry_ptr.notes) {
		return nil, nil, false
	}
	return entry_ptr, &entry_ptr.notes[note_idx], true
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

voice_entry_effective_beat :: proc(entries: []theory.Entry, idx: int) -> theory.Rational {
	if idx < 0 || len(entries) == 0 {
		return {0, 1}
	}
	limit := min(idx, len(entries) - 1)
	cur := theory.Rational{0, 1}
	prev_reg_onset := theory.Rational{0, 1}
	for i in 0 ..= limit {
		e := &entries[i]
		if !e.is_grace {
			if i == limit {
				return cur
			}
			prev_reg_onset = cur
			cur = theory.rational_add(cur, e.duration)
		}
		else if i == limit {
			switch e.grace_anchor {
			case .Next:
				return cur
			case .Prev:
				return prev_reg_onset
			case .None:
				return e.grace_beat
			}
		}
	}
	return cur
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
					delete(v.entries[i].notes)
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

compare_dynamic_pos :: proc(m0: int, b0: theory.Rational, m1: int, b1: theory.Rational) -> int {
	if m0 < m1 {
		return -1
	}
	if m0 > m1 {
		return 1
	}
	return theory.rational_cmp(b0, b1)
}

is_dynamic_layout_kind :: proc(kind: Layout_Target_Kind) -> bool {
	#partial switch kind {
	case .Dynamic_Point, .Dynamic_Start, .Dynamic_End, .Dynamic_Body:
		return true
	}
	return false
}

is_phrase_layout_kind :: proc(kind: Layout_Target_Kind) -> bool {
	#partial switch kind {
	case .Phrase_Start, .Phrase_End, .Phrase_Body, .Phrase_Peak:
		return true
	}
	return false
}

is_curve_peak_layout_kind :: proc(kind: Layout_Target_Kind) -> bool {
	return kind == .Phrase_Peak || kind == .Tie_Peak
}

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

is_text_layout_kind :: proc(kind: Layout_Target_Kind) -> bool {
	#partial switch kind {
	case .Title_Text,
	     .Subtitle_Text,
	     .Composer_Text,
	     .Part_Header_Text,
	     .Part_Label_Text,
	     .Tempo_Mark,
	     .Staff_Text_Mark,
	     .Page_Text_Mark:
		return true
	}
	return false
}

is_page_margin_layout_kind :: proc "contextless" (kind: Layout_Target_Kind) -> bool {
	#partial switch kind {
	case .Margin_Left, .Margin_Right, .Margin_Top, .Margin_Bottom:
		return true
	}
	return false
}

is_staff_position_layout_kind :: proc "contextless" (kind: Layout_Target_Kind) -> bool {
	return kind == .System_Pos || kind == .Staff_Spacing
}

is_note_mark_layout_kind :: proc "contextless" (kind: Layout_Target_Kind) -> bool {
	return kind == .Accidental || kind == .Articulation_Mark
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

system_height_at :: proc "contextless" (layout: ^Score_Layout, sys_idx: int) -> f32 {
	if sys_idx >= 0 && sys_idx < layout.system_count && layout.systems[sys_idx].system_h > 0.0 {
		return layout.systems[sys_idx].system_h
	}
	return layout.system_h
}

staff_y_in_system :: proc "contextless" (layout: ^Score_Layout, sys_idx, flat_staff: int) -> f32 {
	has_sys := sys_idx >= 0 && sys_idx < layout.system_count
	base_y := has_sys ? layout.systems[sys_idx].y : layout.first_staff_y
	if flat_staff <= 0 {
		return base_y
	}
	use_sys_offs := has_sys && layout.systems[sys_idx].system_h > 0.0
	if flat_staff < MAX_STAVES {
		off := use_sys_offs ? layout.systems[sys_idx].staff_y_off[flat_staff] : layout.staff_y_off[flat_staff]
		return base_y + off
	}
	last_off :=
		use_sys_offs ? layout.systems[sys_idx].staff_y_off[MAX_STAVES - 1] : layout.staff_y_off[MAX_STAVES - 1]
	return base_y + last_off + f32(flat_staff - (MAX_STAVES - 1)) * layout.staff_step_y
}

has_f32_offset :: proc "contextless" (v: f32) -> bool {
	return abs(v) >= 0.0005
}

ensure_zero_f32_slice_len :: proc(arr: ^[dynamic]f32, total: int) {
	for len(arr^) < total {
		append(arr, 0.0)
	}
}

active_staff_gaps_ptr :: proc(s: ^Score) -> ^[dynamic]f32 {
	if p_idx, ok := isolated_part_index(s); ok {
		return &s.parts[p_idx].staff_gaps
	}
	return &s.staff_gaps
}

active_staff_gaps :: proc(s: ^Score) -> []f32 {
	return active_staff_gaps_ptr(s)[:]
}

active_staff_gap_at :: proc(s: ^Score, flat_staff: int) -> f32 {
	gaps := active_staff_gaps(s)
	if flat_staff > 0 && flat_staff < len(gaps) {
		return gaps[flat_staff]
	}
	return 0.0
}

active_sys_staff_gaps_ptr :: proc(s: ^Score) -> ^[dynamic]Sys_Staff_Gap {
	if p_idx, ok := isolated_part_index(s); ok {
		return &s.parts[p_idx].sys_staff_gaps
	}
	return &s.sys_staff_gaps
}

active_sys_staff_gaps :: proc(s: ^Score) -> []Sys_Staff_Gap {
	return active_sys_staff_gaps_ptr(s)[:]
}

active_sys_staff_gap_at :: proc(s: ^Score, sys_idx, flat_staff: int) -> (f32, bool) {
	if sys_idx < 0 || sys_idx >= MAX_SYSTEMS || flat_staff <= 0 || flat_staff >= MAX_STAVES {
		return 0.0, false
	}
	for entry in active_sys_staff_gaps(s) {
		if int(entry.sys_idx) == sys_idx && int(entry.flat_staff) == flat_staff {
			if has_f32_offset(entry.gap) {
				return entry.gap, true
			}
			return 0.0, false
		}
	}
	return 0.0, false
}

set_sys_staff_gap_in_list :: proc(
	list: ^[dynamic]Sys_Staff_Gap,
	sys_idx, flat_staff: int,
	gap: f32,
) {
	if list == nil ||
	   sys_idx < 0 ||
	   sys_idx >= MAX_SYSTEMS ||
	   flat_staff <= 0 ||
	   flat_staff >= MAX_STAVES {
		return
	}
	for i in 0 ..< len(list^) {
		if int(list[i].sys_idx) == sys_idx && int(list[i].flat_staff) == flat_staff {
			if has_f32_offset(gap) {
				list[i].gap = gap
			}
			else {
				ordered_remove(list, i)
			}
			return
		}
	}
	if !has_f32_offset(gap) {
		return
	}
	insert_at := len(list^)
	for i in 0 ..< len(list^) {
		cur_s := int(list[i].sys_idx)
		cur_f := int(list[i].flat_staff)
		if sys_idx < cur_s || (sys_idx == cur_s && flat_staff < cur_f) {
			insert_at = i
			break
		}
	}
	inject_at(
		list,
		insert_at,
		Sys_Staff_Gap{sys_idx = i16(sys_idx), flat_staff = i16(flat_staff), gap = gap},
	)
}

set_active_sys_staff_gap_at :: proc(s: ^Score, sys_idx, flat_staff: int, gap: f32) {
	set_sys_staff_gap_in_list(active_sys_staff_gaps_ptr(s), sys_idx, flat_staff, gap)
}

clear_active_sys_staff_gaps_for_staff :: proc(s: ^Score, flat_staff: int) -> bool {
	list := active_sys_staff_gaps_ptr(s)
	removed := false
	for i := len(list^) - 1; i >= 0; i -= 1 {
		if int(list[i].flat_staff) == flat_staff {
			if has_f32_offset(list[i].gap) {
				removed = true
			}
			ordered_remove(list, i)
		}
	}
	return removed
}

effective_staff_gap_at :: proc(s: ^Score, sys_idx, flat_staff: int) -> f32 {
	base := active_staff_gap_at(s, flat_staff)
	sys_delta, _ := active_sys_staff_gap_at(s, sys_idx, flat_staff)
	return base + sys_delta
}

active_sys_y_offsets_ptr :: proc(s: ^Score) -> ^[dynamic]f32 {
	if p_idx, ok := isolated_part_index(s); ok {
		return &s.parts[p_idx].sys_y_offsets
	}
	return &s.sys_y_offsets
}

active_sys_y_offsets :: proc(s: ^Score) -> []f32 {
	return active_sys_y_offsets_ptr(s)[:]
}

active_sys_y_offset_at :: proc(s: ^Score, sys_idx: int) -> f32 {
	offs := active_sys_y_offsets(s)
	if sys_idx >= 0 && sys_idx < len(offs) {
		return offs[sys_idx]
	}
	return 0.0
}

has_vec2_offset :: proc "contextless" (v: [2]f32) -> bool {
	return abs(v.x) >= 0.0005 || abs(v.y) >= 0.0005
}

ensure_vec2_slice_len :: proc(arr: ^[dynamic][2]f32, total: int) {
	for len(arr^) < total {
		append(arr, [2]f32{0.0, 0.0})
	}
}

active_tempo_offsets_ptr :: proc(s: ^Score) -> ^[dynamic][2]f32 {
	if p_idx, ok := isolated_part_index(s); ok {
		return &s.parts[p_idx].tempo_offsets
	}
	return &s.tempo_offsets
}

active_tempo_offsets :: proc(s: ^Score) -> [][2]f32 {
	return active_tempo_offsets_ptr(s)[:]
}

active_tempo_offset_at :: proc(s: ^Score, m_idx: int) -> [2]f32 {
	offs := active_tempo_offsets(s)
	if m_idx >= 0 && m_idx < len(offs) {
		return offs[m_idx]
	}
	return {0.0, 0.0}
}

part_label_offset_at :: proc(part: ^Part, sys_idx: int) -> [2]f32 {
	if part != nil && sys_idx >= 0 && sys_idx < len(part.label_offsets) {
		return part.label_offsets[sys_idx]
	}
	return {0.0, 0.0}
}

measure_has_visible_tempo_mark :: proc(s: ^Score, m_idx: int) -> bool {
	if m_idx < 0 || m_idx >= measure_count(s) {
		return false
	}
	meta := measure_meta_at(s, m_idx)
	if meta.tempo_bpm <= 0.0 {
		return false
	}
	if m_idx == 0 {
		return true
	}
	prev_meta := measure_meta_at(s, m_idx - 1)
	return abs(meta.tempo_bpm - prev_meta.tempo_bpm) >= 0.05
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

remap_moved_part_index :: proc(idx, src_idx, dst_idx: int) -> int {
	if idx == src_idx {
		return dst_idx
	}
	if src_idx < dst_idx && idx > src_idx && idx <= dst_idx {
		return idx - 1
	}
	if dst_idx < src_idx && idx >= dst_idx && idx < src_idx {
		return idx + 1
	}
	return idx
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