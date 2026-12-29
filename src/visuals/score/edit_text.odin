package score

import "../theory"
import "core:strings"

@(private = "file")
normalize_saved_style :: proc "contextless" (
	style, def: theory.Text_Style,
) -> theory.Text_Style {
	eff := theory.resolve_text_style(style, def)
	if theory.text_style_matches_default(eff, def) {
		return {}
	}
	return eff
}

reset_text_edit_target_style :: proc(s: ^Score, target: Text_Edit_Target) -> bool {
	switch target.kind {
	case .None:
		return false
	case .Title:
		if s.title_style == {} && !has_vec2_offset(s.title_offset) {
			return false
		}
		s.title_style = {}
		s.title_offset = {0.0, 0.0}
		return true
	case .Subtitle:
		if s.subtitle_style == {} && !has_vec2_offset(s.subtitle_offset) {
			return false
		}
		s.subtitle_style = {}
		s.subtitle_offset = {0.0, 0.0}
		return true
	case .Composer:
		if s.composer_style == {} && !has_vec2_offset(s.composer_offset) {
			return false
		}
		s.composer_style = {}
		s.composer_offset = {0.0, 0.0}
		return true
	case .Part_Header:
		if target.part_idx < 0 || target.part_idx >= len(s.parts) {
			return false
		}
		p := &s.parts[target.part_idx]
		if p.header_style == {} && !has_vec2_offset(p.header_offset) {
			return false
		}
		p.header_style = {}
		p.header_offset = {0.0, 0.0}
		return true
	case .Part_Label:
		if target.part_idx < 0 || target.part_idx >= len(s.parts) {
			return false
		}
		p := &s.parts[target.part_idx]
		changed := p.label_style != {}
		p.label_style = {}
		if target.sys_idx >= 0 &&
		   target.sys_idx < len(p.label_offsets) &&
		   has_vec2_offset(p.label_offsets[target.sys_idx]) {
			p.label_offsets[target.sys_idx] = {0.0, 0.0}
			changed = true
		}
		return changed
	case .Staff_Text:
		if target.is_new {
			return false
		}
		st_ptr, ok := lookup_staff_text(s, target.part_idx, target.staff_idx, target.text_idx)
		if !ok || st_ptr.style == {} {
			return false
		}
		st_ptr.style = {}
		return true
	case .Page_Text:
		if target.is_new {
			return false
		}
		pt_ptr, ok := lookup_page_text(s, target.text_idx)
		if !ok || (pt_ptr.style == {} && !has_vec2_offset(pt_ptr.offset)) {
			return false
		}
		pt_ptr.style = {}
		pt_ptr.offset = {0.0, 0.0}
		return true
	case .Lyric:
		entry_ptr, e_ok := lookup_entry(
			s,
			target.part_idx,
			target.staff_idx,
			target.measure_idx,
			target.voice_idx,
			target.entry_idx,
		)
		if !e_ok {
			return false
		}
		staff := &s.parts[target.part_idx].staves[target.staff_idx]
		changed := staff.lyric_style != {}
		staff.lyric_style = {}
		if syl_ptr, s_ok := theory.entry_lyric_for_verse(entry_ptr, target.verse_idx);
		   s_ok && has_vec2_offset(syl_ptr.offset) {
			syl_ptr.offset = {0.0, 0.0}
			changed = true
		}
		return changed
	}
	return false
}

