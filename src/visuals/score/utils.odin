package score

import "../../shared"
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
	     .Lyric_Mark:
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

is_supported_score_filename :: proc(name: string) -> bool {
	return shared.is_supported_score_filename(name)
}

score_filename_badge :: proc(name: string) -> string {
	return shared.score_filename_badge(name)
}

detect_score_format :: proc(path: string, data: []u8) -> Score_Format {
	if len(data) >= 4 {
		if data[0] == 'M' && data[1] == 'T' && data[2] == 'h' && data[3] == 'd' {
			return .MIDI
		}
		if data[0] == 'P' && data[1] == 'K' && data[2] == 3 && data[3] == 4 {
			return .MusicXML
		}
	}
	trimmed := data
	if len(trimmed) >= 3 && trimmed[0] == 0xEF && trimmed[1] == 0xBB && trimmed[2] == 0xBF {
		trimmed = trimmed[3:]
	}
	for len(trimmed) > 0 &&
	    (trimmed[0] == ' ' || trimmed[0] == '\t' || trimmed[0] == '\r' || trimmed[0] == '\n') {
		trimmed = trimmed[1:]
	}
	if len(trimmed) >= 5 && trimmed[0] == '<' {
		head := string(trimmed[:min(len(trimmed), 128)])
		if strings.has_prefix(head, "<?xml") ||
		   strings.has_prefix(head, "<!DOCTYPE") ||
		   strings.has_prefix(head, "<score-partwise") ||
		   strings.has_prefix(head, "<score-timewise") {
			return .MusicXML
		}
	}
	last_sep := max(strings.last_index_byte(path, '/'), strings.last_index_byte(path, '\\'))
	dot := strings.last_index_byte(path, '.')
	if dot > last_sep {
		ext := path[dot:]
		if shared.equal_ci(ext, ".mid") || shared.equal_ci(ext, ".midi") {
			return .MIDI
		}
		if shared.equal_ci(ext, ".musicxml") ||
		   shared.equal_ci(ext, ".xml") ||
		   shared.equal_ci(ext, ".mxl") {
			return .MusicXML
		}
	}
	return .TOML
}

toml_path_for_source :: proc(path: string) -> string {
	if len(path) == 0 {
		return strings.clone("score.toml")
	}
	last_sep := max(strings.last_index_byte(path, '/'), strings.last_index_byte(path, '\\'))
	dot := strings.last_index_byte(path, '.')
	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	if dot > last_sep + 1 || (last_sep < 0 && dot > 0) {
		strings.write_string(&b, path[:dot])
	}
	else {
		strings.write_string(&b, path)
	}
	strings.write_string(&b, ".toml")
	return strings.clone(strings.to_string(b))
}

stem_to_default_title :: proc(path: string) -> string {
	last_sep := max(strings.last_index_byte(path, '/'), strings.last_index_byte(path, '\\'))
	base := last_sep >= 0 ? path[last_sep + 1:] : path
	if dot := strings.last_index_byte(base, '.'); dot > 0 {
		base = base[:dot]
	}
	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	for i in 0 ..< len(base) {
		c := base[i]
		if c == '_' || c == '-' {
			if len(b.buf) > 0 && b.buf[len(b.buf) - 1] != ' ' {
				strings.write_byte(&b, ' ')
			}
		}
		else {
			strings.write_byte(&b, c)
		}
	}
	res := strings.trim_space(strings.to_string(b))
	return strings.clone(len(res) > 0 ? res : "Imported Score")
}

score_export_filename :: proc(b: ^strings.Builder, s: ^Score, ext: string) -> string {
	strings.builder_reset(b)
	if len(s.file_path) > 0 {
		last_sep := max(
			strings.last_index_byte(s.file_path, '/'),
			strings.last_index_byte(s.file_path, '\\'),
		)
		dot := strings.last_index_byte(s.file_path, '.')
		if dot > last_sep + 1 || (last_sep < 0 && dot > 0) {
			strings.write_string(b, s.file_path[:dot])
			strings.write_string(b, ext)
			return strings.to_string(b^)
		}
	}
	return build_score_filename(b, s.title, ext)
}

// ---------------------------------------------------------------------------
// General MIDI Program <-> Sound_Kind Helpers (shared with io_midi.odin)
// ---------------------------------------------------------------------------

