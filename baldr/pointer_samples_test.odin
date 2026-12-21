package baldr

@(require) import "core:testing"
@(require) import "baldr:platform"

// Test files are part of the package, so everything that imports Baldr
// type-checks them too: they sit behind this `when` so an app does not pay
// for them. ODIN_TEST is set by `odin test`; BALDR_TESTS lets ./build.sh
// check look inside too.
when ODIN_TEST || #config(BALDR_TESTS, false) {

// Every pointer and pen sample for a canvas, once a frame; and a pen that
// works the rest of the window as a pointer does.


@(private = "file")
Ps_Msg :: union { Pointer_Samples, Ps_Click }
@(private = "file")
Ps_Click :: struct {}

@(private = "file")
canvas_pair :: proc(ui: ^Ui(Ps_Msg), hover := false) -> (c, b: Node) {
	begin_view(ui)
	row(ui, padding = f32(20), gap = f32(20))
	c = box(ui, width = 300, height = 200, key = 1)
	pointer_samples(ui, c, proc(e: Ev(Pointer_Samples)) -> Ps_Msg { return e.value }, hover = hover) // as an app does: the slice as given
	b = button(ui, "Tool", Ps_Msg(Ps_Click{}), key = 2)
	end(ui)
	end_view(ui)
	frame(&ui.tree, {700, 300})
	return
}

@(private = "file")
clone_samples :: proc(s: []Pointer_Sample) -> []Pointer_Sample {
	out := make([]Pointer_Sample, len(s), context.temp_allocator)
	copy(out, s)
	return out
}

@(private = "file")
batches :: proc(ui: ^Ui(Ps_Msg)) -> (out: [dynamic]Pointer_Samples) {
	out = make([dynamic]Pointer_Samples, context.temp_allocator)
	for m in ui.msgs do if b, ok := m.(Pointer_Samples); ok do append(&out, b)
	return
}

// A stroke is every sample, in order, with its time and the buttons held,
// from the press through to the release — outside the canvas too — in one
// message a frame.
@(test)
a_canvas_hears_every_sample_of_a_stroke :: proc(t: ^testing.T) {
	ui: Ui(Ps_Msg)
	ui_init(&ui)
	defer ui_destroy(&ui)
	c, _ := canvas_pair(&ui)
	o := node_get(&ui.tree, c).abs
	at :: proc(o: Rect, x, y: f32) -> [2]f32 { return {o.x + x, o.y + y} }

	pointer_move(&ui, at(o, 10, 10))
	mouse_sample(&ui, .Move, .Left, 100, at(o, 10, 10)) // hovering, not asked for: not kept
	pointer_button(&ui, .Left, true, at(o, 10, 10))
	mouse_sample(&ui, .Press, .Left, 101, at(o, 10, 10))
	for i in 1 ..= 5 {
		p := at(o, 10 + f32(i) * 3.25, 10 + f32(i))
		pointer_move(&ui, p)
		mouse_sample(&ui, .Move, .Left, 101 + u32(i), p)
	}
	pointer_move(&ui, at(o, 400, 10)) // out past its edge, still held
	mouse_sample(&ui, .Move, .Left, 107, at(o, 400, 10))
	pointer_button(&ui, .Left, false, at(o, 400, 10))
	mouse_sample(&ui, .Release, .Left, 108, at(o, 400, 10))
	pointer_move(&ui, at(o, 20, 20)) // let go: no more
	mouse_sample(&ui, .Move, .Left, 109, at(o, 20, 20))

	clear(&ui.msgs)
	ui_after_events(&ui, 1)
	// the run loop handles these messages on its next pass, after the frame's
	// temp memory has been freed and used again: the samples must not live there
	free_all(context.temp_allocator)
	junk := make([]u8, 1 << 16, context.temp_allocator)
	for &j in junk do j = 0
	b := batches(&ui)
	testing.expect_value(t, len(b), 1) // one message for the frame
	if len(b) != 1 do return
	s := b[0].samples
	testing.expect_value(t, len(s), 8)
	if len(s) != 8 do return
	testing.expect(t, s[0].kind == .Press && s[0].buttons == {.Left} && s[0].pressure == 1 && s[0].contact, "the press")
	testing.expect_value(t, s[3].pos, [2]f32{19.75, 13}) // sub-pixel, from the canvas' corner
	testing.expect_value(t, s[3].time_ms, f64(104)) // the event's own time
	testing.expect(t, s[6].kind == .Move && s[6].pos.x == 400, "past its edge, still its")
	testing.expect(t, s[7].kind == .Release && s[7].buttons == {} && s[7].pressure == 0, "the release, nothing held")
	testing.expect_value(t, b[0].size, [2]f32{300, 200})

	clear(&ui.msgs)
	ui_after_events(&ui, 2)
	testing.expect_value(t, len(batches(&ui)), 0) // nothing new: no message
}