remove_text_edit_target :: proc(s: ^Score, target: Text_Edit_Target) -> bool {
	#partial switch target.kind {
	case .Title:
		if len(s.title) == 0 && s.title_style == {} && !has_vec2_offset(s.title_offset) {
			return false
		}
		delete(s.title)
		s.title = strings.clone("")
		s.title_style = {}
		s.title_offset = {0.0, 0.0}
		return true
	case .Subtitle:
		if len(s.subtitle) == 0 && s.subtitle_style == {} && !has_vec2_offset(s.subtitle_offset) {
			return false
		}
		delete(s.subtitle)
		s.subtitle = strings.clone("")
		s.subtitle_style = {}
		s.subtitle_offset = {0.0, 0.0}
		return true
	case .Composer:
		if len(s.composer) == 0 && s.composer_style == {} && !has_vec2_offset(s.composer_offset) {
			return false
		}
		delete(s.composer)
		s.composer = strings.clone("")
		s.composer_style = {}
		s.composer_offset = {0.0, 0.0}
		return true
	case .Part_Header:
		if target.part_idx < 0 || target.part_idx >= len(s.parts) {
			return false
		}
		p := &s.parts[target.part_idx]
		if len(p.name) == 0 && p.header_style == {} && !has_vec2_offset(p.header_offset) {
			return false
		}
		delete(p.name)
		delete(p.abbr)
		p.abbr = ""
		p.name = strings.clone("")
		p.header_style = {}
		p.header_offset = {0.0, 0.0}
		return true
	case .Part_Label:
		if target.part_idx < 0 || target.part_idx >= len(s.parts) {
			return false
		}
		p := &s.parts[target.part_idx]
		has_off := false
		for off in p.label_offsets {
			if has_vec2_offset(off) {
				has_off = true
				break
			}
		}
		if len(p.name) == 0 && p.label_style == {} && !has_off {
			return false
		}
		delete(p.name)
		delete(p.abbr)
		p.abbr = ""
		p.name = strings.clone("")
		p.label_style = {}
		clear(&p.label_offsets)
		return true
	case .Staff_Text:
		if target.is_new {
			return false
		}
		st_ptr, ok := lookup_staff_text(s, target.part_idx, target.staff_idx, target.text_idx)
		if !ok {
			return false
		}
		delete(st_ptr.text)
		ordered_remove(&s.parts[target.part_idx].staves[target.staff_idx].texts, target.text_idx)
		return true
	case .Page_Text:
		if target.is_new {
			return false
		}
		pt_ptr, ok := lookup_page_text(s, target.text_idx)
		if !ok {
			return false
		}
		delete(pt_ptr.text)
		ordered_remove(&s.page_texts, target.text_idx)
		return true
	case .Lyric:
		entry_ptr, e_ok := lookup_entry(
			s,
			target.part_idx,
			target.staff_idx,
			target.measure_idx,
			target.voice_idx,
			target.entry_idx,
		)
		if !e_ok {
			return false
		}
		return theory.clear_entry_lyric(entry_ptr, target.verse_idx)
	}
	return false
}

