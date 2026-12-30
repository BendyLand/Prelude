package score

import "../theory"

MAX_METRIC_SPLIT_PIECES :: 32

@(private = "package")
clone_note_slice_to_dynamic :: proc(src: []theory.Note) -> [dynamic]theory.Note {
	if len(src) == 0 {
		return nil
	}
	dst := make([dynamic]theory.Note, len(src))
	for n, i in src {
		dst[i] = n
		dst[i].tie_arch = 0.0
		dst[i].acc_offset = {0.0, 0.0}
	}
	return dst
}

@(private = "package")
clone_existing_entry :: proc(src: ^theory.Entry) -> theory.Entry {
	dst := theory.Entry {
		duration     = src.duration,
		x_offset     = src.x_offset,
		articulation = src.articulation,
		artic_offset = src.artic_offset,
		tremolo      = src.tremolo,
		stem_dir     = src.stem_dir,
		is_grace     = src.is_grace,
		grace_anchor = src.grace_anchor,
		grace_beat   = src.grace_beat,
		lyrics       = theory.clone_entry_lyrics(src.lyrics[:]),
	}
	if len(src.notes) > 0 {
		dst.notes = make([dynamic]theory.Note, len(src.notes))
		copy(dst.notes[:], src.notes[:])
	}
	return dst
}

@(private = "package")
rational_is_multiple_of :: proc(val, unit: theory.Rational) -> bool {
	v := theory.rational_reduce(val)
	u := theory.rational_reduce(unit)
	if u.num <= 0 || u.den <= 0 {
		return false
	}
	if v.num == 0 {
		return true
	}
	lhs := i64(v.num) * i64(u.den)
	rhs := i64(v.den) * i64(u.num)
	return rhs != 0 && (lhs % rhs) == 0
}

@(private = "package")
next_grid_multiple_gt :: proc(val, unit: theory.Rational) -> theory.Rational {
	v := theory.rational_reduce(val)
	u := theory.rational_reduce(unit)
	if u.num <= 0 || u.den <= 0 {
		return v
	}
	num := i64(v.num) * i64(u.den)
	den := i64(v.den) * i64(u.num)
	if den <= 0 {
		return v
	}
	q := num >= 0 ? (num / den + 1) : (num / den)
	return theory.rational_reduce({i32(q * i64(u.num)), u.den})
}

@(private = "package")
prev_grid_multiple_lt :: proc(val, unit: theory.Rational) -> theory.Rational {
	v := theory.rational_reduce(val)
	u := theory.rational_reduce(unit)
	if u.num <= 0 || u.den <= 0 {
		return {0, 1}
	}
	num := i64(v.num) * i64(u.den)
	den := i64(v.den) * i64(u.num)
	if den <= 0 || num <= 0 {
		return {0, 1}
	}
	q := (num - 1) / den
	return theory.rational_reduce({i32(q * i64(u.num)), u.den})
}

@(private = "file")
is_standard_single_duration :: proc(d: theory.Rational, allow_dotted: bool) -> bool {
	norm := theory.rational_reduce(d)
	if norm.num <= 0 || norm.den <= 0 {
		return false
	}
	@(static, rodata)
	plain_durs := [6]theory.Rational{{1, 1}, {1, 2}, {1, 4}, {1, 8}, {1, 16}, {1, 32}}
	for p in plain_durs {
		if norm == p {
			return true
		}
	}
	if allow_dotted {
		@(static, rodata)
		dotted_durs := [6]theory.Rational{{3, 2}, {3, 4}, {3, 8}, {3, 16}, {3, 32}, {3, 64}}
		for dd in dotted_durs {
			if norm == dd {
				return true
			}
		}
	}
	return false
}

@(private = "file")
is_compound_meter :: proc(ts: theory.Rational) -> bool {
	return ts.den == 8 && ts.num >= 6 && (ts.num % 3) == 0
}

