package score

import "../theory"
import "core:fmt"
import "core:strings"

editor_tool_rehearsal_custom_str :: proc "contextless" (tool: ^Editor_Tool) -> string {
	if tool == nil {
		return ""
	}
	n := min(int(tool.rehearsal_label_len), len(tool.rehearsal_label))
	return string(tool.rehearsal_label[:n])
}

set_editor_tool_rehearsal_custom :: proc(tool: ^Editor_Tool, text: string) {
	if tool == nil {
		return
	}
	trimmed := strings.trim_space(text)
	n := min(len(trimmed), len(tool.rehearsal_label))
	if n > 0 {
		copy(tool.rehearsal_label[:n], trimmed[:n])
	}
	tool.rehearsal_label_len = u8(n)
}

set_measure_number_mode :: proc(s: ^Score, mode: Measure_Number_Mode) -> bool {
	if s == nil || s.measure_numbers == mode {
		return false
	}
	s.measure_numbers = mode
	return true
}

cycle_measure_number_mode :: proc(s: ^Score) -> bool {
	if s == nil {
		return false
	}
	switch s.measure_numbers {
	case .Print:
		s.measure_numbers = .Editor_Only
	case .Editor_Only:
		s.measure_numbers = .Off
	case .Off:
		s.measure_numbers = .Print
	}
	return true
}

remove_rehearsal_mark_at_measure :: proc(s: ^Score, measure_idx: int) -> bool {
	if s == nil || measure_idx < 0 {
		return false
	}
	removed := false
	for i := len(s.rehearsal_marks) - 1; i >= 0; i -= 1 {
		if s.rehearsal_marks[i].measure == measure_idx {
			if len(s.rehearsal_marks[i].label) > 0 {
				delete(s.rehearsal_marks[i].label)
			}
			ordered_remove(&s.rehearsal_marks, i)
			removed = true
		}
	}
	if removed {
		for &part in s.parts {
			if measure_idx < len(part.rehearsal_offsets) {
				part.rehearsal_offsets[measure_idx] = {0.0, 0.0}
			}
		}
	}
	return removed
}

set_rehearsal_mark :: proc(
	s: ^Score,
	measure_idx: int,
	kind: Rehearsal_Mark_Kind,
	custom_label: string = "",
) -> bool {
	if s == nil || measure_idx < 0 || measure_idx >= max(1, measure_count(s)) {
		return false
	}
	if kind == .None {
		return remove_rehearsal_mark_at_measure(s, measure_idx)
	}
	trimmed := kind == .Custom ? strings.trim_space(custom_label) : ""
	if kind == .Custom && len(trimmed) == 0 {
		return remove_rehearsal_mark_at_measure(s, measure_idx)
	}

	if existing_idx, found := find_rehearsal_mark_at_measure(s, measure_idx); found {
		rm := &s.rehearsal_marks[existing_idx]
		if rm.kind == kind && (kind != .Custom || rm.label == trimmed) {
			return false
		}
		if len(rm.label) > 0 {
			delete(rm.label)
			rm.label = ""
		}
		rm.kind = kind
		if kind == .Custom {
			rm.label = strings.clone(trimmed)
		}
		return true
	}

	insert_at := len(s.rehearsal_marks)
	for rm, i in s.rehearsal_marks {
		if rm.measure > measure_idx {
			insert_at = i
			break
		}
	}
	inject_at(
		&s.rehearsal_marks,
		insert_at,
		Rehearsal_Mark {
			kind    = kind,
			measure = measure_idx,
			label   = kind == .Custom ? strings.clone(trimmed) : "",
		},
	)
	return true
}

toggle_rehearsal_mark :: proc(
	s: ^Score,
	measure_idx: int,
	kind: Rehearsal_Mark_Kind,
	custom_label: string = "",
) -> bool {
	if s == nil || measure_idx < 0 || measure_idx >= max(1, measure_count(s)) || kind == .None {
		return false
	}
	trimmed := kind == .Custom ? strings.trim_space(custom_label) : ""
	if kind == .Custom && len(trimmed) == 0 {
		trimmed = "A"
	}
	if existing_idx, found := find_rehearsal_mark_at_measure(s, measure_idx); found {
		rm := s.rehearsal_marks[existing_idx]
		if rm.kind == kind && (kind != .Custom || rm.label == trimmed) {
			return remove_rehearsal_mark_at_measure(s, measure_idx)
		}
	}
	return set_rehearsal_mark(s, measure_idx, kind, trimmed)
}

clear_selection_rehearsal_marks :: proc(s: ^Score, sel: Selection) -> bool {
	if s == nil || !sel.active {
		return false
	}
	total := measure_count(s)
	if total <= 0 {
		return false
	}
	m_lo := clamp(sel.start_measure, 0, total - 1)
	m_hi := clamp(sel.end_measure, m_lo, total - 1)
	changed := false
	for m in m_lo ..= m_hi {
		if remove_rehearsal_mark_at_measure(s, m) {
			changed = true
		}
	}
	return changed
}

apply_selection_rehearsal_mark :: proc(
	s: ^Score,
	sel: Selection,
	kind: Rehearsal_Mark_Kind,
	custom_label: string = "",
) -> bool {
	if s == nil || !sel.active {
		return false
	}
	total := measure_count(s)
	if total <= 0 {
		return false
	}
	m_target := clamp(sel.start_measure, 0, total - 1)
	if kind == .None {
		return clear_selection_rehearsal_marks(s, sel)
	}
	return toggle_rehearsal_mark(s, m_target, kind, custom_label)
}

@(private = "package")
import_musicxml_rehearsal_direction :: proc(
	s: ^Score,
	staff: ^Staff,
	m_idx: int,
	dir_beat: theory.Rational,
	rtxt: string,
	is_top_part: bool,
) {
	if len(rtxt) == 0 {
		delete(rtxt)
		return
	}
	if is_top_part && dir_beat.num <= 0 && m_idx >= 0 && m_idx < MAX_MEASURES {
		num_buf: [16]u8
		bar_num_str := fmt.bprintf(num_buf[:], "%d", m_idx + 1)
		kind: Rehearsal_Mark_Kind = rtxt == bar_num_str ? .Measure_Number : .Custom
		lbl := kind == .Custom ? rtxt : ""
		if kind != .Custom {
			delete(rtxt)
		}
		for &existing in s.rehearsal_marks {
			if existing.measure == m_idx {
				delete(existing.label)
				existing.kind = kind
				existing.label = lbl
				return
			}
		}
		insert_at := len(s.rehearsal_marks)
		for rm, i in s.rehearsal_marks {
			if rm.measure > m_idx {
				insert_at = i
				break
			}
		}
		inject_at(
			&s.rehearsal_marks,
			insert_at,
			Rehearsal_Mark{kind = kind, measure = m_idx, label = lbl},
		)
		return
	}
	rb := strings.builder_make()
	strings.write_byte(&rb, '[')
	strings.write_string(&rb, rtxt)
	strings.write_byte(&rb, ']')
	delete(rtxt)
	append(
		&staff.texts,
		Staff_Text {
			text    = strings.to_string(rb),
			measure = m_idx,
			beat    = dir_beat,
			style   = theory.Text_Style {
				font  = .Sans,
				bold  = true,
				align = .Left,
				size  = 11.5,
			},
		},
	)
}
