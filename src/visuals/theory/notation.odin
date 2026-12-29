package theory

import "core:fmt"
import "core:strconv"
import "core:strings"

@(private = "file")
write_compact_f32 :: proc(b: ^strings.Builder, val: f32) {
	buf: [32]u8
	raw := fmt.bprintf(buf[:], "%.4f", val)
	end := len(raw)
	for end > 0 && raw[end - 1] == '0' {
		end -= 1
	}
	if end > 0 && raw[end - 1] == '.' {
		end -= 1
	}
	if end == 0 || (end == 1 && raw[0] == '-') {
		strings.write_byte(b, '0')
		return
	}
	strings.write_string(b, raw[:end])
}

@(private = "file")
parse_compact_vec2 :: proc(raw: string) -> ([2]f32, bool) {
	comma := strings.index_byte(raw, ',')
	if comma <= 0 || comma + 1 >= len(raw) {
		return {}, false
	}
	vx, ok_x := strconv.parse_f32(strings.trim_space(raw[:comma]))
	vy, ok_y := strconv.parse_f32(strings.trim_space(raw[comma + 1:]))
	if !ok_x || !ok_y {
		return {}, false
	}
	return {vx, vy}, true
}

write_beat_anchor :: proc(b: ^strings.Builder, m_idx: int, beat: Rational) {
	norm := rational_reduce(beat)
	if norm.num <= 0 || norm.den <= 0 {
		fmt.sbprintf(b, "%d", m_idx)
	}
	else {
		fmt.sbprintf(b, "%d@%d/%d", m_idx, norm.num, norm.den)
	}
}

parse_beat_anchor :: proc(s: string) -> (m_idx: int, beat: Rational, ok: bool) {
	at := strings.index_byte(s, '@')
	if at < 0 {
		m, m_ok := strconv.parse_int(s)
		if !m_ok || m < 0 {
			return 0, {}, false
		}
		return m, {0, 1}, true
	}
	m, m_ok := strconv.parse_int(s[:at])
	r, r_ok := parse_rational(s[at + 1:])
	if !m_ok || !r_ok || m < 0 || r.num < 0 || r.den <= 0 {
		return 0, {}, false
	}
	return m, rational_reduce(r), true
}

@(private = "file")
write_dynamic_anchor :: proc(b: ^strings.Builder, m_idx: int, beat: Rational) {
	write_beat_anchor(b, m_idx, beat)
}

@(private = "file")
parse_dynamic_anchor :: proc(s: string) -> (m_idx: int, beat: Rational, ok: bool) {
	return parse_beat_anchor(s)
}

write_dynamic_mark :: proc(b: ^strings.Builder, dm: Dynamic_Mark) {
	if dm.kind == .None {
		return
	}
	is_span := dynamic_is_spanner(dm.kind)
	write_dynamic_anchor(b, dm.start_measure, dm.start_beat)
	if is_span {
		strings.write_string(b, "..")
		write_dynamic_anchor(b, dm.end_measure, dm.end_beat)
	}
	strings.write_byte(b, ':')
	strings.write_string(b, dynamic_to_string(dm.kind))
	if dynamic_has_custom_offset(dm) {
		strings.write_byte(b, '(')
		write_compact_f32(b, dm.start_dx)
		strings.write_byte(b, ',')
		if is_span {
			write_compact_f32(b, dm.end_dx)
			strings.write_byte(b, ',')
		}
		write_compact_f32(b, dm.dy)
		strings.write_byte(b, ')')
	}
}

