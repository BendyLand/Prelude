package layer

import "../theory"

key_sig_width :: proc(fifths: int, space: f32) -> f32 {
	return f32(min(abs(fifths), 7)) * space * 1.05
}

key_sig_cancellation_span :: proc "contextless" (
	prev_fifths, cur_fifths: i8,
) -> (
	cancel_sharps: bool,
	start_idx, count: int,
) {
	p := clamp(int(prev_fifths), -7, 7)
	c := clamp(int(cur_fifths), -7, 7)
	if p == 0 || p == c {
		return false, 0, 0
	}
	if p > 0 {
		if c <= 0 {
			return true, 0, p
		}
		if c < p {
			return true, c, p - c
		}
		return false, 0, 0
	}
	abs_p := -p
	if c >= 0 {
		return false, 0, abs_p
	}
	abs_c := -c
	if abs_c < abs_p {
		return false, abs_c, abs_p - abs_c
	}
	return false, 0, 0
}

key_sig_change_width :: proc(prev_fifths, cur_fifths: i8, space: f32) -> f32 {
	_, _, nat_cnt := key_sig_cancellation_span(prev_fifths, cur_fifths)
	new_cnt := min(abs(int(cur_fifths)), 7)
	if nat_cnt == 0 && new_cnt == 0 {
		return 0.0
	}
	gap: f32 = (nat_cnt > 0 && new_cnt > 0) ? (space * 0.25) : 0.0
	return f32(nat_cnt + new_cnt) * space * 1.05 + gap
}

augmentation_dots_span :: proc(dots: int, space: f32) -> f32 {
	if dots <= 0 {
		return 0.0
	}
	return space * (0.45 + f32(dots) * 0.55)
}

barline_bounds :: proc(
	boundary_x, sys_right_x, thin_w, total_w: f32,
	is_sys_end, is_opening, dots_left, dots_right: bool,
) -> (
	left_x, right_x, center_x: f32,
) {
	eff_w := max(thin_w, total_w)
	if is_opening {
		left_x = boundary_x
		right_x = left_x + eff_w
	}
	else if is_sys_end {
		right_x = sys_right_x
		left_x = right_x - eff_w
	}
	else if dots_left && dots_right {
		center_x = boundary_x + thin_w * 0.5
		left_x = center_x - eff_w * 0.5
		right_x = center_x + eff_w * 0.5
		return left_x, right_x, center_x
	}
	else if dots_right {
		left_x = boundary_x
		right_x = left_x + eff_w
	}
	else {
		right_x = boundary_x + thin_w
		left_x = right_x - eff_w
	}
	center_x = (left_x + right_x) * 0.5
	return left_x, right_x, center_x
}

entry_scale :: proc "contextless" (is_grace: bool) -> f32 {
	return is_grace ? theory.GRACE_SCALE : 1.0
}

stem_geometry :: proc(
	min_step, max_step: int,
	head_x, head_w, top_center_y, space: f32,
	is_grace: bool = false,
) -> (
	stem_up: bool,
	stem_x, stem_top, stem_bot, stem_thick: f32,
) {
	high_y := top_center_y + f32(min_step) * (space * 0.5)
	low_y := top_center_y + f32(max_step) * (space * 0.5)
	if is_grace {
		stem_up = true
		stem_thick = max(0.58, space * 0.095)
		stem_len := space * 2.30
		stem_x = head_x + head_w - stem_thick
		stem_bot = low_y - space * 0.10
		stem_top = min(high_y - stem_len, top_center_y + 2.35 * space)
		return stem_up, stem_x, stem_top, stem_bot, stem_thick
	}
	stem_up = (max_step - 4) > (4 - min_step)
	stem_thick = max(0.7, space * 0.12)
	stem_len := space * 3.5
	mid_y := top_center_y + 2.0 * space
	if stem_up {
		stem_x = head_x + head_w - stem_thick
		stem_bot = low_y - space * 0.14
		stem_top = min(high_y - stem_len, mid_y)
	}
	else {
		stem_x = head_x
		stem_top = high_y + space * 0.14
		stem_bot = max(low_y + stem_len, mid_y)
	}
	return stem_up, stem_x, stem_top, stem_bot, stem_thick
}

