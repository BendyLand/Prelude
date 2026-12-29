# Prelude

A lightweight desktop music notation, engraving, and playback editor written in Odin with SDL2 and OpenGL 3.3.

> **Status:** Active development.

## Features

- **SMuFL & Orchestral Engraving:** Hardware-accelerated 2D rendering using `Bravura.otf` and `Liberation` font atlases, automatic beaming, chord-second notehead displacement and accidental column staggering, grace notes (slashed/beamed, anchored before/after principal notes or free-standing), open-diamond harmonics, stem tremolos, string bowings, curved ties & slurs, dynamics, percussion clefs, full orchestral scaling (up to 48 parts / 64 staves / 512 measures), and isolated part views.
- **Typography & Rhythm-Locked Lyrics:** Free-floating page and staff text annotations (with per-item font family, point size, bold/italic, and alignment) alongside a Finale-style rhythm-locked Lyrics Mode supporting up to 8 verses, automatic centered hyphens across bar/system breaks, melisma extenders, and clipboard paste distribution.
- **Interactive Authoring, Layout & Playback:** Beat-snapped ghost note cursor, chord stacking, Reposition Mode with 2D handle nudging, curve-peak reshaping, vertical staff/system spacing, page margin handles, and modifier-assisted vertical beat alignment (`Shift` / `Ctrl`), paired with allocation-free physical-modeling synthesis (legato/portamento retargeting, Karplus-Strong waveguides, PAF vocal formants, body resonators, dynamic swells, tempo changes, and repeat unrolling).
- **TOML, MusicXML, MIDI & Vector PDF Interchange:** Zero-dependency TOML 1.0 project format ([FORMAT.md](./FORMAT.md)), automatic import from MusicXML (`.musicxml`, `.xml`, compressed `.mxl`) and Standard MIDI (`.mid`, `.midi`) with transparent `.toml` conversion on first edit or save, and export to `.toml`, `.musicxml`, `.mid`, and native vector PDF 1.4 (`.pdf`).

## Requirements & Build

