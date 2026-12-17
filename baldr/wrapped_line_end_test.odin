package baldr

@(require) import "core:strings"
@(require) import "core:testing"

// Test files are part of the package, so everything that imports Baldr
// type-checks them too: they sit behind this `when` so an app does not pay
// for them (see canvas_test.odin).
when ODIN_TEST || #config(BALDR_TESTS, false) {

// Where a line wraps, its end and the next one's start are the same byte or
// one space apart. End, a click past the text, Up and Down all mean the line
// they were made on.

@(private = "file")
Line_End_Kind :: enum { Plain, Rich, Code }

@(private = "file")
LINE_END_TEXTS := [][2]string{
	{"words", "one two a wider line here then short words and a wider line again"},
	{"a word too long for a line", "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"},
	{"hyphens", "a-well-known-state-of-the-art-thing-with-no-space-in-it"},
	{"double spaces", "One.  Two spaces.  After each.  Full stop.  The end.  Yes."},
	{"emoji", "\u2764\uFE0F\u2764\uFE0F\u2764\uFE0F\u2764\uFE0F\u2764\uFE0F\u2764\uFE0F\u2764\uFE0F\u2764\uFE0F\u2764\uFE0F\u2764\uFE0F\u2764\uFE0F\u2764\uFE0F\u2764\uFE0F\u2764\uFE0F\u2764\uFE0F\u2764\uFE0F\u2764\uFE0F\u2764\uFE0F\u2764\uFE0F\u2764\uFE0F\u2764\uFE0F\u2764\uFE0F\u2764\uFE0F\u2764\uFE0F\u2764\uFE0F\u2764\uFE0F\u2764\uFE0F\u2764\uFE0F\u2764\uFE0F\u2764\uFE0F\u2764\uFE0F\u2764\uFE0F\u2764\uFE0F\u2764\uFE0F\u2764\uFE0F\u2764\uFE0F"},
	{"Hebrew", "שלום עולם מה שלומך היום אני כותב הודעה ארוכה"},
}

@(private = "file")
Line_End_Fx :: struct {
	te:   Text_Engine,
	ui:   Ui(int),
	doc:  Document,
	area: Node,
	ms:   u32,
}

@(private = "file")
line_end_setup :: proc(t: ^testing.T, fx: ^Line_End_Fx, kind: Line_End_Kind, src: string) -> ^Text_Area_State {
	if !text_engine_init(&fx.te) do testing.fail_now(t, "text_engine_init: the embedded fonts failed to load")
	ui_init(&fx.ui)
	tree_use_text_engine(&fx.ui.tree, &fx.te)
	fx.doc = document_make(src)
	fx.ms = 1000
	line_end_build(fx, kind)
	set_focus(&fx.ui.tree, fx.area, true)
	return &fx.ui.tree.areas[fx.area]
}

@(private = "file")
line_end_build :: proc(fx: ^Line_End_Fx, kind: Line_End_Kind) {
	ui := &fx.ui
	for _ in 0 ..< 2 {
		set_viewport(&ui.tree, {400, 600})
		begin_view(ui)
		column(ui, padding = .lg)
		n: Node
		switch kind {
		case .Plain: n = text_area(ui, &fx.doc, label = "Notes", width = 130)
		case .Rich:  n = rich_text(ui, &fx.doc, label = "Notes", width = 130)
		case .Code:  n = code_editor(ui, &fx.doc, label = "Notes", width = 190)
		}
		if kind == .Plain {
			editor_options(ui, n, wrap = true, max_lines = 16) // every line in view, to click on
		} else {
			editor_options(ui, n, wrap = true)
		}
		end(ui)
		end_view(ui)
		frame(&ui.tree, {400, 600})
		fx.area, _ = editor_area(&ui.tree, n)
	}
}

@(private = "file")
line_end_destroy :: proc(fx: ^Line_End_Fx) {
	ui_destroy(&fx.ui)
	text_engine_destroy(&fx.te)
	document_destroy(&fx.doc)
	free_all(context.temp_allocator)
}