parse_dynamic_mark :: proc(tok: string) -> (dm: Dynamic_Mark, ok: bool) {
	colon := strings.last_index_byte(tok, ':')
	if colon <= 0 || colon + 1 >= len(tok) {
		return {}, false
	}
	rhs := tok[colon + 1:]
	start_dx: f32 = 0.0
	end_dx: f32 = 0.0
	dy: f32 = 0.0
	if len(rhs) > 3 && rhs[len(rhs) - 1] == ')' {
		if lp := strings.index_byte(rhs, '('); lp > 0 {
			inner := rhs[lp + 1:len(rhs) - 1]
			rhs = rhs[:lp]
			c0 := strings.index_byte(inner, ',')
			if c0 >= 0 {
				rest := inner[c0 + 1:]
				c1 := strings.index_byte(rest, ',')
				if c1 >= 0 {
					if v0, ok0 := strconv.parse_f32(inner[:c0]); ok0 {
						start_dx = v0
					}
					if v1, ok1 := strconv.parse_f32(rest[:c1]); ok1 {
						end_dx = v1
					}
					if v2, ok2 := strconv.parse_f32(rest[c1 + 1:]); ok2 {
						dy = v2
					}
				}
				else {
					if v0, ok0 := strconv.parse_f32(inner[:c0]); ok0 {
						start_dx = v0
					}
					if v1, ok1 := strconv.parse_f32(rest); ok1 {
						dy = v1
					}
				}
			}
		}
	}
	kind, k_ok := string_to_dynamic(rhs)
	if !k_ok || kind == .None {
		return {}, false
	}
	loc := tok[:colon]
	dots := strings.index(loc, "..")
	if dots >= 0 {
		sm, sb, ok0 := parse_dynamic_anchor(loc[:dots])
		em, eb, ok1 := parse_dynamic_anchor(loc[dots + 2:])
		if !ok0 || !ok1 {
			return {}, false
		}
		if em < sm || (em == sm && rational_cmp(eb, sb) < 0) {
			em = sm
			eb = sb
		}
		return Dynamic_Mark {
				kind = kind,
				start_measure = sm,
				start_beat = sb,
				end_measure = em,
				end_beat = eb,
				start_dx = start_dx,
				end_dx = end_dx,
				dy = dy,
			},
			true
	}
	sm, sb, ok0 := parse_dynamic_anchor(loc)
	if !ok0 {
		return {}, false
	}
	return Dynamic_Mark {
			kind = kind,
			start_measure = sm,
			start_beat = sb,
			end_measure = sm,
			end_beat = sb,
			start_dx = start_dx,
			dy = dy,
		},
		true
}

write_phrase_mark :: proc(b: ^strings.Builder, pm: Phrase_Mark) {
	if pm.kind == .None {
		return
	}
	write_dynamic_anchor(b, pm.start_measure, pm.start_beat)
	strings.write_string(b, "..")
	write_dynamic_anchor(b, pm.end_measure, pm.end_beat)
	strings.write_byte(b, ':')
	strings.write_string(b, phrase_to_string(pm.kind))
	if phrase_has_custom_offset(pm) {
		strings.write_byte(b, '(')
		write_compact_f32(b, pm.start_dx)
		strings.write_byte(b, ',')
		write_compact_f32(b, pm.end_dx)
		strings.write_byte(b, ',')
		write_compact_f32(b, pm.dy)
		if abs(pm.arch) >= 0.0005 {
			strings.write_byte(b, ',')
			write_compact_f32(b, pm.arch)
		}
		strings.write_byte(b, ')')
	}
}

parse_phrase_mark :: proc(tok: string) -> (pm: Phrase_Mark, ok: bool) {
	dots := strings.index(tok, "..")
	if dots <= 0 {
		return {}, false
	}
	start_dx: f32 = 0.0
	end_dx: f32 = 0.0
	dy: f32 = 0.0
	arch: f32 = 0.0
	work := tok
	if len(work) > 3 && work[len(work) - 1] == ')' {
		if lp := strings.last_index_byte(work, '('); lp > dots {
			inner := work[lp + 1:len(work) - 1]
			work = work[:lp]
			c0 := strings.index_byte(inner, ',')
			if c0 >= 0 {
				rest := inner[c0 + 1:]
				c1 := strings.index_byte(rest, ',')
				if c1 >= 0 {
					rest2 := rest[c1 + 1:]
					c2 := strings.index_byte(rest2, ',')
					if c2 >= 0 {
						if v0, ok0 := strconv.parse_f32(inner[:c0]); ok0 {
							start_dx = v0
						}
						if v1, ok1 := strconv.parse_f32(rest[:c1]); ok1 {
							end_dx = v1
						}
						if v2, ok2 := strconv.parse_f32(rest2[:c2]); ok2 {
							dy = v2
						}
						if v3, ok3 := strconv.parse_f32(rest2[c2 + 1:]); ok3 {
							arch = v3
						}
					}
					else {
						if v0, ok0 := strconv.parse_f32(inner[:c0]); ok0 {
							start_dx = v0
						}
						if v1, ok1 := strconv.parse_f32(rest[:c1]); ok1 {
							end_dx = v1
						}
						if v2, ok2 := strconv.parse_f32(rest2); ok2 {
							dy = v2
						}
					}
				}
				else {
					if v0, ok0 := strconv.parse_f32(inner[:c0]); ok0 {
						start_dx = v0
					}
					if v1, ok1 := strconv.parse_f32(rest); ok1 {
						dy = v1
					}
				}
			}
		}
	}
	kind := Phrase_Kind.Slur
	loc := work
	if colon := strings.last_index_byte(work, ':'); colon > dots {
		parsed_kind, k_ok := string_to_phrase(work[colon + 1:])
		if !k_ok || parsed_kind == .None {
			return {}, false
		}
		kind = parsed_kind
		loc = work[:colon]
	}
	sm, sb, ok0 := parse_dynamic_anchor(loc[:dots])
	em, eb, ok1 := parse_dynamic_anchor(loc[dots + 2:])
	if !ok0 || !ok1 {
		return {}, false
	}
	if em < sm || (em == sm && rational_cmp(eb, sb) < 0) {
		em = sm
		eb = sb
	}
	return Phrase_Mark {
			kind = kind,
			start_measure = sm,
			start_beat = sb,
			end_measure = em,
			end_beat = eb,
			start_dx = start_dx,
			end_dx = end_dx,
			dy = dy,
			arch = arch,
		},
		true
}

