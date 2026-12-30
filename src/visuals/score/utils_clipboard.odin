package score

import "../theory"
import "core:strings"

clipboard_destroy :: proc(clip: ^Score_Clipboard) {
	if clip == nil {
		return
	}
	for &cs in clip.staves {
		for &cv in cs.voices {
			for &sp in cv.spans {
				delete(sp.notes)
				for &ly in sp.lyrics {
					delete(ly.text)
				}
				delete(sp.lyrics)
			}
			for &gr in cv.graces {
				delete(gr.notes)
			}
			delete(cv.spans)
			delete(cv.graces)
		}
		for &tx in cs.texts {
			delete(tx.text)
		}
		delete(cs.voices)
		delete(cs.dynamics)
		delete(cs.phrases)
		delete(cs.texts)
	}
	delete(clip.staves)
	clip^ = {}
}

clipboard_has_content :: proc(clip: ^Score_Clipboard) -> bool {
	return(
		clip != nil &&
		clip.active &&
		clip.total_span.num > 0 &&
		clip.total_span.den > 0 &&
		len(clip.staves) > 0 \
	)
}

@(private = "file")
adapt_clipboard_pitch :: proc(
	concert_p: theory.Pitch,
	src_tr: theory.Transposition,
	src_clef: theory.Clef,
	src_key_sig: i8,
	dst_tr: theory.Transposition,
	dst_clef: theory.Clef,
	dst_key_sig: i8,
) -> theory.Pitch {
	if src_clef == .Percussion || dst_clef == .Percussion || src_tr == dst_tr {
		return concert_p
	}
	src_dw, src_cw, _ := theory.effective_transposition(src_tr, src_key_sig, true)
	src_written := theory.transpose_pitch(concert_p, src_dw, src_cw)

	dst_dw, dst_cw, dst_written_key := theory.effective_transposition(dst_tr, dst_key_sig, true)
	dst_written := theory.transpose_pitch(concert_p, dst_dw, dst_cw)

	target_written_midi := theory.pitch_to_midi(concert_p) + dst_cw
	max_allowed_alter := max(i8(1), abs(src_written.alter))
	if abs(dst_written.alter) > max_allowed_alter ||
	   theory.pitch_to_midi(dst_written) != target_written_midi {
		clean_written := theory.midi_to_pitch(target_written_midi, dst_written_key)
		cand_concert := theory.transpose_pitch(clean_written, -dst_dw, -dst_cw)
		if theory.pitch_to_midi(cand_concert) == theory.pitch_to_midi(concert_p) {
			return cand_concert
		}
	}
	return concert_p
}

@(private = "file")
can_coalesce_tied_spans :: proc(
	prev: ^Clip_Span,
	cur: ^Clip_Span,
	graces: []Clip_Grace,
) -> bool {
	if prev == nil || cur == nil {
		return false
	}
	join_t := theory.rational_add(prev.rel_onset, prev.duration)
	if theory.rational_cmp(join_t, cur.rel_onset) != 0 {
		return false
	}
	if len(prev.notes) == 0 ||
	   len(prev.notes) != len(cur.notes) ||
	   len(cur.lyrics) > 0 ||
	   cur.articulation != .None ||
	   cur.tremolo != prev.tremolo ||
	   cur.stem_dir != prev.stem_dir {
		return false
	}
	for g in graces {
		if theory.rational_cmp(g.rel_beat, join_t) == 0 {
			return false
		}
	}
	for i in 0 ..< len(prev.notes) {
		pn := prev.notes[i]
		cn := cur.notes[i]
		if pn.pitch != cn.pitch || pn.harmonic != cn.harmonic || !pn.tie_start || !cn.tie_end {
			return false
		}
	}
	return true
}

