package score

import "../layer"
import "../theory"
import "core:strings"

lyric_cursor_sync_bounds :: proc(s: ^Score, cur: ^Lyric_Cursor, select_all: bool = false) {
	if cur == nil || !cur.active {
		return
	}
	cur.verse = clamp(cur.verse, 0, theory.MAX_LYRIC_VERSES - 1)
	syl_len := 0
	if syl_ptr, ok := lookup_lyric_syllable(
		s,
		cur.part_idx,
		cur.staff_idx,
		cur.measure_idx,
		cur.voice_idx,
		cur.entry_idx,
		cur.verse,
	); ok {
		syl_len = len(syl_ptr.text)
	}
	if select_all {
		cur.sel_anchor = 0
		cur.caret = syl_len
	}
	else {
		cur.caret = clamp(cur.caret, 0, syl_len)
		cur.sel_anchor = clamp(cur.sel_anchor, 0, syl_len)
	}
}

lyric_cursor_validate :: proc(s: ^Score, cur: ^Lyric_Cursor) -> bool {
	if cur == nil || !cur.active {
		return false
	}
	entry_ptr, ok := lookup_entry(
		s,
		cur.part_idx,
		cur.staff_idx,
		cur.measure_idx,
		cur.voice_idx,
		cur.entry_idx,
	)
	if !ok || entry_ptr.is_grace || len(entry_ptr.notes) == 0 {
		cur^ = {}
		return false
	}
	if _, vis_ok := staff_flat_index(s, cur.part_idx, cur.staff_idx); !vis_ok {
		cur^ = {}
		return false
	}
	lyric_cursor_sync_bounds(s, cur, false)
	return true
}

lyric_cursor_for_note :: proc(
	s: ^Score,
	part_idx, staff_idx, measure_idx, voice_idx, entry_idx, verse: int,
	select_all: bool = true,
) -> (
	Lyric_Cursor,
	bool,
) {
	entry_ptr, ok := lookup_entry(s, part_idx, staff_idx, measure_idx, voice_idx, entry_idx)
	if !ok || entry_ptr.is_grace || len(entry_ptr.notes) == 0 {
		return {}, false
	}
	cur := Lyric_Cursor {
		active      = true,
		part_idx    = part_idx,
		staff_idx   = staff_idx,
		measure_idx = measure_idx,
		voice_idx   = voice_idx,
		entry_idx   = entry_idx,
		verse       = clamp(verse, 0, theory.MAX_LYRIC_VERSES - 1),
	}
	lyric_cursor_sync_bounds(s, &cur, select_all)
	return cur, true
}

first_lyric_cursor_in_selection :: proc(
	s: ^Score,
	sel: Selection,
	verse: int = 0,
) -> (
	Lyric_Cursor,
	bool,
) {
	if !sel.active {
		return {}, false
	}
	total_staves := total_staff_count(s)
	if total_staves <= 0 {
		return {}, false
	}
	s_lo := clamp(sel.start_staff, 0, total_staves - 1)
	s_hi := clamp(sel.end_staff, s_lo, total_staves - 1)
	start_b, _ := selection_beat_bounds(s, sel)
	for flat_s in s_lo ..= s_hi {
		p_idx, st_idx, ok := staff_at_flat_index(s, flat_s)
		if !ok {
			continue
		}
		if m_i, v_i, e_i, found := first_singable_lyric_entry_in_staff(
			s,
			p_idx,
			st_idx,
			sel.start_measure,
			start_b,
		); found && m_i <= sel.end_measure {
			return lyric_cursor_for_note(s, p_idx, st_idx, m_i, v_i, e_i, verse, true)
		}
	}
	return {}, false
}

lyric_cursor_active_text :: proc(
	s: ^Score,
	cur: Lyric_Cursor,
) -> (
	text: string,
	link: theory.Lyric_Link,
	has_syl: bool,
) {
	if !cur.active {
		return "", .None, false
	}
	if syl_ptr, ok := lookup_lyric_syllable(
		s,
		cur.part_idx,
		cur.staff_idx,
		cur.measure_idx,
		cur.voice_idx,
		cur.entry_idx,
		cur.verse,
	); ok {
		return syl_ptr.text, syl_ptr.link, true
	}
	return "", .None, false
}

