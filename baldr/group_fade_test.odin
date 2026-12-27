package baldr

@(require) import "core:testing"
@(require) import "baldr:gpu"

// A node faded as one picture (`Style.fade_as_one`): what it holds is drawn
// as at rest inside a group, and the group is laid on at the whole fade, so a
// label over a photograph never shows the photograph through itself.
when ODIN_TEST || #config(BALDR_TESTS, false) {

@(private = "file")
Gf_Msg :: union { int }

@(private = "file")
GF_BLUE :: Color{0.1, 0.3, 0.8, 1}
@(private = "file")
GF_RED :: Color{0.9, 0.1, 0.1, 1}

// A slide: a blue ground with a red photograph on it and a label on that.
// `around` fades a column the slide sits in; `as_layer` puts the slide in a
// layer of its own inside it.
@(private = "file")
gf_view :: proc(ui: ^Ui(Gf_Msg), opacity: f32, as_one: bool, around: f32 = 1, as_layer := false) -> (slide: Node) {
	set_viewport(&ui.tree, {400, 300})
	begin_view(ui)
	outer := column(ui, padding = .md, key = 1)
	ost := node_get(&ui.tree, outer).style
	ost.opacity = around
	set_style(&ui.tree, outer, ost)
	holder := column(ui, key = 2)
	set_layer(&ui.tree, holder, as_layer)
	slide = column(ui, padding = .lg, bg = GF_BLUE, key = 3)
	st := node_get(&ui.tree, slide).style
	st.opacity = opacity
	st.fade_as_one = as_one
	set_style(&ui.tree, slide, st)
	column(ui, width = 120, height = 80, bg = GF_RED, key = 4)
	text(ui, "Caption", color = {1, 1, 1, 1}, key = 5)
	end(ui)
	end(ui)
	end(ui)
	end(ui)
	end_view(ui)
	frame(&ui.tree, {400, 300})
	return
}

// What the draw list holds: the groups, and the alpha the blue ground, the
// red photograph and the caption were drawn at, and inside how many groups.
@(private = "file")
Gf_Seen :: struct {
	groups:              [dynamic]Draw_Group_Push,
	blue, red, caption:  f32,
	red_depth:           int,
}

@(private = "file")
gf_seen :: proc(tr: ^Tree) -> (s: Gf_Seen) {
	s.groups = make([dynamic]Draw_Group_Push, context.temp_allocator)
	depth := 0
	near :: proc(c, want: Color) -> bool { return abs(c.r - want.r) < 0.01 && abs(c.g - want.g) < 0.01 && abs(c.b - want.b) < 0.01 }
	for c in draw_list(tr) {
		#partial switch v in c {
		case Draw_Group_Push:
			append(&s.groups, v)
			depth += 1
		case Draw_Group_Pop:
			depth -= 1
		case Draw_Rect:
			if near(v.color, GF_BLUE) do s.blue = v.color.a
			if near(v.color, GF_RED) {
				s.red = v.color.a
				s.red_depth = depth
			}
		case Draw_Text:
			if v.str == "Caption" do s.caption = v.color.a
		}
	}
	testing_expect_balanced :: proc(depth: int) -> bool { return depth == 0 }
	assert(testing_expect_balanced(depth))
	return
}

@(test)
a_slide_faded_as_one_is_drawn_whole_and_laid_on_once :: proc(t: ^testing.T) {
	ui: Ui(Gf_Msg)
	ui_init(&ui)
	defer ui_destroy(&ui)

	// Piece by piece, as before: every part at half, the photograph showing
	// through the caption.
	gf_view(&ui, 0.5, false)
	s := gf_seen(&ui.tree)
	testing.expect_value(t, len(s.groups), 0)
	testing.expect(t, abs(s.blue - 0.5) < 0.01 && abs(s.red - 0.5) < 0.01 && abs(s.caption - 0.5) < 0.01, "each part at half")

	// As one: every part whole, inside one group laid on at half.
	slide := gf_view(&ui, 0.5, true)
	s = gf_seen(&ui.tree)
	testing.expect_value(t, len(s.groups), 1)
	if len(s.groups) != 1 do return
	testing.expectf(t, abs(s.groups[0].opacity - 0.5) < 1e-4, "laid on at half: %v", s.groups[0].opacity)
	testing.expect(t, s.blue == 1 && s.red == 1 && s.caption == 1, "each part whole inside it")
	testing.expect_value(t, s.red_depth, 1)
	sd := node_get(&ui.tree, slide)
	g := s.groups[0].rect
	testing.expectf(t, g.x <= sd.abs.x && g.y <= sd.abs.y && g.x + g.w >= sd.abs.x + sd.abs.w && g.y + g.h >= sd.abs.y + sd.abs.h, "the group holds all of the slide: %v around %v", g, sd.abs)

	// At rest it is no group at all: nothing to fade.
	gf_view(&ui, 1, true)
	s = gf_seen(&ui.tree)
	testing.expect_value(t, len(s.groups), 0)
	testing.expect(t, s.red == 1, "drawn as ever")
}