write_note :: proc(b: ^strings.Builder, n: Note) {
	if n.tie_end {
		strings.write_byte(b, '~')
		if !n.tie_start && abs(n.tie_arch) >= 0.0005 {
			strings.write_byte(b, '(')
			write_compact_f32(b, n.tie_arch)
			strings.write_byte(b, ')')
		}
	}
	step_chars := [Step]u8 {
		.C = 'C',
		.D = 'D',
		.E = 'E',
		.F = 'F',
		.G = 'G',
		.A = 'A',
		.B = 'B',
	}
	strings.write_byte(b, step_chars[n.pitch.step])
	switch n.pitch.alter {
	case -2:
		strings.write_string(b, "bb")
	case -1:
		strings.write_byte(b, 'b')
	case 1:
		strings.write_byte(b, '#')
	case 2:
		strings.write_string(b, "##")
	}
	fmt.sbprintf(b, "%d", n.pitch.octave)
	if n.harmonic {
		strings.write_string(b, "<>")
	}
	if abs(n.acc_offset.x) >= 0.0005 || abs(n.acc_offset.y) >= 0.0005 {
		strings.write_byte(b, '[')
		write_compact_f32(b, n.acc_offset.x)
		strings.write_byte(b, ',')
		write_compact_f32(b, n.acc_offset.y)
		strings.write_byte(b, ']')
	}
	if n.tie_start {
		strings.write_byte(b, '~')
		if abs(n.tie_arch) >= 0.0005 {
			strings.write_byte(b, '(')
			write_compact_f32(b, n.tie_arch)
			strings.write_byte(b, ')')
		}
	}
}

parse_note :: proc(tok: string) -> (n: Note, ok: bool) {
	s := tok
	if len(s) == 0 {
		return {}, false
	}
	if s[0] == '~' {
		n.tie_end = true
		s = s[1:]
		if len(s) > 2 && s[0] == '(' {
			if rp := strings.index_byte(s, ')'); rp > 1 {
				if v, v_ok := strconv.parse_f32(s[1:rp]); v_ok {
					n.tie_arch = v
				}
				s = s[rp + 1:]
			}
		}
	}
	if len(s) > 3 && s[len(s) - 1] == ')' {
		if tp := strings.last_index(s, "~("); tp > 0 {
			if v, v_ok := strconv.parse_f32(s[tp + 2:len(s) - 1]); v_ok {
				n.tie_arch = v
			}
			n.tie_start = true
			s = s[:tp]
		}
	}
	else if len(s) > 0 && s[len(s) - 1] == '~' {
		n.tie_start = true
		s = s[:len(s) - 1]
	}
	if len(s) > 4 && s[len(s) - 1] == ']' {
		if lb := strings.last_index_byte(s, '['); lb > 1 {
			if pair, p_ok := parse_compact_vec2(s[lb + 1:len(s) - 1]); p_ok {
				n.acc_offset = {clamp(pair.x, -16.0, 16.0), clamp(pair.y, -16.0, 16.0)}
			}
			s = s[:lb]
		}
	}
	if len(s) > 3 && strings.has_suffix(s, "<>") {
		n.harmonic = true
		s = s[:len(s) - 2]
	}
	if len(s) < 2 {
		return {}, false
	}
	switch s[0] {
	case 'C', 'c':
		n.pitch.step = .C
	case 'D', 'd':
		n.pitch.step = .D
	case 'E', 'e':
		n.pitch.step = .E
	case 'F', 'f':
		n.pitch.step = .F
	case 'G', 'g':
		n.pitch.step = .G
	case 'A', 'a':
		n.pitch.step = .A
	case 'B', 'b':
		n.pitch.step = .B
	case:
		return {}, false
	}
	s = s[1:]
	for len(s) > 0 {
		if s[0] == '#' {
			n.pitch.alter += 1
			s = s[1:]
		}
		else if s[0] == 'b' {
			n.pitch.alter -= 1
			s = s[1:]
		}
		else {
			break
		}
	}
	oct, oct_ok := strconv.parse_int(s)
	if !oct_ok {
		return {}, false
	}
	n.pitch.octave = i8(oct)
	return n, true
}