copy_selection :: proc(s: ^Score, sel: Selection, clip: ^Score_Clipboard) -> bool {
	if s == nil || clip == nil || !sel.active {
		return false
	}
	total_bars := measure_count(s)
	total_staves := total_staff_count(s)
	if total_bars <= 0 || total_staves <= 0 {
		return false
	}

	s_lo := clamp(sel.start_staff, 0, total_staves - 1)
	s_hi := clamp(sel.end_staff, s_lo, total_staves - 1)
	m_lo := clamp(sel.start_measure, 0, total_bars - 1)
	m_hi := clamp(sel.end_measure, m_lo, total_bars - 1)
	start_b, end_b := selection_beat_bounds(s, sel)

	bar_cnt := m_hi - m_lo + 1
	bar_abs := make([]theory.Rational, bar_cnt + 1)
	defer delete(bar_abs)
	bar_abs[0] = {0, 1}
	for k in 0 ..< bar_cnt {
		cap_k := measure_effective_capacity(s, m_lo + k, s_lo, s_hi)
		bar_abs[k + 1] = theory.rational_add(bar_abs[k], cap_k)
	}

	total_span := theory.rational_reduce(
		theory.rational_sub(theory.rational_add(bar_abs[bar_cnt - 1], end_b), start_b),
	)
	if total_span.num <= 0 || total_span.den <= 0 {
		return false
	}

	to_rel :: proc(
		bar_abs: []theory.Rational,
		m_lo, m_hi: int,
		start_b: theory.Rational,
		m: int,
		beat: theory.Rational,
	) -> theory.Rational {
		if m < m_lo {
			return {-1, 1}
		}
		if m > m_hi {
			return theory.rational_sub(bar_abs[m_hi - m_lo + 1], start_b)
		}
		return theory.rational_reduce(
			theory.rational_sub(theory.rational_add(bar_abs[m - m_lo], beat), start_b),
		)
	}

	clipboard_destroy(clip)
	clip.active = true
	clip.total_span = total_span
	clip.staves = make([dynamic]Clip_Staff, 0, s_hi - s_lo + 1)

	p_lo, p_hi := visible_part_range(s)
	flat_s := 0
	for p_idx in p_lo ..< p_hi {
		part := &s.parts[p_idx]
		for &staff in part.staves {
			if flat_s >= s_lo && flat_s <= s_hi {
				cs := Clip_Staff {
					src_transpose = part.transpose,
					src_clef      = staff.clef,
				}
				max_v := 0
				for m in m_lo ..= min(m_hi, len(staff.measures) - 1) {
					max_v = max(max_v, len(staff.measures[m].voices))
				}
				if max_v > 0 {
					cs.voices = make([dynamic]Clip_Voice, max_v)
				}
				for v_idx in 0 ..< max_v {
					cv := &cs.voices[v_idx]
					for m in m_lo ..= min(m_hi, len(staff.measures) - 1) {
						sm := &staff.measures[m]
						if v_idx >= len(sm.voices) {
							continue
						}
						entries := sm.voices[v_idx].entries[:]
						for &entry, e_idx in entries {
							if !entry.is_grace || len(entry.notes) == 0 {
								continue
							}
							eb := voice_entry_effective_beat(entries, e_idx)
							rel_b := to_rel(bar_abs, m_lo, m_hi, start_b, m, eb)
							in_start := theory.rational_cmp(rel_b, {0, 1}) >= 0
							in_end :=
								theory.rational_cmp(rel_b, total_span) < 0 ||
								(theory.rational_cmp(rel_b, total_span) == 0 &&
										entry.grace_anchor == .Prev)
							if in_start && in_end {
								notes_cp := clone_note_slice_to_dynamic(entry.notes[:])
								for &n in notes_cp {
									n.tie_start = false
									n.tie_end = false
								}
								append(
									&cv.graces,
									Clip_Grace {
										rel_beat     = rel_b,
										duration     = entry.duration,
										grace_anchor = entry.grace_anchor,
										articulation = entry.articulation,
										stem_dir     = entry.stem_dir,
										src_key_sig  = sm.meta.key_sig,
										notes        = notes_cp,
									},
								)
							}
						}
					}

					for m in m_lo ..= min(m_hi, len(staff.measures) - 1) {
						sm := &staff.measures[m]
						if v_idx >= len(sm.voices) {
							continue
						}
						cur_b := theory.Rational{0, 1}
						for &entry in sm.voices[v_idx].entries {
							if entry.is_grace {
								continue
							}
							next_b := theory.rational_add(cur_b, entry.duration)
							if len(entry.notes) > 0 {
								t0 := to_rel(bar_abs, m_lo, m_hi, start_b, m, cur_b)
								t1 := theory.rational_add(t0, entry.duration)
								clip_t0 :=
									theory.rational_cmp(t0, {0, 1}) > 0 ? t0 : theory.Rational{0, 1}
								clip_t1 :=
									theory.rational_cmp(t1, total_span) < 0 ? t1 : total_span
								if theory.rational_cmp(clip_t1, clip_t0) > 0 {
									clipped_left := theory.rational_cmp(clip_t0, t0) > 0
									clipped_right := theory.rational_cmp(clip_t1, t1) < 0
									at_sel_start := clip_t0.num == 0
									at_sel_end := theory.rational_cmp(clip_t1, total_span) == 0

									notes_cp := clone_note_slice_to_dynamic(entry.notes[:])
									for &n in notes_cp {
										if clipped_left || at_sel_start {
											n.tie_end = false
										}
										if clipped_right || at_sel_end {
											n.tie_start = false
										}
									}
									theory.sort_chord_notes(notes_cp[:])

									sp := Clip_Span {
										rel_onset    = clip_t0,
										duration     = theory.rational_reduce(
											theory.rational_sub(clip_t1, clip_t0),
										),
										src_key_sig  = sm.meta.key_sig,
										articulation = clipped_left ? .None : entry.articulation,
										tremolo      = entry.tremolo,
										stem_dir     = entry.stem_dir,
										notes        = notes_cp,
										lyrics       = clipped_left ? nil : theory.clone_entry_lyrics(entry.lyrics[:]),
									}

									if len(cv.spans) > 0 &&
									   can_coalesce_tied_spans(
										   &cv.spans[len(cv.spans) - 1],
										   &sp,
										   cv.graces[:],
									   ) {
										prev := &cv.spans[len(cv.spans) - 1]
										prev.duration = theory.rational_reduce(
											theory.rational_add(prev.duration, sp.duration),
										)
										for i in 0 ..< len(prev.notes) {
											prev.notes[i].tie_start = sp.notes[i].tie_start
										}
										delete(sp.notes)
										for &ly in sp.lyrics {
											delete(ly.text)
										}
										delete(sp.lyrics)
									}
									else {
										append(&cv.spans, sp)
									}
								}
							}
							cur_b = next_b
						}
					}
				}

				for dm in staff.dynamics {
					rs := to_rel(bar_abs, m_lo, m_hi, start_b, dm.start_measure, dm.start_beat)
					if !theory.dynamic_is_spanner(dm.kind) {
						if theory.rational_cmp(rs, {0, 1}) >= 0 &&
						   theory.rational_cmp(rs, total_span) < 0 {
							append(
								&cs.dynamics,
								Clip_Dynamic {
									kind      = dm.kind,
									rel_start = rs,
									rel_end   = rs,
									start_dx  = dm.start_dx,
									dy        = dm.dy,
								},
							)
						}
					}
					else {
						re := to_rel(bar_abs, m_lo, m_hi, start_b, dm.end_measure, dm.end_beat)
						cs0 := theory.rational_cmp(rs, {0, 1}) > 0 ? rs : theory.Rational{0, 1}
						ce1 := theory.rational_cmp(re, total_span) < 0 ? re : total_span
						if theory.rational_cmp(ce1, cs0) > 0 {
							append(
								&cs.dynamics,
								Clip_Dynamic {
									kind      = dm.kind,
									rel_start = cs0,
									rel_end   = ce1,
									start_dx  = dm.start_dx,
									end_dx    = dm.end_dx,
									dy        = dm.dy,
								},
							)
						}
					}
				}

				for pm in staff.phrases {
					rs := to_rel(bar_abs, m_lo, m_hi, start_b, pm.start_measure, pm.start_beat)
					re := to_rel(bar_abs, m_lo, m_hi, start_b, pm.end_measure, pm.end_beat)
					cs0 := theory.rational_cmp(rs, {0, 1}) > 0 ? rs : theory.Rational{0, 1}
					ce1 := theory.rational_cmp(re, total_span) < 0 ? re : total_span
					if theory.rational_cmp(ce1, cs0) > 0 {
						append(
							&cs.phrases,
							Clip_Phrase {
								kind      = pm.kind,
								rel_start = cs0,
								rel_end   = ce1,
								start_dx  = pm.start_dx,
								end_dx    = pm.end_dx,
								dy        = pm.dy,
								arch      = pm.arch,
							},
						)
					}
				}

				for st in staff.texts {
					rb := to_rel(bar_abs, m_lo, m_hi, start_b, st.measure, st.beat)
					if theory.rational_cmp(rb, {0, 1}) >= 0 &&
					   theory.rational_cmp(rb, total_span) < 0 &&
					   len(st.text) > 0 {
						append(
							&cs.texts,
							Clip_Staff_Text {
								rel_beat = rb,
								text     = strings.clone(st.text),
								offset   = st.offset,
								style    = st.style,
							},
						)
					}
				}

				append(&clip.staves, cs)
			}
			flat_s += 1
		}
	}

	if len(clip.staves) == 0 {
		clipboard_destroy(clip)
		return false
	}
	return true
}

