package score

import "../layer"
import "../theory"

FORMAT_VERSION :: 2
DEFAULT_BARS_PER_SYSTEM :: 4
MAX_PARTS :: 48
MAX_STAVES :: 64
MAX_SYSTEMS :: 128
MAX_MEASURES :: 512
MAX_VOICE_ENTRIES :: 128
MAX_BEAM_SEGMENTS :: 256
MAX_MEASURE_DIVISIONS :: 128
MAX_HISTORY_STEPS :: 128
MIDI_EXPORT_TPQ :: 480
MIDI_EXPORT_WHOLE_TICKS :: MIDI_EXPORT_TPQ * 4
MIDI_QUANT_DEN :: 32
MAX_MXML_PART_STAVES :: 4
MAX_MXML_STAFF_VOICES :: 8

DEFAULT_STAFF_GAP_SPACES :: f32(5.5)
MIN_STAFF_GAP_SPACES :: f32(1.5)
MAX_STAFF_GAP_SPACES :: f32(30.0)
MIN_SYSTEM_CLEARANCE_SPACES :: f32(2.0)
MIN_PAGE_MARGIN_PT :: f32(12.0)

DEFAULT_TITLE_STYLE :: theory.Text_Style {
	font  = .Mono,
	align = .Center,
	size  = 20.0,
}

DEFAULT_SUBTITLE_STYLE :: theory.Text_Style {
	font  = .Mono,
	align = .Center,
	size  = 11.5,
}

DEFAULT_COMPOSER_STYLE :: theory.Text_Style {
	font  = .Mono,
	align = .Right,
	size  = 10.5,
}

DEFAULT_PART_HEADER_STYLE :: theory.Text_Style {
	font  = .Mono,
	align = .Left,
	size  = 11.0,
}

DEFAULT_PART_LABEL_STYLE :: theory.Text_Style {
	font  = .Mono,
	align = .Right,
	size  = 8.5,
}

// ---------------------------------------------------------------------------
// Enums (zero struct dependencies)
// ---------------------------------------------------------------------------

Measure_Break :: enum {
	Auto,
	Force_Next,
	Lock_Prev,
}

View_Mode :: enum {
	Page_Vertical,
	Page_Horizontal,
	Scroll,
}

Measure_Number_Mode :: enum u8 {
	Print,
	Editor_Only,
	Off,
}

Rehearsal_Mark_Kind :: enum u8 {
	None,
	Measure_Number,
	Letter,
	Custom,
}

Edit_Mode :: enum {
	Select,
	Note_Entry,
	Note_Select,
	Erase,
	Layout,
	Text,
	Lyrics,
	Dynamics,
	Articulation,
	Phrase,
	Rehearsal,
}

Note_Target_Kind :: enum {
	None,
	Append_Entry,
	Existing_Entry,
	Insert_Grace_Entry,
}

Layout_Target_Kind :: enum {
	None,
	Barline,
	Note_Handle,
	Dynamic_Point,
	Dynamic_Start,
	Dynamic_End,
	Dynamic_Body,
	Phrase_Start,
	Phrase_End,
	Phrase_Body,
	Phrase_Peak,
	Tie_Peak,
	Title_Text,
	Subtitle_Text,
	Composer_Text,
	Part_Header_Text,
	Part_Label_Text,
	Tempo_Mark,
	Margin_Left,
	Margin_Right,
	Margin_Top,
	Margin_Bottom,
	System_Pos,
	Staff_Spacing,
	Accidental,
	Articulation_Mark,
	Staff_Text_Mark,
	Page_Text_Mark,
	Lyric_Mark,
	Measure_Number,
	Rehearsal_Mark,
}

Text_Edit_Kind :: enum {
	None,
	Title,
	Subtitle,
	Composer,
	Part_Header,
	Part_Label,
	Staff_Text,
	Page_Text,
	Lyric,
}

Lyric_Span_Kind :: enum u8 {
	Hyphen,
	Extender,
}

Score_Format :: enum {
	TOML,
	MusicXML,
	MIDI,
}

// ---------------------------------------------------------------------------
// Primitive-only geometry & editor state structs
// ---------------------------------------------------------------------------