@(private = "file")
is_valid_single_metric_span :: proc(
	t0, t1, ts_raw: theory.Rational,
	is_rest: bool,
) -> bool {
	ts := (ts_raw.num > 0 && ts_raw.den > 0) ? ts_raw : theory.Rational{4, 4}
	d := theory.rational_reduce(theory.rational_sub(t1, t0))
	if d.num <= 0 || d.den <= 0 {
		return false
	}

	if t0.num == 0 && theory.rational_cmp(t1, ts) == 0 && is_standard_single_duration(d, true) {
		return true
	}

	if is_compound_meter(ts) {
		comp_beat := theory.Rational{3, 8}
		if is_rest {
			if d == comp_beat && rational_is_multiple_of(t0, comp_beat) {
				return true
			}
			if d == (theory.Rational{3, 4}) &&
			   ts == (theory.Rational{12, 8}) &&
			   (t0.num == 0 || t0 == (theory.Rational{3, 4})) {
				return true
			}
			if !is_standard_single_duration(d, false) || theory.rational_cmp(d, {1, 4}) > 0 {
				return false
			}
			next_cb := next_grid_multiple_gt(t0, comp_beat)
			if theory.rational_cmp(t1, next_cb) > 0 {
				return false
			}
			if d == (theory.Rational{1, 4}) {
				return rational_is_multiple_of(t0, comp_beat)
			}
			return rational_is_multiple_of(t0, d)
		}

		if !is_standard_single_duration(d, true) {
			return false
		}
		if ts == (theory.Rational{12, 8}) {
			mid := theory.Rational{3, 4}
			if theory.rational_cmp(t0, mid) < 0 && theory.rational_cmp(t1, mid) > 0 {
				return false
			}
		}
		if rational_is_multiple_of(t0, comp_beat) {
			return(
				d == comp_beat ||
				d == (theory.Rational{3, 4}) ||
				theory.rational_cmp(d, comp_beat) < 0 \
			)
		}
		next_cb := next_grid_multiple_gt(t0, comp_beat)
		if theory.rational_cmp(t1, next_cb) > 0 {
			return false
		}
		eighth := theory.Rational{1, 8}
		if !rational_is_multiple_of(t0, eighth) {
			return theory.rational_cmp(t1, next_grid_multiple_gt(t0, eighth)) <= 0
		}
		return true
	}

	beat_u := theory.Rational{1, max(i32(1), ts.den)}
	if ts.num == 4 {
		mid := theory.rational_reduce({2, ts.den})
		if theory.rational_cmp(t0, mid) < 0 && theory.rational_cmp(t1, mid) > 0 {
			if is_rest {
				return false
			}
			return(
				is_standard_single_duration(d, true) &&
				rational_is_multiple_of(t0, beat_u) &&
				rational_is_multiple_of(t1, beat_u) \
			)
		}
	}

	if is_rest {
		if !is_standard_single_duration(d, false) {
			return false
		}
		if theory.rational_cmp(d, beat_u) > 0 && ts.num == 3 {
			return false
		}
		return rational_is_multiple_of(t0, d)
	}

	if !is_standard_single_duration(d, true) {
		return false
	}
	if rational_is_multiple_of(t0, beat_u) {
		return true
	}

	u := theory.rational_reduce({1, beat_u.den * 2})
	for _ in 0 ..< 4 {
		if rational_is_multiple_of(t0, u) {
			break
		}
		u = theory.rational_reduce({1, u.den * 2})
	}
	two_u := theory.rational_reduce({u.num * 2, u.den})
	if d == two_u && is_standard_single_duration(d, false) {
		return true
	}
	next_grid := next_grid_multiple_gt(t0, two_u)
	return theory.rational_cmp(t1, next_grid) <= 0
}

