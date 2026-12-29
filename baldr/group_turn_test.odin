package baldr

@(require) import "core:math"
@(require) import "core:testing"
@(require) import "baldr:gpu"

// A node turned or grown (`Style.turn`, `grow`, `about`): drawn as at rest
// into a picture, laid on turned about its point; the damage goes where it
// lands, and the pointer and the reader keep it where it stands.
when ODIN_TEST || #config(BALDR_TESTS, false) {

@(private = "file")
Gturn_Msg :: union { int }

@(private = "file")
GTURN_RED :: Color{0.9, 0.1, 0.1, 1}

// A bar 200 × 20 in the middle of a 400 × 300 window, a red square at its
// start: turned a quarter about its middle, it stays on screen.
@(private = "file")
gturn_view :: proc(ui: ^Ui(Gturn_Msg), turn: f32, grow: [2]f32 = {}, about: [2]f32 = {}, opacity: f32 = 1, square := GTURN_RED) -> (bar, sq: Node) {
	set_viewport(&ui.tree, {400, 300})
	begin_view(ui)
	row(ui, align = .Center, justify = .Center, width = 400, height = 300, key = 1)
	bar = row(ui, width = 200, height = 20, bg = {0.2, 0.4, 0.8, 1}, key = 2)
	st := node_get(&ui.tree, bar).style
	st.turn, st.grow, st.about, st.opacity = turn, grow, about, opacity
	set_style(&ui.tree, bar, st)
	sq = box(ui, width = 20, height = 20, bg = square, key = 3)
	end(ui)
	end(ui)
	end_view(ui)
	frame(&ui.tree, {400, 300})
	return
}

@(private = "file")
gturn_groups :: proc(tr: ^Tree) -> [dynamic]Draw_Group_Push {
	out := make([dynamic]Draw_Group_Push, context.temp_allocator)
	for c in draw_list(tr) do if g, ok := c.(Draw_Group_Push); ok do append(&out, g)
	return out
}

@(private = "file")
gturn_covered :: proc(rects: []Rect, r: Rect) -> bool {
	for d in rects do if d.x <= r.x + 0.01 && d.y <= r.y + 0.01 && d.x + d.w >= r.x + r.w - 0.01 && d.y + d.h >= r.y + r.h - 0.01 do return true
	return false
}

// Turned, it is one group laid on whole at its turn, about its middle; a
// whole turn, or none, is no group at all.
@(test)
a_turned_node_is_one_picture_laid_on_turned :: proc(t: ^testing.T) {
	ui: Ui(Gturn_Msg)
	ui_init(&ui)
	defer ui_destroy(&ui)

	bar, _ := gturn_view(&ui, math.PI / 2)
	gs := gturn_groups(&ui.tree)
	testing.expect_value(t, len(gs), 1)
	if len(gs) != 1 do return
	d := node_get(&ui.tree, bar)
	testing.expectf(t, abs(gs[0].turn - math.PI / 2) < 1e-5 && gs[0].opacity == 1, "at its turn, whole: %v", gs[0])
	testing.expectf(t, abs(gs[0].about.x - (d.abs.x + 100)) < 1e-3 && abs(gs[0].about.y - (d.abs.y + 10)) < 1e-3, "about its middle: %v of %v", gs[0].about, d.abs)

	// about its top-left corner, grown half as big again, and faded: one group still
	gturn_view(&ui, 0, grow = {1.5, 1.5}, about = {-0.5, -0.5}, opacity = 0.5)
	gs = gturn_groups(&ui.tree)
	testing.expect_value(t, len(gs), 1)
	if len(gs) == 1 {
		testing.expectf(t, gs[0].grow == {1.5, 1.5} && abs(gs[0].opacity - 0.5) < 1e-4, "grown and faded as one: %v", gs[0])
		testing.expectf(t, abs(gs[0].about.x - d.abs.x) < 1e-3 && abs(gs[0].about.y - d.abs.y) < 1e-3, "about its corner: %v", gs[0].about)
	}

	for turn in ([]f32{0, 2 * math.PI, -4 * math.PI}) {
		gturn_view(&ui, turn)
		testing.expectf(t, len(gturn_groups(&ui.tree)) == 0, "no group at %v: it stands where it is", turn)
	}
}

// Turned a quarter about its middle, it repaints where it lands and where it
// stood; a part of it that changes repaints where that part lands.
@(test)
a_turned_node_repaints_where_it_lands :: proc(t: ^testing.T) {
	ui: Ui(Gturn_Msg)
	ui_init(&ui)
	defer ui_destroy(&ui)

	bar, _ := gturn_view(&ui, 0)
	take_damage(&ui.tree)
	d := node_get(&ui.tree, bar)
	stood := d.abs
	testing.expect_value(t, stood, Rect{100, 140, 200, 20})
	c := [2]f32{stood.x + stood.w / 2, stood.y + stood.h / 2}
	gturn_view(&ui, math.PI / 2)
	dmg := take_damage(&ui.tree)
	lands := Rect{c.x - 10, c.y - 100, 20, 200} // 20 wide and 200 high, about the same middle
	testing.expectf(t, gturn_covered(dmg, lands), "where it lands: %v in %v", lands, dmg)
	testing.expectf(t, gturn_covered(dmg, stood), "where it stood: %v in %v", stood, dmg)

	// the square at its start, turned a quarter clockwise, is above the middle
	gturn_view(&ui, math.PI / 2, square = {0.1, 0.8, 0.2, 1})
	dmg = take_damage(&ui.tree)
	sq_lands := Rect{c.x - 10, c.y - 100, 20, 20}
	testing.expectf(t, gturn_covered(dmg, sq_lands), "the square repaints where it lands: %v in %v", sq_lands, dmg)
	for r in dmg do testing.expectf(t, r.w <= 24 && r.h <= 24, "nothing but the square: %v", r)
}

// The pointer and the reader find it where it stands, turned or not.
@(test)
a_turned_node_is_found_where_it_stands :: proc(t: ^testing.T) {
	ui: Ui(Gturn_Msg)
	ui_init(&ui)
	defer ui_destroy(&ui)
	bar, sq := gturn_view(&ui, 0)
	before := node_get(&ui.tree, bar).abs
	gturn_view(&ui, math.PI / 2)
	d := node_get(&ui.tree, bar)
	testing.expect_value(t, d.abs, before)
	testing.expect_value(t, hit_test(&ui.tree, {before.x + 10, before.y + 10}), sq)
	testing.expect_value(t, hit_test(&ui.tree, {before.x + 190, before.y + 10}), bar)
}

// The turn reaches the GPU in device pixels, its point scaled with the rect.
@(test)
a_turn_reaches_the_gpu_in_device_pixels :: proc(t: ^testing.T) {
	ui: Ui(Gturn_Msg)
	ui_init(&ui)
	defer ui_destroy(&ui)
	gturn_view(&ui, math.PI / 4, grow = {2, 1})
	gs := gturn_groups(&ui.tree)
	if len(gs) != 1 do return
	cmds := make([dynamic]gpu.Cmd, context.temp_allocator)
	render_prepare(&ui.tree, 2, nil, &cmds)
	begins := 0
	for c in cmds {
		if v, ok := c.(gpu.Group_Begin); ok {
			begins += 1
			testing.expect_value(t, v.about, gs[0].about * 2)
			testing.expect(t, abs(v.turn - math.PI / 4) < 1e-5 && v.grow == {2, 1} && v.opacity == 1, "its turn and grow as they are")
		}
	}
	testing.expect_value(t, begins, 1)
}

}
