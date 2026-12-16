package baldr

@(require) import "core:strings"
@(require) import "core:testing"

// Test files are part of the package, so everything that imports Baldr
// type-checks them too: they sit behind this `when` so an app does not pay
// for them (see canvas_test.odin).
when ODIN_TEST || #config(BALDR_TESTS, false) {

// Text drawn with fewer glyphs than it has characters, ahead of a wrap: an
// emoji with its variation selector, skin tone or joiners, a flag, a
// ligature (Inter draws "->" as one arrow), a letter and its accent composed.
// Where a line starts can't be counted from glyphs in any of them.
@(private = "file")
WRAP_CASES := [][2]string{
	{"plain", "a short word here"},
	{"a heart", "i love it ❤️ ❤️ ❤️ so much"},
	{"flags", "from \U0001F1EC\U0001F1E7 to \U0001F1EF\U0001F1F5"},
	{"a joined family", "the \U0001F468‍\U0001F469‍\U0001F467 came"},
	{"skin tones", "ok \U0001F44D\U0001F3FD \U0001F44D\U0001F3FD fine"},
	{"a soft hyphen", "extra­ordinary hy­phen­ation"},
	{"ligatures", "a -> b -> c -> d"},
	{"composed accents", "café résumé"},
	{"Hebrew", "שלום עולם מה שלומך היום אני כותב"},
	{"Hebrew and hearts", "שלום ❤️ עולם ❤️ מה שלומך"},
	{"arrows with no space to break at", "->->->->->->->->->->->->->->->->->->->->->->->->->->->->->->->->->->->->->->"},
}

@(private = "file")
WRAP_TAIL :: " and then the rest of the message goes on for long enough to wrap over several more lines so there is something to click on"

@(private = "file")
wrap_editor :: proc(ui: ^Ui(int), doc: ^Document) -> (n: Node) {
	for _ in 0 ..< 2 {
		set_viewport(&ui.tree, {400, 600})
		begin_view(ui)
		column(ui, padding = .lg)
		n = text_area(ui, doc, label = "Message", width = 300)
		editor_options(ui, n, wrap = true, max_lines = 16)
		end(ui)
		end_view(ui)
		frame(&ui.tree, {400, 600})
	}
	return
}

// A click puts the caret before the character under it, on the line it was
// made on, for every glyph drawn; Home goes to that line's first character.
@(test)
a_click_in_wrapped_text_lands_on_the_character_under_it :: proc(t: ^testing.T) {
	for c in WRAP_CASES {
		te: Text_Engine
		if !text_engine_init(&te) do testing.fail_now(t, "text_engine_init: the embedded fonts failed to load")
		defer text_engine_destroy(&te)
		ui: Ui(int)
		ui_init(&ui)
		defer ui_destroy(&ui)
		tree_use_text_engine(&ui.tree, &te)
		src := strings.concatenate({c[1], WRAP_TAIL})
		defer delete(src)
		doc := document_make(src)
		defer document_destroy(&doc)
		n := wrap_editor(&ui, &doc)
		s := &ui.tree.areas[n]
		inner := input_inner(node_get(&ui.tree, n))
		lh := area_line_h(&ui.tree, s, 0)
		lines := text_lines(&te, src, s.size, s.wrap_w)
		testing.expectf(t, len(lines) > 3, "%s: it wraps (%d lines)", c[0], len(lines))

		wrong, total := 0, 0
		first_wrong := ""
		ms := u32(1000)
		for l, i in lines {
			y := inner.y + (f32(i) + 0.5) * lh
			lowest := len(src)
			pen: f32
			for g, gi in l.glyphs {
				at := int(g.cluster)
				x := pen
				pen += g.x_advance
				lowest = min(lowest, at)
				// one glyph of several for a character has no edge of its own
				if gi > 0 && int(l.glyphs[gi - 1].cluster) == at do continue
				if gi + 1 < len(l.glyphs) && int(l.glyphs[gi + 1].cluster) == at do continue
				if g.x_advance < 2 do continue
				// What is drawn is what the byte says, so the offsets this
				// test steers by are not shifted ones.
				if ch := src[at]; ch >= 'a' && ch <= 'z' && !strings.has_prefix(src[at + 1:], "́") {
					alone := text_lines(&te, src[at:at + 1], s.size, 0)
					testing.expectf(t, alone[0].glyphs[0].glyph_id == g.glyph_id, "%s: line %d draws another letter than byte %d's", c[0], i, at)
				}
				// a quarter in from the side the character starts on
				x += g.x_advance * (0.75 if g.level % 2 == 1 else 0.25)
				ms += 5000 // never a double click
				p := [2]f32{inner.x + area_text_x(s) + x, y}
				mouse_button_event(&ui, .Left, true, p, ms)
				mouse_button_event(&ui, .Left, false, p, ms + 20)
				total += 1
				on, _, _ := caret_line(&ui.tree, s, s.caret)
				if s.caret.off != at || on != i {
					wrong += 1
					if first_wrong == "" do first_wrong = tprint_wrap(i, at, on, s.caret.off)
				}
			}
			key_event(&ui, .Home, true, {})
			testing.expectf(t, s.caret.off == (0 if i == 0 else lowest), "%s: Home on line %d goes to byte %d, its first is %d", c[0], i, s.caret.off, lowest)
		}
		testing.expectf(t, wrong == 0, "%s: %d of %d clicks went astray; %s", c[0], wrong, total, first_wrong)
		free_all(context.temp_allocator)
	}
}

@(private = "file")
tprint_wrap :: proc(line, want, got_line, got: int) -> string {
	b := strings.builder_make(context.temp_allocator)
	strings.write_string(&b, "first: line ")
	strings.write_int(&b, line)
	strings.write_string(&b, " byte ")
	strings.write_int(&b, want)
	strings.write_string(&b, " gave line ")
	strings.write_int(&b, got_line)
	strings.write_string(&b, " byte ")
	strings.write_int(&b, got)
	return strings.to_string(b)
}

// Along a left-to-right line the caret only moves right, its last stops
// included: a character with no glyph of its own, drawn as part of the last
// one on a line, must not take its place from the line below.
@(test)
caret_stops_never_go_back_along_a_wrapped_line :: proc(t: ^testing.T) {
	for c in WRAP_CASES {
		te: Text_Engine
		if !text_engine_init(&te) do testing.fail_now(t, "text_engine_init: the embedded fonts failed to load")
		defer text_engine_destroy(&te)
		ui: Ui(int)
		ui_init(&ui)
		defer ui_destroy(&ui)
		tree_use_text_engine(&ui.tree, &te)
		src := strings.concatenate({c[1], WRAP_TAIL})
		defer delete(src)
		doc := document_make(src)
		defer document_destroy(&doc)
		n := wrap_editor(&ui, &doc)
		s := &ui.tree.areas[n]
		for sp, i in block_spans(&ui.tree, s, 0) {
			if span_bidi(&ui.tree, s, 0, sp).on do continue
			was: f32
			for o := sp.start; o < sp.end; o = grapheme_next(src, o) {
				x := span_x_disp(&ui.tree, s, 0, sp, o)
				testing.expectf(t, x >= was - 0.01 && x <= sp.width + 0.01, "%s: line %d (bytes %d..%d, %.1f wide): the stop at byte %d is at %.1f, after one at %.1f", c[0], i, sp.start, sp.end, sp.width, o, x, was)
				was = x
			}
		}
		free_all(context.temp_allocator)
	}
}

} // when ODIN_TEST
