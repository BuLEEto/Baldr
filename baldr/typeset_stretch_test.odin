package baldr

@(require) import "core:math"
@(require) import "core:testing"
@(require) import "baldr:gpu"

// A run whose letters are set wider or narrower than the face draws them:
// Word's character scale, OpenDocument's text-scale.
when ODIN_TEST || #config(BALDR_TESTS, false) {

@(private = "file")
ts_width :: proc(t: ^testing.T, tr: ^Tree, text: string, stretch: f32, tracking: f32 = 0, wrap: f32 = 0) -> (w: f32, lines: int, line_h: f32) {
	runs := []Typeset_Run{{end = len(text), stretch = stretch, tracking = tracking}}
	ts, ok := typeset(tr, text, Typeset_Style{size = 20, runs = runs, wrap_width = wrap})
	defer typeset_destroy(&ts)
	testing.expect(t, ok, "typeset")
	if len(ts.lines) == 0 do return
	for g in ts.glyphs do w = max(w, g.x1)
	return w, len(ts.lines), ts.lines[0].rect.h
}

@(test)
a_run_set_wider_takes_more_room_and_no_more_height :: proc(t: ^testing.T) {
	te: Text_Engine
	if !text_engine_init(&te) do testing.fail_now(t, "text_engine_init: embedded fonts failed to load")
	defer text_engine_destroy(&te)
	tr: Tree
	tree_init(&tr)
	defer tree_destroy(&tr)
	tree_use_text_engine(&tr, &te)
	text := "Scaled letters"

	w1, _, h1 := ts_width(t, &tr, text, 1)
	w0, _, _ := ts_width(t, &tr, text, 0)
	wide, _, hw := ts_width(t, &tr, text, 1.5)
	narrow, _, hn := ts_width(t, &tr, text, 0.8)
	testing.expect(t, w1 > 50, "a measured line")
	testing.expect_value(t, w0, w1) // 0 is as the face has them
	testing.expectf(t, abs(wide - w1 * 1.5) < 0.5, "half as wide again: %v vs %v", wide, w1)
	testing.expectf(t, abs(narrow - w1 * 0.8) < 0.5, "squeezed to 80%%: %v vs %v", narrow, w1)
	testing.expect(t, hw == h1 && hn == h1, "no taller, no shorter")

	// tracking is added after the letters are scaled, not scaled with them
	tw1, _, _ := ts_width(t, &tr, text, 1, tracking = 100)
	tw, _, _ := ts_width(t, &tr, text, 1.5, tracking = 100)
	testing.expectf(t, abs((tw - wide) - (tw1 - w1)) < 0.5, "the same tracking either way: %v vs %v", tw - wide, tw1 - w1)

	// a line that fits as the face has it wraps once it is wider
	_, one, _ := ts_width(t, &tr, text, 1, wrap = w1 + 2)
	_, more, _ := ts_width(t, &tr, text, 1.5, wrap = w1 + 2)
	testing.expect_value(t, one, 1)
	testing.expect(t, more > 1, "the wider letters wrap")

	// out of range is kept in Word's range, and what is not a number is 1
	huge, _, _ := ts_width(t, &tr, text, 100)
	testing.expectf(t, abs(huge - w1 * TYPESET_MAX_STRETCH) < 1, "at most six times: %v", huge)
	nan, _, _ := ts_width(t, &tr, text, math.nan_f32())
	neg, _, _ := ts_width(t, &tr, text, -2)
	testing.expect(t, nan == w1 && neg == w1, "as the face has them")
}

// Drawn from a bitmap that is only ever shrunk: a wide run is rasterised
// at its width and drawn shorter, a narrow one at its height and drawn
// narrower, so both keep the face's height and neither is blurred.
@(test)
a_run_set_wider_is_drawn_wider :: proc(t: ^testing.T) {
	te: Text_Engine
	if !text_engine_init(&te) do testing.fail_now(t, "text_engine_init: embedded fonts failed to load")
	defer text_engine_destroy(&te)
	tr: Tree
	tree_init(&tr)
	defer tree_destroy(&tr)
	tree_use_text_engine(&tr, &te)

	drawn :: proc(t: ^testing.T, tr: ^Tree, te: ^Text_Engine, stretch: f32) -> []gpu.Glyph {
		text := "HMW"
		runs := []Typeset_Run{{end = len(text), stretch = stretch}}
		ts, ok := typeset(tr, text, Typeset_Style{size = 40, runs = runs})
		defer typeset_destroy(&ts)
		testing.expect(t, ok, "typeset")
		cmds := make([dynamic]gpu.Cmd, context.temp_allocator)
		render_typeset(te, Draw_Typeset{pos = {10, 10}, ts = &ts, count = len(ts.lines), color = {1, 1, 1, 1}}, 1, nil, &cmds)
		out := make([dynamic]gpu.Glyph, context.temp_allocator)
		for c in cmds do if g, is := c.(gpu.Glyph); is do append(&out, g)
		return out[:]
	}
	plain := drawn(t, &tr, &te, 1)
	wide := drawn(t, &tr, &te, 1.5)
	narrow := drawn(t, &tr, &te, 0.8)
	testing.expect(t, len(plain) == 3 && len(wide) == 3 && len(narrow) == 3, "every letter drawn")
	if len(plain) != 3 || len(wide) != 3 || len(narrow) != 3 do return
	for i in 0 ..< 3 {
		p, w, n := plain[i].rect, wide[i].rect, narrow[i].rect
		testing.expectf(t, abs(w[2] - p[2] * 1.5) < 2 && abs(w[3] - p[3]) < 2, "letter %d half as wide again, as tall: %v vs %v", i, w, p)
		testing.expectf(t, abs(n[2] - p[2] * 0.8) < 2 && abs(n[3] - p[3]) < 2, "letter %d squeezed, as tall: %v vs %v", i, n, p)
		pu := plain[i].uv[3] - plain[i].uv[1]
		testing.expectf(t, (wide[i].uv[3] - wide[i].uv[1]) > pu * 1.3, "letter %d rasterised at its width, so taller than drawn", i)
		testing.expectf(t, abs((narrow[i].uv[3] - narrow[i].uv[1]) - pu) < 1e-4, "letter %d rasterised at its height", i)
	}
	// each letter sits where its stretched advance put it
	testing.expect(t, wide[1].rect[0] - wide[0].rect[0] > (plain[1].rect[0] - plain[0].rect[0]) * 1.4, "the letters spread with their width")
}

}
