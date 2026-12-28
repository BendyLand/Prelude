package theory

beam_level :: proc(kind: Note_Kind) -> int {
	#partial switch kind {
	case .Eighth:
		return 1
	case .Sixteenth:
		return 2
	case .Thirty_Second:
		return 3
	}
	return 0
}

@(private = "file")
has_four_plain_eighths_in_window :: proc(entries: []Entry, win_lo, win_hi: Rational) -> bool {
	cur := Rational{0, 1}
	matched := 0
	for &e in entries {
		if e.is_grace {
			continue
		}
		end_off := rational_add(cur, e.duration)
		if rational_cmp(end_off, win_lo) <= 0 {
			cur = end_off
			continue
		}
		if rational_cmp(cur, win_hi) >= 0 {
			break
		}
		if rational_cmp(cur, win_lo) < 0 || rational_cmp(end_off, win_hi) > 0 {
			return false
		}
		norm_dur := rational_reduce(e.duration)
		if len(e.notes) == 0 || norm_dur.num != 1 || norm_dur.den != 8 {
			return false
		}
		matched += 1
		cur = end_off
	}
	return matched == 4
}

@(private = "file")
build_measure_beam_windows :: proc(
	entries: []Entry,
	time_sig: Rational,
	out_bounds: [][2]Rational,
) -> int {
	ts := (time_sig.num > 0 && time_sig.den > 0) ? time_sig : Rational{4, 4}
	cnt := 0
	push_win :: proc(out_b: [][2]Rational, c: ^int, lo, hi: Rational) {
		if c^ < len(out_b) && rational_cmp(lo, hi) < 0 {
			out_b[c^] = {rational_reduce(lo), rational_reduce(hi)}
			c^ += 1
		}
	}

	num := ts.num
	den := ts.den
	if (den == 8 || den == 16) && (num == 3 || (num >= 6 && (num % 3) == 0)) {
		groups := int(num / 3)
		for g in 0 ..< groups {
			push_win(out_bounds, &cnt, {i32(g * 3), den}, {i32((g + 1) * 3), den})
		}
	}
	else if (den == 8 || den == 16) && num >= 5 && (num % 2) == 1 {
		// Asymmetric meters like 5/8 (3+2), 7/8 (3+2+2), etc.
		push_win(out_bounds, &cnt, {0, 1}, {3, den})
		pos: i32 = 3
		for pos < num {
			step := min(i32(2), num - pos)
			push_win(out_bounds, &cnt, {pos, den}, {pos + step, den})
			pos += step
		}
	}
	else if (den == 8 || den == 16) && (num % 2) == 0 {
		groups := int(num / 2)
		for g in 0 ..< groups {
			push_win(out_bounds, &cnt, {i32(g * 2), den}, {i32((g + 1) * 2), den})
		}
	}
	else if (num == 4 && den == 4) || den == 2 {
		// In 4/4 and N/2 meters, four consecutive plain 8ths in a half-note span [k/2, (k+1)/2)
		// beam together as a group of 4; mixed subdivisions or rests subdivide by quarter beat (1/4).
		half_count := (num == 4 && den == 4) ? 2 : int(max(i32(1), num))
		for h in 0 ..< half_count {
			h_lo := Rational{i32(h), 2}
			h_hi := Rational{i32(h + 1), 2}
			if has_four_plain_eighths_in_window(entries, h_lo, h_hi) {
				push_win(out_bounds, &cnt, h_lo, h_hi)
			}
			else {
				h_mid := Rational{i32(h * 2 + 1), 4}
				push_win(out_bounds, &cnt, h_lo, h_mid)
				push_win(out_bounds, &cnt, h_mid, h_hi)
			}
		}
	}
	else {
		// Simple meters (2/4, 3/4, 5/4, etc.): group by single beat {1, den}
		unit_den := den > 0 ? den : 4
		beat_count := int(max(i32(1), num))
		for b in 0 ..< beat_count {
			push_win(out_bounds, &cnt, {i32(b), unit_den}, {i32(b + 1), unit_den})
		}
	}
	return cnt
}