System_Layout :: struct {
	page_idx:      int,
	start_measure: int,
	end_measure:   int, // exclusive
	page_x:        f32,
	x:             f32,
	y:             f32,
	header_w:      f32,
	music_x0:      f32,
	staff_w:       f32,
	measure_w:     f32,
	system_h:      f32,
	staff_y_off:   [MAX_STAVES]f32,
}

Score_Layout :: struct {
	view_mode:      View_Mode,
	staff_w:        f32,
	base_bar_w:     f32,
	space:          f32,
	line_thick:     f32,
	staff_h:        f32,
	staff_step_y:   f32,
	system_h:       f32,
	system_step_y:  f32,
	first_staff_y:  f32,
	total_staves:   int,
	total_measures: int,
	page_count:     int,
	sheet_w:        f32,
	sheet_h:        f32,
	page_step_x:    f32,
	page_step_y:    f32,
	canvas_w:       f32,
	canvas_h:       f32,
	systems:        [MAX_SYSTEMS]System_Layout,
	system_count:   int,
	staff_y_off:    [MAX_STAVES]f32,
	measure_x:      [MAX_MEASURES]f32,
	measure_w:      [MAX_MEASURES]f32,
}

Playhead :: struct {
	active:      bool,
	measure_idx: int,
	beat_frac:   f32, // Normalized [0.0, 1.0] progress across `measure_idx`'s capacity
	beat_num:    int, // 1-based beat number in current measure for status display
}

Entry_Span :: struct {
	cx:        f32,
	left_ext:  f32,
	right_ext: f32,
}

Entry_Beam_Stem :: struct {
	beamed:     bool,
	stem_up:    bool,
	stem_x:     f32,
	stem_top:   f32,
	stem_bot:   f32,
	stem_thick: f32,
	overhead_y: f32,
}

Beam_Segment :: struct {
	x0, y0:     f32,
	x1, y1:     f32,
	thick:      f32,
	entry_idx:  i16,
	is_primary: bool,
	is_custom:  bool,
	stem_up:    bool,
}

Layout_Target :: struct {
	kind:        Layout_Target_Kind,
	page_idx:    int,
	sys_idx:     int,
	flat_staff:  int,
	part_idx:    int,
	staff_idx:   int,
	measure_idx: int,
	voice_idx:   int,
	entry_idx:   int,
	note_idx:    int,
	dynamic_idx: int,
	phrase_idx:  int,
	text_idx:    int,
	verse_idx:   int,
	x:           f32,
	y:           f32,
	min_x:       f32,
	max_x:       f32,
	min_y:       f32,
	max_y:       f32,
	norm_x:      f32,
	norm_y:      f32,
}

MAX_LAYOUT_SYNC_PEERS :: 128

Layout_Note_Peer :: struct {
	part_idx:      i16,
	staff_idx:     i16,
	voice_idx:     i16,
	entry_idx:     i16,
	orig_x_offset: f32,
	min_x:         f32,
	max_x:         f32,
	bounds_ready:  bool,
}

Sys_Staff_Gap :: struct {
	sys_idx:    i16,
	flat_staff: i16,
	gap:        f32,
}

Layout_Drag :: struct {
	active:                 bool,
	target:                 Layout_Target,
	cur_x:                  f32,
	cur_y:                  f32,
	last_world_pos:         [2]f32,
	sync_all:               bool,
	orig_x_offset:          f32,
	orig_start_dx:          f32,
	orig_end_dx:            f32,
	orig_dy:                f32,
	orig_prev_page_eff_sum: f32,
	orig_sys_gaps:          [MAX_SYSTEMS]f32,
	orig_has_sys_gap:       [MAX_SYSTEMS]bool,
	peers:                  [MAX_LAYOUT_SYNC_PEERS]Layout_Note_Peer,
	peer_count:             int,
	shared_min_x:           f32,
	shared_max_x:           f32,
	moved:                  bool,
}

Layout_Target_Metrics :: struct {
	cur_val:       f32,
	default_val:   f32,
	min_val:       f32,
	max_val:       f32,
	has_y:         bool,
	cur_val_y:     f32,
	default_val_y: f32,
	min_val_y:     f32,
	max_val_y:     f32,
	world_pos:     [2]f32,
}

