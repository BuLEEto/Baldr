package gpu

// A group faded as one picture, as the batcher turns it into breaks in the
// drawing that both backends follow.

@(require) import "core:math"
@(require) import "core:testing"

when ODIN_TEST || #config(BALDR_TESTS, false) {

@(private = "file")
group_batches :: proc(r: ^Renderer, cmds: []Cmd) {
	build_batches(r, cmds, {400, 300})
}

@(private = "file")
group_free :: proc(r: ^Renderer) {
	delete(r.verts)
	delete(r.batches)
	delete(r.clips)
}

// Drawing turns to the group's picture, clipped to the group, turns back,
// and one quad lays the picture on at the group's opacity, sampled where
// each pixel is.
@(test)
a_group_is_drawn_apart_and_laid_on_once :: proc(t: ^testing.T) {
	r: Renderer
	defer group_free(&r)
	cmds := []Cmd{
		Quad{rect = {0, 0, 400, 300}, color = {1, 1, 1, 1}},
		Group_Begin{rect = {50.5, 40, 100, 60}, opacity = 0.5},
		Quad{rect = {0, 0, 400, 300}, color = {1, 0, 0, 1}}, // the photograph, larger than the group
		Quad{rect = {60, 50, 40, 10}, color = {0, 0, 0, 1}}, // the label on it
		Group_End{},
		Quad{rect = {300, 200, 10, 10}, color = {0, 0, 1, 1}},
	}
	group_batches(&r, cmds)
	kinds := make([dynamic]Batch_Kind, context.temp_allocator)
	for b in r.batches do append(&kinds, b.kind)
	testing.expect_value(t, len(r.batches), 5)
	if len(r.batches) != 5 do return
	testing.expect(t, kinds[0] == .Draw && kinds[1] == .Group_Begin && kinds[2] == .Draw && kinds[3] == .Group_End && kinds[4] == .Draw, "draw, into the group, back, lay it on")
	begin := r.batches[1]
	testing.expect_value(t, begin.level, u8(0))
	testing.expect_value(t, begin.scissor, Scissor{x = 50, y = 40, w = 101, h = 60}) // whole pixels, rounded out
	inside := r.batches[2]
	testing.expect_value(t, inside.scissor, begin.scissor) // what the group draws stays inside it
	testing.expect_value(t, inside.count, u32(12))
	laid := r.batches[4]
	testing.expect_value(t, laid.page, GROUP_PAGE)
	testing.expect_value(t, laid.scissor, Scissor{w = 400, h = 300})
	testing.expect_value(t, laid.count, u32(12)) // the picture's quad, and the blue square after it
	v := r.verts[laid.first]
	testing.expect_value(t, v.kind, KIND_GROUP)
	testing.expect_value(t, v.color[3], f32(0.5))
	for i in laid.first ..< laid.first + 6 {
		w := r.verts[i]
		testing.expectf(t, abs(w.uv.x - w.pos.x / 400) < 1e-6 && abs(w.uv.y - w.pos.y / 300) < 1e-6, "sampled where it lands: %v at %v", w.uv, w.pos)
		testing.expect(t, w.pos.x >= 50 && w.pos.x <= 151 && w.pos.y >= 40 && w.pos.y <= 100, "over the group's pixels alone")
	}
}

