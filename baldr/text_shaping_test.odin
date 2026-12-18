package baldr

@(require) import "core:testing"
@(require) import runa "baldr:third_party/runa"

// Test files are part of the package, so everything that imports Baldr
// type-checks them too: they sit behind this `when` so an app does not pay
// for them (see canvas_test.odin).
when ODIN_TEST || #config(BALDR_TESTS, false) {

// What the toolkit's text relies on runa for: a new runa must keep it.

@(test)
an_emoji_of_several_characters_is_one_glyph_in_colour :: proc(t: ^testing.T) {
	te: Text_Engine
	if !text_engine_init(&te) do testing.fail_now(t, "text_engine_init: the embedded fonts failed to load")
	defer text_engine_destroy(&te)
	for mono in ([]bool{false, true}) do for s in ([]string{
		"\u2764\uFE0F", "\u2600\uFE0F", "\u2764\uFE0F\u200D\U0001F525", "\U0001F468\u200D\u2764\uFE0F\u200D\U0001F468",
		"1\uFE0F\u20E3", "\u261D\U0001F3FD", "\U0001F3F3\uFE0F\u200D\U0001F308", "\U0001F1EC\U0001F1E7", "\u2B1C", "\u26A1",
	}) {
		g := text_lines(&te, s, 16, 0, mono = mono)[0].glyphs
		testing.expectf(t, len(g) == 1 && g[0].font == te.fonts[.Emoji], "%s (mono %v): %d glyphs, the first from the emoji font: %v", s, mono, len(g), g[0].font == te.fonts[.Emoji])
	}
	// The text's own face draws what does not ask to be an emoji.
	for s in ([]string{"\u2764", "\u2764\uFE0E", "\u00A9", "\u2122", "1", "#", "1\u20E3"}) {
		g := text_lines(&te, s, 16, 0)[0].glyphs
		testing.expectf(t, g[0].font == te.fonts[.UI], "%s is drawn in the text's face", s)
	}
	free_all(context.temp_allocator)
}

// A mark the emoji font lacks comes from another face and leaves the emoji as
// it is without one.
@(test)
an_emoji_with_a_mark_after_it_keeps_its_colour :: proc(t: ^testing.T) {
	te: Text_Engine
	if !text_engine_init(&te) do testing.fail_now(t, "text_engine_init: the embedded fonts failed to load")
	defer text_engine_destroy(&te)
	for mono in ([]bool{false, true}) do for s in ([]string{
		"\U0001F600\u0301", "\u2764\uFE0F\u0301", "\u2764\uFE0F\u200D\U0001F525\u0301", "\U0001F44D\U0001F3FD\u20DD",
	}) {
		emoji := 0
		g := text_lines(&te, s, 16, 0, mono = mono)[0].glyphs
		for gl in g {
			emoji += int(gl.font == te.fonts[.Emoji])
			testing.expectf(t, gl.glyph_id != 0, "%s (mono %v): an empty box at byte %d", s, mono, gl.cluster)
		}
		testing.expectf(t, emoji == 1 && g[0].font == te.fonts[.Emoji], "%s (mono %v): %d glyphs from the emoji font, not one", s, mono, emoji)
	}
	free_all(context.temp_allocator)
}