Text_Element_Geometry :: struct {
	visible:  bool,
	base_x:   f32,
	base_y:   f32,
	draw_x:   f32,
	draw_y:   f32,
	box:      layer.Rect,
	handle_x: f32,
	handle_y: f32,
	min_dx:   f32,
	max_dx:   f32,
	min_dy:   f32,
	max_dy:   f32,
}

Text_Edit_Target :: struct {
	kind:        Text_Edit_Kind,
	is_new:      bool,
	page_idx:    int,
	sys_idx:     int,
	part_idx:    int,
	staff_idx:   int,
	measure_idx: int,
	voice_idx:   int,
	entry_idx:   int,
	verse_idx:   int,
	text_idx:    int,
	beat:        theory.Rational,
	pos:         [2]f32, // page-local pos for Page_Text, or initial offset_sp for new Staff_Text
	world_pos:   [2]f32,
	box:         layer.Rect,
}

MAX_SYSTEM_LYRIC_SPANS :: 256

Lyric_Span_Seg :: struct {
	kind: Lyric_Span_Kind,
	x0:   f32,
	x1:   f32,
	y:    f32,
}

Lyric_Cursor :: struct {
	active:      bool,
	part_idx:    int,
	staff_idx:   int,
	measure_idx: int,
	voice_idx:   int,
	entry_idx:   int,
	verse:       int,
	caret:       int,
	sel_anchor:  int,
}

Dynamic_Sys_Geometry :: struct {
	visible:       bool,
	starts_on_sys: bool,
	ends_on_sys:   bool,
	base_x0:       f32,
	base_x1:       f32,
	base_cy:       f32,
	x0:            f32,
	x1:            f32,
	cy:            f32,
	half_w:        f32,
	handle_y:      f32,
	min_y:         f32,
	max_y:         f32,
}

Phrase_Port_Seg :: struct {
	x0, y0: f32,
	x1, y1: f32,
}

Phrase_Note_Anchor :: struct {
	cx:      f32,
	head_w:  f32,
	top_y:   f32,
	bot_y:   f32,
	mid_y:   f32,
	stem_up: bool,
}

MAX_PHRASE_PORT_SEGS :: 32
MAX_PHRASE_ANCHORS :: 96
MAX_MEASURE_TIE_ARCS :: 128

Phrase_Sys_Geometry :: struct {
	visible:           bool,
	starts_on_sys:     bool,
	ends_on_sys:       bool,
	above:             bool,
	default_above:     bool,
	is_portamento:     bool,
	base_x0:           f32,
	base_x1:           f32,
	base_y0:           f32,
	base_y1:           f32,
	x0:                f32,
	y0:                f32,
	x1:                f32,
	y1:                f32,
	default_arch_h:    f32,
	arch_h:            f32,
	peak_x:            f32,
	peak_y:            f32,
	down_nx:           f32,
	down_ny:           f32,
	min_arch_delta_pt: f32,
	max_arch_delta_pt: f32,
	min_y:             f32,
	max_y:             f32,
	port_segs:         [MAX_PHRASE_PORT_SEGS]Phrase_Port_Seg,
	port_seg_cnt:      int,
}

Tie_Arc_Geometry :: struct {
	part_idx:          int,
	staff_idx:         int,
	sys_idx:           int,
	measure_idx:       int,
	voice_idx:         int,
	entry_idx:         int,
	note_idx:          int,
	x0:                f32,
	y0:                f32,
	x1:                f32,
	y1:                f32,
	above:             bool,
	arch_h:            f32,
	peak_x:            f32,
	peak_y:            f32,
	down_nx:           f32,
	down_ny:           f32,
	min_arch_delta_pt: f32,
	max_arch_delta_pt: f32,
	is_custom:         bool,
}

Selected_Note :: struct {
	active:      bool,
	part_idx:    int,
	staff_idx:   int,
	measure_idx: int,
	voice_idx:   int,
	entry_idx:   int,
	note_idx:    int,
}

