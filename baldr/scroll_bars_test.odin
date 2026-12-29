package baldr

@(require) import "core:math"
@(require) import "core:testing"

// `bars = .Always` keeps a scroll's bars in view, dimmed, along each way it
// has more to show, with no pointer over it and nothing moving.
when ODIN_TEST || #config(BALDR_TESTS, false) {

@(private = "file")
Sbars_Msg :: union { int }

// sbars_build is a 200 px tall scroll of `rows` 30 px rows, `wide` px wide
// (0: it scrolls only down), in a 420 px window.
@(private = "file")
sbars_build :: proc(ui: ^Ui(Sbars_Msg), rows: int, wide: f32, bars: Scroll_Bars) -> (sc: Node) {
	set_viewport(&ui.tree, {420, 300})
	begin_view(ui)
	column(ui, flex = 1)
	sc = scroll(ui, .Column, height = 200, content_width = wide, bars = bars, key = 1)
	for i in 0 ..< rows {
		box(ui, height = 30, key = u64(i + 1))
	}
	end(ui) // scroll
	end(ui) // column
	end_view(ui)
	frame(&ui.tree, {420, 300})
	return
}

// sbars_thumb is the alpha the thumb of `axis` (1 the vertical bar, 0 the one
// along the bottom) is drawn with, and whether it is drawn at all.
@(private = "file")
sbars_thumb :: proc(t: ^Tree, sc: Node, axis: int) -> (alpha: f32, drawn: bool) {
	_, thumb, ok := scrollbar_geometry(t, sc, axis)
	if !ok do return
	for c in draw_list(t) {
		if r, is := c.(Draw_Rect); is && r.rect == thumb do return r.color.a, true
	}
	return
}

@(private = "file")
sbars_idle :: proc(t: ^Tree) -> f32 {
	return scrollbar_look(&t.theme).thumb.a * SCROLLBAR_IDLE
}

// Shown from the first frame, with no fade in: a dialog opens saying so.
@(test)
bars_kept_in_view_show_both_ways_at_rest :: proc(t: ^testing.T) {
	ui: Ui(Sbars_Msg)
	ui_init(&ui)
	defer ui_destroy(&ui)
	tr := &ui.tree

	anim_tick(tr, 60_000) // long after anything moved
	sc := sbars_build(&ui, 20, 800, .Always)
	va, v := sbars_thumb(tr, sc, 1)
	ha, h := sbars_thumb(tr, sc, 0)
	testing.expect(t, v, "the bar down the side is drawn")
	testing.expect(t, h, "the bar along the bottom is drawn")
	testing.expectf(t, math.abs(va - sbars_idle(tr)) < 0.01 && math.abs(ha - sbars_idle(tr)) < 0.01,
		"both at the dimmed amount (%.3f, %.3f; want %.3f)", va, ha, sbars_idle(tr))

	auto: Ui(Sbars_Msg)
	ui_init(&auto)
	defer ui_destroy(&auto)
	anim_tick(&auto.tree, 60_000)
	sc = sbars_build(&auto, 20, 800, .Auto)
	_, v = sbars_thumb(&auto.tree, sc, 1)
	_, h = sbars_thumb(&auto.tree, sc, 0)
	testing.expect(t, !v && !h, "bars shown only in use are gone at rest")
}

@(test)
bars_kept_in_view_show_none_for_a_way_with_nothing_more :: proc(t: ^testing.T) {
	ui: Ui(Sbars_Msg)
	ui_init(&ui)
	defer ui_destroy(&ui)
	tr := &ui.tree

	sc := sbars_build(&ui, 3, 800, .Always) // 90 px of rows in 200: nothing more down
	_, v := sbars_thumb(tr, sc, 1)
	_, h := sbars_thumb(tr, sc, 0)
	testing.expect(t, !v, "no bar down the side when everything down fits")
	testing.expect(t, h, "a bar along the bottom for the width that does not")

	sc = sbars_build(&ui, 20, 0, .Always)
	_, v = sbars_thumb(tr, sc, 1)
	_, h = sbars_thumb(tr, sc, 0)
	testing.expect(t, v, "a bar down the side for the rows that do not fit")
	testing.expect(t, !h, "none along the bottom of a scroll that does not pan")

	sc = sbars_build(&ui, 3, 0, .Always)
	_, v = sbars_thumb(tr, sc, 1)
	_, h = sbars_thumb(tr, sc, 0)
	testing.expect(t, !v && !h, "nothing to scroll to, no bars")
}