// The fades of what it sits in fade it whole too: in a column at half, a
// slide at half is laid on at a quarter, its parts still whole. The same
// when a layer between them is what carries the fade.
@(test)
a_slide_faded_as_one_takes_the_fades_around_it :: proc(t: ^testing.T) {
	ui: Ui(Gf_Msg)
	ui_init(&ui)
	defer ui_destroy(&ui)
	for as_layer in ([]bool{false, true}) {
		gf_view(&ui, 0.5, true, around = 0.5, as_layer = as_layer)
		s := gf_seen(&ui.tree)
		testing.expectf(t, len(s.groups) == 1, "one group (layer %v)", as_layer)
		if len(s.groups) != 1 do continue
		testing.expectf(t, abs(s.groups[0].opacity - 0.25) < 1e-3, "laid on at a quarter (layer %v): %v", as_layer, s.groups[0].opacity)
		testing.expectf(t, s.red == 1 && s.caption == 1, "its parts whole (layer %v): %v %v", as_layer, s.red, s.caption)
	}
}

// Groups nest as deep as the GPU keeps pictures for; one deeper fades its
// parts piece by piece instead.
@(test)
groups_nested_too_deep_fade_piece_by_piece :: proc(t: ^testing.T) {
	ui: Ui(Gf_Msg)
	ui_init(&ui)
	defer ui_destroy(&ui)
	set_viewport(&ui.tree, {400, 300})
	begin_view(&ui)
	for i in 0 ..< gpu.MAX_GROUPS + 1 {
		n := column(&ui, padding = .sm, key = u64(i + 1))
		st := node_get(&ui.tree, n).style
		st.opacity = 0.9
		st.fade_as_one = true
		set_style(&ui.tree, n, st)
	}
	column(&ui, width = 20, height = 20, bg = GF_RED, key = 99)
	end(&ui)
	for _ in 0 ..< gpu.MAX_GROUPS + 1 do end(&ui)
	end_view(&ui)
	frame(&ui.tree, {400, 300})
	s := gf_seen(&ui.tree)
	testing.expect_value(t, len(s.groups), gpu.MAX_GROUPS)
	testing.expectf(t, abs(s.red - 0.9) < 1e-3, "the innermost fade on the photograph itself: %v", s.red)
	testing.expect_value(t, s.red_depth, gpu.MAX_GROUPS)
}

// The group reaches the GPU in device pixels and clips what it holds.
@(test)
a_group_reaches_the_gpu_in_device_pixels :: proc(t: ^testing.T) {
	ui: Ui(Gf_Msg)
	ui_init(&ui)
	defer ui_destroy(&ui)
	gf_view(&ui, 0.5, true)
	s := gf_seen(&ui.tree)
	if len(s.groups) != 1 do return
	cmds := make([dynamic]gpu.Cmd, context.temp_allocator)
	render_prepare(&ui.tree, 2, nil, &cmds)
	begins, ends := 0, 0
	for c in cmds {
		#partial switch v in c {
		case gpu.Group_Begin:
			begins += 1
			r := s.groups[0].rect
			testing.expect_value(t, v.rect, [4]f32{r.x * 2, r.y * 2, r.w * 2, r.h * 2})
			testing.expect(t, abs(v.opacity - 0.5) < 1e-4, "at its fade")
		case gpu.Group_End:
			ends += 1
		}
	}
	testing.expect(t, begins == 1 && ends == 1, "one group, closed")
}

}