lyric_cursor_step_note :: proc(
	s: ^Score,
	cur: ^Lyric_Cursor,
	dir: int,
	select_all: bool = true,
) -> bool {
	if !lyric_cursor_validate(s, cur) || dir == 0 {
		return false
	}
	next_m, next_e, ok := find_singable_lyric_entry_in_voice(
		s,
		cur.part_idx,
		cur.staff_idx,
		cur.voice_idx,
		cur.measure_idx,
		cur.entry_idx,
		dir,
		true,
	)
	if !ok {
		return false
	}
	cur.measure_idx = next_m
	cur.entry_idx = next_e
	lyric_cursor_sync_bounds(s, cur, select_all)
	return true
}

lyric_cursor_step_verse :: proc(s: ^Score, cur: ^Lyric_Cursor, delta: int) -> bool {
	if !lyric_cursor_validate(s, cur) || delta == 0 {
		return false
	}
	next_v := clamp(cur.verse + delta, 0, theory.MAX_LYRIC_VERSES - 1)
	if next_v == cur.verse {
		return false
	}
	cur.verse = next_v
	lyric_cursor_sync_bounds(s, cur, true)
	return true
}

@(private = "file")
load_cursor_text_buf :: proc(
	s: ^Score,
	cur: Lyric_Cursor,
) -> (
	tb: layer.Text_Buf,
	link: theory.Lyric_Link,
) {
	txt, lnk, has_s := lyric_cursor_active_text(s, cur)
	if has_s {
		layer.text_buf_set(&tb, txt)
		return tb, lnk
	}
	return {}, .None
}

@(private = "file")
commit_cursor_text_buf :: proc(
	s: ^Score,
	cur: ^Lyric_Cursor,
	tb: ^layer.Text_Buf,
	link: theory.Lyric_Link,
) -> bool {
	entry_ptr, ok := lookup_entry(
		s,
		cur.part_idx,
		cur.staff_idx,
		cur.measure_idx,
		cur.voice_idx,
		cur.entry_idx,
	)
	if !ok || entry_ptr.is_grace || len(entry_ptr.notes) == 0 {
		return false
	}
	str := layer.text_buf_str(tb)
	eff_link := link
	if len(str) > 0 && eff_link == .Melisma {
		eff_link = .None
	}
	return theory.set_entry_lyric(entry_ptr, cur.verse, str, eff_link)
}

@(private = "file")
delete_cursor_selection_if_any :: proc(tb: ^layer.Text_Buf, cur: ^Lyric_Cursor) -> bool {
	if cur.caret == cur.sel_anchor {
		return false
	}
	lo := min(cur.caret, cur.sel_anchor)
	hi := max(cur.caret, cur.sel_anchor)
	layer.text_buf_delete_range(tb, lo, hi)
	cur.caret = lo
	cur.sel_anchor = lo
	return true
}

