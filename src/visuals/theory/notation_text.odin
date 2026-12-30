package theory

import "../../shared"
import "core:fmt"
import "core:strconv"
import "core:strings"

@(private = "package")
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

@(private = "package")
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

stem_dir_to_string :: proc "contextless" (dir: Stem_Dir) -> string {
	switch dir {
	case .Auto:
		return ""
	case .Up:
		return "up"
	case .Down:
		return "down"
	}
	return ""
}

string_to_stem_dir :: proc(raw: string) -> (Stem_Dir, bool) {
	if shared.equal_ci(raw, "up") || shared.equal_ci(raw, "u") {
		return .Up, true
	}
	if shared.equal_ci(raw, "down") || shared.equal_ci(raw, "dn") || shared.equal_ci(raw, "d") {
		return .Down, true
	}
	if shared.equal_ci(raw, "auto") {
		return .Auto, true
	}
	return .Auto, false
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
