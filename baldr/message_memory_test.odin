package baldr

@(require) import "base:runtime"
@(require) import "core:strings"
@(require) import "core:testing"
@(require) import "baldr:platform"

// Test files are part of the package, so everything that imports Baldr
// type-checks them too; behind this `when` an app does not pay for them.
// ODIN_TEST is set by `odin test`; BALDR_TESTS lets ./build.sh check look
// inside too.
when ODIN_TEST || #config(BALDR_TESTS, false) {

// What a message points into is there until update has read it: text, files,
// pointer samples. Each test runs whole turns in the run loop's order
// (events, update, the ticks, the view, the temp memory freed) on memory
// that is overwritten the moment it is freed, so a stale read cannot pass
// for a good one.

// Mm_Poison is an allocator whose freed memory is filled with 0xDD and kept
// aside until the test ends.
@(private = "file")
Mm_Poison :: struct {
	live: map[rawptr]int,
	dead: [dynamic]rawptr,
}

@(private = "file")
mm_kill :: proc(p: ^Mm_Poison, ptr: rawptr) {
	size, has := p.live[ptr]
	if !has do return
	for &b in ([^]u8)(ptr)[:size] do b = 0xDD
	delete_key(&p.live, ptr)
	append(&p.dead, ptr)
}

@(private = "file")
mm_poison_proc :: proc(data: rawptr, mode: runtime.Allocator_Mode, size, alignment: int, old: rawptr, old_size: int, loc := #caller_location) -> ([]byte, runtime.Allocator_Error) {
	p := (^Mm_Poison)(data)
	heap := runtime.heap_allocator()
	switch mode {
	case .Alloc, .Alloc_Non_Zeroed:
		if size <= 0 do return nil, nil
		b, err := runtime.mem_alloc(size, alignment, heap)
		if err == nil do p.live[raw_data(b)] = size
		return b, err
	case .Free:
		mm_kill(p, old)
	case .Free_All:
		all := make([dynamic]rawptr, heap)
		defer delete(all)
		for ptr in p.live do append(&all, ptr)
		for ptr in all do mm_kill(p, ptr)
	case .Resize, .Resize_Non_Zeroed:
		if size <= 0 {
			mm_kill(p, old)
			return nil, nil
		}
		b, err := runtime.mem_alloc(size, alignment, heap)
		if err != nil do return nil, err
		p.live[raw_data(b)] = size
		if old != nil {
			runtime.mem_copy(raw_data(b), old, min(p.live[old], size))
			mm_kill(p, old)
		}
		return b, nil
	case .Query_Features, .Query_Info:
		return nil, .Mode_Not_Implemented
	}
	return nil, nil
}

@(private = "file")
mm_poison_init :: proc(p: ^Mm_Poison) -> runtime.Allocator {
	heap := runtime.heap_allocator()
	p.live, p.dead = make(map[rawptr]int, heap), make([dynamic]rawptr, heap)
	return {procedure = mm_poison_proc, data = p}
}

@(private = "file")
mm_poison_free :: proc(p: ^Mm_Poison) {
	heap := runtime.heap_allocator()
	for ptr in p.live do free(ptr, heap)
	for ptr in p.dead do free(ptr, heap)
	delete(p.live)
	delete(p.dead)
}

@(private = "file")
Mm_Msg :: union { Mm_Text, Mm_Samples, Mm_Go, Mm_Paste, Mm_Link }
@(private = "file")
Mm_Text    :: struct { text: string } // an app keeping what its handler was given, and reading it in update
@(private = "file")
Mm_Samples :: struct { s: []Pointer_Sample }
@(private = "file")
Mm_Go      :: struct {} // the view turns to another page, without what was on this one
@(private = "file")
Mm_Paste   :: struct {}
@(private = "file")
Mm_Link    :: struct {}

@(private = "file")
Mm_Page :: enum { Samples, Cell, Icon, Field, Password, Drag, Plain }

@(private = "file")
Mm_State :: struct {
	page:  Mm_Page,
	heard: [dynamic]string, // what update read, copied as it was read
	at:    [dynamic][2]f32,
	sel:   Selection,
}