@(private = "file")
choose_metric_split_point :: proc(
	t0, t1, ts_raw: theory.Rational,
	is_rest: bool,
) -> (
	split: theory.Rational,
	ok: bool,
) {
	ts := (ts_raw.num > 0 && ts_raw.den > 0) ? ts_raw : theory.Rational{4, 4}

	if is_compound_meter(ts) {
		if ts == (theory.Rational{12, 8}) {
			mid := theory.Rational{3, 4}
			if theory.rational_cmp(t0, mid) < 0 && theory.rational_cmp(mid, t1) < 0 {
				return mid, true
			}
		}
		comp_beat := theory.Rational{3, 8}
		if !rational_is_multiple_of(t0, comp_beat) {
			nb := next_grid_multiple_gt(t0, comp_beat)
			if theory.rational_cmp(t0, nb) < 0 && theory.rational_cmp(nb, t1) < 0 {
				return nb, true
			}
		}
		pb := prev_grid_multiple_lt(t1, comp_beat)
		if theory.rational_cmp(t0, pb) < 0 && theory.rational_cmp(pb, t1) < 0 {
			return pb, true
		}
	}
	else if ts.num == 4 {
		mid := theory.rational_reduce({2, ts.den})
		if theory.rational_cmp(t0, mid) < 0 && theory.rational_cmp(mid, t1) < 0 {
			return mid, true
		}
	}

	base_den := max(i32(1), ts.den)
	units := [5]theory.Rational {
		{1, base_den},
		{1, base_den * 2},
		{1, base_den * 4},
		{1, base_den * 8},
		{1, 32},
	}
	for u in units {
		if !rational_is_multiple_of(t0, u) {
			nb := next_grid_multiple_gt(t0, u)
			if theory.rational_cmp(t0, nb) < 0 && theory.rational_cmp(nb, t1) < 0 {
				return nb, true
			}
		}
		else {
			pb := prev_grid_multiple_lt(t1, u)
			if theory.rational_cmp(t0, pb) < 0 && theory.rational_cmp(pb, t1) < 0 {
				return pb, true
			}
		}
	}

	rem := theory.rational_sub(t1, t0)
	if piece, p_ok := theory.largest_standard_dur_le(rem, !is_rest); p_ok {
		cand := theory.rational_add(t0, piece)
		if theory.rational_cmp(t0, cand) < 0 && theory.rational_cmp(cand, t1) < 0 {
			return cand, true
		}
	}
	return {}, false
}

@(private = "file")
decompose_metric_span_rec :: proc(
	t0, t1, ts: theory.Rational,
	is_rest: bool,
	out_durs: []theory.Rational,
	cnt: ^int,
	depth: int,
) {
	if cnt^ >= len(out_durs) || theory.rational_cmp(t1, t0) <= 0 {
		return
	}
	d := theory.rational_reduce(theory.rational_sub(t1, t0))
	if is_valid_single_metric_span(t0, t1, ts, is_rest) || depth >= 10 {
		if is_standard_single_duration(d, !is_rest) {
			out_durs[cnt^] = d
			cnt^ += 1
			return
		}
		rem := d
		for rem.num > 0 && cnt^ < len(out_durs) {
			piece, ok := theory.largest_standard_dur_le(rem, !is_rest)
			if !ok || piece.num <= 0 {
				break
			}
			out_durs[cnt^] = piece
			cnt^ += 1
			rem = theory.rational_sub(rem, piece)
		}
		return
	}

	if split, ok := choose_metric_split_point(t0, t1, ts, is_rest); ok {
		decompose_metric_span_rec(t0, split, ts, is_rest, out_durs, cnt, depth + 1)
		decompose_metric_span_rec(split, t1, ts, is_rest, out_durs, cnt, depth + 1)
		return
	}

	rem := d
	for rem.num > 0 && cnt^ < len(out_durs) {
		piece, ok := theory.largest_standard_dur_le(rem, !is_rest)
		if !ok || piece.num <= 0 {
			break
		}
		out_durs[cnt^] = piece
		cnt^ += 1
		rem = theory.rational_sub(rem, piece)
	}
}

@(private = "package")
decompose_metric_span :: proc(
	t0, t1, ts: theory.Rational,
	is_rest: bool,
	out_durs: []theory.Rational,
) -> int {
	cnt := 0
	eff_ts := (ts.num > 0 && ts.den > 0) ? ts : theory.Rational{4, 4}
	decompose_metric_span_rec(
		theory.rational_reduce(t0),
		theory.rational_reduce(t1),
		eff_ts,
		is_rest,
		out_durs,
		&cnt,
		0,
	)
	return cnt
}