write_entry :: proc(b: ^strings.Builder, entry: ^Entry, include_dur: bool) {
	if entry.is_grace && len(entry.notes) > 0 {
		strings.write_byte(b, '*')
		switch entry.grace_anchor {
		case .Next:
		case .Prev:
			strings.write_byte(b, '<')
		case .None:
			strings.write_byte(b, '[')
			norm_gb := rational_reduce(entry.grace_beat)
			if norm_gb.num <= 0 || norm_gb.den <= 0 {
				strings.write_byte(b, '0')
			}
			else {
				fmt.sbprintf(b, "%d/%d", norm_gb.num, norm_gb.den)
			}
			strings.write_byte(b, ']')
		}
	}
	if len(entry.notes) == 0 {
		strings.write_byte(b, 'r')
	}
	else {
		for note, i in entry.notes {
			if i > 0 {
				strings.write_byte(b, '+')
			}
			write_note(b, note)
		}
	}
	if include_dur {
		fmt.sbprintf(b, ":%d/%d", entry.duration.num, entry.duration.den)
	}
	if len(entry.notes) > 0 && entry.tremolo >= 1 && entry.tremolo <= 3 {
		fmt.sbprintf(b, "^%d", entry.tremolo)
	}
	if len(entry.notes) > 0 && entry.articulation != .None {
		strings.write_byte(b, '!')
		strings.write_string(b, articulation_to_string(entry.articulation))
		if abs(entry.artic_offset.x) >= 0.0005 || abs(entry.artic_offset.y) >= 0.0005 {
			strings.write_byte(b, '(')
			write_compact_f32(b, entry.artic_offset.x)
			strings.write_byte(b, ',')
			write_compact_f32(b, entry.artic_offset.y)
			strings.write_byte(b, ')')
		}
	}
	if abs(entry.x_offset) >= 0.0005 {
		strings.write_byte(b, '@')
		write_compact_f32(b, entry.x_offset)
	}
}