@(private = "file")
Mm_Fx :: struct {
	app, temp: Mm_Poison,
	rt:        Runtime(Mm_State, Mm_Msg),
	backend:   platform.Backend,
	c:         ^Surface_Ctx(Mm_Msg),
	now:       f64,
	node:      Node, // what the page is about
}

@(private = "file")
mm_update :: proc(s: ^Mm_State, m: Mm_Msg) -> Cmd(Mm_Msg) {
	heap := runtime.heap_allocator()
	say := proc(e: Ev(Pasted)) -> Mm_Msg { return Mm_Text{e.value.text} }
	switch v in m {
	case Mm_Text:    append(&s.heard, strings.clone(v.text, heap))
	case Mm_Samples: for p in v.s do append(&s.at, p.pos)
	case Mm_Go:      s.page = .Plain
	case Mm_Paste:   return paste(Mm_Msg, say)
	case Mm_Link:    return open_url(Mm_Msg, "file:///not/a/link", proc(e: Ev(Url_Opened)) -> Mm_Msg { return Mm_Text{e.value.url} })
	}
	return {}
}

@(private = "file")
mm_text :: proc(e: Ev(string)) -> Mm_Msg { return Mm_Text{e.value} }

@(private = "file")
mm_view :: proc(fx: ^Mm_Fx) {
	ui := &fx.c.ui
	begin_view(ui)
	column(ui, gap = .md, padding = .md, flex = 1)
	button(ui, "Elsewhere", Mm_Msg(Mm_Go{}), key = 99)
	switch fx.rt.state.page {
	case .Samples:
		fx.node = box(ui, width = 200, height = 100, key = 1)
		pointer_samples(ui, fx.node, proc(e: Ev(Pointer_Samples)) -> Mm_Msg { return Mm_Samples{e.value.samples} }, hover = true)
	case .Cell:
		first, last := table(ui, []Column{{title = "Name"}}, 1, &fx.rt.state.sel, label = "Files", key = 2)
		for i in first ..< last {
			table_row(ui, i)
			cell_edit(ui, "Report-final.txt", mm_text)
			end(ui)
		}
		end(ui)
	case .Icon:
		first, last := icon_view(ui, 1, &fx.rt.state.sel, label = "Files", key = 3)
		for i in first ..< last do icon_item(ui, i, .File, "Report-final.txt", on_submit = mm_text)
		end(ui)
	case .Field:
		fx.node = text_input(ui, nil, initial = "", on_change = mm_text, label = "Name", key = 4)
	case .Password:
		fx.node = text_input(ui, nil, initial = "", on_change = mm_text, password = true, label = "Password", key = 7)
	case .Drag:
		fx.node = row(ui, width = 100, height = 30, key = 5)
		text(ui, "Tab")
		end(ui)
		draggable(ui, fx.node, "a kind of its own", tag = 1)
		over := row(ui, width = 200, height = 60, key = 6)
		end(ui)
		drop_target(ui, over, Mm_Msg(Mm_Go{}), on_over = proc(e: Ev(Drag_Over)) -> Mm_Msg { return Mm_Text{e.value.kind} })
		drag_rest(ui, over, proc(e: Ev(Drag_Rest)) -> Mm_Msg { return Mm_Text{e.value.kind} })
	case .Plain:
	}
	end(ui)
	end_view(ui)
	frame(&ui.tree, {600, 400})
}

@(private = "file")
mm_open :: proc(fx: ^Mm_Fx, page: Mm_Page) {
	heap := runtime.heap_allocator()
	app := mm_poison_init(&fx.app)
	fx.rt.state = {page = page, heard = make([dynamic]string, heap), at = make([dynamic][2]f32, heap), sel = selection_make(multi = true)}
	fx.rt.app.update = mm_update
	fx.rt.msgs = make([dynamic]Mm_Msg, heap)
	fx.rt.ctxs = make([dynamic]^Surface_Ctx(Mm_Msg), heap)
	fx.rt.backend = &fx.backend
	fx.backend.clipboard_get = proc(b: ^platform.Backend, allocator := context.allocator) -> (string, bool) {
		return strings.clone("from the clipboard", allocator), true
	}
	fx.c = new(Surface_Ctx(Mm_Msg), heap)
	ui_init(&fx.c.ui, app)
	set_viewport(&fx.c.ui.tree, {600, 400})
	append(&fx.rt.ctxs, fx.c)
	for _ in 0 ..< 2 do mm_view(fx) // twice: an icon view learns its width from the first
	clear(&fx.c.ui.msgs)
}

