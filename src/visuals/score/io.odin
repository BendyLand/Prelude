package score

import "../layer"
import "core:fmt"
import "core:os"
import "core:strings"

save :: proc(s: ^Score, path: string) -> bool {
	return save_toml(s, path)
}

load :: proc(path: string) -> (s: Score, ok: bool) {
	data, read_err := os.read_entire_file(path, context.allocator)
	if read_err != nil {
		return {}, false
	}
	defer delete(data)

	switch detect_score_format(path, data) {
	case .TOML:
		return load_toml_bytes(data, path)
	case .MusicXML:
		s, ok = load_musicxml_bytes(data, path)
		if ok {
			delete(s.file_path)
			s.file_path = toml_path_for_source(path)
		}
		return s, ok
	case .MIDI:
		s, ok = load_midi_bytes(data, path)
		if ok {
			delete(s.file_path)
			s.file_path = toml_path_for_source(path)
		}
		return s, ok
	}
	return {}, false
}

save_score :: proc(s: ^Score) -> bool {
	if len(s.file_path) == 0 {
		b := strings.builder_make()
		defer strings.builder_destroy(&b)
		s.file_path = strings.clone(build_score_filename(&b, s.title, ".toml"))
	}
	if save(s, s.file_path) {
		fmt.printfln("Saved %s", s.file_path)
		return true
	}
	fmt.eprintfln("Failed to save %s", s.file_path)
	return false
}

export_score_musicxml :: proc(s: ^Score) -> bool {
	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	path := score_export_filename(&b, s, ".musicxml")
	if export_musicxml(s, path) {
		fmt.printfln("Exported %s", path)
		return true
	}
	fmt.eprintfln("Failed to export %s", path)
	return false
}

export_score_midi :: proc(s: ^Score) -> bool {
	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	path := score_export_filename(&b, s, ".mid")
	if export_midi(s, path) {
		fmt.printfln("Exported %s", path)
		return true
	}
	fmt.eprintfln("Failed to export %s", path)
	return false
}

export_pdf :: proc(s: ^Score, fonts: ^layer.Fonts, path: string) -> bool {
	if len(fonts.music.font_bytes) == 0 {
		return false
	}
	layout := compute_score_layout_mode(s, &fonts.music, .Page_Vertical)
	cmds: [dynamic]layer.Pdf_Cmd
	defer delete(cmds)

	export_layer := layer.Layer {
		space    = .World,
		visible  = true,
		pdf_cmds = &cmds,
	}
	draw_score(&export_layer, s, &layout, fonts)

	return layer.write_pdf_document(path, s.page, layout.page_count, cmds[:])
}

export_score_pdf :: proc(s: ^Score, fonts: ^layer.Fonts) {
	b := strings.builder_make()
	defer strings.builder_destroy(&b)

	path := score_pdf_filename(&b, s)
	if export_pdf(s, fonts, path) {
		fmt.printfln("Exported %s", path)
	}
	else {
		fmt.eprintfln("Failed to export %s", path)
	}
}