@(test)
a_canvas_hears_hovering_only_when_asked :: proc(t: ^testing.T) {
	ui: Ui(Ps_Msg)
	ui_init(&ui)
	defer ui_destroy(&ui)
	c, b := canvas_pair(&ui, hover = true)
	o := node_get(&ui.tree, c).abs
	pointer_move(&ui, {o.x + 50, o.y + 50})
	mouse_sample(&ui, .Move, .Left, 10, {o.x + 50, o.y + 50})
	bd := node_get(&ui.tree, b).abs
	pointer_move(&ui, {bd.x + 5, bd.y + 5}) // over the button beside it
	mouse_sample(&ui, .Move, .Left, 11, {bd.x + 5, bd.y + 5})
	clear(&ui.msgs)
	ui_after_events(&ui, 1)
	bs := batches(&ui)
	testing.expect(t, len(bs) == 1 && len(bs[0].samples) == 1 && bs[0].samples[0].pos == {50, 50}, "the hover over it, not beside it")
}

// A pen: its tip presses what it is on, as the left button (the rest of the
// window works with it), and its samples carry pressure, tilt and the tool.
@(test)
a_pen_draws_and_presses :: proc(t: ^testing.T) {
	ui: Ui(Ps_Msg)
	ui_init(&ui)
	defer ui_destroy(&ui)
	c, b := canvas_pair(&ui, hover = true)
	o := node_get(&ui.tree, c).abs
	pen :: proc(ui: ^Ui(Ps_Msg), phase: platform.Pen_Phase, at: [2]f32, pressure: f32, time: u32, tool := platform.Pen_Tool.Pen) {
		pen_event(ui, platform.Ev_Pen{phase = phase, tool = tool, pos = at, pressure = pressure, tilt = {12, -30}, rotation = 5, distance = -1,
			contact = phase == .Down || (phase == .Move && pressure > 0), time_ms = time}, at)
	}
	pen(&ui, .Near, {o.x + 30, o.y + 30}, 0, 1)
	pen(&ui, .Down, {o.x + 30, o.y + 30}, 0.2, 2)
	pen(&ui, .Move, {o.x + 40, o.y + 32}, 0.55, 3)
	pen(&ui, .Up, {o.x + 40, o.y + 32}, 0, 4)
	pen(&ui, .Away, {o.x + 40, o.y + 32}, 0, 5)
	clear(&ui.msgs)
	ui_after_events(&ui, 1)
	bs := batches(&ui)
	if len(bs) != 1 do testing.fail_now(t, "one batch")
	s := bs[0].samples
	testing.expect_value(t, len(s), 5)
	if len(s) == 5 {
		testing.expect(t, s[0].kind == .Enter && s[0].tool == .Pen, "near")
		testing.expect(t, s[2].kind == .Move && s[2].pressure == 0.55 && s[2].tilt == {12, -30} && s[2].rotation == 5 && s[2].contact, "pressure and tilt")
		testing.expect(t, s[3].kind == .Release && s[3].buttons == {}, "the tip up")
		testing.expect(t, s[4].kind == .Leave, "away")
	}

	clear(&ui.msgs) // the pen on a button clicks it
	bd := node_get(&ui.tree, b).abs
	p := [2]f32{bd.x + 5, bd.y + 5}
	pen(&ui, .Near, p, 0, 10)
	pen(&ui, .Down, p, 0.4, 11)
	pen(&ui, .Up, p, 0, 12)
	clicked := false
	for m in ui.msgs do if _, ok := m.(Ps_Click); ok do clicked = true
	testing.expect(t, clicked, "the pen's tip clicks a button")

	pen(&ui, .Near, {o.x + 10, o.y + 10}, 0, 20, tool = .Eraser)
	clear(&ui.msgs)
	ui_after_events(&ui, 2)
	bs = batches(&ui)
	testing.expect(t, len(bs) == 1 && bs[0].samples[len(bs[0].samples) - 1].tool == .Eraser, "the other end: the eraser")
}