// line_end_point is a window position on line `line`, `x` along it.
@(private = "file")
line_end_point :: proc(fx: ^Line_End_Fx, line: int, x: f32) -> [2]f32 {
	s := &fx.ui.tree.areas[fx.area]
	inner := input_inner(node_get(&fx.ui.tree, fx.area))
	return {inner.x + area_text_x(s) + x, inner.y + (f32(line) + 0.5) * area_line_h(&fx.ui.tree, s, 0)}
}

@(private = "file")
line_end_click :: proc(fx: ^Line_End_Fx, line: int, x: f32) {
	fx.ms += 5000 // never a double click
	p := line_end_point(fx, line, x)
	mouse_button_event(&fx.ui, .Left, true, p, fx.ms)
	mouse_button_event(&fx.ui, .Left, false, p, fx.ms + 20)
}

@(test)
end_and_a_click_past_the_text_stay_on_their_line :: proc(t: ^testing.T) {
	for c in LINE_END_TEXTS do for kind in Line_End_Kind {
		fx: Line_End_Fx
		s := line_end_setup(t, &fx, kind, c[1])
		defer line_end_destroy(&fx)
		tr := &fx.ui.tree
		spans := block_spans(tr, s, 0)
		testing.expectf(t, len(spans) > 2, "%s, %v: it wraps (%d lines)", c[0], kind, len(spans))
		for sp, i in spans {
			area_move(tr, fx.area, s, {0, sp.start}, false)
			key_event(&fx.ui, .End, true, {})
			line, _, x := caret_here(tr, s)
			end := s.caret
			testing.expectf(t, line == i && end.off >= sp.end - 1, "%s, %v: End on line %d goes to byte %d on line %d, the line is %d..%d", c[0], kind, i, end.off, line, sp.start, sp.end)
			key_event(&fx.ui, .End, true, {})
			again, _, _ := caret_here(tr, s)
			testing.expectf(t, s.caret == end && again == i, "%s, %v: End again stays at the end of line %d (line %d, byte %d)", c[0], kind, i, again, s.caret.off)

			if !span_bidi(tr, s, 0, sp).on {
				line_end_click(&fx, i, sp.width + 12)
				on, _, cx := caret_here(tr, s)
				testing.expectf(t, s.caret == end && on == i && cx == x, "%s, %v: a click past line %d's text goes to byte %d on line %d, where End goes to %d", c[0], kind, i, s.caret.off, on, end.off)
			}

			key_event(&fx.ui, .Left, true, {})
			left, _, _ := caret_here(tr, s)
			testing.expectf(t, left == i && s.caret.off < end.off, "%s, %v: Left from the end of line %d steps back along it (line %d)", c[0], kind, i, left)
			area_move(tr, fx.area, s, {0, sp.start}, false)
			key_event(&fx.ui, .End, true, {})
			key_event(&fx.ui, .Home, true, {})
			home, _, _ := caret_here(tr, s)
			testing.expectf(t, home == i && s.caret.off == sp.start, "%s, %v: Home from the end of line %d goes to its start (line %d, byte %d)", c[0], kind, i, home, s.caret.off)
		}
	}
}

// The x kept from a long line is past the end of a short one.
@(test)
up_and_down_past_a_short_line_move_one_line :: proc(t: ^testing.T) {
	for c in LINE_END_TEXTS do for kind in Line_End_Kind {
		fx: Line_End_Fx
		s := line_end_setup(t, &fx, kind, c[1])
		defer line_end_destroy(&fx)
		tr := &fx.ui.tree
		last := len(block_spans(tr, s, 0)) - 1
		area_move(tr, fx.area, s, {0, 0}, false)
		s.goal_x = 500
		for want in 1 ..= last {
			key_event(&fx.ui, .Down, true, {})
			line, _, _ := caret_here(tr, s)
			testing.expectf(t, line == want, "%s, %v: Down goes to line %d, not %d", c[0], kind, want, line)
		}
		for want := last - 1; want >= 0; want -= 1 {
			key_event(&fx.ui, .Up, true, {})
			line, _, _ := caret_here(tr, s)
			testing.expectf(t, line == want, "%s, %v: Up goes to line %d, not %d", c[0], kind, want, line)
		}
	}
}