@(private = "file")
mm_close :: proc(fx: ^Mm_Fx) {
	heap := runtime.heap_allocator()
	ui_destroy(&fx.c.ui)
	free(fx.c, heap)
	delete(fx.rt.ctxs)
	delete(fx.rt.msgs)
	for h in fx.rt.state.heard do delete(h, heap)
	delete(fx.rt.state.heard)
	delete(fx.rt.state.at)
	selection_destroy(&fx.rt.state.sel)
	mm_poison_free(&fx.app)
}

// mm_turn is one pass of the run loop, after its events.
@(private = "file")
mm_turn :: proc(fx: ^Mm_Fx) {
	fx.now += 16
	dispatch_msgs(&fx.rt)
	fx.c.ui.tree.now_ms = fx.now
	ui_after_events(&fx.c.ui, fx.now)
	mm_view(fx)
	free_all(context.temp_allocator)
}

@(private = "file")
mm_mid :: proc(fx: ^Mm_Fx, n: Node) -> [2]f32 {
	d := node_get(&fx.c.ui.tree, n)
	return {d.abs.x + d.abs.w / 2, d.abs.y + d.abs.h / 2}
}

// The pointer moves over a canvas in the turn that takes the canvas away.
@(test)
pointer_samples_outlive_the_node_they_were_over :: proc(t: ^testing.T) {
	fx: Mm_Fx
	context.temp_allocator = mm_poison_init(&fx.temp)
	defer mm_poison_free(&fx.temp)
	mm_open(&fx, .Samples)
	defer mm_close(&fx)
	ui := &fx.c.ui
	at := mm_mid(&fx, fx.node)
	pointer_move(ui, at)
	mouse_sample(ui, .Move, .Left, 10, at)
	append(&ui.msgs, Mm_Msg(Mm_Go{}))
	mm_turn(&fx)
	mm_turn(&fx)
	testing.expect_value(t, len(fx.rt.state.at), 1)
	if len(fx.rt.state.at) == 1 do testing.expect_value(t, fx.rt.state.at[0], [2]f32{100, 50})
}

// A rename is committed by clicking somewhere that turns the page, so the
// editor it was typed in is gone by the time the app hears the name.
@(test)
a_rename_left_for_another_page_keeps_its_name :: proc(t: ^testing.T) {
	for page in ([]Mm_Page{.Cell, .Icon}) {
		fx: Mm_Fx
		context.temp_allocator = mm_poison_init(&fx.temp)
		defer mm_poison_free(&fx.temp)
		mm_open(&fx, page)
		defer mm_close(&fx)
		ui := &fx.c.ui
		testing.expect(t, text_event(ui, "Notes") || text_area_text(ui, "Notes"), "fixture: typed over the name")
		set_focus(&ui.tree, ui.root, false)
		ui.tree.focus = NODE_NONE // clicked away
		append(&ui.msgs, Mm_Msg(Mm_Go{}))
		mm_turn(&fx)
		mm_turn(&fx)
		testing.expectf(t, len(fx.rt.state.heard) == 1, "%v: heard %v", page, fx.rt.state.heard[:])
		if len(fx.rt.state.heard) == 1 do testing.expect_value(t, fx.rt.state.heard[0], "Notes.txt")
	}
}

