package baldr

@(require) import "core:testing"
@(require) import runa "baldr:third_party/runa"

// Test files are part of the package, so everything that imports Baldr
// type-checks them too: they sit behind this `when` so an app does not pay
// for them (see canvas_test.odin).
when ODIN_TEST || #config(BALDR_TESTS, false) {

// A ligature is one glyph over several characters (Inter draws "->" as one
// arrow, many faces join "fi"). The caret has a place between them in every
// widget: the arrow keys always move it, a click reaches it, and a selection
// covers only the characters chosen.

@(private = "file")
LIGA_TEXT :: "go a -> b" // the arrow is bytes 5 and 6

@(private = "file")
LIGA_RTL :: "אב -> ab" // the same bytes, on a line that runs right to left

@(private = "file")
liga_engine :: proc(t: ^testing.T, ui: ^Ui(int), te: ^Text_Engine) {
	if !text_engine_init(te) do testing.fail_now(t, "text_engine_init: the embedded fonts failed to load")
	ui_init(ui)
	tree_use_text_engine(&ui.tree, te)
}

@(private = "file")
liga_half_way :: proc(t: ^testing.T, what: string, x5, x6, x7: f32) {
	testing.expectf(t, abs(x7 - x5) > 4, "%s: the arrow has a width (%.2f to %.2f)", what, x5, x7)
	testing.expectf(t, abs(x6 - (x5 + x7) / 2) < 0.01, "%s: the caret inside the arrow stands half way: %.2f, between %.2f and %.2f", what, x6, x5, x7)
}

@(test)
a_caret_stands_inside_a_ligature_in_every_editor :: proc(t: ^testing.T) {
	te: Text_Engine
	ui: Ui(int)
	liga_engine(t, &ui, &te)
	defer text_engine_destroy(&te)
	defer ui_destroy(&ui)
	one := text_lines(&te, "->", 15, 0)
	testing.expect_value(t, len(one[0].glyphs), 1) // or the rest of this proves nothing

	for src in ([]string{LIGA_TEXT, LIGA_RTL}) do for rich in ([]bool{false, true}) {
		what := "a rich editor" if rich else "a plain editor"
		doc := document_make(src)
		defer document_destroy(&doc)
		set_viewport(&ui.tree, {400, 300})
		begin_view(&ui)
		n: Node
		if rich {
			n = rich_text(&ui, &doc, label = "Notes", width = 300)
		} else {
			n = text_area(&ui, &doc, label = "Notes", width = 300)
		}
		end_view(&ui)
		frame(&ui.tree, {400, 300})
		area, s := editor_area(&ui.tree, n)
		if !testing.expectf(t, s != nil, "%s keeps its state", what) do return
		sp := block_spans(&ui.tree, s, 0)[0]
		x5, x6, x7 := span_x_disp(&ui.tree, s, 0, sp, 5), span_x_disp(&ui.tree, s, 0, sp, 6), span_x_disp(&ui.tree, s, 0, sp, 7)
		liga_half_way(t, what, x5, x6, x7)
		testing.expectf(t, span_hit_disp(&ui.tree, s, 0, sp, x6 + 1) == 6, "%s: a click in its middle goes there", what)

		// choosing the arrow's second half lights that half alone
		check :: proc(t: ^testing.T, what: string, got: [][2]f32, a, b: f32) {
			testing.expectf(t, len(got) == 1 && abs(got[0][0] - min(a, b)) < 0.01 && abs(got[0][1] - max(a, b)) < 0.01, "%s: %v is lit, wanted %.2f to %.2f", what, got, min(a, b), max(a, b))
		}
		check(t, what, span_ranges(&ui.tree, s, 0, sp, 6, 7), x6, x7)
		check(t, what, span_ranges(&ui.tree, s, 0, sp, 5, 7), x5, x7)

		if src != LIGA_TEXT do continue
		// the keys: no press leaves the caret where it was on screen
		set_focus(&ui.tree, area, true)
		key_event(&ui, .Home, true, {})
		was := f32(-2)
		for i in 0 ..= len(src) {
			_, _, x := caret_line(&ui.tree, s, s.caret)
			testing.expectf(t, s.caret.off == i && x > was + 1, "%s: Right, press %d: byte %d at %.2f, after %.2f", what, i, s.caret.off, x, was)
			was = x
			key_event(&ui, .Right, true, {})
		}
	}
	free_all(context.temp_allocator)
}