Erase_Target :: struct {
	valid:        bool,
	is_rest:      bool,
	part_idx:     int,
	staff_idx:    int,
	measure_idx:  int,
	voice_idx:    int,
	entry_idx:    int,
	note_idx:     int,
	cx:           f32,
	cy:           f32,
	top_center_y: f32,
	staff_step:   int,
}

Zip_Entry_Meta :: struct {
	name:         string,
	method:       u16,
	comp_size:    u32,
	uncomp_size:  u32,
	local_offset: u32,
}

Raw_Midi_Note :: struct {
	start_tick: i64,
	end_tick:   i64,
	pitch:      u8,
	velocity:   u8,
	channel:    u8,
}

Midi_Tempo_Evt :: struct {
	tick: i64,
	bpm:  f32,
}

Midi_Key_Sig_Evt :: struct {
	tick:   i64,
	fifths: i8,
}

Midi_Note_Stream :: struct {
	name:    string,
	channel: u8,
	program: int,
	notes:   [dynamic]Raw_Midi_Note,
}

Midi_Scheduled_Note :: struct {
	start_tick: i64,
	end_tick:   i64,
	pitch:      u8,
	velocity:   u8,
}

Midi_Track_Event :: struct {
	tick:  i64,
	is_on: bool,
	b0:    u8,
	b1:    u8,
	b2:    u8,
}

Last_Voice_Entry :: struct {
	valid:     bool,
	entry_idx: int,
}

// ---------------------------------------------------------------------------
// Theory & document model structs (strictly bottom-up)
// ---------------------------------------------------------------------------

Selection :: struct {
	active:        bool,
	start_staff:   int, // flat staff index across all parts (inclusive)
	end_staff:     int, // inclusive
	start_measure: int, // inclusive
	end_measure:   int, // inclusive
	start_beat:    theory.Rational, // inclusive beat offset within start_measure
	end_beat:      theory.Rational, // exclusive beat offset within end_measure (<= 0 defaults to full end_measure)
}

Editor_Tool :: struct {
	mode:                Edit_Mode,
	duration:            theory.Note_Kind,
	is_dotted:           bool,
	is_tied:             bool,
	is_rest:             bool,
	is_grace:            bool,
	grace_free:          bool,
	accidental:          theory.Accidental_Override,
	articulation:        theory.Articulation_Kind,
	artic_kind:          theory.Articulation_Kind,
	dyn_kind:            theory.Dynamic_Kind,
	phrase_kind:         theory.Phrase_Kind,
	rehearsal_kind:      Rehearsal_Mark_Kind,
	rehearsal_label:     [32]u8,
	rehearsal_label_len: u8,
	text_style:          theory.Text_Style,
	sel_note:            Selected_Note,
	lyric_cur:           Lyric_Cursor,
}

Rehearsal_Target :: struct {
	valid:        bool,
	sys_idx:      int,
	measure_idx:  int,
	existing_idx: int,
}

Articulation_Target :: struct {
	valid:        bool,
	part_idx:     int,
	staff_idx:    int,
	measure_idx:  int,
	voice_idx:    int,
	entry_idx:    int,
	cx:           f32,
	top_center_y: f32,
	min_step:     int,
	max_step:     int,
	stem_up:      bool,
	existing:     theory.Articulation_Kind,
}

Dynamic_Target :: struct {
	valid:        bool,
	part_idx:     int,
	staff_idx:    int,
	flat_staff:   int,
	measure_idx:  int,
	beat:         theory.Rational,
	measure_cap:  theory.Rational,
	world_x:      f32,
	dyn_y:        f32,
	existing_idx: int,
}

Dynamic_Drag :: struct {
	active: bool,
	start:  Dynamic_Target,
	cur:    Dynamic_Target,
	moved:  bool,
}

Phrase_Target :: struct {
	valid:       bool,
	part_idx:    int,
	staff_idx:   int,
	flat_staff:  int,
	measure_idx: int,
	beat:        theory.Rational,
	measure_cap: theory.Rational,
	world_x:     f32,
	staff_y:     f32,
}

Phrase_Drag :: struct {
	active: bool,
	start:  Phrase_Target,
	cur:    Phrase_Target,
	moved:  bool,
}