// A joiner or a soft hyphen inside a word belongs to the word: given the
// direction of the line it would split it, and the halves would swap.
@(test)
a_joiner_inside_a_word_leaves_its_letters_in_order :: proc(t: ^testing.T) {
	Case :: struct { text: string, word: int, rtl: bool } // the word starts at byte `word` and ends the text
	CASES := []Case{
		{"P: \u0646\u0645\u06CC\u200C\u062F\u0627\u0646\u0645", 3, true},
		{"P: \u05D0\u05D1\u200D\u05D2\u05D3", 3, true},
		{"P: \u05D0\u05D1\u00AD\u05D2\u05D3", 3, true},
		{"\u05D0\u05D1 ex\u00ADtra", 5, false},
	}
	te: Text_Engine
	if !text_engine_init(&te) do testing.fail_now(t, "text_engine_init: the embedded fonts failed to load")
	defer text_engine_destroy(&te)
	for c in CASES {
		last := -1
		for g in text_lines(&te, c.text, 16, 0)[0].glyphs {
			at := int(g.cluster)
			if at < c.word || !draws_ink(c.text[at:]) do continue
			testing.expectf(t, last < 0 || (at < last) == c.rtl, "%s: byte %d is drawn right of byte %d", c.text, at, last)
			last = at
		}
		testing.expectf(t, last >= 0, "%s: the word is drawn", c.text)
	}
	free_all(context.temp_allocator)
}

// The space after a word takes no room where the line wraps.
@(test)
a_word_that_fits_stays_on_its_line :: proc(t: ^testing.T) {
	te: Text_Engine
	if !text_engine_init(&te) do testing.fail_now(t, "text_engine_init: the embedded fonts failed to load")
	defer text_engine_destroy(&te)
	src := "alpha beta  gamma delta epsilon zeta eta theta iota kappa"
	fits := prefix_width(&te, "alpha beta", 16)
	lines := text_lines(&te, src, 16, fits + 1)
	testing.expect_value(t, line_starts(lines, len(src))[1], len("alpha beta  "))
	testing.expectf(t, abs(lines[0].width - fits) < 0.01, "the line is as wide as its words: %.2f, not %.2f", lines[0].width, fits)
	for w := f32(60); w < 300; w += 3 {
		wrapped := text_lines(&te, src, 16, w)
		for at, i in line_starts(wrapped, len(src))[:len(wrapped)] {
			testing.expectf(t, src[at] != ' ', "at %.0f px line %d starts with a space", w, i)
			testing.expectf(t, wrapped[i].width <= w, "at %.0f px line %d is %.2f wide", w, i, wrapped[i].width)
		}
	}
	free_all(context.temp_allocator)
}

// Read off the ink, as a face may draw a mark left of its own origin. The
// code face has no U+0347, so its letter comes from the face that does.
@(test)
a_mark_is_drawn_on_its_letter :: proc(t: ^testing.T) {
	ink_centre :: proc(g: runa.Paragraph_Glyph, size: f32) -> f32 {
		o: runa.Outline
		defer runa.outline_destroy(&o)
		if runa.font_glyph_outline(g.font, g.glyph_id, &o) != .None || len(o.points) == 0 do return -1e9
		lo, hi := o.points[0].x, o.points[0].x
		for p in o.points do lo, hi = min(lo, p.x), max(hi, p.x)
		return g.x_offset + f32(lo + hi) / 2 * size / f32(g.font.units_per_em)
	}
	te: Text_Engine
	if !text_engine_init(&te) do testing.fail_now(t, "text_engine_init: the embedded fonts failed to load")
	defer text_engine_destroy(&te)
	for s in ([]string{"xx\u0323x", "xx\u0301x", "xx\u0347x"}) do for mono in ([]bool{false, true}) {
		g := text_lines(&te, s, 100, 0, mono = mono)[0].glyphs
		if !testing.expect_value(t, len(g), 4) do continue
		testing.expectf(t, g[1].font == g[2].font, "%s (mono %v): the mark is in its letter's face", s, mono)
		testing.expectf(t, g[2].x_advance == 0, "%s (mono %v): the mark takes no room (%.1f)", s, mono, g[2].x_advance)
		letter := g[0].x_advance + ink_centre(g[1], 100)
		mark := g[0].x_advance + g[1].x_advance + ink_centre(g[2], 100)
		testing.expectf(t, abs(mark - letter) < 12, "%s (mono %v): the mark is centred at %.1f, its letter at %.1f", s, mono, mark, letter)
	}
	free_all(context.temp_allocator)
}

} // when ODIN_TEST
