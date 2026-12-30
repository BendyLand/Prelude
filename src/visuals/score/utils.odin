package score

import "../theory"
import "core:fmt"
import "core:strings"

isolated_part_index :: proc(s: ^Score) -> (part_idx: int, ok: bool) {
	if s.isolate_part && len(s.parts) > 1 && s.active_part >= 0 && s.active_part < len(s.parts) {
		return s.active_part, true
	}
	return -1, false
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

measure_number_mode_to_string :: proc "contextless" (mode: Measure_Number_Mode) -> string {
	switch mode {
	case .Print:
		return "print"
	case .Editor_Only:
		return "hide_pdf"
	case .Off:
		return "off"
	}
	return "print"
}

measure_number_mode_label :: proc "contextless" (mode: Measure_Number_Mode) -> string {
	switch mode {
	case .Print:
		return "Show in PDF"
	case .Editor_Only:
		return "Hide in PDF"
	case .Off:
		return "Off"
	}
	return "Show in PDF"
}

string_to_measure_number_mode :: proc(str: string) -> (Measure_Number_Mode, bool) {
	trimmed := strings.trim_space(str)
	if len(trimmed) == 0 {
		return .Print, false
	}
	if strings.equal_fold(trimmed, "print") ||
	   strings.equal_fold(trimmed, "pdf") ||
	   strings.equal_fold(trimmed, "system_breaks") ||
	   strings.equal_fold(trimmed, "on") ||
	   strings.equal_fold(trimmed, "true") ||
	   strings.equal_fold(trimmed, "yes") {
		return .Print, true
	}
	if strings.equal_fold(trimmed, "hide_pdf") ||
	   strings.equal_fold(trimmed, "hidden_in_pdf") ||
	   strings.equal_fold(trimmed, "editor") ||
	   strings.equal_fold(trimmed, "editor_only") ||
	   strings.equal_fold(trimmed, "screen") {
		return .Editor_Only, true
	}
	if strings.equal_fold(trimmed, "off") ||
	   strings.equal_fold(trimmed, "none") ||
	   strings.equal_fold(trimmed, "hidden") ||
	   strings.equal_fold(trimmed, "false") ||
	   strings.equal_fold(trimmed, "no") {
		return .Off, true
	}
	return .Print, false
}

rehearsal_mark_kind_label :: proc "contextless" (kind: Rehearsal_Mark_Kind) -> string {
	switch kind {
	case .None:
		return "None"
	case .Measure_Number:
		return "Boxed Measure #"
	case .Letter:
		return "Rehearsal Letter"
	case .Custom:
		return "Custom Boxed Mark"
	}
	return "None"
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

is_text_layout_kind :: proc(kind: Layout_Target_Kind) -> bool {
	#partial switch kind {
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

active_measure_num_offsets_ptr :: proc(s: ^Score) -> ^[dynamic][2]f32 {
	if p_idx, ok := isolated_part_index(s); ok {
		return &s.parts[p_idx].measure_num_offsets
	}
	return &s.measure_num_offsets
}

active_measure_num_offsets :: proc(s: ^Score) -> [][2]f32 {
	return active_measure_num_offsets_ptr(s)[:]
}

active_measure_num_offset_at :: proc(s: ^Score, sys_idx: int) -> [2]f32 {
	offs := active_measure_num_offsets(s)
	if sys_idx >= 0 && sys_idx < len(offs) {
		return offs[sys_idx]
	}
	return {0.0, 0.0}
}

lookup_rehearsal_mark :: proc(s: ^Score, rm_idx: int) -> (^Rehearsal_Mark, bool) {
	if s == nil || rm_idx < 0 || rm_idx >= len(s.rehearsal_marks) {
		return nil, false
	}
	rm := &s.rehearsal_marks[rm_idx]
	if rm.kind == .None || (rm.kind == .Custom && len(rm.label) == 0) {
		return nil, false
	}
	return rm, true
}

find_rehearsal_mark_at_measure :: proc(s: ^Score, m_idx: int) -> (rm_idx: int, ok: bool) {
	if s == nil || m_idx < 0 {
		return -1, false
	}
	for rm, idx in s.rehearsal_marks {
		if rm.measure == m_idx && rm.kind != .None {
			if rm.kind == .Custom && len(rm.label) == 0 {
				continue
			}
			return idx, true
		}
	}
	return -1, false
}

measure_has_boxed_number :: proc(s: ^Score, m_idx: int) -> bool {
	if idx, ok := find_rehearsal_mark_at_measure(s, m_idx); ok {
		return s.rehearsal_marks[idx].kind == .Measure_Number
	}
	return false
}

system_has_visible_measure_number :: proc(
	s: ^Score,
	sys_idx, start_measure: int,
	include_editor_only: bool = false,
) -> bool {
	if s == nil || sys_idx <= 0 || start_measure <= 0 || start_measure >= measure_count(s) {
		return false
	}
	if s.measure_numbers == .Off {
		return false
	}
	if s.measure_numbers == .Editor_Only && !include_editor_only {
		return false
	}
	return !measure_has_boxed_number(s, start_measure)
}

active_rehearsal_offset_at :: proc(s: ^Score, rm_idx: int) -> [2]f32 {
	rm_ptr, ok := lookup_rehearsal_mark(s, rm_idx)
	if !ok {
		return {0.0, 0.0}
	}
	if p_idx, is_iso := isolated_part_index(s); is_iso {
		p_offs := s.parts[p_idx].rehearsal_offsets[:]
		if rm_ptr.measure >= 0 && rm_ptr.measure < len(p_offs) {
			return p_offs[rm_ptr.measure]
		}
		return {0.0, 0.0}
	}
	return rm_ptr.offset
}

format_auto_rehearsal_letter :: proc "contextless" (buf: []u8, seq_idx: int) -> string {
	if len(buf) == 0 {
		return ""
	}
	idx := max(0, seq_idx)
	ch := u8('A' + (idx % 26))
	reps := min((idx / 26) + 1, len(buf))
	for i in 0 ..< reps {
		buf[i] = ch
	}
	return string(buf[:reps])
}

rehearsal_letter_seq_before_measure :: proc(s: ^Score, m_idx: int) -> int {
	if s == nil {
		return 0
	}
	seq := 0
	for rm in s.rehearsal_marks {
		if rm.measure < m_idx && rm.kind == .Letter {
			seq += 1
		}
	}
	return seq
}

format_rehearsal_mark_text :: proc(s: ^Score, rm_idx: int, buf: []u8) -> string {
	rm_ptr, ok := lookup_rehearsal_mark(s, rm_idx)
	if !ok {
		return ""
	}
	switch rm_ptr.kind {
	case .None:
		return ""
	case .Measure_Number:
		return fmt.bprintf(buf, "%d", rm_ptr.measure + 1)
	case .Letter:
		return format_auto_rehearsal_letter(
			buf,
			rehearsal_letter_seq_before_measure(s, rm_ptr.measure),
		)
	case .Custom:
		return rm_ptr.label
	}
	return ""
}

preview_rehearsal_text_at_measure :: proc(
	s: ^Score,
	m_idx: int,
	kind: Rehearsal_Mark_Kind,
	custom_label: string,
	buf: []u8,
) -> string {
	switch kind {
	case .None:
		return ""
	case .Measure_Number:
		return fmt.bprintf(buf, "%d", max(1, m_idx + 1))
	case .Letter:
		return format_auto_rehearsal_letter(buf, rehearsal_letter_seq_before_measure(s, m_idx))
	case .Custom:
		return len(custom_label) > 0 ? custom_label : "A"
	}
	return ""
}

sort_rehearsal_marks :: proc "contextless" (marks: []Rehearsal_Mark) {
	for i := 1; i < len(marks); i += 1 {
		cur := marks[i]
		j := i - 1
		for j >= 0 && marks[j].measure > cur.measure {
			marks[j + 1] = marks[j]
			j -= 1
		}
		marks[j + 1] = cur
	}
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

@(private = "package")
find_note_pitch_index :: proc(notes: []theory.Note, target_pitch: theory.Pitch) -> int {
	for n, idx in notes {
		if n.pitch == target_pitch {
			return idx
		}
	}
	return 0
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