// Computes canonical chord notehead displacement for diatonic seconds (and augmented unisons),
// dot anti-collision, and right-to-left horizontal accidental staggering for close intervals.
compute_entry_chord_layout :: proc(
	atlas: ^Glyph_Atlas,
	entry: ^theory.Entry,
	clef: theory.Clef,
	bar_acc: ^theory.Bar_Accidental_State,
	cx, top_center_y, space: f32,
	diatonic_delta: int = 0,
	chromatic_delta: int = 0,
	has_stem_override: bool = false,
	stem_up_override: bool = false,
) -> Entry_Chord_Layout {
	cl := Entry_Chord_Layout{}
	if entry == nil || len(entry.notes) == 0 {
		return cl
	}
	kind, dots := theory.classify_duration(entry.duration)
	note_cnt := min(len(entry.notes), MAX_CHORD_LAYOUT_NOTES)
	scale := entry_scale(entry.is_grace)
	eff_space := space * scale
	eff_em := eff_space * 4.0
	head_cp := theory.notehead_glyph(kind)
	raw_hw := glyph_advance(atlas, head_cp, eff_em)
	head_w := raw_hw > 0.0 ? raw_hw : (kind == .Whole ? eff_space * 1.55 : eff_space * 1.18)
	base_head_x := cx - head_w * 0.5

	min_step := max(int)
	max_step := min(int)
	order: [MAX_CHORD_LAYOUT_NOTES]int

	for i in 0 ..< note_cnt {
		note := entry.notes[i]
		disp_note := note
		disp_note.pitch = theory.transpose_pitch(note.pitch, diatonic_delta, chromatic_delta)
		st := theory.pitch_to_staff_step(disp_note.pitch, clef)
		if st < min_step {min_step = st}
		if st > max_step {max_step = st}
		cy := top_center_y + f32(st) * (space * 0.5)
		shows_acc :=
			(clef != .Percussion && bar_acc != nil) ? theory.should_draw_accidental(bar_acc, disp_note) : false
		acc_cp: rune = 0
		acc_w: f32 = 0.0
		if shows_acc {
			acc_cp = theory.accidental_glyph(disp_note.pitch.alter)
			raw_aw := glyph_advance(atlas, acc_cp, eff_em)
			acc_w =
				raw_aw > 0.0 ? raw_aw : (abs(disp_note.pitch.alter) >= 2 ? eff_space * 1.42 : eff_space * 0.92)
		}
		cl.notes[i] = Chord_Note_Placement {
			staff_step = st,
			alter      = disp_note.pitch.alter,
			head_x     = base_head_x,
			note_cx    = cx,
			cy         = cy,
			dot_y      = (st % 2 == 0) ? (cy - space * 0.5) : cy,
			shows_acc  = shows_acc,
			acc_cp     = acc_cp,
			acc_w      = acc_w,
		}
		order[i] = i
	}

	// Sort `order` bottom-to-top on the staff (descending `staff_step`, then ascending `alter`)
	for i := 1; i < note_cnt; i += 1 {
		cur := order[i]
		cur_st := cl.notes[cur].staff_step
		cur_alt := cl.notes[cur].alter
		j := i - 1
		for j >= 0 {
			prev := order[j]
			prev_st := cl.notes[prev].staff_step
			prev_alt := cl.notes[prev].alter
			if prev_st > cur_st || (prev_st == cur_st && prev_alt <= cur_alt) {
				break
			}
			order[j + 1] = order[j]
			j -= 1
		}
		order[j + 1] = cur
	}

	auto_up, stem_x, stem_top, stem_bot, stem_thick := stem_geometry(
		min_step,
		max_step,
		base_head_x,
		head_w,
		top_center_y,
		space,
		entry.is_grace,
	)
	eff_stem_up := has_stem_override ? stem_up_override : auto_up
	if eff_stem_up != auto_up {
		stem_x = eff_stem_up ? (base_head_x + head_w - stem_thick) : base_head_x
	}
	shift_dx := max(0.0, head_w - stem_thick)

	// Displace seconds so for any pair 1 step apart, lower note sits left of stem and upper sits right:
	// - Stem-up (walk bottom -> top): main column left of stem; push note 1 step above unshifted note right.
	// - Stem-down (walk top -> bottom): main column right of stem; push note 1 step below unshifted note left.
	if note_cnt > 1 {
		has_last_unshifted := false
		last_unshifted_step := 0
		if eff_stem_up {
			for k in 0 ..< note_cnt {
				idx := order[k]
				st := cl.notes[idx].staff_step
				if has_last_unshifted && (last_unshifted_step - st) <= 1 {
					cl.notes[idx].shifted = true
					cl.notes[idx].head_x = base_head_x + shift_dx
					cl.notes[idx].note_cx = cx + shift_dx
				}
				else {
					cl.notes[idx].shifted = false
					cl.notes[idx].head_x = base_head_x
					cl.notes[idx].note_cx = cx
					has_last_unshifted = true
					last_unshifted_step = st
				}
			}
		}
		else {
			for k := note_cnt - 1; k >= 0; k -= 1 {
				idx := order[k]
				st := cl.notes[idx].staff_step
				if has_last_unshifted && (st - last_unshifted_step) <= 1 {
					cl.notes[idx].shifted = true
					cl.notes[idx].head_x = base_head_x - shift_dx
					cl.notes[idx].note_cx = cx - shift_dx
				}
				else {
					cl.notes[idx].shifted = false
					cl.notes[idx].head_x = base_head_x
					cl.notes[idx].note_cx = cx
					has_last_unshifted = true
					last_unshifted_step = st
				}
			}
		}
	}

	min_head_x := base_head_x
	max_head_r := base_head_x + head_w
	for i in 0 ..< note_cnt {
		min_head_x = min(min_head_x, cl.notes[i].head_x)
		max_head_r = max(max_head_r, cl.notes[i].head_x + head_w)
	}

	// Prevent augmentation dots on adjacent chord tones from colliding in the same staff space
	if dots > 0 && note_cnt > 1 {
		used_dot_steps: [MAX_CHORD_LAYOUT_NOTES]int
		used_dot_cnt := 0
		for k := note_cnt - 1; k >= 0; k -= 1 {
			idx := order[k]
			st := cl.notes[idx].staff_step
			cand_step := (st % 2 == 0) ? (st - 1) : st
			taken := false
			for u in 0 ..< used_dot_cnt {
				if used_dot_steps[u] == cand_step {
					taken = true
					break
				}
			}
			if taken && (st % 2 == 0) {
				alt_step := st + 1
				alt_taken := false
				for u in 0 ..< used_dot_cnt {
					if used_dot_steps[u] == alt_step {
						alt_taken = true
						break
					}
				}
				if !alt_taken {
					cand_step = alt_step
				}
			}
			cl.notes[idx].dot_y = top_center_y + f32(cand_step) * (space * 0.5)
			used_dot_steps[used_dot_cnt] = cand_step
			used_dot_cnt += 1
		}
	}

	// Stagger accidentals horizontally right-to-left (walking top pitch -> bottom pitch),
	// starting to the left of `min_head_x` so no accidental crashes into a left-shifted notehead.
	Placed_Acc :: struct {
		left_edge:  f32,
		right_edge: f32,
		vy0:        f32,
		vy1:        f32,
	}
	placed: [MAX_CHORD_LAYOUT_NOTES]Placed_Acc
	placed_cnt := 0
	acc_right_limit := min_head_x - eff_space * 0.25
	min_acc_x := min_head_x
	h_gap := eff_space * 0.20
	v_pad := eff_space * 0.08

	for k := note_cnt - 1; k >= 0; k -= 1 {
		idx := order[k]
		np := &cl.notes[idx]
		if !np.shows_acc {
			continue
		}

		has_box := false
		g: Glyph_Metrics
		if atlas != nil {
			g, has_box = atlas.glyphs[np.acc_cp]
			if has_box && (g.x1 <= g.x0 || g.y1 <= g.y0) {
				has_box = false
			}
		}

		vy0, vy1: f32
		if has_box {
			vy0 = np.cy + g.y0 * eff_em - v_pad
			vy1 = np.cy + g.y1 * eff_em + v_pad
		}
		else if np.alter < 0 {
			vy0 = np.cy - eff_space * 1.78
			vy1 = np.cy + eff_space * 0.72
		}
		else if np.alter >= 2 {
			vy0 = np.cy - eff_space * 0.62
			vy1 = np.cy + eff_space * 0.62
		}
		else {
			vy0 = np.cy - eff_space * 1.38
			vy1 = np.cy + eff_space * 1.38
		}

		ink_x0: f32 = has_box ? min(0.0, g.x0 * eff_em) : 0.0
		ink_w := has_box ? max(np.acc_w, (g.x1 - g.x0) * eff_em) : np.acc_w

		right_edge := acc_right_limit
		for iter := 0; iter < placed_cnt + 1; iter += 1 {
			bumped := false
			left_edge := right_edge - ink_w
			for p_i in 0 ..< placed_cnt {
				p := placed[p_i]
				if vy0 < p.vy1 && vy1 > p.vy0 {
					if left_edge < p.right_edge + h_gap && right_edge > p.left_edge - h_gap {
						right_edge = p.left_edge - h_gap
						bumped = true
					}
				}
			}
			if !bumped {
				break
			}
		}

		left_edge := right_edge - ink_w
		np.acc_base_x = left_edge - ink_x0
		min_acc_x = min(min_acc_x, min(left_edge, np.acc_base_x))
		placed[placed_cnt] = Placed_Acc {
			left_edge  = left_edge,
			right_edge = right_edge,
			vy0        = vy0,
			vy1        = vy1,
		}
		placed_cnt += 1
	}

	cl.note_count = note_cnt
	cl.dots = dots
	cl.scale = scale
	cl.eff_space = eff_space
	cl.eff_em = eff_em
	cl.head_cp = head_cp
	cl.head_w = head_w
	cl.base_head_x = base_head_x
	cl.shift_dx = shift_dx
	cl.min_step = min_step
	cl.max_step = max_step
	cl.min_head_x = min_head_x
	cl.max_head_r = max_head_r
	cl.min_acc_x = min_acc_x
	cl.stem_up = eff_stem_up
	cl.stem_x = stem_x
	cl.stem_top = stem_top
	cl.stem_bot = stem_bot
	cl.stem_thick = stem_thick
	return cl
}

