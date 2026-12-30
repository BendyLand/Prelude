package visuals

import "layer"
import "score"
import win "window"

@(private)
handle_active_lyric_cursor_key_down :: proc(
	e: win.Event_Key_Down,
	s: ^score.Score,
	fonts: ^layer.Fonts,
	cam: ^layer.Camera,
	tool: ^score.Editor_Tool,
	win_w, win_h: f32,
	skip_history: ^bool,
) -> (
	res: Editor_Event_Result,
	handled: bool,
) {
	if e.ctrl {
		#partial switch e.key {
		case .A:
			skip_history^ = true
			syl_txt, _, _ := score.lyric_cursor_active_text(s, tool.lyric_cur)
			tool.lyric_cur.sel_anchor = 0
			tool.lyric_cur.caret = len(syl_txt)
			return {redraw = true}, true
		case .C, .Insert:
			skip_history^ = true
			syl_txt, _, _ := score.lyric_cursor_active_text(s, tool.lyric_cur)
			if len(syl_txt) > 0 {
				lo := clamp(min(tool.lyric_cur.caret, tool.lyric_cur.sel_anchor), 0, len(syl_txt))
				hi := clamp(max(tool.lyric_cur.caret, tool.lyric_cur.sel_anchor), lo, len(syl_txt))
				win.set_clipboard_text(hi > lo ? syl_txt[lo:hi] : syl_txt)
			}
			return {}, true
		case .X:
			syl_txt, _, _ := score.lyric_cursor_active_text(s, tool.lyric_cur)
			if len(syl_txt) == 0 {
				skip_history^ = true
				return {}, true
			}
			lo := clamp(min(tool.lyric_cur.caret, tool.lyric_cur.sel_anchor), 0, len(syl_txt))
			hi := clamp(max(tool.lyric_cur.caret, tool.lyric_cur.sel_anchor), lo, len(syl_txt))
			if hi <= lo {
				tool.lyric_cur.sel_anchor = 0
				tool.lyric_cur.caret = len(syl_txt)
				win.set_clipboard_text(syl_txt)
			}
			else {
				win.set_clipboard_text(syl_txt[lo:hi])
			}
			mut := score.lyric_cursor_delete(s, &tool.lyric_cur)
			if !mut {
				skip_history^ = true
			}
			return {score_dirty = mut, redraw = mut}, true
		case .V:
			clip_buf: [2048]u8
			n := win.get_clipboard_text(clip_buf[:])
			if n <= 0 {
				skip_history^ = true
				return {}, true
			}
			mut := score.lyric_cursor_paste(s, &tool.lyric_cur, string(clip_buf[:n]))
			if !mut {
				skip_history^ = true
			}
			else {
				layout := score.compute_score_layout(s, &fonts.music)
				ensure_lyric_cursor_visible(cam, s, &layout, fonts, tool.lyric_cur, win_w, win_h)
			}
			return {score_dirty = mut, redraw = mut}, true
		case .Left:
			skip_history^ = true
			if score.lyric_cursor_step_note(s, &tool.lyric_cur, -1) {
				layout := score.compute_score_layout(s, &fonts.music)
				ensure_lyric_cursor_visible(cam, s, &layout, fonts, tool.lyric_cur, win_w, win_h)
				return {redraw = true}, true
			}
			return {}, true
		case .Right:
			skip_history^ = true
			if score.lyric_cursor_step_note(s, &tool.lyric_cur, 1) {
				layout := score.compute_score_layout(s, &fonts.music)
				ensure_lyric_cursor_visible(cam, s, &layout, fonts, tool.lyric_cur, win_w, win_h)
				return {redraw = true}, true
			}
			return {}, true
		}
		return {}, false
	}

	#partial switch e.key {
	case .Escape, .Enter:
		skip_history^ = true
		tool.lyric_cur.active = false
		tool.lyric_cur.caret = 0
		tool.lyric_cur.sel_anchor = 0
		return {redraw = true}, true
	case .Tab:
		skip_history^ = true
		if score.lyric_cursor_step_note(s, &tool.lyric_cur, e.shift ? -1 : 1) {
			layout := score.compute_score_layout(s, &fonts.music)
			ensure_lyric_cursor_visible(cam, s, &layout, fonts, tool.lyric_cur, win_w, win_h)
			return {redraw = true}, true
		}
		return {}, true
	case .Up:
		skip_history^ = true
		if score.lyric_cursor_step_verse(s, &tool.lyric_cur, -1) {
			layout := score.compute_score_layout(s, &fonts.music)
			ensure_lyric_cursor_visible(cam, s, &layout, fonts, tool.lyric_cur, win_w, win_h)
			return {redraw = true}, true
		}
		return {}, true
	case .Down:
		skip_history^ = true
		if score.lyric_cursor_step_verse(s, &tool.lyric_cur, 1) {
			layout := score.compute_score_layout(s, &fonts.music)
			ensure_lyric_cursor_visible(cam, s, &layout, fonts, tool.lyric_cur, win_w, win_h)
			return {redraw = true}, true
		}
		return {}, true
	case .Left:
		skip_history^ = true
		syl_txt, _, _ := score.lyric_cursor_active_text(s, tool.lyric_cur)
		c := clamp(tool.lyric_cur.caret, 0, len(syl_txt))
		a := clamp(tool.lyric_cur.sel_anchor, 0, len(syl_txt))
		if e.shift {
			if c > 0 {
				tool.lyric_cur.caret = c - 1
				return {redraw = true}, true
			}
			return {}, true
		}
		if c != a {
			lo := min(c, a)
			tool.lyric_cur.caret = lo
			tool.lyric_cur.sel_anchor = lo
			return {redraw = true}, true
		}
		if c > 0 {
			tool.lyric_cur.caret = c - 1
			tool.lyric_cur.sel_anchor = c - 1
			return {redraw = true}, true
		}
		if score.lyric_cursor_step_note(s, &tool.lyric_cur, -1) {
			layout := score.compute_score_layout(s, &fonts.music)
			ensure_lyric_cursor_visible(cam, s, &layout, fonts, tool.lyric_cur, win_w, win_h)
			return {redraw = true}, true
		}
		return {}, true
	case .Right:
		skip_history^ = true
		syl_txt, _, _ := score.lyric_cursor_active_text(s, tool.lyric_cur)
		c := clamp(tool.lyric_cur.caret, 0, len(syl_txt))
		a := clamp(tool.lyric_cur.sel_anchor, 0, len(syl_txt))
		if e.shift {
			if c < len(syl_txt) {
				tool.lyric_cur.caret = c + 1
				return {redraw = true}, true
			}
			return {}, true
		}
		if c != a {
			hi := max(c, a)
			tool.lyric_cur.caret = hi
			tool.lyric_cur.sel_anchor = hi
			return {redraw = true}, true
		}
		if c < len(syl_txt) {
			tool.lyric_cur.caret = c + 1
			tool.lyric_cur.sel_anchor = c + 1
			return {redraw = true}, true
		}
		if score.lyric_cursor_step_note(s, &tool.lyric_cur, 1) {
			layout := score.compute_score_layout(s, &fonts.music)
			ensure_lyric_cursor_visible(cam, s, &layout, fonts, tool.lyric_cur, win_w, win_h)
			return {redraw = true}, true
		}
		return {}, true
	case .Home:
		skip_history^ = true
		tool.lyric_cur.caret = 0
		if !e.shift {
			tool.lyric_cur.sel_anchor = 0
		}
		return {redraw = true}, true
	case .End:
		skip_history^ = true
		syl_txt, _, _ := score.lyric_cursor_active_text(s, tool.lyric_cur)
		tool.lyric_cur.caret = len(syl_txt)
		if !e.shift {
			tool.lyric_cur.sel_anchor = len(syl_txt)
		}
		return {redraw = true}, true
	case .Backspace:
		mut, moved := score.lyric_cursor_backspace(s, &tool.lyric_cur)
		if !mut {
			skip_history^ = true
		}
		if moved {
			layout := score.compute_score_layout(s, &fonts.music)
			ensure_lyric_cursor_visible(cam, s, &layout, fonts, tool.lyric_cur, win_w, win_h)
		}
		return {score_dirty = mut, redraw = mut || moved}, true
	case .Delete:
		mut := score.lyric_cursor_delete(s, &tool.lyric_cur)
		if !mut {
			skip_history^ = true
		}
		return {score_dirty = mut, redraw = mut}, true
	}

	skip_history^ = true
	return {}, true
}