// After a scroll the bar shows in full, and past the linger it goes back to
// the dimmed amount rather than away.
@(test)
bars_kept_in_view_fade_back_to_dimmed :: proc(t: ^testing.T) {
	ui: Ui(Sbars_Msg)
	ui_init(&ui)
	defer ui_destroy(&ui)
	tr := &ui.tree

	anim_tick(tr, 5000)
	sc := sbars_build(&ui, 20, 0, .Always)
	scroll_by(tr, sc, {0, 60})
	frame(tr, {420, 300})
	anim_tick(tr, 5300)
	frame(tr, {420, 300})
	full, _ := sbars_thumb(tr, sc, 1)
	testing.expectf(t, math.abs(full - scrollbar_look(&tr.theme).thumb.a) < 0.01, "in full while it moves (%.3f)", full)

	anim_tick(tr, 5000 + SCROLLBAR_LINGER_MS + 1)
	frame(tr, {420, 300})
	anim_tick(tr, 5000 + SCROLLBAR_LINGER_MS + 1000)
	frame(tr, {420, 300})
	rest, drawn := sbars_thumb(tr, sc, 1)
	testing.expect(t, drawn, "still drawn after the linger")
	testing.expectf(t, math.abs(rest - sbars_idle(tr)) < 0.01, "at the dimmed amount (%.3f; want %.3f)", rest, sbars_idle(tr))
}

// Asked for on a scroll already at rest, the bars appear without anything
// else repainting it.
@(test)
bars_kept_in_view_appear_when_asked_for_at_rest :: proc(t: ^testing.T) {
	ui: Ui(Sbars_Msg)
	ui_init(&ui)
	defer ui_destroy(&ui)
	tr := &ui.tree

	anim_tick(tr, 60_000)
	sc := sbars_build(&ui, 20, 0, .Auto)
	sbars_build(&ui, 20, 0, .Auto) // settled: the same view again repaints nothing
	_, v := sbars_thumb(tr, sc, 1)
	testing.expect(t, !v, "none at rest")
	sc = sbars_build(&ui, 20, 0, .Always)
	anim_tick(tr, 61_000)
	frame(tr, {420, 300})
	_, v = sbars_thumb(tr, sc, 1)
	testing.expect(t, v, "drawn once asked for")
}

@(private = "file")
SBARS_COLS := []Column{{title = "Name", width = 250}, {title = "Size", width = 250}, {title = "Kind", width = 250}}

// A table passes it to the list it is built on: a preview with more columns
// and rows than fit shows both bars at rest.
@(test)
a_table_keeps_its_bars_in_view :: proc(t: ^testing.T) {
	ui: Ui(Sbars_Msg)
	ui_init(&ui)
	defer ui_destroy(&ui)
	tr := &ui.tree

	anim_tick(tr, 60_000)
	set_viewport(tr, {440, 320})
	begin_view(&ui)
	column(&ui, width = 400, height = 200, key = 1)
	first, last := table(&ui, SBARS_COLS, 40, label = "Preview", bars = .Always, key = 2)
	for i in first ..< last {
		table_row(&ui, i)
		cell_text(&ui, "a"); cell_text(&ui, "b"); cell_text(&ui, "c")
		end(&ui)
	}
	end(&ui)
	end(&ui)
	end_view(&ui)
	frame(tr, {440, 320})

	body := NODE_NONE
	for n, _ in tr.scrolls do if d := node_get(tr, n); d != nil && .Scroll_H in d.flags do body = n
	testing.expect(t, body != NODE_NONE, "the table's rows scroll both ways")
	_, v := sbars_thumb(tr, body, 1)
	_, h := sbars_thumb(tr, body, 0)
	testing.expect(t, v, "the bar down the side is drawn at rest")
	testing.expect(t, h, "the bar along the bottom is drawn at rest")
}

// The desktop's "always show scroll bars" keeps the bars of every scroll in
// view, those left at `.Auto` included, and lets go of them again.
@(test)
the_desktops_always_shown_bars_reach_every_scroll :: proc(t: ^testing.T) {
	ui: Ui(Sbars_Msg)
	ui_init(&ui)
	defer ui_destroy(&ui)
	tr := &ui.tree

	p := a11y_prefs_of({text_scale = 1, scroll_bars_always = true})
	testing.expect_value(t, p.scroll_bars, Scroll_Bars.Always)
	testing.expect_value(t, a11y_prefs_of({text_scale = 1}).scroll_bars, Scroll_Bars.Auto)

	anim_tick(tr, 60_000)
	sc := sbars_build(&ui, 20, 800, .Auto)
	_, v := sbars_thumb(tr, sc, 1)
	testing.expect(t, !v, "at rest, nothing asked: no bars")

	tree_desktop_a11y(tr, p)
	frame(tr, {420, 300})
	anim_tick(tr, 61_000)
	frame(tr, {420, 300})
	va, v2 := sbars_thumb(tr, sc, 1)
	_, h2 := sbars_thumb(tr, sc, 0)
	testing.expect(t, v2 && h2, "the desktop asked: both bars drawn on a scroll that asked for nothing")
	testing.expectf(t, math.abs(va - sbars_idle(tr)) < 0.01, "at the dimmed amount (%.3f; want %.3f)", va, sbars_idle(tr))

	tree_desktop_a11y(tr, a11y_prefs_of({text_scale = 1}))
	frame(tr, {420, 300})
	anim_tick(tr, 62_000)
	frame(tr, {420, 300})
	_, v = sbars_thumb(tr, sc, 1)
	testing.expect(t, !v, "turned off again: gone at rest")
}

}