@(private = "file")
Under_Msg :: union { Under_Samples, Under_At, Under_Text, Under_Closed, Under_Size }
@(private = "file")
Under_Samples :: struct { got: Pointer_Samples }
@(private = "file")
Under_At      :: struct { at: Pointer_At }
@(private = "file")
Under_Text    :: struct {}
@(private = "file")
Under_Closed  :: struct {}
@(private = "file")
Under_Size    :: struct { size: f32 }

// Under is a canvas with things over it: a document zoomed wider and longer
// than its scroll, typed into round it, or a split's second pane.
@(private = "file")
Under :: struct {
	split, menu, hover: bool,
	target, sc, canvas, anchor: Node,
}

@(private = "file")
under_view :: proc(ui: ^Ui(Under_Msg), u: ^Under) {
	samples :: proc(e: Ev(Pointer_Samples)) -> Under_Msg { return Under_Samples{e.value} }
	begin_view(ui)
	column(ui)
	u.anchor = button(ui, "Menu", Under_Msg(Under_Text{}), key = 9)
	if u.split {
		split(ui, 200, proc(e: Ev(f32)) -> Under_Msg { return Under_Size{e.value} }, width = 480, height = 200, key = 1)
		pane(ui)
		end(ui)
		pane(ui)
		u.canvas = box(ui, flex = 1, key = 3)
		pointer_samples(ui, u.canvas, samples, hover = u.hover)
		end(ui)
		end(ui)
	} else {
		u.target = column(ui, key = 1)
		u.sc = scroll(ui, height = 200, width = 300, content_width = 600, key = 2)
		u.canvas = box(ui, width = 600, height = 800, key = 3)
		pointer_samples(ui, u.canvas, samples, hover = u.hover)
		pointer_track(ui, u.canvas, proc(e: Ev(Pointer_At)) -> Under_Msg { return Under_At{e.value} })
		end(ui)
		end(ui)
		text_target(ui, u.target, "words", 0, 0, on_text = proc(e: Ev(string)) -> Under_Msg { return Under_Text{} }, caret_rect = {5, 5, 0, 12}, label = "Page")
	}
	if popover(ui, u.anchor, u.menu, Under_Msg(Under_Closed{})) {
		text(ui, "One")
		end(ui)
	}
	end(ui)
	end_view(ui)
	frame(&ui.tree, {500, 400})
}

// under_drag presses at `from`, moves to `to` and lets go, as the run loop
// delivers it, and says what the canvas heard.
@(private = "file")
under_drag :: proc(ui: ^Ui(Under_Msg), button: Mouse_Button, from, to: [2]f32) -> (samples: int, held: bool) {
	pointer_move(ui, from)
	mouse_sample(ui, .Move, .Left, 100, from)
	ui_after_events(ui, 0)
	clear(&ui.msgs) // what hovering said on the way
	mouse_button_event(ui, button, true, from, 101)
	track_tick(ui)
	for i in 1 ..= 4 {
		p := from + (to - from) * f32(i) / 4
		pointer_move(ui, p)
		mouse_sample(ui, .Move, .Left, 101 + u32(i), p)
	}
	mouse_button_event(ui, button, false, to, 110)
	ui_after_events(ui, 0)
	for m in ui.msgs {
		#partial switch v in m {
		case Under_Samples: samples += len(v.got.samples)
		case Under_At:      held |= v.at.held
		}
	}
	clear(&ui.msgs)
	return
}