// Computes SMuFL articulation glyph placement opposite the stem/beam direction,
// ensuring marks inside the 5-line staff center inside a staff space (never on a staff line)
// while accents, marcatos, and two-part combined marks sit cleanly outside the staff.
articulation_placement :: proc(
	atlas: ^Glyph_Atlas,
	kind: theory.Articulation_Kind,
	min_step, max_step: int,
	stem_up: bool,
	cx, top_center_y, space, em_size: f32,
) -> (
	cp: rune,
	ox, oy, top_y, bot_y: f32,
	ok: bool,
) {
	is_bow := kind == .Down_Bow || kind == .Up_Bow
	above := is_bow ? true : (!stem_up)
	cp_val, has_cp := theory.articulation_glyph(kind, above)
	if !has_cp {
		return 0, 0.0, 0.0, 0.0, 0.0, false
	}

	has_metrics := false
	g: Glyph_Metrics
	if atlas != nil {
		g, has_metrics = atlas.glyphs[cp_val]
	}
	has_box := has_metrics && g.x1 > g.x0 && g.y1 > g.y0
	est_h :=
		has_box ? ((g.y1 - g.y0) * em_size) : (theory.articulation_always_outside_staff(kind) ? space * 1.15 : space * 0.45)

	if has_box {
		ox = cx - (g.x0 + g.x1) * 0.5 * em_size
	}
	else {
		adv := atlas != nil ? glyph_advance(atlas, cp_val, em_size) : space * 0.8
		ox = cx - adv * 0.5
	}

	outside := theory.articulation_always_outside_staff(kind)
	adj_step := above ? (min_step - 2) : (max_step + 2)
	if !outside && adj_step >= 0 && adj_step <= 8 && adj_step % 2 == 0 {
		adj_step += above ? -1 : 1
	}

	if !outside && adj_step >= 1 && adj_step <= 7 {
		space_cy := top_center_y + f32(adj_step) * (space * 0.5)
		oy = has_box ? (space_cy - (g.y0 + g.y1) * 0.5 * em_size) : space_cy
		top_y = space_cy - est_h * 0.5
		bot_y = space_cy + est_h * 0.5
		return cp_val, ox, oy, top_y, bot_y, true
	}

	if above {
		note_top := top_center_y + f32(min_step) * (space * 0.5) - space * 0.55
		if is_bow && stem_up {
			stem_tip := min(top_center_y + f32(min_step) * (space * 0.5) - space * 3.5, top_center_y + 2.0 * space)
			note_top = min(note_top, stem_tip)
		}
		staff_top_clear := top_center_y - space * 0.42
		target_bot := min(staff_top_clear, note_top - space * 0.34)
		oy = has_box ? (target_bot - g.y1 * em_size) : (target_bot - est_h * 0.5)
		bot_y = target_bot
		top_y = target_bot - est_h
	}
	else {
		note_bot := top_center_y + f32(max_step) * (space * 0.5) + space * 0.55
		staff_bot_clear := top_center_y + 4.0 * space + space * 0.42
		target_top := max(staff_bot_clear, note_bot + space * 0.34)
		oy = has_box ? (target_top - g.y0 * em_size) : (target_top + est_h * 0.5)
		top_y = target_top
		bot_y = target_top + est_h
	}
	return cp_val, ox, oy, top_y, bot_y, true
}

measure_time_num :: proc(atlas: ^Glyph_Atlas, n: i32, em_size: f32) -> f32 {
	if n <= 0 {
		return glyph_advance(atlas, theory.SMUFL_TIME_SIG_0, em_size)
	}
	w: f32 = 0
	v := n
	for v > 0 {
		d := v % 10
		w += glyph_advance(atlas, theory.SMUFL_TIME_SIG_0 + rune(d), em_size)
		v /= 10
	}
	return w
}