// Assigns a non-negative beam group ID to each entry belonging to a beamed group of >= 2 notes,
// or -1 for rests, quarter-or-longer notes, syncopations crossing beat boundaries, and singletons.
compute_entry_beam_groups :: proc(
	entries: []Entry,
	time_sig: Rational,
	out_group_ids: []int,
) -> int {
	n := min(len(entries), len(out_group_ids))
	for i in 0 ..< n {
		out_group_ids[i] = -1
	}
	if n < 2 {
		return 0
	}

	windows: [32][2]Rational
	win_cnt := build_measure_beam_windows(entries[:n], time_sig, windows[:])

	find_win :: proc(wins: [][2]Rational, start_off, end_off: Rational) -> int {
		for w, idx in wins {
			if rational_cmp(start_off, w[0]) >= 0 && rational_cmp(start_off, w[1]) < 0 {
				if rational_cmp(end_off, w[1]) <= 0 {
					return idx
				}
				return -1
			}
		}
		// Fallback beyond nominal bar capacity: group within quarter-note {1, 4} beats
		if start_off.den > 0 && end_off.den > 0 {
			q_idx := int((i64(start_off.num) * 4) / i64(start_off.den))
			q_hi := Rational{i32(q_idx + 1), 4}
			if rational_cmp(end_off, q_hi) <= 0 {
				return 1000 + q_idx
			}
		}
		return -1
	}

	next_group := 0
	run_indices: [128]int
	run_len := 0
	run_win := -1
	cur_off := Rational{0, 1}

	flush_run :: proc(out_ids: []int, r_idx: []int, r_len: ^int, next_g: ^int) {
		if r_len^ >= 2 {
			gid := next_g^
			next_g^ += 1
			for k in 0 ..< r_len^ {
				out_ids[r_idx[k]] = gid
			}
		}
		r_len^ = 0
	}

	// Pass 1: Regular (non-grace) beam groups across metrical beat windows.
	// Intervening grace notes neither consume metrical time nor break an enclosing regular beam group.
	for i in 0 ..< n {
		e := &entries[i]
		if e.is_grace {
			continue
		}
		end_off := rational_add(cur_off, e.duration)
		kind, _ := classify_duration(e.duration)
		lvl := beam_level(kind)
		if len(e.notes) > 0 && lvl >= 1 {
			w_idx := find_win(windows[:win_cnt], cur_off, end_off)
			if w_idx >= 0 {
				if run_len > 0 && w_idx == run_win && run_len < len(run_indices) {
					run_indices[run_len] = i
					run_len += 1
				}
				else {
					flush_run(out_group_ids, run_indices[:], &run_len, &next_group)
					run_indices[0] = i
					run_len = 1
					run_win = w_idx
				}
			}
			else {
				flush_run(out_group_ids, run_indices[:], &run_len, &next_group)
			}
		}
		else {
			flush_run(out_group_ids, run_indices[:], &run_len, &next_group)
		}
		cur_off = end_off
	}
	flush_run(out_group_ids, run_indices[:], &run_len, &next_group)

	// Pass 2: Miniature beam groups for contiguous grace-note runs sharing an anchor or close beat proximity.
	g_run_start := -1
	flush_grace_run :: proc(out_ids: []int, g_start: ^int, g_end: int, next_g: ^int) {
		if g_start^ >= 0 && g_end - g_start^ >= 2 {
			gid := next_g^
			next_g^ += 1
			for k in g_start^ ..< g_end {
				out_ids[k] = gid
			}
		}
		g_start^ = -1
	}

	for i in 0 ..< n {
		e := &entries[i]
		if !e.is_grace || len(e.notes) == 0 {
			flush_grace_run(out_group_ids, &g_run_start, i, &next_group)
			continue
		}
		kind, _ := classify_duration(e.duration)
		if beam_level(kind) < 1 {
			flush_grace_run(out_group_ids, &g_run_start, i, &next_group)
			continue
		}
		if g_run_start < 0 {
			g_run_start = i
			continue
		}
		prev := &entries[i - 1]
		same_cluster := false
		if e.grace_anchor == prev.grace_anchor && (i - g_run_start) < 8 {
			if e.grace_anchor == .Next || e.grace_anchor == .Prev {
				same_cluster = true
			}
			else {
				diff := rational_sub(e.grace_beat, prev.grace_beat)
				same_cluster =
					rational_cmp(diff, {0, 1}) >= 0 && rational_cmp(diff, {1, 8}) <= 0
			}
		}
		if !same_cluster {
			flush_grace_run(out_group_ids, &g_run_start, i, &next_group)
			g_run_start = i
		}
	}
	flush_grace_run(out_group_ids, &g_run_start, n, &next_group)

	return next_group
}

beam_breaks_sublevel :: proc(level: int, boundary_offset: Rational) -> bool {
	if level < 3 || boundary_offset.den <= 0 {
		return false
	}
	// Subdivide 32nd-note beams at eighth-note (1/8) sub-beat boundaries while keeping primary beam continuous.
	return (i64(boundary_offset.num) * 8) % i64(boundary_offset.den) == 0
}

isolated_beamlet_points_right :: proc(
	idx_in_group, group_len: int,
	onset: Rational,
	level: int,
) -> bool {
	if idx_in_group <= 0 {
		return true
	}
	if idx_in_group >= group_len - 1 {
		return false
	}
	sub_den: i64 = level >= 3 ? 16 : 8
	den := i64(max(i32(1), onset.den))
	return (i64(onset.num) * sub_den) % den == 0
}