@(test)
a_caret_stands_inside_a_ligature_in_a_field_and_in_read_only_text :: proc(t: ^testing.T) {
	te: Text_Engine
	ui: Ui(int)
	liga_engine(t, &ui, &te)
	defer text_engine_destroy(&te)
	defer ui_destroy(&ui)
	for src, i in ([]string{LIGA_TEXT, LIGA_RTL}) {
		begin_view(&ui)
		column(&ui)
		n := text_input(&ui, nil, label = "Name", initial = src, width = 300, key = u64(i + 1))
		end(&ui)
		end_view(&ui)
		frame(&ui.tree, {400, 100})
		s := text_input_state(&ui.tree, n)
		x5, x6, x7 := input_caret_x(&ui.tree, s, 5), input_caret_x(&ui.tree, s, 6), input_caret_x(&ui.tree, s, 7)
		liga_half_way(t, "a field", x5, x6, x7)
		testing.expect_value(t, input_hit(&ui.tree, s, x6 + 1), 6)

		lay := rich_layout(&ui.tree, src, nil, Rich_Style{size = 15}, 0)
		x5, x6, x7 = rich_x(&lay, 0, 5), rich_x(&lay, 0, 6), rich_x(&lay, 0, 7)
		liga_half_way(t, "read-only text", x5, x6, x7)
		testing.expect_value(t, rich_hit(&lay, src, 0, x6 + 1), 6)
	}
	free_all(context.temp_allocator)
}

// The caret stands on the drawn line's own pen, kerning included: a ligature
// elsewhere on the line does not change how the rest is measured.
@(test)
a_ligature_does_not_cost_a_field_its_kerning :: proc(t: ^testing.T) {
	te: Text_Engine
	ui: Ui(int)
	liga_engine(t, &ui, &te)
	defer text_engine_destroy(&te)
	defer ui_destroy(&ui)
	src := "AVAVA To Ty -> b"
	begin_view(&ui)
	n := text_input(&ui, nil, label = "Name", initial = src, width = 300)
	end_view(&ui)
	frame(&ui.tree, {400, 100})
	s := text_input_state(&ui.tree, n)
	pen, kerned: f32
	for g in input_glyphs(&ui.tree, s) {
		c := int(g.cluster)
		x := input_caret_x(&ui.tree, s, c)
		testing.expectf(t, abs(x - pen) < 0.01, "before byte %d: the caret is at %.2f, the glyph at %.2f", c, x, pen)
		kerned = max(kerned, abs(pen - prefix_width(&te, src[:c], s.size)))
		pen += g.x_advance
	}
	testing.expectf(t, kerned > 0.2, "the text has kerning to lose (%.2f)", kerned) // or this proves nothing
	free_all(context.temp_allocator)
}

// Only characters that are drawn share a glyph. One the shaper drops falls in
// the cluster before it and has no part of that glyph's width.
@(test)
only_the_characters_a_ligature_joins_share_its_width :: proc(t: ^testing.T) {
	same :: proc(t: ^testing.T, cluster: string, want: []f32) {
		got := cluster_parts(cluster)
		if !testing.expectf(t, len(got) == len(want), "%q: %v, wanted %v", cluster, got, want) do return
		for w, i in want do testing.expectf(t, abs(got[i] - w) < 0.001, "%q: byte %d is %.3f across, wanted %.3f", cluster, i, got[i], w)
	}
	same(t, "fi", {0, 0.5, 1})
	same(t, "ffi", {0, 1.0 / 3, 2.0 / 3, 1})
	same(t, "لا", {0, 0.5, 0.5, 1, 1})      // lam and alef, two bytes each
	same(t, "f\u00ADi", {0, 0.5, 0.5, 0.5, 1}) // a soft hyphen between the two it joins
	for one in ([]string{
		"", "a", "é", "e\u0301", "a\u00AD", "a\u200B", "a ", "a   ", "a\n", "a\t",
		"\u2764\uFE0F", "\u2764\uFE0F\u200B", "\U0001F1EC\U0001F1E7", "\U0001F44D\U0001F3FD",
		"\U0001F468\u200D\U0001F469\u200D\U0001F467", "\u200B\u200B",
	}) {
		testing.expectf(t, cluster_parts(one) == nil, "%q is one character with nothing to share", one)
	}
	free_all(context.temp_allocator)
}

// A right-to-left ligature fills from its right edge.
@(test)
a_right_to_left_ligature_is_shared_from_its_right :: proc(t: ^testing.T) {
	text := "سلام" // the middle two letters drawn as one, the line right to left
	glyphs := []runa.Paragraph_Glyph{
		{cluster = 6, x_advance = 10, level = 1},
		{cluster = 2, x_advance = 8, level = 1},
		{cluster = 0, x_advance = 12, level = 1},
	}
	for want, i in ([]f32{30, 18, 14, 10, 0}) {
		x := line_caret_x(text, glyphs, i * 2)
		testing.expectf(t, x == want, "the caret before byte %d is at %v, wanted %v", i * 2, x, want)
	}
	check :: proc(t: ^testing.T, got: [][2]f32, want: [2]f32) {
		testing.expectf(t, len(got) == 1 && got[0] == want, "%v, wanted %v", got, want)
	}
	check(t, line_ranges(text, glyphs, 2, 4), {14, 18})
	check(t, line_ranges(text, glyphs, 4, 6), {10, 14})
	check(t, line_ranges(text, glyphs, 0, 4), {14, 30})
	check(t, line_ranges(text, glyphs, 4, 8), {0, 14})
	check(t, line_ranges(text, glyphs, 0, 8), {0, 30})
	testing.expect_value(t, len(line_ranges(text, glyphs, 4, 4)), 0)
	free_all(context.temp_allocator)
}

} // when ODIN_TEST