- [Odin](https://odin-lang.org/) compiler
- SDL2 & OpenGL 3.3 development libraries
- `Bravura.otf` and `liberation/` fonts directory in the project root

```sh
# Build and run with Odin directly
odin run src -out:prelude

# Or via lash
lash run

# Run headless unit, engraving, I/O & round-trip test suites (with leak tracking)
odin test src

# Cross-compile optimized (-o:speed) release .tar.gz bundles into dist/ (requires Zig)
lash dist
# or: ./scripts/build_releases.sh v0.1.0
```

## Controls

| Input | Action |
| :--- | :--- |
| **Left Click / Drag** | Select measure/beat range (Select) / Place or select note (Note Entry) / Edit or place text (Text) / Click note to enter syllables (Lyrics) / Erase notes (Eraser) / Drag handles (Reposition) |
| **Right / Double Click (Handle)** | Open numeric X/Y coordinate, arch, or barline style popup in Reposition mode (or edit text in Text mode) |
| **Right Drag / Scrollbar Drag** | Pan canvas freely or drag active horizontal/vertical scrollbar |
| **Mouse Wheel** | Zoom in / out around cursor (`0` to reset camera, `Home` / `End` to jump to score start / end) |
| **`Shift + Mouse Wheel`** | Scroll score vertically |
| **`Ctrl + Mouse Wheel`** | Scroll score horizontally |
| **`Ctrl + N` / Toolbar New Button** | Open Score Setup & File Open wizard (supports `.toml`, `.musicxml`, `.xml`, `.mxl`, `.mid`, `.midi`) |
| **`W` / Toolbar View Buttons** | Switch between Vertical Pages, Horizontal Pages, and continuous Scroll View |
| **`C` / Toolbar Pitch Button** | Toggle Concert Pitch (`C`) vs. Transposed Written Pitch (`B♭`) display |
| **`Space`** | Play / Stop score playback (`P` triggers A440 reference tone) |
| **`Tab`** | Toggle Select and Note Entry modes (`Shift + Tab` or `M` for Reposition mode) |
| **`M` / Toolbar Reposition Button** | Toggle Reposition mode; hold **`Shift` or `Ctrl`** while dragging a note handle to align vertical beat peers across staves, or while dragging a staff gap to apply across all systems/pages |
| **`X` / Toolbar Text Button** | Toggle Text Tool mode (click title/headers, staff beats, or page canvas to add/edit styled text; drag to reposition) |
| **`Y` / Toolbar Lyrics Button** | Toggle rhythm-locked Lyrics Mode (`Space` advances/extends melisma, `-` adds hyphen & advances, `Up`/`Down` switches verse 1–8, `Tab`/`Shift+Tab` walks notes, `Ctrl+V` distributes pasted lyrics) |
| **`E` / Toolbar Eraser Button** | Toggle Eraser mode (click or drag placed notes to remove them) |
| **`1` – `6`** | Switch to Note Entry with Whole, Half, Quarter, 8th, 16th, or 32nd duration |
| **`R`** | Toggle rest input |
| **`.` / Toolbar Dot Button** | Toggle dotted note / rest duration |
| **`T` / Toolbar Tie Button** | Toggle tie on selected note, tie consecutive matching pitches in selection, or toggle auto-tie in Note Entry |
| **`G` / Toolbar Grace Button** | Toggle Grace Note entry mode (`Shift + G` toggles anchored vs. free-standing grace mode; `L` on a selected grace note toggles its anchor) |
| **`-` / `N` / `=`** | Apply/toggle Flat, Natural, or Sharp on selected note, or toggle accidental override in Note Entry |
| **`Up` / `Down` (Selected Note)** | Step selected note pitch up or down on the staff (`Shift + Up/Down` for octave; `Left/Right` to walk notes) |
| **`B` / Toolbar Barline Button** | Open graphical barline picker (Single Thin, Single Thick, Double Thin, Final, Double Thick, Dashed, Forward/End/Both Repeat, Invisible) |
| **`A` / Toolbar Articulations Button** | Open graphical articulations & bowings picker (Staccato, Staccatissimo, Tenuto, Accent, Marcato, Down-Bow, Up-Bow & combinations) |
| **`S` / Toolbar Slur Button** | Open graphical slur & portamento picker (`Slur`, `Slur Above`, `Slur Below`, `Portamento`) |
| **`D` / Toolbar Dynamics Button** | Open graphical dynamics picker (`ppp`–`fff`, `fp`, `sfz`, `<`, `>`, `cresc.`, `dim.`, `decresc.`) |
| **`V` / Toolbar Parts Button** | Open part management & isolated part view menu (add, remove, drag-reorder parts, or isolate a part) |
| **`Ctrl + T` / Toolbar Tempo Button** | Open score / measure-range quarter-note Tempo (BPM) popup |
| **`Ctrl + =` / `Ctrl + -`** | Insert a measure or remove selected measure(s) (`Ctrl + A` selects all measures) |
| **`Down` / `Up` / `L` / `U` (Select)** | Push measure to next system, pull measure to previous system, lock system, or unlock system |
| **`Ctrl + Z` / `Ctrl + Y`** | Undo / Redo (`Ctrl + Shift + Z` also redoes) |
| **`Backspace` / `Delete`** | Remove selected note, pop last entry, clear selection, delete hovered annotation, or reset hovered Reposition handle (`Shift`/`Ctrl` batch-resets aligned peers) |
| **`Ctrl + S`** | Save project to `.toml` |
| **`Ctrl + E` / Toolbar Export Button** | Open Save / Export format menu (`.toml`, `.musicxml`, `.mid`, `.pdf`) |
| **`Ctrl + P`** | Quick-export score (or isolated part) to `<title>.pdf` |
| **Hold `Ctrl` (Hover Toolbar)** | Show toolbar button tooltip label |
| **`Escape`** | Cancel active drag / Exit active tool / Clear selection / Quit |

## License

See [LICENSE](./LICENSE) for details.
