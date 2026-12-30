package score

import "../theory"

entry_is_tied_continuation :: proc "contextless" (entry: ^theory.Entry) -> bool {
	if entry == nil || len(entry.notes) == 0 {
		return false
	}
	for n in entry.notes {
		if !n.tie_end {
			return false
		}
	}
	return true
}

entry_is_singable_for_lyrics :: proc "contextless" (
	entry: ^theory.Entry,
	skip_tied: bool = true,
) -> bool {
	if entry == nil || entry.is_grace || len(entry.notes) == 0 {
		return false
	}
	if skip_tied && entry_is_tied_continuation(entry) {
		return false
	}
	return true
}

staff_has_any_lyrics :: proc(staff: ^Staff) -> bool {
	if staff == nil {
		return false
	}
	for &sm in staff.measures {
		for &v in sm.voices {
			for &e in v.entries {
				if theory.entry_has_any_lyrics(&e) {
					return true
				}
			}
		}
	}
	return false
}

staff_max_lyric_verse :: proc(staff: ^Staff) -> int {
	max_v := -1
	if staff == nil {
		return -1
	}
	for &sm in staff.measures {
		for &v in sm.voices {
			for &e in v.entries {
				for syl in e.lyrics {
					if len(syl.text) > 0 || syl.link == .Melisma {
						max_v = max(max_v, int(syl.verse))
					}
				}
			}
		}
	}
	return max_v
}

find_singable_lyric_entry_in_voice :: proc(
	s: ^Score,
	part_idx, staff_idx, voice_idx, start_m, start_e, dir: int,
	skip_tied: bool = true,
) -> (
	out_m, out_e: int,
	ok: bool,
) {
	if s == nil ||
	   part_idx < 0 ||
	   part_idx >= len(s.parts) ||
	   staff_idx < 0 ||
	   staff_idx >= len(s.parts[part_idx].staves) ||
	   voice_idx < 0 ||
	   dir == 0 {
		return 0, 0, false
	}
	staff := &s.parts[part_idx].staves[staff_idx]
	total_m := len(staff.measures)
	if total_m == 0 {
		return 0, 0, false
	}

	if dir > 0 {
		m0 := clamp(start_m, 0, total_m - 1)
		for m in m0 ..< total_m {
			sm := &staff.measures[m]
			if voice_idx >= len(sm.voices) {
				continue
			}
			entries := sm.voices[voice_idx].entries[:]
			e_start := (m == start_m) ? max(0, start_e + 1) : 0
			for e_i in e_start ..< len(entries) {
				if entry_is_singable_for_lyrics(&entries[e_i], skip_tied) {
					return m, e_i, true
				}
			}
		}
		return 0, 0, false
	}

	m0 := clamp(start_m, 0, total_m - 1)
	for m := m0; m >= 0; m -= 1 {
		sm := &staff.measures[m]
		if voice_idx >= len(sm.voices) {
			continue
		}
		entries := sm.voices[voice_idx].entries[:]
		e_hi := (m == start_m) ? min(len(entries) - 1, start_e - 1) : (len(entries) - 1)
		for e_i := e_hi; e_i >= 0; e_i -= 1 {
			if entry_is_singable_for_lyrics(&entries[e_i], skip_tied) {
				return m, e_i, true
			}
		}
	}
	return 0, 0, false
}

first_singable_lyric_entry_in_staff :: proc(
	s: ^Score,
	part_idx, staff_idx, min_measure: int,
	min_beat: theory.Rational = {0, 1},
) -> (
	measure_idx, voice_idx, entry_idx: int,
	ok: bool,
) {
	if s == nil ||
	   part_idx < 0 ||
	   part_idx >= len(s.parts) ||
	   staff_idx < 0 ||
	   staff_idx >= len(s.parts[part_idx].staves) {
		return 0, 0, 0, false
	}
	staff := &s.parts[part_idx].staves[staff_idx]
	m_lo := clamp(min_measure, 0, max(0, len(staff.measures) - 1))
	for m in m_lo ..< len(staff.measures) {
		sm := &staff.measures[m]
		for &v, v_i in sm.voices {
			for &e, e_i in v.entries {
				if !entry_is_singable_for_lyrics(&e, true) {
					continue
				}
				if m == min_measure {
					eb := voice_entry_effective_beat(v.entries[:], e_i)
					if theory.rational_cmp(eb, min_beat) < 0 {
						continue
					}
				}
				return m, v_i, e_i, true
			}
		}
	}
	return 0, 0, 0, false
}

lookup_lyric_syllable :: proc(
	s: ^Score,
	part_idx, staff_idx, measure_idx, voice_idx, entry_idx, verse: int,
) -> (
	^theory.Lyric_Syllable,
	bool,
) {
	entry_ptr, ok := lookup_entry(s, part_idx, staff_idx, measure_idx, voice_idx, entry_idx)
	if !ok || entry_ptr.is_grace || len(entry_ptr.notes) == 0 {
		return nil, false
	}
	return theory.entry_lyric_for_verse(entry_ptr, verse)
}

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