Note_Target :: struct {
	kind:             Note_Target_Kind,
	part_idx:         int,
	staff_idx:        int,
	measure_idx:      int,
	entry_idx:        int,
	match_note_idx:   int,
	cx:               f32,
	note_cx:          f32,
	top_center_y:     f32,
	staff_step:       int,
	clef:             theory.Clef,
	pitch:            theory.Pitch,
	written_pitch:    theory.Pitch,
	draw_acc:         bool,
	will_select:      bool,
	effective_dur:    theory.Rational,
	is_grace:         bool,
	grace_anchor:     theory.Grace_Anchor,
	grace_beat:       theory.Rational,
	anchor_entry_idx: int,
	anchor_cx:        f32,
	anchor_cy:        f32,
}

Staff_Measure_Frame :: struct {
	bar_x:        f32,
	bar_w:        f32,
	left_inset:   f32,
	right_inset:  f32,
	notes_x0:     f32,
	usable_w:     f32,
	d_to_written: int,
	c_to_written: int,
	written_key:  i8,
	cap:          theory.Rational,
}

Midi_Time_Sig_Evt :: struct {
	tick: i64,
	ts:   theory.Rational,
}

Midi_Bar_Span :: struct {
	start_tick: i64,
	end_tick:   i64,
	meta:       theory.Measure_Meta,
	cap_units:  int, // capacity in 1/32 whole-note units
}

Quant_Slice :: struct {
	u_start:   int,
	u_end:     int,
	pitch:     theory.Pitch,
	velocity:  u8,
	tie_start: bool,
	tie_end:   bool,
}

Quant_Grace :: struct {
	u_beat: int,
	pitch:  theory.Pitch,
	order:  i64,
}

Quant_Chord :: struct {
	u_start:  int,
	u_end:    int,
	velocity: u8,
	notes:    [dynamic]theory.Note,
}

Midi_Pending_Tie :: struct {
	active:          bool,
	pitch:           theory.Pitch,
	start_tick:      i64,
	end_tick:        i64,
	abs_start_whole: f64,
	abs_end_whole:   f64,
	artic:           theory.Articulation_Kind,
}

MXML_Part_Spec :: struct {
	id:        string,
	name:      string,
	abbr:      string,
	sound:     theory.Sound_Kind,
	transpose: theory.Transposition,
	measures:  [dynamic]u32,
}

Open_Wedge :: struct {
	active: bool,
	kind:   theory.Dynamic_Kind,
	m_idx:  int,
	beat:   theory.Rational,
}

Open_Slur :: struct {
	active: bool,
	kind:   theory.Phrase_Kind,
	m_idx:  int,
	beat:   theory.Rational,
}

Staff_Measure :: struct {
	meta:        theory.Measure_Meta,
	sig_changes: [dynamic]theory.Signature_Change,
	voices:      [dynamic]theory.Voice,
}

Staff_Text :: struct {
	text:    string,
	measure: int,
	beat:    theory.Rational,
	offset:  [2]f32,
	style:   theory.Text_Style,
}

Page_Text :: struct {
	text:     string,
	page_idx: int,
	pos:      [2]f32,
	offset:   [2]f32,
	style:    theory.Text_Style,
}

Staff :: struct {
	clef:        theory.Clef,
	lyric_style: theory.Text_Style,
	measures:    [dynamic]Staff_Measure,
	dynamics:    [dynamic]theory.Dynamic_Mark,
	phrases:     [dynamic]theory.Phrase_Mark,
	texts:       [dynamic]Staff_Text,
}

Rehearsal_Mark :: struct {
	kind:    Rehearsal_Mark_Kind,
	measure: int,
	label:   string,
	offset:  [2]f32,
}

Part :: struct {
	name:                string,
	abbr:                string,
	sound:               theory.Sound_Kind,
	transpose:           theory.Transposition,
	staves:              [dynamic]Staff,
	breaks:              [dynamic]Measure_Break,
	measure_weights:     [dynamic]f32,
	sys_widths:          [dynamic]f32,
	header_offset:       [2]f32,
	header_style:        theory.Text_Style,
	label_offsets:       [dynamic][2]f32,
	label_style:         theory.Text_Style,
	tempo_offsets:       [dynamic][2]f32,
	measure_num_offsets: [dynamic][2]f32,
	rehearsal_offsets:   [dynamic][2]f32,
	staff_gaps:          [dynamic]f32,
	sys_staff_gaps:      [dynamic]Sys_Staff_Gap,
	sys_y_offsets:       [dynamic]f32,
}