@(private = "package")
emit_metric_rest_entries :: proc(dst: ^[dynamic]theory.Entry, b0, b1, ts: theory.Rational) {
	if theory.rational_cmp(b1, b0) <= 0 {
		return
	}
	pieces: [MAX_METRIC_SPLIT_PIECES]theory.Rational
	n := decompose_metric_span(b0, b1, ts, true, pieces[:])
	for i in 0 ..< n {
		if len(dst^) >= MAX_VOICE_ENTRIES {
			break
		}
		append(dst, theory.Entry{duration = pieces[i]})
	}
}

@(private = "package")
emit_metric_note_entries :: proc(
	dst: ^[dynamic]theory.Entry,
	b0, b1, ts: theory.Rational,
	base_notes: []theory.Note,
	lyrics: []theory.Lyric_Syllable,
	artic: theory.Articulation_Kind,
	tremolo: u8,
	force_tie_in: bool,
	force_tie_out: bool,
	stem_dir: theory.Stem_Dir = .Auto,
) {
	if theory.rational_cmp(b1, b0) <= 0 || len(base_notes) == 0 {
		return
	}
	pieces: [MAX_METRIC_SPLIT_PIECES]theory.Rational
	n := decompose_metric_span(b0, b1, ts, false, pieces[:])
	if n <= 0 {
		return
	}
	for k in 0 ..< n {
		if len(dst^) >= MAX_VOICE_ENTRIES {
			break
		}
		is_first := k == 0
		is_last := k == n - 1
		e := theory.Entry {
			duration     = pieces[k],
			articulation = is_first ? artic : .None,
			tremolo      = tremolo,
			stem_dir     = stem_dir,
			lyrics       = is_first ? theory.clone_entry_lyrics(lyrics) : nil,
		}
		e.notes = make([dynamic]theory.Note, len(base_notes))
		for src_n, ni in base_notes {
			nn := src_n
			nn.tie_arch = 0.0
			nn.acc_offset = {0.0, 0.0}
			nn.tie_end = !is_first || force_tie_in || src_n.tie_end
			nn.tie_start = !is_last || force_tie_out || src_n.tie_start
			e.notes[ni] = nn
		}
		theory.sort_chord_notes(e.notes[:])
		append(dst, e)
	}
}

@(private = "package")
resolve_beam_group_stem_up :: proc(
	entries: []theory.Entry,
	members: []int,
	group_is_grace: bool,
	up_dist, down_dist, step_sum: int,
) -> (
	stem_up: bool,
	is_overridden: bool,
) {
	auto_up :=
		group_is_grace ? true : ((down_dist != up_dist) ? (down_dist > up_dist) : (step_sum > 0))
	up_cnt := 0
	down_cnt := 0
	first_dir := theory.Stem_Dir.Auto
	for idx in members {
		if idx < 0 || idx >= len(entries) {
			continue
		}
		switch entries[idx].stem_dir {
		case .Auto:
		case .Up:
			if first_dir == .Auto {
				first_dir = .Up
			}
			up_cnt += 1
		case .Down:
			if first_dir == .Auto {
				first_dir = .Down
			}
			down_cnt += 1
		}
	}
	if up_cnt == 0 && down_cnt == 0 {
		return auto_up, false
	}
	if up_cnt > down_cnt {
		return true, true
	}
	if down_cnt > up_cnt {
		return false, true
	}
	return first_dir == .Up, true
}