// Typing faster than the turns: several changes reach update together, each
// with the text as it was then, though the field has moved its buffer since.
@(test)
each_change_in_one_turn_keeps_its_own_text :: proc(t: ^testing.T) {
	fx: Mm_Fx
	context.temp_allocator = mm_poison_init(&fx.temp)
	defer mm_poison_free(&fx.temp)
	mm_open(&fx, .Field)
	defer mm_close(&fx)
	ui := &fx.c.ui
	set_focus(&ui.tree, fx.node, true)
	for _ in 0 ..< 40 do testing.expect(t, text_event(ui, "ab"), "fixture: typed")
	key_event(ui, .Backspace, true, {})
	text_event(ui, "Z")
	mm_turn(&fx)
	testing.expect_value(t, len(fx.rt.state.heard), 42)
	if len(fx.rt.state.heard) != 42 do return
	for h, i in fx.rt.state.heard[:40] do testing.expect_value(t, h, strings.repeat("ab", i + 1, context.temp_allocator))
	testing.expect(t, strings.has_suffix(fx.rt.state.heard[40], "aba"), "the backspace's own text, not what was typed over it")
	testing.expect(t, strings.has_suffix(fx.rt.state.heard[41], "abaZ"))
}

// A password's copy in a message is wiped once update has read it: the block
// it was in is used again, not freed, so it would stay there to be found.
@(test)
a_password_does_not_stay_in_message_memory :: proc(t: ^testing.T) {
	fx: Mm_Fx
	context.temp_allocator = mm_poison_init(&fx.temp)
	defer mm_poison_free(&fx.temp)
	mm_open(&fx, .Password)
	defer mm_close(&fx)
	ui := &fx.c.ui
	set_focus(&ui.tree, fx.node, true)
	testing.expect(t, text_event(ui, "hunter2"), "fixture: typed")
	sent: string
	for m in ui.msgs do if v, is_text := m.(Mm_Text); is_text do sent = v.text
	testing.expect_value(t, sent, "hunter2")
	mm_turn(&fx)
	testing.expect(t, len(fx.rt.state.heard) == 1 && fx.rt.state.heard[0] == "hunter2", "update read it")
	for b in transmute([]u8)sent do testing.expect_value(t, b, 0)
}

// A drag that rests on something, and one that leaves it, are heard by kind
// though the drag is over by then.
@(test)
a_drags_kind_outlives_the_drag :: proc(t: ^testing.T) {
	fx: Mm_Fx
	context.temp_allocator = mm_poison_init(&fx.temp)
	defer mm_poison_free(&fx.temp)
	mm_open(&fx, .Drag)
	defer mm_close(&fx)
	ui := &fx.c.ui
	from := mm_mid(&fx, fx.node)
	pointer_button(ui, .Left, true, from)
	pointer_move(ui, from + {20, 0})
	pointer_move(ui, from + {0, 60})
	testing.expect(t, ui.drag.active && ui.drag.target != NODE_NONE, "fixture: carried over the target")
	mm_turn(&fx)
	fx.now += DRAG_REST_MS * 2
	mm_turn(&fx) // it has stood still: told at the end of the turn
	key_event(ui, .Escape, true, {})
	drag_end(ui)
	mm_turn(&fx)
	testing.expectf(t, len(fx.rt.state.heard) >= 3, "over, rested, left: heard %v", fx.rt.state.heard[:])
	for h in fx.rt.state.heard do testing.expect_value(t, h, "a kind of its own")
}

// Commands returned for a widget's message answer in the next turn, after
// this one's temp memory has gone.
@(test)
a_commands_answer_outlives_the_turn_it_was_asked_in :: proc(t: ^testing.T) {
	fx: Mm_Fx
	context.temp_allocator = mm_poison_init(&fx.temp)
	defer mm_poison_free(&fx.temp)
	mm_open(&fx, .Plain)
	defer mm_close(&fx)
	append(&fx.c.ui.msgs, Mm_Msg(Mm_Paste{}), Mm_Msg(Mm_Link{}))
	mm_turn(&fx)
	mm_turn(&fx)
	testing.expect_value(t, len(fx.rt.state.heard), 2)
	if len(fx.rt.state.heard) != 2 do return
	testing.expect_value(t, fx.rt.state.heard[0], "from the clipboard")
	testing.expect_value(t, fx.rt.state.heard[1], "file:///not/a/link")
}

} // when ODIN_TEST