@(private = "package")
sound_to_gm_program :: proc(sound: theory.Sound_Kind, part_name: string) -> u8 {
	inst := shared.resolve_sound_instrument(sound, part_name)
	switch inst {
	case .Sine:
		return 80 // Lead 1 (square/pure)
	case .Piano:
		return 0 // Acoustic Grand Piano
	case .Harpsichord:
		return 6 // Harpsichord
	case .Guitar:
		return 24 // Acoustic Guitar (nylon)
	case .Harp:
		return 46 // Orchestral Harp
	case .Pizzicato:
		return 45 // Pizzicato Strings
	case .Mallet:
		return 12 // Marimba
	case .Brass:
		if shared.contains_ci(part_name, "trombone") {
			return 57
		}
		if shared.contains_ci(part_name, "tuba") {
			return 58
		}
		if shared.contains_ci(part_name, "horn") {
			return 60
		}
		return 56 // Trumpet
	case .Flute:
		if shared.contains_ci(part_name, "piccolo") {
			return 72
		}
		return 73 // Flute
	case .Clarinet:
		if shared.contains_ci(part_name, "alto sax") {
			return 65
		}
		if shared.contains_ci(part_name, "tenor sax") {
			return 66
		}
		if shared.contains_ci(part_name, "baritone sax") || shared.contains_ci(part_name, "bari sax") {
			return 67
		}
		if shared.contains_ci(part_name, "soprano sax") {
			return 64
		}
		return 71 // Clarinet
	case .Oboe:
		if shared.contains_ci(part_name, "english horn") || shared.contains_ci(part_name, "cor anglais") {
			return 69
		}
		if shared.contains_ci(part_name, "bassoon") {
			return 70
		}
		return 68 // Oboe
	case .Strings:
		if shared.contains_ci(part_name, "viola") {
			return 41
		}
		if shared.contains_ci(part_name, "cello") {
			return 42
		}
		if shared.contains_ci(part_name, "contrabass") || shared.contains_ci(part_name, "double bass") {
			return 43
		}
		if shared.contains_ci(part_name, "violin") {
			return 40
		}
		return 48 // String Ensemble 1
	case .Choir:
		return 52 // Choir Aahs
	}
	return 0
}

@(private = "package")
gm_program_to_sound :: proc(prog: int) -> (theory.Sound_Kind, string) {
	p := clamp(prog, 0, 127)
	switch p {
	case 0 ..= 5:
		return .Piano, "Piano"
	case 6, 7:
		return .Harpsichord, "Harpsichord"
	case 8 ..= 15, 47:
		return .Mallet, "Marimba"
	case 16 ..= 23:
		return .Choir, "Organ"
	case 24 ..= 31:
		return .Guitar, "Acoustic Guitar"
	case 32 ..= 39:
		return .Strings, "Acoustic Bass"
	case 40:
		return .Strings, "Violin"
	case 41:
		return .Strings, "Viola"
	case 42:
		return .Strings, "Violoncello"
	case 43:
		return .Strings, "Double Bass"
	case 44, 48 ..= 51:
		return .Strings, "Strings"
	case 45:
		return .Pizzicato, "Pizzicato Strings"
	case 46:
		return .Harp, "Concert Harp"
	case 52 ..= 55:
		return .Choir, "Choir"
	case 56, 59:
		return .Brass, "Trumpet"
	case 57:
		return .Brass, "Trombone"
	case 58:
		return .Brass, "Tuba"
	case 60 ..= 63:
		return .Brass, "Horn"
	case 64 ..= 67:
		return .Clarinet, "Saxophone"
	case 68:
		return .Oboe, "Oboe"
	case 69:
		return .Oboe, "English Horn"
	case 70:
		return .Oboe, "Bassoon"
	case 71:
		return .Clarinet, "Clarinet"
	case 72:
		return .Flute, "Piccolo"
	case 73 ..= 79:
		return .Flute, "Flute"
	case 80 ..= 87:
		return .Sine, "Synth Lead"
	case:
		return .Piano, "Part"
	}
}

@(private = "package")
concert_fifths_from_written :: proc(written_fifths: i8, tr: theory.Transposition) -> i8 {
	if tr.diatonic == 0 && tr.chromatic == 0 {
		return clamp(written_fifths, -7, 7)
	}
	delta := 7 * int(tr.chromatic) - 12 * int(tr.diatonic)
	fifths := int(written_fifths) + delta
	for fifths > 6 {
		fifths -= 12
	}
	for fifths < -6 {
		fifths += 12
	}
	return i8(clamp(fifths, -7, 7))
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