// A turned or grown group's picture is laid on with its corners turned and
// grown about its point, each sampling where it was drawn, and every sample
// kept half a pixel inside the area that was cleared.
@(test)
a_turned_group_turns_its_corners_and_samples_where_it_was_drawn :: proc(t: ^testing.T) {
	near :: proc(a, b: [2]f32) -> bool { return abs(a.x - b.x) < 1e-3 && abs(a.y - b.y) < 1e-3 }
	laid :: proc(r: ^Renderer, g: Group_Begin) -> []Vertex {
		clear(&r.verts)
		cmds := []Cmd{g, Quad{rect = {110, 105, 10, 10}, color = {1, 0, 0, 1}}, Group_End{}}
		group_batches(r, cmds)
		for b in r.batches do if b.page == GROUP_PAGE do return r.verts[b.first:][:b.count]
		return nil
	}
	r: Renderer
	defer group_free(&r)
	vs := laid(&r, Group_Begin{rect = {100, 100, 40, 20}, opacity = 1, turn = math.PI / 2, about = {120, 110}})
	testing.expect_value(t, len(vs), 6)
	if len(vs) != 6 do return
	testing.expect(t, near(vs[0].pos, {130, 90}), "the top-left corner, a quarter turn clockwise, is the top-right")
	testing.expect(t, near(vs[1].pos, {130, 130}), "the top-right is the bottom-right")
	testing.expect(t, near(vs[2].pos, {110, 130}), "the bottom-right is the bottom-left")
	testing.expect(t, near(vs[5].pos, {110, 90}), "the bottom-left is the top-left")
	testing.expect(t, near(vs[0].uv, {100.0 / 400, 100.0 / 300}) && near(vs[2].uv, {140.0 / 400, 120.0 / 300}), "sampled where it was drawn")
	inside := vs[0].rect
	testing.expectf(t, abs(inside[0] - 100.5 / 400) < 1e-6 && abs(inside[1] - 100.5 / 300) < 1e-6 && abs(inside[2] - 139.5 / 400) < 1e-6 && abs(inside[3] - 119.5 / 300) < 1e-6, "samples inside the cleared area: %v", inside)

	vs = laid(&r, Group_Begin{rect = {100, 100, 40, 20}, opacity = 1, grow = {1.5, 1.5}, about = {120, 110}})
	if len(vs) == 6 do testing.expect(t, near(vs[0].pos, {90, 95}) && near(vs[2].pos, {150, 125}), "grown half again about its middle")

	vs = laid(&r, Group_Begin{rect = {100, 100, 40, 20}, opacity = 0.5})
	if len(vs) == 6 do testing.expect(t, near(vs[0].pos, {100, 100}) && near(vs[2].pos, {140, 120}), "upright and as it is: where it was drawn")
}

// Four groups nest, each with a picture of its own; a fifth is drawn
// straight through. A group with nothing to show draws nothing inside it.
@(test)
groups_nest_four_deep_and_a_gone_one_draws_nothing :: proc(t: ^testing.T) {
	r: Renderer
	defer group_free(&r)
	cmds := make([dynamic]Cmd, context.temp_allocator)
	for _ in 0 ..< 5 do append(&cmds, Group_Begin{rect = {0, 0, 400, 300}, opacity = 0.8})
	append(&cmds, Quad{rect = {10, 10, 10, 10}, color = {1, 0, 0, 1}})
	for _ in 0 ..< 5 do append(&cmds, Group_End{})
	group_batches(&r, cmds[:])
	begins, ends, levels := 0, 0, 0
	for b in r.batches {
		if b.kind == .Group_Begin { begins += 1; levels = max(levels, int(b.level) + 1) }
		if b.kind == .Group_End do ends += 1
	}
	testing.expect_value(t, begins, MAX_GROUPS)
	testing.expect_value(t, ends, MAX_GROUPS)
	testing.expect_value(t, levels, MAX_GROUPS)

	clear(&r.verts)
	gone := []Cmd{
		Group_Begin{rect = {0, 0, 400, 300}, opacity = 0},
		Quad{rect = {10, 10, 10, 10}, color = {1, 0, 0, 1}},
		Group_End{},
		Quad{rect = {30, 10, 10, 10}, color = {0, 0, 1, 1}},
	}
	group_batches(&r, gone)
	testing.expect_value(t, len(r.verts), 6) // the blue square only
	for b in r.batches do testing.expect(t, b.kind == .Draw, "no picture for a group that does not show")

	// a group left open still lands, so the backends always turn back
	open := []Cmd{Group_Begin{rect = {0, 0, 100, 100}, opacity = 0.5}, Quad{rect = {10, 10, 10, 10}, color = {1, 0, 0, 1}}}
	group_batches(&r, open)
	last := r.batches[len(r.batches) - 1]
	testing.expect(t, last.page == GROUP_PAGE && r.verts[last.first].kind == KIND_GROUP, "laid on at the end")
}

}