parse_bar :: proc(bar_text: string, voice: ^Voice) {
	if len(bar_text) == 0 {
		return
	}
	tokens := strings.fields(bar_text)
	defer delete(tokens)
	last_dur := Rational{1, 4}
	for tok in tokens {
		raw_tok := tok
		x_off: f32 = 0.0
		if at := strings.last_index_byte(raw_tok, '@'); at >= 0 {
			if parsed_off, ok := strconv.parse_f32(raw_tok[at + 1:]); ok {
				x_off = clamp(parsed_off, -2.0, 2.0)
			}
			raw_tok = raw_tok[:at]
		}
		artic: Articulation_Kind = .None
		artic_off := [2]f32{0.0, 0.0}
		if bang := strings.last_index_byte(raw_tok, '!'); bang >= 0 {
			art_raw := raw_tok[bang + 1:]
			if len(art_raw) > 3 && art_raw[len(art_raw) - 1] == ')' {
				if lp := strings.index_byte(art_raw, '('); lp > 0 {
					if pair, p_ok := parse_compact_vec2(art_raw[lp + 1:len(art_raw) - 1]); p_ok {
						artic_off = {clamp(pair.x, -16.0, 16.0), clamp(pair.y, -16.0, 16.0)}
					}
					art_raw = art_raw[:lp]
				}
			}
			if parsed_artic, ok := string_to_articulation(art_raw); ok {
				artic = parsed_artic
			}
			raw_tok = raw_tok[:bang]
		}
		tremolo: u8 = 0
		if caret_pos := strings.last_index_byte(raw_tok, '^');
		   caret_pos > 0 && caret_pos + 1 < len(raw_tok) {
			if t_cnt, t_ok := strconv.parse_int(raw_tok[caret_pos + 1:]);
			   t_ok && t_cnt >= 1 && t_cnt <= 3 {
				tremolo = u8(t_cnt)
				raw_tok = raw_tok[:caret_pos]
			}
		}
		body := raw_tok
		dur := last_dur
		if colon := strings.index_byte(raw_tok, ':'); colon >= 0 {
			body = raw_tok[:colon]
			if parsed, ok := parse_rational(raw_tok[colon + 1:]); ok {
				dur = parsed
				last_dur = parsed
			}
		}
		is_grace := false
		grace_anchor := Grace_Anchor.None
		grace_beat := Rational{0, 1}
		if len(body) > 1 && body[0] == '*' {
			is_grace = true
			grace_anchor = .Next
			body = body[1:]
			if len(body) > 1 && body[0] == '>' {
				grace_anchor = .Next
				body = body[1:]
			}
			else if len(body) > 1 && body[0] == '<' {
				grace_anchor = .Prev
				body = body[1:]
			}
			else if len(body) > 2 && body[0] == '[' {
				if rb := strings.index_byte(body, ']'); rb > 1 && rb + 1 < len(body) {
					gb_raw := body[1:rb]
					grace_anchor = .None
					if gb_raw == "0" {
						grace_beat = {0, 1}
					}
					else if gb_rat, gb_ok := parse_rational(gb_raw);
					   gb_ok && gb_rat.num >= 0 && gb_rat.den > 0 {
						grace_beat = rational_reduce(gb_rat)
					}
					body = body[rb + 1:]
				}
			}
		}
		entry := Entry {
			duration     = dur,
			x_offset     = x_off,
			is_grace     = is_grace,
			grace_anchor = grace_anchor,
			grace_beat   = grace_beat,
		}
		if body != "r" && body != "R" {
			depth := 0
			seg_start := 0
			for idx in 0 ..= len(body) {
				if idx == len(body) || (body[idx] == '+' && depth == 0) {
					if idx > seg_start {
						if note, ok := parse_note(body[seg_start:idx]); ok {
							append(&entry.notes, note)
						}
					}
					seg_start = idx + 1
				}
				else if body[idx] == '[' || body[idx] == '(' {
					depth += 1
				}
				else if (body[idx] == ']' || body[idx] == ')') && depth > 0 {
					depth -= 1
				}
			}
		}
		if entry.is_grace && len(entry.notes) == 0 {
			destroy_entry(&entry)
			continue
		}
		if len(entry.notes) > 0 && artic != .None {
			entry.articulation = artic
			entry.artic_offset = artic_off
		}
		if len(entry.notes) > 0 && tremolo > 0 {
			entry.tremolo = tremolo
		}
		append(&voice.entries, entry)
	}
}

format_beat_range :: proc(buf: []u8, start_beat, end_beat, time_sig: Rational) -> string {
	sb := rational_reduce(start_beat)
	eb := rational_reduce(end_beat)
	den := time_sig.den > 0 ? time_sig.den : 4
	s_den := max(i32(1), sb.den)
	e_den := max(i32(1), eb.den)
	if (i64(sb.num) * i64(den)) % i64(s_den) == 0 && (i64(eb.num) * i64(den)) % i64(e_den) == 0 {
		b0 := int((i64(sb.num) * i64(den)) / i64(s_den)) + 1
		b1 := int((i64(eb.num) * i64(den)) / i64(e_den))
		if b1 <= b0 {
			return fmt.bprintf(buf, "Beat %d", b0)
		}
		return fmt.bprintf(buf, "Beats %d-%d", b0, b1)
	}
	if sb.num <= 0 {
		return fmt.bprintf(buf, "0..%d/%d", eb.num, e_den)
	}
	return fmt.bprintf(buf, "%d/%d..%d/%d", sb.num, s_den, eb.num, e_den)
}

default_custom_text_style :: proc "contextless" () -> Text_Style {
	return Text_Style {
		font   = .Serif,
		bold   = false,
		italic = false,
		align  = .Left,
		size   = DEFAULT_CUSTOM_TEXT_SIZE_PT,
	}
}

clamp_text_size :: proc "contextless" (sz: f32) -> f32 {
	return clamp(sz, MIN_TEXT_SIZE_PT, MAX_TEXT_SIZE_PT)
}