@(private = "package")
normalize_voice_beam_overrides :: proc(
	entries: []theory.Entry,
	time_sig: theory.Rational,
	clef: theory.Clef,
	d_to_written, c_to_written: int,
) {
	n := min(len(entries), MAX_VOICE_ENTRIES)
	if n <= 0 {
		return
	}
	group_ids: [MAX_VOICE_ENTRIES]int
	theory.compute_entry_beam_groups(entries[:n], time_sig, group_ids[:n])
	visited: [MAX_VOICE_ENTRIES]bool
	members: [MAX_VOICE_ENTRIES]int
	for i in 0 ..< n {
		gid := group_ids[i]
		if gid < 0 {
			entries[i].stem_dir = .Auto
			continue
		}
		if gid >= MAX_VOICE_ENTRIES || visited[gid] {
			continue
		}
		visited[gid] = true
		m := 0
		for j in i ..< n {
			if group_ids[j] == gid && m < len(members) {
				members[m] = j
				m += 1
			}
		}
		if m < 2 {
			entries[i].stem_dir = .Auto
			continue
		}
		group_is_grace := entries[members[0]].is_grace
		up_dist := min(int)
		down_dist := min(int)
		step_sum := 0
		for k in 0 ..< m {
			e := &entries[members[k]]
			min_st := max(int)
			max_st := min(int)
			for note in e.notes {
				wp := theory.transpose_pitch(note.pitch, d_to_written, c_to_written)
				st := theory.pitch_to_staff_step(wp, clef)
				min_st = min(min_st, st)
				max_st = max(max_st, st)
				step_sum += (st - 4)
			}
			up_dist = max(up_dist, 4 - min_st)
			down_dist = max(down_dist, max_st - 4)
		}
		auto_up :=
			group_is_grace ? true : ((down_dist != up_dist) ? (down_dist > up_dist) : (step_sum > 0))
		eff_up, has_ov := resolve_beam_group_stem_up(
			entries[:n],
			members[:m],
			group_is_grace,
			up_dist,
			down_dist,
			step_sum,
		)
		keep_dir: theory.Stem_Dir = (has_ov && eff_up != auto_up) ? (eff_up ? .Up : .Down) : .Auto
		for k in 0 ..< m {
			entries[members[k]].stem_dir = keep_dir
		}
	}
}

compute_beam_group_stem_dirs :: proc(
	entries: []theory.Entry,
	beam_groups: []int,
	clef: theory.Clef,
	d_to_written, c_to_written: int,
	out_beamed: []bool,
	out_stem_up: []bool,
) {
	n := min(len(entries), len(beam_groups), len(out_beamed), len(out_stem_up), MAX_VOICE_ENTRIES)
	for i in 0 ..< n {
		out_beamed[i] = false
		out_stem_up[i] = true
	}
	if n < 2 {
		return
	}
	visited: [MAX_VOICE_ENTRIES]bool
	members: [MAX_VOICE_ENTRIES]int
	for start_i in 0 ..< n {
		gid := beam_groups[start_i]
		if gid < 0 || gid >= MAX_VOICE_ENTRIES || visited[gid] {
			continue
		}
		visited[gid] = true
		m := 0
		for scan_i in start_i ..< n {
			if beam_groups[scan_i] == gid && m < len(members) {
				members[m] = scan_i
				m += 1
			}
		}
		if m < 2 {
			continue
		}
		group_is_grace := entries[members[0]].is_grace
		up_dist := min(int)
		down_dist := min(int)
		step_sum := 0
		for k in 0 ..< m {
			e := &entries[members[k]]
			min_st := max(int)
			max_st := min(int)
			for note in e.notes {
				wp := theory.transpose_pitch(note.pitch, d_to_written, c_to_written)
				st := theory.pitch_to_staff_step(wp, clef)
				min_st = min(min_st, st)
				max_st = max(max_st, st)
				step_sum += (st - 4)
			}
			up_dist = max(up_dist, 4 - min_st)
			down_dist = max(down_dist, max_st - 4)
		}
		stem_up, _ := resolve_beam_group_stem_up(
			entries[:n],
			members[:m],
			group_is_grace,
			up_dist,
			down_dist,
			step_sum,
		)
		for k in 0 ..< m {
			idx := members[k]
			out_beamed[idx] = true
			out_stem_up[idx] = stem_up
		}
	}
}