@(private = "package")
splice_measure_voice :: proc(
	old_entries: []theory.Entry,
	cap, ts: theory.Rational,
	win_lo, win_hi: theory.Rational,
	rel_m_lo, rel_m_hi: theory.Rational,
	cv: ^Clip_Voice,
	src_tr: theory.Transposition,
	src_clef: theory.Clef,
	dst_tr: theory.Transposition,
	dst_clef: theory.Clef,
	dst_key_sig: i8,
) -> [dynamic]theory.Entry {
	new_entries := make([dynamic]theory.Entry, 0, max(8, len(old_entries) + 4))

	if win_lo.num > 0 {
		cur_old := theory.Rational{0, 1}
		used_prefix := theory.Rational{0, 1}
		for &oe, oe_i in old_entries {
			if oe.is_grace {
				eb := voice_entry_effective_beat(old_entries, oe_i)
				keep_g :=
					theory.rational_cmp(eb, win_lo) < 0 ||
					(theory.rational_cmp(eb, win_lo) == 0 && oe.grace_anchor == .Prev)
				if keep_g && len(new_entries) < MAX_VOICE_ENTRIES {
					append(&new_entries, clone_existing_entry(&oe))
				}
				continue
			}
			next_old := theory.rational_add(cur_old, oe.duration)
			if theory.rational_cmp(cur_old, win_lo) >= 0 {
				break
			}
			if theory.rational_cmp(next_old, win_lo) <= 0 {
				cp_e := clone_existing_entry(&oe)
				if theory.rational_cmp(next_old, win_lo) == 0 {
					for &n in cp_e.notes {
						n.tie_start = false
						if !n.tie_end {
							n.tie_arch = 0.0
						}
					}
				}
				if len(new_entries) < MAX_VOICE_ENTRIES {
					append(&new_entries, cp_e)
				}
				used_prefix = next_old
			}
			else {
				if len(oe.notes) == 0 {
					emit_metric_rest_entries(&new_entries, cur_old, win_lo, ts)
				}
				else {
					trimmed_notes := make([]theory.Note, len(oe.notes))
					defer delete(trimmed_notes)
					for n, ni in oe.notes {
						tn := n
						tn.tie_start = false
						trimmed_notes[ni] = tn
					}
					emit_metric_note_entries(
						&new_entries,
						cur_old,
						win_lo,
						ts,
						trimmed_notes,
						oe.lyrics[:],
						oe.articulation,
						oe.tremolo,
						false,
						false,
						oe.stem_dir,
					)
				}
				used_prefix = win_lo
			}
			cur_old = next_old
		}
		if theory.rational_cmp(used_prefix, win_lo) < 0 {
			emit_metric_rest_entries(&new_entries, used_prefix, win_lo, ts)
		}
	}

	cur_t := win_lo
	if cv != nil {
		graces_used := make([]bool, len(cv.graces))
		defer delete(graces_used)

		emit_clip_grace :: proc(
			dst: ^[dynamic]theory.Entry,
			g: Clip_Grace,
			mapped_beat: theory.Rational,
			src_tr: theory.Transposition,
			src_clef: theory.Clef,
			dst_tr: theory.Transposition,
			dst_clef: theory.Clef,
			dst_key_sig: i8,
		) {
			if len(dst^) >= MAX_VOICE_ENTRIES || len(g.notes) == 0 {
				return
			}
			ge := theory.Entry {
				duration     = g.duration,
				articulation = g.articulation,
				stem_dir     = src_clef == dst_clef ? g.stem_dir : .Auto,
				is_grace     = true,
				grace_anchor = g.grace_anchor,
				grace_beat   = mapped_beat,
			}
			ge.notes = make([dynamic]theory.Note, len(g.notes))
			for sn, ni in g.notes {
				ge.notes[ni] = theory.Note {
					pitch    = adapt_clipboard_pitch(
						sn.pitch,
						src_tr,
						src_clef,
						g.src_key_sig,
						dst_tr,
						dst_clef,
						dst_key_sig,
					),
					harmonic = sn.harmonic,
				}
			}
			theory.sort_chord_notes(ge.notes[:])
			append(dst, ge)
		}

		for &sp in cv.spans {
			sp_end := theory.rational_add(sp.rel_onset, sp.duration)
			ov_lo := theory.rational_cmp(rel_m_lo, sp.rel_onset) > 0 ? rel_m_lo : sp.rel_onset
			ov_hi := theory.rational_cmp(rel_m_hi, sp_end) < 0 ? rel_m_hi : sp_end
			if theory.rational_cmp(ov_hi, ov_lo) <= 0 {
				continue
			}

			b0 := theory.rational_reduce(
				theory.rational_add(win_lo, theory.rational_sub(ov_lo, rel_m_lo)),
			)
			b1 := theory.rational_reduce(
				theory.rational_add(win_lo, theory.rational_sub(ov_hi, rel_m_lo)),
			)

			for g, gi in cv.graces {
				if graces_used[gi] || g.grace_anchor == .Prev {
					continue
				}
				if theory.rational_cmp(g.rel_beat, rel_m_lo) >= 0 &&
				   theory.rational_cmp(g.rel_beat, ov_lo) < 0 {
					gb := theory.rational_reduce(
						theory.rational_add(win_lo, theory.rational_sub(g.rel_beat, rel_m_lo)),
					)
					if theory.rational_cmp(gb, cur_t) > 0 {
						emit_metric_rest_entries(&new_entries, cur_t, gb, ts)
						cur_t = gb
					}
					emit_clip_grace(
						&new_entries,
						g,
						gb,
						src_tr,
						src_clef,
						dst_tr,
						dst_clef,
						dst_key_sig,
					)
					graces_used[gi] = true
				}
			}

			if theory.rational_cmp(b0, cur_t) > 0 {
				emit_metric_rest_entries(&new_entries, cur_t, b0, ts)
				cur_t = b0
			}

			is_span_onset := theory.rational_cmp(ov_lo, sp.rel_onset) == 0
			is_span_end := theory.rational_cmp(ov_hi, sp_end) == 0

			if is_span_onset {
				for g, gi in cv.graces {
					if !graces_used[gi] &&
					   g.grace_anchor != .Prev &&
					   theory.rational_cmp(g.rel_beat, ov_lo) == 0 {
						emit_clip_grace(
							&new_entries,
							g,
							b0,
							src_tr,
							src_clef,
							dst_tr,
							dst_clef,
							dst_key_sig,
						)
						graces_used[gi] = true
					}
				}
			}

			adapted := make([]theory.Note, len(sp.notes))
			for sn, ni in sp.notes {
				an := sn
				an.pitch = adapt_clipboard_pitch(
					sn.pitch,
					src_tr,
					src_clef,
					sp.src_key_sig,
					dst_tr,
					dst_clef,
					dst_key_sig,
				)
				if !is_span_onset {
					an.tie_end = true
				}
				if !is_span_end {
					an.tie_start = true
				}
				adapted[ni] = an
			}

			emit_metric_note_entries(
				&new_entries,
				b0,
				b1,
				ts,
				adapted,
				is_span_onset ? sp.lyrics[:] : nil,
				is_span_onset ? sp.articulation : .None,
				sp.tremolo,
				!is_span_onset,
				!is_span_end,
				src_clef == dst_clef ? sp.stem_dir : .Auto,
			)
			delete(adapted)

			if is_span_end {
				for g, gi in cv.graces {
					if !graces_used[gi] &&
					   g.grace_anchor == .Prev &&
					   theory.rational_cmp(g.rel_beat, ov_hi) == 0 {
						emit_clip_grace(
							&new_entries,
							g,
							b0,
							src_tr,
							src_clef,
							dst_tr,
							dst_clef,
							dst_key_sig,
						)
						graces_used[gi] = true
					}
				}
			}
			cur_t = b1
		}

		for g, gi in cv.graces {
			if !graces_used[gi] &&
			   theory.rational_cmp(g.rel_beat, rel_m_lo) >= 0 &&
			   theory.rational_cmp(g.rel_beat, rel_m_hi) < 0 {
				gb := theory.rational_reduce(
					theory.rational_add(win_lo, theory.rational_sub(g.rel_beat, rel_m_lo)),
				)
				if theory.rational_cmp(gb, cur_t) > 0 {
					emit_metric_rest_entries(&new_entries, cur_t, gb, ts)
					cur_t = gb
				}
				emit_clip_grace(
					&new_entries,
					g,
					gb,
					src_tr,
					src_clef,
					dst_tr,
					dst_clef,
					dst_key_sig,
				)
				graces_used[gi] = true
			}
		}
	}

	if theory.rational_cmp(cur_t, win_hi) < 0 {
		emit_metric_rest_entries(&new_entries, cur_t, win_hi, ts)
		cur_t = win_hi
	}

	if theory.rational_cmp(win_hi, cap) < 0 {
		cur_old := theory.Rational{0, 1}
		for &oe, oe_i in old_entries {
			if oe.is_grace {
				eb := voice_entry_effective_beat(old_entries, oe_i)
				keep_g :=
					theory.rational_cmp(eb, win_hi) > 0 ||
					(theory.rational_cmp(eb, win_hi) == 0 && oe.grace_anchor != .Prev)
				if keep_g && len(new_entries) < MAX_VOICE_ENTRIES {
					append(&new_entries, clone_existing_entry(&oe))
				}
				continue
			}
			next_old := theory.rational_add(cur_old, oe.duration)
			if theory.rational_cmp(next_old, win_hi) <= 0 {
				cur_old = next_old
				continue
			}
			if theory.rational_cmp(cur_old, win_hi) >= 0 {
				cp_e := clone_existing_entry(&oe)
				if theory.rational_cmp(cur_old, win_hi) == 0 {
					for &n in cp_e.notes {
						n.tie_end = false
						if !n.tie_start {
							n.tie_arch = 0.0
						}
					}
				}
				if len(new_entries) < MAX_VOICE_ENTRIES {
					append(&new_entries, cp_e)
				}
			}
			else {
				tail_hi := theory.rational_cmp(next_old, cap) < 0 ? next_old : cap
				if len(oe.notes) == 0 {
					emit_metric_rest_entries(&new_entries, win_hi, tail_hi, ts)
				}
				else {
					tail_notes := make([]theory.Note, len(oe.notes))
					defer delete(tail_notes)
					for n, ni in oe.notes {
						tn := n
						tn.tie_end = false
						tail_notes[ni] = tn
					}
					emit_metric_note_entries(
						&new_entries,
						win_hi,
						tail_hi,
						ts,
						tail_notes,
						nil,
						.None,
						oe.tremolo,
						false,
						false,
					)
				}
			}
			cur_old = next_old
		}
	}

	has_any_note := false
	for &ne in new_entries {
		if len(ne.notes) > 0 {
			has_any_note = true
			break
		}
	}
	if !has_any_note {
		for &ne in new_entries {
			theory.destroy_entry(&ne)
		}
		delete(new_entries)
		return nil
	}

	used_total := theory.voice_duration_sum(new_entries[:])
	if theory.rational_cmp(used_total, cap) < 0 {
		emit_metric_rest_entries(&new_entries, used_total, cap, ts)
	}
	return new_entries
}