resolve_text_style :: proc "contextless" (style, def: Text_Style) -> Text_Style {
	if style.size <= 0.0 {
		return def
	}
	return Text_Style {
		font   = style.font,
		bold   = style.bold,
		italic = style.italic,
		align  = style.align,
		size   = clamp_text_size(style.size),
	}
}

text_style_matches_default :: proc "contextless" (style, def: Text_Style) -> bool {
	if style.size <= 0.0 {
		return true
	}
	eff := resolve_text_style(style, def)
	return(
		eff.font == def.font &&
		eff.bold == def.bold &&
		eff.italic == def.italic &&
		eff.align == def.align &&
		abs(eff.size - def.size) < 0.05 \
	)
}

text_font_family_label :: proc "contextless" (f: Text_Font_Family) -> string {
	switch f {
	case .Mono:
		return "Mono"
	case .Serif:
		return "Serif"
	case .Sans:
		return "Sans"
	}
	return "Serif"
}

text_align_label :: proc "contextless" (a: Text_Align) -> string {
	switch a {
	case .Left:
		return "Left"
	case .Center:
		return "Center"
	case .Right:
		return "Right"
	}
	return "Left"
}

write_text_style_spec :: proc(b: ^strings.Builder, style, def: Text_Style) {
	eff := resolve_text_style(style, def)
	switch eff.font {
	case .Mono:
		strings.write_string(b, "mono,")
	case .Serif:
		strings.write_string(b, "serif,")
	case .Sans:
		strings.write_string(b, "sans,")
	}
	write_compact_f32(b, eff.size)
	if eff.bold {
		strings.write_string(b, ",bold")
	}
	if eff.italic {
		strings.write_string(b, ",italic")
	}
	if eff.align != def.align {
		switch eff.align {
		case .Left:
			strings.write_string(b, ",left")
		case .Center:
			strings.write_string(b, ",center")
		case .Right:
			strings.write_string(b, ",right")
		}
	}
}

parse_text_style_spec :: proc(raw: string, def: Text_Style) -> (Text_Style, bool) {
	trimmed := strings.trim_space(raw)
	if len(trimmed) == 0 {
		return {}, false
	}
	res := def
	if res.size <= 0.0 {
		res.size = DEFAULT_CUSTOM_TEXT_SIZE_PT
	}
	rest := trimmed
	any_tok := false
	for raw_tok in strings.split_iterator(&rest, ",") {
		tok := strings.trim_space(raw_tok)
		if len(tok) == 0 {
			continue
		}
		any_tok = true
		if strings.equal_fold(tok, "mono") || strings.equal_fold(tok, "monospace") {
			res.font = .Mono
		}
		else if strings.equal_fold(tok, "serif") {
			res.font = .Serif
		}
		else if strings.equal_fold(tok, "sans") || strings.equal_fold(tok, "sans-serif") {
			res.font = .Sans
		}
		else if strings.equal_fold(tok, "bold") || strings.equal_fold(tok, "b") {
			res.bold = true
		}
		else if strings.equal_fold(tok, "regular") || strings.equal_fold(tok, "normal") {
			res.bold = false
			res.italic = false
		}
		else if strings.equal_fold(tok, "italic") || strings.equal_fold(tok, "i") {
			res.italic = true
		}
		else if strings.equal_fold(tok, "bold_italic") || strings.equal_fold(tok, "bolditalic") {
			res.bold = true
			res.italic = true
		}
		else if strings.equal_fold(tok, "left") {
			res.align = .Left
		}
		else if strings.equal_fold(tok, "center") || strings.equal_fold(tok, "centre") {
			res.align = .Center
		}
		else if strings.equal_fold(tok, "right") {
			res.align = .Right
		}
		else if sz, sz_ok := strconv.parse_f32(tok); sz_ok && sz > 0.0 {
			res.size = clamp_text_size(sz)
		}
	}
	if !any_tok {
		return {}, false
	}
	return res, true
}

@(private = "file")
hex_nibble :: proc "contextless" (c: u8) -> (u8, bool) {
	if c >= '0' && c <= '9' {
		return c - '0', true
	}
	if c >= 'a' && c <= 'f' {
		return c - 'a' + 10, true
	}
	if c >= 'A' && c <= 'F' {
		return c - 'A' + 10, true
	}
	return 0, false
}