// Finale-style "Type Into Score" character handler:
// - Normal ASCII characters insert at caret
// - Space (without Shift) ends word and advances to the next singable note in the voice
// - '-' marks syllable as hyphenated and advances to the next singable note
// - '_' marks/extends a melisma extender rule and advances to the next singable note
lyric_cursor_insert_text :: proc(
	s: ^Score,
	cur: ^Lyric_Cursor,
	bytes: []u8,
	shift_space: bool = false,
) -> (
	mutated: bool,
	moved: bool,
) {
	if !lyric_cursor_validate(s, cur) {
		return false, false
	}
	entry_ptr, ok := lookup_entry(
		s,
		cur.part_idx,
		cur.staff_idx,
		cur.measure_idx,
		cur.voice_idx,
		cur.entry_idx,
	)
	if !ok {
		return false, false
	}

	for b in bytes {
		if b < 0x20 || b > 0x7E {
			continue
		}
		if b == ' ' && !shift_space {
			tb, lnk := load_cursor_text_buf(s, cur^)
			if tb.len > 0 && lnk != .None {
				if commit_cursor_text_buf(s, cur, &tb, .None) {
					mutated = true
				}
			}
			if lyric_cursor_step_note(s, cur, 1, true) {
				moved = true
			}
			entry_ptr, _ = lookup_entry(
				s,
				cur.part_idx,
				cur.staff_idx,
				cur.measure_idx,
				cur.voice_idx,
				cur.entry_idx,
			)
			continue
		}
		if b == '-' {
			tb, _ := load_cursor_text_buf(s, cur^)
			if tb.len > 0 {
				if commit_cursor_text_buf(s, cur, &tb, .Hyphen) {
					mutated = true
				}
			}
			if lyric_cursor_step_note(s, cur, 1, true) {
				moved = true
			}
			entry_ptr, _ = lookup_entry(
				s,
				cur.part_idx,
				cur.staff_idx,
				cur.measure_idx,
				cur.voice_idx,
				cur.entry_idx,
			)
			continue
		}
		if b == '_' {
			tb, _ := load_cursor_text_buf(s, cur^)
			if tb.len > 0 {
				if commit_cursor_text_buf(s, cur, &tb, .Extender) {
					mutated = true
				}
				if lyric_cursor_step_note(s, cur, 1, true) {
					moved = true
					if next_e, n_ok := lookup_entry(
						s,
						cur.part_idx,
						cur.staff_idx,
						cur.measure_idx,
						cur.voice_idx,
						cur.entry_idx,
					); n_ok {
						if _, has_existing := theory.entry_lyric_for_verse(next_e, cur.verse);
						   !has_existing {
							if theory.set_entry_lyric(next_e, cur.verse, "", .Melisma) {
								mutated = true
							}
							lyric_cursor_sync_bounds(s, cur, false)
						}
					}
				}
			}
			else if entry_ptr != nil {
				if theory.set_entry_lyric(entry_ptr, cur.verse, "", .Melisma) {
					mutated = true
				}
				if lyric_cursor_step_note(s, cur, 1, true) {
					moved = true
				}
			}
			entry_ptr, _ = lookup_entry(
				s,
				cur.part_idx,
				cur.staff_idx,
				cur.measure_idx,
				cur.voice_idx,
				cur.entry_idx,
			)
			continue
		}

		// Printable lyric text character
		tb, lnk := load_cursor_text_buf(s, cur^)
		if delete_cursor_selection_if_any(&tb, cur) {
			mutated = true
		}
		ch := [1]u8{b}
		if layer.text_buf_insert_ascii(&tb, &cur.caret, ch[:]) {
			cur.sel_anchor = cur.caret
			keep_link := (lnk == .Hyphen || lnk == .Extender) ? lnk : theory.Lyric_Link.None
			if commit_cursor_text_buf(s, cur, &tb, keep_link) {
				mutated = true
			}
		}
	}
	return mutated, moved
}

lyric_cursor_backspace :: proc(
	s: ^Score,
	cur: ^Lyric_Cursor,
	delete_word: bool = false,
) -> (
	mutated: bool,
	moved: bool,
) {
	if !lyric_cursor_validate(s, cur) {
		return false, false
	}
	tb, lnk := load_cursor_text_buf(s, cur^)
	if delete_cursor_selection_if_any(&tb, cur) {
		keep_link := tb.len > 0 && (lnk == .Hyphen || lnk == .Extender) ? lnk : .None
		mutated = commit_cursor_text_buf(s, cur, &tb, keep_link) || true
		return mutated, false
	}
	if cur.caret > 0 && tb.len > 0 {
		if layer.text_buf_backspace(&tb, &cur.caret, delete_word) {
			cur.sel_anchor = cur.caret
			keep_link := tb.len > 0 && (lnk == .Hyphen || lnk == .Extender) ? lnk : .None
			commit_cursor_text_buf(s, cur, &tb, keep_link)
			return true, false
		}
	}
	if lnk == .Melisma {
		if entry_ptr, ok := lookup_entry(
			s,
			cur.part_idx,
			cur.staff_idx,
			cur.measure_idx,
			cur.voice_idx,
			cur.entry_idx,
		); ok {
			mutated = theory.clear_entry_lyric(entry_ptr, cur.verse)
		}
		if lyric_cursor_step_note(s, cur, -1, false) {
			moved = true
			prev_txt, _, _ := lyric_cursor_active_text(s, cur^)
			cur.caret = len(prev_txt)
			cur.sel_anchor = cur.caret
		}
		return mutated, moved
	}
	// Empty syllable or caret at 0: step back to previous singable note (clearing trailing hyphen/extender link)
	if lyric_cursor_step_note(s, cur, -1, false) {
		moved = true
		prev_tb, prev_lnk := load_cursor_text_buf(s, cur^)
		cur.caret = prev_tb.len
		cur.sel_anchor = cur.caret
		if prev_lnk == .Hyphen || prev_lnk == .Extender {
			if commit_cursor_text_buf(s, cur, &prev_tb, .None) {
				mutated = true
			}
		}
		else if prev_lnk == .Melisma {
			if prev_e, p_ok := lookup_entry(
				s,
				cur.part_idx,
				cur.staff_idx,
				cur.measure_idx,
				cur.voice_idx,
				cur.entry_idx,
			); p_ok {
				if theory.clear_entry_lyric(prev_e, cur.verse) {
					mutated = true
				}
			}
		}
	}
	return mutated, moved
}