apply_text_edit_target :: proc(
	s: ^Score,
	target: Text_Edit_Target,
	raw_text: string,
	new_style: theory.Text_Style,
) -> bool {
	trimmed := strings.trim_space(raw_text)
	if len(trimmed) == 0 {
		if target.is_new {
			return false
		}
		return remove_text_edit_target(s, target)
	}
	def_style := text_edit_target_default_style(target.kind)
	stored_style := normalize_saved_style(new_style, def_style)

	switch target.kind {
	case .None:
		return false
	case .Title:
		changed := s.title != trimmed || s.title_style != stored_style
		if !changed {
			return false
		}
		delete(s.title)
		s.title = strings.clone(trimmed)
		s.title_style = stored_style
		return true
	case .Subtitle:
		changed := s.subtitle != trimmed || s.subtitle_style != stored_style
		if !changed {
			return false
		}
		delete(s.subtitle)
		s.subtitle = strings.clone(trimmed)
		s.subtitle_style = stored_style
		return true
	case .Composer:
		changed := s.composer != trimmed || s.composer_style != stored_style
		if !changed {
			return false
		}
		delete(s.composer)
		s.composer = strings.clone(trimmed)
		s.composer_style = stored_style
		return true
	case .Part_Header:
		if target.part_idx < 0 || target.part_idx >= len(s.parts) {
			return false
		}
		p := &s.parts[target.part_idx]
		changed := p.name != trimmed || p.header_style != stored_style
		if !changed {
			return false
		}
		if p.name != trimmed {
			delete(p.abbr)
			p.abbr = ""
		}
		delete(p.name)
		p.name = strings.clone(trimmed)
		p.header_style = stored_style
		return true
	case .Part_Label:
		if target.part_idx < 0 || target.part_idx >= len(s.parts) {
			return false
		}
		p := &s.parts[target.part_idx]
		changed := p.name != trimmed || p.label_style != stored_style
		if !changed {
			return false
		}
		if p.name != trimmed {
			delete(p.abbr)
			p.abbr = ""
		}
		delete(p.name)
		p.name = strings.clone(trimmed)
		p.label_style = stored_style
		return true
	case .Staff_Text:
		if target.part_idx < 0 ||
		   target.part_idx >= len(s.parts) ||
		   target.staff_idx < 0 ||
		   target.staff_idx >= len(s.parts[target.part_idx].staves) {
			return false
		}
		staff := &s.parts[target.part_idx].staves[target.staff_idx]
		if target.is_new {
			if len(trimmed) == 0 {
				return false
			}
			append(
				&staff.texts,
				Staff_Text {
					text    = strings.clone(trimmed),
					measure = max(0, target.measure_idx),
					beat    = theory.rational_reduce(target.beat),
					offset  = target.pos,
					style   = stored_style,
				},
			)
			return true
		}
		st_ptr, ok := lookup_staff_text(s, target.part_idx, target.staff_idx, target.text_idx)
		if !ok {
			return false
		}
		if len(trimmed) == 0 {
			delete(st_ptr.text)
			ordered_remove(&staff.texts, target.text_idx)
			return true
		}
		changed := st_ptr.text != trimmed || st_ptr.style != stored_style
		if !changed {
			return false
		}
		delete(st_ptr.text)
		st_ptr.text = strings.clone(trimmed)
		st_ptr.style = stored_style
		return true
	case .Page_Text:
		if target.is_new {
			if len(trimmed) == 0 {
				return false
			}
			append(
				&s.page_texts,
				Page_Text {
					text     = strings.clone(trimmed),
					page_idx = max(0, target.page_idx),
					pos      = target.pos,
					style    = stored_style,
				},
			)
			return true
		}
		pt_ptr, ok := lookup_page_text(s, target.text_idx)
		if !ok {
			return false
		}
		if len(trimmed) == 0 {
			delete(pt_ptr.text)
			ordered_remove(&s.page_texts, target.text_idx)
			return true
		}
		changed := pt_ptr.text != trimmed || pt_ptr.style != stored_style
		if !changed {
			return false
		}
		delete(pt_ptr.text)
		pt_ptr.text = strings.clone(trimmed)
		pt_ptr.style = stored_style
		return true
	case .Lyric:
		entry_ptr, e_ok := lookup_entry(
			s,
			target.part_idx,
			target.staff_idx,
			target.measure_idx,
			target.voice_idx,
			target.entry_idx,
		)
		if !e_ok || entry_ptr.is_grace || len(entry_ptr.notes) == 0 {
			return false
		}
		staff := &s.parts[target.part_idx].staves[target.staff_idx]
		style_changed := staff.lyric_style != stored_style
		staff.lyric_style = stored_style
		body := trimmed
		link := theory.Lyric_Link.None
		if syl_existing, s_ok := theory.entry_lyric_for_verse(entry_ptr, target.verse_idx); s_ok {
			link = syl_existing.link == .Melisma ? .None : syl_existing.link
		}
		if body == "_" {
			link = .Melisma
			body = ""
		}
		else if len(body) > 1 && body[len(body) - 1] == '-' {
			link = .Hyphen
			body = body[:len(body) - 1]
		}
		else if len(body) > 1 && body[len(body) - 1] == '_' {
			link = .Extender
			body = body[:len(body) - 1]
		}
		txt_changed := theory.set_entry_lyric(entry_ptr, target.verse_idx, body, link)
		return txt_changed || style_changed
	}
	return false
}