@(test)
a_drag_past_the_end_of_a_wrapped_line_selects_to_its_end :: proc(t: ^testing.T) {
	for c in LINE_END_TEXTS[:3] do for kind in Line_End_Kind {
		fx: Line_End_Fx
		s := line_end_setup(t, &fx, kind, c[1])
		defer line_end_destroy(&fx)
		tr := &fx.ui.tree
		sp := block_spans(tr, s, 0)[1]
		mouse_button_event(&fx.ui, .Left, true, line_end_point(&fx, 1, 0), 9000)
		pointer_move(&fx.ui, line_end_point(&fx, 1, 20))
		pointer_move(&fx.ui, line_end_point(&fx, 1, sp.width + 12))
		line, _, _ := caret_here(tr, s)
		testing.expectf(t, line == 1 && s.anchor.off == sp.start && s.caret.off >= sp.end - 1, "%s, %v: the drag selects %d..%d and shows on line %d, the line is %d..%d", c[0], kind, s.anchor.off, s.caret.off, line, sp.start, sp.end)
		mouse_button_event(&fx.ui, .Left, false, line_end_point(&fx, 1, sp.width + 12), 9100)
		testing.expect(t, s.caret.off >= sp.end - 1, "letting go keeps it")
	}
}

@(test)
typing_at_the_end_of_a_wrapped_line_follows_its_last_word :: proc(t: ^testing.T) {
	for kind in ([]Line_End_Kind{.Plain, .Rich}) {
		fx: Line_End_Fx
		s := line_end_setup(t, &fx, kind, "one two a wider line here then short words")
		defer line_end_destroy(&fx)
		sp := block_spans(&fx.ui.tree, s, 0)[0]
		line_end_click(&fx, 0, sp.width + 12)
		text_area_text(&fx.ui, ",")
		testing.expectf(t, s.caret.off == sp.end && block_str(&fx.doc, 0)[sp.end - 1] == ',', "%v: the comma follows the word: %q", kind, block_str(&fx.doc, 0))
	}
}

// Spaces hang past a wrap. Each press still moves the caret, up to the edge
// of the box, which it never leaves.
@(test)
the_caret_steps_over_hanging_spaces_and_stays_in_the_box :: proc(t: ^testing.T) {
	for kind in ([]Line_End_Kind{.Plain, .Rich}) {
		many := strings.concatenate({"one two three four", strings.repeat(" ", 60, context.temp_allocator)}, context.temp_allocator)
		for src in ([]string{many, "One.  Two spaces.  After each.  Full stop.  The end.  Yes."}) {
			fx: Line_End_Fx
			s := line_end_setup(t, &fx, kind, src)
			tr := &fx.ui.tree
			area_move(tr, fx.area, s, {0, 0}, false)
			was_line, _, was_x := caret_here(tr, s)
			for i in 1 ..= len(src) {
				key_event(&fx.ui, .Right, true, {})
				line, _, x := caret_here(tr, s)
				testing.expectf(t, x <= s.wrap_w + 0.01, "%v: after %d presses the caret is at %.1f, past the edge at %.1f", kind, i, x, s.wrap_w)
				testing.expectf(t, line > was_line || x > was_x + 1 || x >= s.wrap_w - 4, "%v: press %d moves nothing on screen (line %d, %.1f)", kind, i, line, x)
				was_line, was_x = line, x
			}
			line_end_destroy(&fx)
		}
	}
}

} // when ODIN_TEST