@(private = "file")
write_percent_byte :: proc(b: ^strings.Builder, ch: u8) {
	@(static, rodata)
	hex_digits := [16]u8{
		'0', '1', '2', '3', '4', '5', '6', '7',
		'8', '9', 'A', 'B', 'C', 'D', 'E', 'F',
	}
	strings.write_byte(b, '%')
	strings.write_byte(b, hex_digits[(ch >> 4) & 0x0F])
	strings.write_byte(b, hex_digits[ch & 0x0F])
}

write_lyric_token :: proc(b: ^strings.Builder, syl: Lyric_Syllable) {
	has_off := abs(syl.offset.x) >= 0.0005 || abs(syl.offset.y) >= 0.0005
	if syl.link == .Melisma {
		strings.write_byte(b, '_')
		if has_off {
			strings.write_byte(b, '(')
			write_compact_f32(b, syl.offset.x)
			strings.write_byte(b, ',')
			write_compact_f32(b, syl.offset.y)
			strings.write_byte(b, ')')
		}
		return
	}
	if len(syl.text) == 0 {
		strings.write_byte(b, '.')
		return
	}
	n := len(syl.text)
	for i in 0 ..< n {
		c := syl.text[i]
		is_single_reserved := n == 1 && syl.link == .None && (c == '.' || c == '*' || c == '_')
		is_trailing_link_collision := i == n - 1 && (c == '-' || c == '_')
		if c == ' ' {
			strings.write_byte(b, '~')
		}
		else if c <= 0x20 ||
		   c == 0x7F ||
		   c == '%' ||
		   c == '~' ||
		   c == '|' ||
		   c == '"' ||
		   c == '\\' ||
		   c == '(' ||
		   c == ')' ||
		   is_single_reserved ||
		   is_trailing_link_collision {
			write_percent_byte(b, c)
		}
		else {
			strings.write_byte(b, c)
		}
	}
	#partial switch syl.link {
	case .Hyphen:
		strings.write_byte(b, '-')
	case .Extender:
		strings.write_byte(b, '_')
	}
	if has_off {
		strings.write_byte(b, '(')
		write_compact_f32(b, syl.offset.x)
		strings.write_byte(b, ',')
		write_compact_f32(b, syl.offset.y)
		strings.write_byte(b, ')')
	}
}

// Parses a single pipe-bar lyric token. When `len(text) > 0`, `text` is newly heap-cloned.
parse_lyric_token :: proc(raw_tok: string) -> (
	text: string,
	link: Lyric_Link,
	offset: [2]f32,
	is_empty: bool,
	ok: bool,
) {
	tok := strings.trim_space(raw_tok)
	if len(tok) == 0 {
		return "", .None, {}, true, false
	}
	if tok == "." || tok == "*" {
		return "", .None, {}, true, true
	}
	if len(tok) > 3 && tok[len(tok) - 1] == ')' {
		if lp := strings.last_index_byte(tok, '('); lp > 0 {
			if pair, p_ok := parse_compact_vec2(tok[lp + 1:len(tok) - 1]); p_ok {
				offset = {clamp(pair.x, -24.0, 24.0), clamp(pair.y, -24.0, 24.0)}
				tok = tok[:lp]
			}
		}
	}
	if tok == "." || tok == "*" {
		return "", .None, {}, true, true
	}
	if tok == "_" {
		return "", .Melisma, offset, false, true
	}
	link = .None
	if len(tok) > 1 && tok[len(tok) - 1] == '-' {
		link = .Hyphen
		tok = tok[:len(tok) - 1]
	}
	else if len(tok) > 1 && tok[len(tok) - 1] == '_' {
		link = .Extender
		tok = tok[:len(tok) - 1]
	}

	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	i := 0
	for i < len(tok) {
		c := tok[i]
		if c == '~' {
			strings.write_byte(&b, ' ')
			i += 1
		}
		else if c == '%' && i + 2 < len(tok) {
			hi, ok_hi := hex_nibble(tok[i + 1])
			lo, ok_lo := hex_nibble(tok[i + 2])
			if ok_hi && ok_lo {
				strings.write_byte(&b, (hi << 4) | lo)
				i += 3
				continue
			}
			strings.write_byte(&b, c)
			i += 1
		}
		else {
			strings.write_byte(&b, c)
			i += 1
		}
	}
	decoded := strings.to_string(b)
	if len(decoded) == 0 {
		return "", .None, {}, true, true
	}
	return strings.clone(decoded), link, offset, false, true
}