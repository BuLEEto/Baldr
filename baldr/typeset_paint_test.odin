package baldr

@(require) import "core:math"
@(require) import "core:testing"
@(require) import "baldr:gpu"

// Set type drawn by a typeset_view or a custom painter fades with what
// holds it, a run with its own ink too, and a painter can set type turned.
when ODIN_TEST || #config(BALDR_TESTS, false) {

@(private = "file")
TP_Msg :: union { int }

@(private = "file")
TP_TEXT :: "Fading words, and a red link."

// A paragraph whose last stretch has an ink of its own and an underline.
@(private = "file")
tp_typeset :: proc(t: ^testing.T, tr: ^Tree) -> Typeset {
	link := len("Fading words, and a ")
	runs := []Typeset_Run{{end = link}, {end = len(TP_TEXT), ink = {1, 0, 0, 1}, underline = true}}
	ts, ok := typeset(tr, TP_TEXT, Typeset_Style{size = 16, runs = runs})
	testing.expect(t, ok, "typeset")
	return ts
}

@(private = "file")
tp_render :: proc(tr: ^Tree) -> []gpu.Cmd {
	cmds := make([dynamic]gpu.Cmd, context.temp_allocator)
	render_prepare(tr, 1, nil, &cmds)
	return cmds[:]
}

@(private = "file")
tp_is_red :: proc(c: [4]f32) -> bool { return c[0] > 0.9 && c[1] < 0.1 && c[2] < 0.1 }

@(test)
set_type_fades_with_what_holds_it :: proc(t: ^testing.T) {
	te: Text_Engine
	if !text_engine_init(&te) do testing.fail_now(t, "text_engine_init: embedded fonts failed to load")
	defer text_engine_destroy(&te)
	ui: Ui(TP_Msg)
	ui_init(&ui)
	defer ui_destroy(&ui)
	tree_use_text_engine(&ui.tree, &te)
	tr := &ui.tree
	ts := tp_typeset(t, tr)
	defer typeset_destroy(&ts)

	build :: proc(ui: ^Ui(TP_Msg), ts: ^Typeset, opacity: f32) {
		set_viewport(&ui.tree, {500, 200})
		begin_view(ui)
		col := column(ui, padding = .md)
		st := node_get(&ui.tree, col).style
		st.opacity = opacity
		set_style(&ui.tree, col, st)
		typeset_view(ui, ts, label = "Slide", key = 1)
		end(ui)
		end_view(ui)
		frame(&ui.tree, {500, 200})
	}

	alphas :: proc(cmds: []gpu.Cmd) -> (plain, red, rule: f32, glyphs: int) {
		for c in cmds {
			#partial switch v in c {
			case gpu.Glyph:
				glyphs += 1
				if tp_is_red(v.color) do red = max(red, v.color[3])
				else do plain = max(plain, v.color[3])
			case gpu.Quad:
				if tp_is_red(v.color) do rule = max(rule, v.color[3])
			}
		}
		return
	}

	build(&ui, &ts, 1)
	plain1, red1, rule1, n1 := alphas(tp_render(tr))
	testing.expect(t, n1 > 10 && plain1 > 0.5 && red1 > 0.99 && rule1 > 0.99, "drawn at full strength, the link's own red and underline too")

	build(&ui, &ts, 0.4)
	plain, red, rule, n := alphas(tp_render(tr))
	testing.expect_value(t, n, n1)
	testing.expectf(t, abs(red - 0.4) < 0.01, "the link's own red fades with the slide: %v", red)
	testing.expectf(t, abs(rule - 0.4) < 0.01, "and its underline: %v", rule)
	testing.expectf(t, abs(plain - plain1 * 0.4) < 0.01, "and the words in the slide's ink: %v of %v", plain, plain1)
}

@(test)
a_painter_sets_type_turned_and_faded :: proc(t: ^testing.T) {
	te: Text_Engine
	if !text_engine_init(&te) do testing.fail_now(t, "text_engine_init: embedded fonts failed to load")
	defer text_engine_destroy(&te)
	ui: Ui(TP_Msg)
	ui_init(&ui)
	defer ui_destroy(&ui)
	tree_use_text_engine(&ui.tree, &te)
	tr := &ui.tree
	ts := tp_typeset(t, tr)
	defer typeset_destroy(&ts)

	Cell :: struct { ts: ^Typeset, angle: f32 }
	build :: proc(ui: ^Ui(TP_Msg), cell: ^Cell, opacity: f32) -> Node {
		set_viewport(&ui.tree, {500, 400})
		begin_view(ui)
		col := column(ui)
		st := node_get(&ui.tree, col).style
		st.opacity = opacity
		set_style(&ui.tree, col, st)
		n := custom(ui, proc(p: ^Painter) {
			c := (^Cell)(p.user)
			draw_typeset(p, {p.rect.x + 40, p.rect.y + 300}, c.ts, ink = {0, 0, 1, 1}, angle = c.angle)
		}, cell, width = 400, height = 360, key = 1)
		end(ui)
		end_view(ui)
		frame(&ui.tree, {500, 400})
		return n
	}
	glyphs :: proc(cmds: []gpu.Cmd) -> []gpu.Glyph {
		out := make([dynamic]gpu.Glyph, context.temp_allocator)
		for c in cmds do if g, ok := c.(gpu.Glyph); ok do append(&out, g)
		return out[:]
	}

	cell := Cell{ts = &ts}
	n := build(&ui, &cell, 1)
	nd := node_get(tr, n)
	pos := [2]f32{nd.abs.x + 40, nd.abs.y + 300}
	upright := glyphs(tp_render(tr))
	testing.expect(t, len(upright) > 10, "the painter drew the line")
	blue, red := 0, 0
	for g in upright {
		if g.color[2] > 0.9 && g.color[0] < 0.1 do blue += 1
		if tp_is_red(g.color) do red += 1
		testing.expect(t, g.angle == 0, "upright")
	}
	testing.expect(t, blue > 0 && red > 0, "the painter's ink where a run has none, the run's own where it has one")

	// Up its column: every glyph turned about where the line starts, from
	// the same bitmap as upright.
	cell.angle = -math.PI / 2
	build(&ui, &cell, 1)
	cmds := tp_render(tr)
	turned := glyphs(cmds)
	testing.expect_value(t, len(turned), len(upright))
	for g, i in turned {
		testing.expect(t, g.angle == cell.angle && g.pivot == pos, "turned about the line's start")
		if i < len(upright) do testing.expect_value(t, g.rect, upright[i].rect)
	}
	// the underline turns with the words: a line, not a flat quad
	lines := 0
	for c in cmds do if l, ok := c.(gpu.Line); ok && tp_is_red(l.color) {
		lines += 1
		testing.expectf(t, abs(l.a.x - l.b.x) < 0.5 && l.b.y < l.a.y, "reading up the page: %v → %v", l.a, l.b)
	}
	testing.expect_value(t, lines, 1)

	// Faded with the column it sits in, the run's own red too.
	build(&ui, &cell, 0.5)
	for g in glyphs(tp_render(tr)) do testing.expectf(t, abs(g.color[3] - 0.5) < 0.01, "faded to half: %v", g.color)
}

}