lyric_cursor_delete :: proc(s: ^Score, cur: ^Lyric_Cursor) -> bool {
	if !lyric_cursor_validate(s, cur) {
		return false
	}
	tb, lnk := load_cursor_text_buf(s, cur^)
	if delete_cursor_selection_if_any(&tb, cur) {
		keep_link := tb.len > 0 && (lnk == .Hyphen || lnk == .Extender) ? lnk : .None
		return commit_cursor_text_buf(s, cur, &tb, keep_link)
	}
	if cur.caret < tb.len {
		if layer.text_buf_delete(&tb, &cur.caret) {
			cur.sel_anchor = cur.caret
			keep_link := tb.len > 0 && (lnk == .Hyphen || lnk == .Extender) ? lnk : .None
			return commit_cursor_text_buf(s, cur, &tb, keep_link)
		}
	}
	if entry_ptr, ok := lookup_entry(
		s,
		cur.part_idx,
		cur.staff_idx,
		cur.measure_idx,
		cur.voice_idx,
		cur.entry_idx,
	); ok {
		if theory.clear_entry_lyric(entry_ptr, cur.verse) {
			cur.caret = 0
			cur.sel_anchor = 0
			return true
		}
	}
	return false
}

// Flows pasted lyrics across consecutive singable notes (splitting on whitespace, '-', and '_')
// or inserts inline when pasting a single plain fragment.
lyric_cursor_paste :: proc(s: ^Score, cur: ^Lyric_Cursor, raw_clip: string) -> bool {
	if !lyric_cursor_validate(s, cur) || len(raw_clip) == 0 {
		return false
	}
	trimmed := strings.trim_space(raw_clip)
	if len(trimmed) == 0 {
		return false
	}
	has_flow_delims := false
	for i in 0 ..< len(trimmed) {
		c := trimmed[i]
		if c == ' ' || c == '\t' || c == '\n' || c == '\r' || c == '-' || c == '_' {
			has_flow_delims = true
			break
		}
	}
	if !has_flow_delims {
		mut, _ := lyric_cursor_insert_text(s, cur, transmute([]u8)trimmed, false)
		return mut
	}

	// Select all on the starting note so flowing multi-word lyrics cleanly overwrites from the cursor forward
	lyric_cursor_sync_bounds(s, cur, true)
	mutated := false
	i := 0
	for i < len(trimmed) {
		c := trimmed[i]
		if c == ' ' || c == '\t' || c == '\n' || c == '\r' {
			for i + 1 < len(trimmed) &&
			    (trimmed[i + 1] == ' ' ||
					    trimmed[i + 1] == '\t' ||
					    trimmed[i + 1] == '\n' ||
					    trimmed[i + 1] == '\r') {
				i += 1
			}
			ch := [1]u8{' '}
			m, _ := lyric_cursor_insert_text(s, cur, ch[:], false)
			mutated = mutated || m
			i += 1
			continue
		}
		if c >= 0x20 && c <= 0x7E {
			ch := [1]u8{c}
			m, _ := lyric_cursor_insert_text(s, cur, ch[:], false)
			mutated = mutated || m
		}
		i += 1
	}
	return mutated
}