Score :: struct {
	version:             int,
	file_path:           string,
	title:               string,
	subtitle:            string,
	composer:            string,
	title_offset:        [2]f32,
	subtitle_offset:     [2]f32,
	composer_offset:     [2]f32,
	title_style:         theory.Text_Style,
	subtitle_style:      theory.Text_Style,
	composer_style:      theory.Text_Style,
	page:                layer.Page_Setup,
	parts:               [dynamic]Part,
	page_texts:          [dynamic]Page_Text,
	rehearsal_marks:     [dynamic]Rehearsal_Mark,
	breaks:              [dynamic]Measure_Break,
	start_barline:       theory.Barline_Style,
	barlines:            [dynamic]theory.Barline_Style,
	measure_weights:     [dynamic]f32,
	sys_widths:          [dynamic]f32,
	tempo_offsets:       [dynamic][2]f32,
	measure_num_offsets: [dynamic][2]f32,
	staff_gaps:          [dynamic]f32,
	sys_staff_gaps:      [dynamic]Sys_Staff_Gap,
	sys_y_offsets:       [dynamic]f32,
	measure_numbers:     Measure_Number_Mode,
	concert_pitch:       bool,
	view_mode:           View_Mode,
	isolate_part:        bool,
	active_part:         int,
}

History_Entry :: struct {
	snapshot:  Score,
	sel:       Selection,
	mode:      Edit_Mode,
	sel_note:  Selected_Note,
	lyric_cur: Lyric_Cursor,
}

History :: struct {
	undo_stack:     [dynamic]History_Entry,
	redo_stack:     [dynamic]History_Entry,
	pending:        History_Entry,
	has_pending:    bool,
	stroke_active:  bool,
	stroke_mutated: bool,
}

// ---------------------------------------------------------------------------
// Measure / Beat-Range Clipboard Timeline
// ---------------------------------------------------------------------------

Clip_Span :: struct {
	rel_onset:    theory.Rational,
	duration:     theory.Rational,
	src_key_sig:  i8,
	articulation: theory.Articulation_Kind,
	tremolo:      u8,
	stem_dir:     theory.Stem_Dir,
	notes:        [dynamic]theory.Note,
	lyrics:       [dynamic]theory.Lyric_Syllable,
}

Clip_Grace :: struct {
	rel_beat:     theory.Rational,
	duration:     theory.Rational,
	grace_anchor: theory.Grace_Anchor,
	articulation: theory.Articulation_Kind,
	stem_dir:     theory.Stem_Dir,
	src_key_sig:  i8,
	notes:        [dynamic]theory.Note,
}

Clip_Voice :: struct {
	spans:  [dynamic]Clip_Span,
	graces: [dynamic]Clip_Grace,
}

Clip_Dynamic :: struct {
	kind:      theory.Dynamic_Kind,
	rel_start: theory.Rational,
	rel_end:   theory.Rational,
	start_dx:  f32,
	end_dx:    f32,
	dy:        f32,
}

Clip_Phrase :: struct {
	kind:      theory.Phrase_Kind,
	rel_start: theory.Rational,
	rel_end:   theory.Rational,
	start_dx:  f32,
	end_dx:    f32,
	dy:        f32,
	arch:      f32,
}

Clip_Staff_Text :: struct {
	rel_beat: theory.Rational,
	text:     string,
	offset:   [2]f32,
	style:    theory.Text_Style,
}

Clip_Staff :: struct {
	src_transpose: theory.Transposition,
	src_clef:      theory.Clef,
	voices:        [dynamic]Clip_Voice,
	dynamics:      [dynamic]Clip_Dynamic,
	phrases:       [dynamic]Clip_Phrase,
	texts:         [dynamic]Clip_Staff_Text,
}

Score_Clipboard :: struct {
	active:     bool,
	total_span: theory.Rational,
	staves:     [dynamic]Clip_Staff,
}