// A press something over the canvas takes is not the canvas's: dragging a
// scroll bar over a document neither moves its caret nor selects in it, and
// the keyboard stays where it was.
@(test)
a_scroll_bars_press_is_not_the_canvas_under_its :: proc(t: ^testing.T) {
	for hover in ([]bool{false, true}) {
		ui: Ui(Under_Msg)
		ui_init(&ui)
		defer ui_destroy(&ui)
		u := Under{hover = hover}
		under_view(&ui, &u)
		set_focus(&ui.tree, u.target, false)
		s := node_get(&ui.tree, u.sc).abs
		for axis in 0 ..< 2 {
			zone, ok := scrollbar_zone(&ui.tree, u.sc, axis)
			testing.expect(t, ok, "it has a bar each way")
			from := [2]f32{zone.x + zone.w / 2, zone.y + zone.h / 2}
			was := scroll_offset(&ui.tree, u.sc)
			n, held := under_drag(&ui, .Left, from, from + ([2]f32{30, 0} if axis == 0 else [2]f32{0, 30}))
			testing.expect(t, scroll_offset(&ui.tree, u.sc)[axis] != was[axis], "the bar scrolls")
			testing.expectf(t, n == 0 && !held, "and the canvas hears none of it: %d samples, held %v", n, held)
			testing.expect_value(t, ui.tree.focus, u.target)
		}
		// beside the bars, the same drag is the canvas's from press to release
		n, held := under_drag(&ui, .Left, {s.x + 50, s.y + 50}, {s.x + 90, s.y + 60})
		testing.expectf(t, n == 6 && held, "a stroke is whole: %d samples, held %v", n, held)
	}
}

// Nor is one that closes a popover, which is swallowed.
@(test)
a_press_that_closes_a_popover_draws_nothing :: proc(t: ^testing.T) {
	for button in ([]Mouse_Button{.Left, .Right}) {
		ui: Ui(Under_Msg)
		ui_init(&ui)
		defer ui_destroy(&ui)
		u := Under{menu = true}
		under_view(&ui, &u)
		s := node_get(&ui.tree, u.sc).abs
		n, held := under_drag(&ui, button, {s.x + 200, s.y + 150}, {s.x + 230, s.y + 150})
		testing.expectf(t, n == 0 && !held, "%v: %d samples, held %v", button, n, held)
		u.menu = false
		under_view(&ui, &u)
		n, held = under_drag(&ui, button, {s.x + 200, s.y + 150}, {s.x + 230, s.y + 150})
		testing.expectf(t, n == 6 && held, "%v: with it gone, a stroke: %d samples, held %v", button, n, held)
	}
}

// Nor one that takes a split's divider, whose reach is over its panes.
@(test)
a_dividers_press_is_not_the_panes :: proc(t: ^testing.T) {
	ui: Ui(Under_Msg)
	ui_init(&ui)
	defer ui_destroy(&ui)
	u := Under{split = true}
	under_view(&ui, &u)
	c := node_get(&ui.tree, u.canvas).abs
	testing.expect(t, split_at(&ui.tree, u.canvas, {c.x + 1, c.y + 50}) != NODE_NONE, "the divider reaches over the canvas")
	n, _ := under_drag(&ui, .Left, {c.x + 1, c.y + 50}, {c.x + 40, c.y + 50})
	testing.expectf(t, n == 0, "%d samples", n)
	n, _ = under_drag(&ui, .Left, {c.x + 60, c.y + 50}, {c.x + 90, c.y + 50})
	testing.expect_value(t, n, 6)
}

// The window's own edge is the desktop's: it takes the pointer with the press,
// and no release comes back to end a stroke begun there.
@(test)
a_press_on_the_windows_edge_begins_no_stroke :: proc(t: ^testing.T) {
	ui: Ui(Under_Msg)
	ui_init(&ui)
	defer ui_destroy(&ui)
	ui.tree.window = {surface = 1, act = proc(user: rawptr, surface: u32, act: platform.Window_Act, edges: platform.Window_Edges, at: [2]f32) -> bool { return true }}
	begin_view(&ui)
	column(&ui)
	window_chrome(&ui, "Drawing")
	end(&ui)
	canvas := box(&ui, flex = 1)
	pointer_samples(&ui, canvas, proc(e: Ev(Pointer_Samples)) -> Under_Msg { return Under_Samples{e.value} })
	end(&ui)
	end_view(&ui)
	frame(&ui.tree, {500, 400})
	mouse_button_event(&ui, .Left, true, {498, 200}, 100) // on the edge, over the canvas
	pointer_leave(&ui)
	ui.pointer.buttons = {}
	pointer_move(&ui, {250, 200}) // back, with nothing held
	mouse_sample(&ui, .Move, .Left, 900, {250, 200})
	samples_tick(&ui)
	testing.expect_value(t, len(ui.msgs), 0)
}

} // when ODIN_TEST