package gpu

// A group faded as one picture, as the batcher turns it into breaks in the
// drawing that both backends follow.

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
