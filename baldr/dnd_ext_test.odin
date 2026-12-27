package baldr

@(require) import "base:runtime"
@(require) import "core:testing"
@(require) import "baldr:platform"

// Test files are part of the package, so everything that imports Baldr
// type-checks them too; behind this `when` an app does not pay for them.
// ODIN_TEST is set by `odin test`; BALDR_TESTS lets ./build.sh check look
// inside too.
when ODIN_TEST || #config(BALDR_TESTS, false) {

@(private = "file")
DndExt_XMsg :: struct { files: []string, kind: string, tag: u64, count: int, action: Drop_Action, at: [2]f32 }

// A fake platform: records what the toolkit asked of it.
@(private = "file")
Fake_Dnd :: struct {
	started:  int,
	items:    int,
	uris:     string,
	accepts:  [dynamic]bool,
	finished: int,
	accepted: bool,
	offer:    string, // what an incoming drag carries
	asked:    int,    // how many times its data was asked for
	icon_size:   [2]i32, // the picture the drag left with
	icon_offset: [2]i32,
}
@(private = "file")
fake_start :: proc(user: rawptr, surface: u32, items: []Clip_Item, serial: u32, icon: Drag_Icon) -> bool {
	f := (^Fake_Dnd)(user)
	f.started += 1
	f.items = len(items)
	f.icon_size, f.icon_offset = icon.size, icon.offset // the pixels are the frame's; the shape is all a fake needs
	for it in items do if it.mime == MIME_URI_LIST do f.uris = string(it.data)
	return serial != 0
}
@(private = "file")
fake_accept :: proc(user: rawptr, accept: bool) { append(&(^Fake_Dnd)(user).accepts, accept) }
@(private = "file")
fake_receive :: proc(user: rawptr, mime: string) -> bool {
	f := (^Fake_Dnd)(user)
	f.asked += 1
	return mime == MIME_URI_LIST
}
@(private = "file")
fake_finish :: proc(user: rawptr, accepted: bool) {
	f := (^Fake_Dnd)(user)
	f.finished += 1
	f.accepted = accepted
}

@(private = "file")
row_files :: proc(user: rawptr, tag: u64, count: int, allocator: runtime.Allocator) -> []string {
	out := make([]string, 1, allocator)
	out[0] = "/home/user/Files/row.txt" if tag == 1 else "/home/user/Files/other.txt"
	return out
}

// A window with a draggable file row and a folder that takes files.
@(private = "file")
files_window :: proc(ui: ^Ui(DndExt_XMsg), accepts := "files", drag_out := false) -> (row_n, folder: Node) {
	set_viewport(&ui.tree, {400, 300})
	begin_view(ui)
	column(ui, gap = .md, padding = .md)
	row_n = row(ui, height = 30, width = 200)
	text(ui, "row.txt")
	end(ui)
	out: Handler(DndExt_XMsg, Drop)
	if drag_out do out = DndExt_XMsg{kind = "out"}
	draggable(ui, row_n, "file", tag = 1, files = row_files, on_drag_out = out)
	folder = row(ui, height = 60, width = 200)
	text(ui, "Pictures")
	end(ui)
	drop_target(ui, folder, proc(e: Ev(Drop)) -> DndExt_XMsg { return DndExt_XMsg{e.value.files, e.value.kind, e.tag, e.value.count, e.value.action, e.value.at} }, accepts = accepts, tag = 7)
	end(ui)
	end_view(ui)
	frame(&ui.tree, {400, 300})
	return
}

@(test)
drop_from_another_app_lands_as_files :: proc(t: ^testing.T) {
	ui: Ui(DndExt_XMsg)
	ui_init(&ui)
	defer ui_destroy(&ui)
	fake := Fake_Dnd{offer = "file:///tmp/a.png\r\nfile:///tmp/b%20c.png\r\n"}
	defer delete(fake.accepts)
	ui.dnd = {user = &fake, surface = 1, start = fake_start, accept = fake_accept, receive = fake_receive, finish = fake_finish}
	_, folder := files_window(&ui)
	fd := node_get(&ui.tree, folder)
	over := [2]f32{fd.abs.x + 10, fd.abs.y + 10}
	away := [2]f32{fd.abs.x + 10, fd.abs.y - 30}

	testing.expect(t, !drag_ext_enter(&ui, away, false), "a drag without files is ignored")
	testing.expect(t, !ui.drag.active)
	testing.expect(t, drag_ext_enter(&ui, away, true), "one with files is taken")
	testing.expect(t, ui.drag.active && ui.drag.external)
	testing.expect_value(t, ui.drag.kind, "files")
	testing.expect_value(t, ui.drag.target, NODE_NONE)
	testing.expect(t, drag_ext_motion(&ui, over))
	testing.expect_value(t, ui.drag.target, folder)
	testing.expect(t, len(fake.accepts) >= 1 && fake.accepts[len(fake.accepts) - 1], "the source hears the folder would take it")
	testing.expect(t, drag_ext_drop(&ui, over))
	testing.expect(t, fake.asked == 1 && ui.drag.receiving && len(ui.msgs) == 0 && fake.finished == 0, "its paths are asked for, and nothing waits for them")
	testing.expect(t, drag_ext_data(&ui, transmute([]u8)fake.offer, true))
	testing.expect_value(t, len(ui.msgs), 1)
	if len(ui.msgs) != 1 do return
	m := ui.msgs[0]
	testing.expect_value(t, m.kind, "files")
	testing.expect_value(t, m.tag, 7)
	testing.expect_value(t, len(m.files), 2)
	testing.expect_value(t, m.files[1], "/tmp/b c.png")
	// Where it landed, inside the target: this path builds its Drop only
	// once the data comes, and must still carry `at`, or an icon view puts
	// the file in its corner. `over` is ten pixels inside the folder.
	testing.expect_value(t, m.at, [2]f32{10, 10})
	testing.expect(t, fake.finished == 1 && fake.accepted, "the platform was told the drop landed")
	testing.expect(t, !ui.drag.active, "and the drag is over")
	testing.expect_value(t, fake.started, 0)
}

@(test)
drop_from_another_app_over_nothing_is_refused :: proc(t: ^testing.T) {
	ui: Ui(DndExt_XMsg)
	ui_init(&ui)
	defer ui_destroy(&ui)
	fake := Fake_Dnd{offer = "file:///tmp/a.png\r\n"}
	defer delete(fake.accepts)
	ui.dnd = {user = &fake, surface = 1, start = fake_start, accept = fake_accept, receive = fake_receive, finish = fake_finish}
	files_window(&ui)
	drag_ext_enter(&ui, {390, 290}, true)
	testing.expect(t, drag_ext_drop(&ui, {390, 290}))
	testing.expect_value(t, len(ui.msgs), 0)
	testing.expect(t, fake.finished == 1 && !fake.accepted)
	testing.expect(t, !ui.drag.active)
}

@(test)
file_drag_leaving_the_window_is_handed_to_the_compositor :: proc(t: ^testing.T) {
	ui: Ui(DndExt_XMsg)
	ui_init(&ui)
	defer ui_destroy(&ui)
	fake: Fake_Dnd
	defer delete(fake.accepts)
	ui.dnd = {user = &fake, surface = 1, start = fake_start, accept = fake_accept, receive = fake_receive, finish = fake_finish}
	row_n, folder := files_window(&ui)
	rd := node_get(&ui.tree, row_n)
	start := [2]f32{rd.abs.x + 20, rd.abs.y + 10}
	ui.pointer.press_serial = 42
	pointer_button(&ui, .Left, true, start)
	pointer_move(&ui, start + {20, 0}) // past the threshold: the drag is up
	testing.expect(t, ui.drag.active && !ui.drag.compositor)
	testing.expect(t, drag_leave_window(&ui), "leaving with files: handed over")
	testing.expect(t, ui.drag.compositor)
	testing.expect_value(t, fake.started, 1)
	testing.expect_value(t, fake.items, 4)
	testing.expect_value(t, fake.uris, "file:///home/user/Files/row.txt\r\n")
	testing.expect(t, !drag_leave_window(&ui), "only once")
	// it comes back over our own folder and drops there: the in-window handler gets it, with the paths
	fd := node_get(&ui.tree, folder)
	over := [2]f32{fd.abs.x + 10, fd.abs.y + 10}
	testing.expect(t, drag_ext_enter(&ui, over, true))
	testing.expect_value(t, ui.drag.target, NODE_NONE) // the folder takes "files", not "file"
	testing.expect(t, drag_ext_drop(&ui, over))
	testing.expect_value(t, len(ui.msgs), 0)
	testing.expect(t, fake.finished == 1 && !fake.accepted)
	testing.expect(t, ui.drag.returning, "over nothing: the ghost springs back")
	testing.expect(t, drag_ext_end(&ui, false), "and the compositor's cancel ends it")
	testing.expect(t, !ui.drag.active)
}

@(test)
file_drag_dropped_elsewhere_ends_on_the_platforms_word :: proc(t: ^testing.T) {
	ui: Ui(DndExt_XMsg)
	ui_init(&ui)
	defer ui_destroy(&ui)
	fake: Fake_Dnd
	defer delete(fake.accepts)
	ui.dnd = {user = &fake, surface = 1, start = fake_start, accept = fake_accept, receive = fake_receive, finish = fake_finish}
	row_n, _ := files_window(&ui)
	rd := node_get(&ui.tree, row_n)
	start := [2]f32{rd.abs.x + 20, rd.abs.y + 10}
	ui.pointer.press_serial = 42
	pointer_button(&ui, .Left, true, start)
	pointer_move(&ui, start + {20, 0})
	pointer_move(&ui, {420, 150}) // past the window's right edge: handed over on the move itself
	testing.expect(t, ui.drag.compositor)
	testing.expect_value(t, fake.started, 1)
	drag_ext_end(&ui, true)
	testing.expect(t, !ui.drag.active, "dropped in another app: over here")
	testing.expect_value(t, len(ui.msgs), 0)
	// without a serial the platform refuses and the drag stays in the window
	pointer_button(&ui, .Left, false, start)
	ui.pointer.press_serial = 0
	pointer_button(&ui, .Left, true, start)
	pointer_move(&ui, start + {20, 0})
	testing.expect(t, ui.drag.active)
	testing.expect(t, !drag_leave_window(&ui))
	testing.expect(t, ui.drag.active && !ui.drag.compositor)
}

// Another app's drop whose data never comes (ok false) lands nowhere, and
// the platform hears it was refused.
@(test)
drop_from_another_app_without_its_data_is_refused :: proc(t: ^testing.T) {
	ui: Ui(DndExt_XMsg)
	ui_init(&ui)
	defer ui_destroy(&ui)
	fake: Fake_Dnd
	defer delete(fake.accepts)
	ui.dnd = {user = &fake, surface = 1, start = fake_start, accept = fake_accept, receive = fake_receive, finish = fake_finish}
	_, folder := files_window(&ui)
	fd := node_get(&ui.tree, folder)
	over := [2]f32{fd.abs.x + 10, fd.abs.y + 10}
	drag_ext_enter(&ui, over, true)
	testing.expect(t, drag_ext_drop(&ui, over))
	testing.expect(t, ui.drag.receiving)
	testing.expect(t, !drag_ext_drop(&ui, over), "released once")
	testing.expect(t, drag_ext_data(&ui, nil, false))
	testing.expect_value(t, len(ui.msgs), 0)
	testing.expect(t, fake.finished == 1 && !fake.accepted, "the platform hears it was refused")
	testing.expect(t, !ui.drag.active)
	testing.expect(t, !drag_ext_data(&ui, nil, true), "nothing waits any more")
}

// A file drag from one window of an app over another of its windows (the
// compositor carries it between them) is taken there as the same drag: its
// kind, tag, count and files, dropped as an in-app Drop with the action the
// modifiers ask for. Nothing is read from a pipe, and the window it left
// ends its drag without on_drag_out, which is for other apps.
@(test)
file_drag_between_two_windows_of_one_app :: proc(t: ^testing.T) {
	a, b: Ui(DndExt_XMsg)
	ui_init(&a)
	defer ui_destroy(&a)
	ui_init(&b)
	defer ui_destroy(&b)
	fa, fb: Fake_Dnd
	defer delete(fa.accepts)
	defer delete(fb.accepts)
	a.dnd = {user = &fa, surface = 1, start = fake_start, accept = fake_accept, receive = fake_receive, finish = fake_finish}
	b.dnd = {user = &fb, surface = 2, start = fake_start, accept = fake_accept, receive = fake_receive, finish = fake_finish}
	row_n, _ := files_window(&a, drag_out = true)
	_, folder := files_window(&b, accepts = "file")
	rd := node_get(&a.tree, row_n)
	start := [2]f32{rd.abs.x + 20, rd.abs.y + 10}
	a.pointer.press_serial = 42
	pointer_button(&a, .Left, true, start)
	pointer_move(&a, start + {20, 0})
	testing.expect(t, drag_leave_window(&a) && a.drag.compositor, "fixture: A's drag went to the compositor")

	fd := node_get(&b.tree, folder)
	over := [2]f32{fd.abs.x + 10, fd.abs.y + 10}
	testing.expect(t, drag_sibling_enter(&b, &a, {390, 290}))
	testing.expect(t, b.drag.active && b.drag.sibling && !b.drag.compositor)
	testing.expect_value(t, b.drag.kind, "file")
	testing.expect_value(t, b.drag.target, NODE_NONE)
	testing.expect(t, drag_ext_leave(&b), "it leaves B again")
	testing.expect(t, !b.drag.active && a.drag.active && a.drag.compositor, "B's view of it ends; A's drag goes on")

	drag_sibling_enter(&b, &a, {390, 290})
	testing.expect(t, drag_ext_motion(&b, over))
	testing.expect_value(t, b.drag.target, folder)
	testing.expect(t, len(fb.accepts) > 0 && fb.accepts[len(fb.accepts) - 1], "the compositor hears B would take it")
	testing.expect(t, drag_ext_drop(&b, over, .Default, {.Alt}, &a))
	testing.expect_value(t, fb.asked, 0) // answered inside the app: no pipe
	testing.expect_value(t, len(b.msgs), 1)
	if len(b.msgs) == 1 {
		m := b.msgs[0]
		testing.expect_value(t, m.kind, "file")
		testing.expect_value(t, m.tag, 7)
		testing.expect_value(t, m.count, 1)
		testing.expect(t, len(m.files) == 1 && m.files[0] == "/home/user/Files/row.txt", "A's own paths")
		testing.expect_value(t, m.action, Drop_Action.Ask) // Alt: Copy here / Move here, as within one window
	}
	testing.expect(t, fb.finished == 1 && fb.accepted, "the compositor hears it landed")
	testing.expect(t, !b.drag.active && !a.drag.active, "both windows' drags are over")
	testing.expect(t, !drag_ext_end(&a, true, .Copy), "the compositor's end then finds nothing to end")
	testing.expect_value(t, len(a.msgs), 0) // A's on_drag_out is for drops in other apps
}

// ---- a drag of the app's own that leaves the window (leaves_window)

@(private = "file")
Dnd_Ext_Tab_Msg :: union { Dnd_Ext_Out, Dnd_Ext_In }
@(private = "file")
Dnd_Ext_Out :: struct { tab: u64, nowhere: bool, desktop: Maybe([2]i32), files: int }
@(private = "file")
Dnd_Ext_In  :: struct { tab, by: u64, action: Drop_Action }

// A strip of two tabs, `first` and the one after it, each dragged and dropped on.
@(private = "file")
tabs_window :: proc(ui: ^Ui(Dnd_Ext_Tab_Msg), first: u64, leaves := true, files: Files_Of = nil) -> (a, b: Node) {
	set_viewport(&ui.tree, {400, 300})
	begin_view(ui)
	column(ui)
	row(ui, gap = .sm, padding = .sm, key = 1)
	out: [2]Node
	for i in 0 ..< 2 {
		id := first + u64(i)
		n := row(ui, width = 100, height = 30, key = id)
		text(ui, "Tab")
		end(ui)
		draggable(ui, n, "tab", tag = id, files = files, leaves_window = leaves,
			on_drag_out = proc(e: Ev(Drop)) -> Dnd_Ext_Tab_Msg { return Dnd_Ext_Out{e.value.tag, e.value.nowhere, e.value.desktop, len(e.value.files)} })
		drop_target(ui, n, proc(e: Ev(Drop)) -> Dnd_Ext_Tab_Msg { return Dnd_Ext_In{e.value.tag, e.tag, e.value.action} },
			accepts = "tab", positions = {.Before, .After}, tag = id)
		out[i] = n
	}
	end(ui)
	end(ui)
	end_view(ui)
	frame(&ui.tree, {400, 300})
	return out[0], out[1]
}

@(private = "file")
middle_of :: proc(ui: ^Ui(Dnd_Ext_Tab_Msg), n: Node) -> [2]f32 {
	d := node_get(&ui.tree, n)
	return {d.abs.x + d.abs.w / 2, d.abs.y + d.abs.h / 2}
}

@(private = "file")
tabs_open :: proc(ui: ^Ui(Dnd_Ext_Tab_Msg), fake: ^Fake_Dnd, surface: u32) {
	ui_init(ui)
	ui.dnd = {user = fake, surface = surface, start = fake_start, accept = fake_accept, receive = fake_receive, finish = fake_finish}
	ui.pointer.press_serial = 42
}

// carried_out presses on `n` and takes it past the window's right edge.
@(private = "file")
carried_out :: proc(ui: ^Ui(Dnd_Ext_Tab_Msg), n: Node) {
	at := middle_of(ui, n)
	pointer_button(ui, .Left, true, at)
	pointer_move(ui, at + {20, 0})
	pointer_move(ui, {440, 150})
}

// With no files it is handed over all the same, under the one form only this
// app knows. Released on nothing, the source hears where;
// cancelled, or let go back over this window, it hears nothing.
@(test)
a_tab_dragged_out_is_let_go_on_the_desktop :: proc(t: ^testing.T) {
	ui: Ui(Dnd_Ext_Tab_Msg)
	fake: Fake_Dnd
	defer delete(fake.accepts)
	tabs_open(&ui, &fake, 1)
	defer ui_destroy(&ui)
	a, b := tabs_window(&ui, 1)
	carried_out(&ui, a)
	testing.expect(t, ui.drag.compositor, "past the edge, the desktop carries it")
	testing.expect(t, fake.started == 1 && fake.items == 1 && fake.uris == "", "one form, and no files")
	testing.expect(t, drag_ext_end(&ui, false, let_go = true, at = [2]i32{900, 400}))
	testing.expect_value(t, len(ui.msgs), 1)
	if len(ui.msgs) == 1 do testing.expect_value(t, ui.msgs[0], Dnd_Ext_Tab_Msg(Dnd_Ext_Out{tab = 1, nowhere = true, desktop = [2]i32{900, 400}}))
	testing.expect(t, !ui.drag.active, "and it is over")
	pointer_button(&ui, .Left, false, {440, 150})
	clear(&ui.msgs)

	a, b = tabs_window(&ui, 1)
	carried_out(&ui, a)
	testing.expect(t, ui.drag.compositor)
	drag_ext_end(&ui, false) // Escape, or a desktop that cannot say
	testing.expect_value(t, len(ui.msgs), 0)
	pointer_button(&ui, .Left, false, {440, 150})

	// Back in over the strip it lands as a reorder, and the desktop is told
	// first that it would: nothing lets a drop land unannounced.
	a, b = tabs_window(&ui, 1)
	carried_out(&ui, a)
	clear(&fake.accepts)
	drag_ext_enter(&ui, {390, 290}, false)
	testing.expect(t, len(fake.accepts) == 1 && !fake.accepts[0], "nothing takes it there")
	drag_ext_motion(&ui, middle_of(&ui, b))
	testing.expect(t, len(fake.accepts) == 2 && fake.accepts[1], "the other tab would")
	testing.expect(t, drag_ext_drop(&ui, middle_of(&ui, b)))
	testing.expect_value(t, len(ui.msgs), 1)
	if len(ui.msgs) == 1 do testing.expect_value(t, ui.msgs[0], Dnd_Ext_Tab_Msg(Dnd_Ext_In{tab = 1, by = 2}))
	drag_ext_end(&ui, true)
	pointer_button(&ui, .Left, false, {440, 150})
	clear(&ui.msgs)

	// The tabs part for it there as they do within the window, so it is over
	// itself when it is let go: the slot it shows in is taken too. Out again,
	// it goes back to its own place.
	a, b = tabs_window(&ui, 1)
	carried_out(&ui, a)
	over := middle_of(&ui, b) + {20, 0}
	drag_ext_enter(&ui, over, false)
	frame(&ui.tree, {400, 300})
	testing.expect(t, ui.drag.previewing && node_first(&ui.tree, node_parent(&ui.tree, a)) == b, "fixture: it shows after the other")
	clear(&fake.accepts)
	drag_ext_motion(&ui, over + {1, 0})
	testing.expect(t, ui.drag.target == NODE_NONE && len(fake.accepts) == 1 && fake.accepts[0], "over itself, in the slot: still taken")
	drag_ext_leave(&ui)
	testing.expect(t, node_first(&ui.tree, node_parent(&ui.tree, a)) == a, "outside again: home")
	drag_ext_enter(&ui, over, false)
	frame(&ui.tree, {400, 300})
	drag_ext_motion(&ui, over + {1, 0})
	testing.expect(t, drag_ext_drop(&ui, over + {1, 0}))
	testing.expect_value(t, len(ui.msgs), 1)
	if len(ui.msgs) == 1 do testing.expect_value(t, ui.msgs[0], Dnd_Ext_Tab_Msg(Dnd_Ext_In{tab = 1, by = 2}))
}

// Another window of the app takes it as the drag it is, and the window it
// came from is not told it went nowhere.
@(test)
a_tab_dragged_to_another_windows_strip :: proc(t: ^testing.T) {
	a, b: Ui(Dnd_Ext_Tab_Msg)
	fa, fb: Fake_Dnd
	defer delete(fa.accepts)
	defer delete(fb.accepts)
	tabs_open(&a, &fa, 1)
	defer ui_destroy(&a)
	tabs_open(&b, &fb, 2)
	defer ui_destroy(&b)
	tab, _ := tabs_window(&a, 1)
	other, _ := tabs_window(&b, 11)
	carried_out(&a, tab)
	testing.expect(t, a.drag.compositor, "fixture: it left the first window")
	testing.expect(t, drag_sibling_enter(&b, &a, {390, 290}))
	testing.expect(t, drag_ext_motion(&b, middle_of(&b, other)))
	testing.expect(t, drag_ext_drop(&b, middle_of(&b, other), from = &a))
	testing.expect_value(t, len(b.msgs), 1)
	if len(b.msgs) == 1 do testing.expect_value(t, b.msgs[0], Dnd_Ext_Tab_Msg(Dnd_Ext_In{tab = 1, by = 11}))
	testing.expect(t, fb.finished == 1 && fb.accepted)
	drag_ext_end(&a, true)
	testing.expect_value(t, len(a.msgs), 0)
}

// Asked while the platform carries it, with no event seen and no frame drawn,
// a window answers from its last layout as drag_ext_motion would, the window
// it left and another of the app's alike, and asking changes nothing.
@(test)
a_carried_tab_is_answered_from_the_last_layout :: proc(t: ^testing.T) {
	a, b: Ui(Dnd_Ext_Tab_Msg)
	fa, fb: Fake_Dnd
	defer delete(fa.accepts)
	defer delete(fb.accepts)
	tabs_open(&a, &fa, 1)
	defer ui_destroy(&a)
	tabs_open(&b, &fb, 2)
	defer ui_destroy(&b)
	tab, next := tabs_window(&a, 1)
	other, _ := tabs_window(&b, 11)
	testing.expect(t, !drag_carried_takes(&b, &a, middle_of(&b, other)), "nothing is out yet")
	carried_out(&a, tab)
	testing.expect(t, a.drag.compositor, "fixture: it left the first window")
	target, accepted := a.drag.target, len(fa.accepts)
	testing.expect(t, drag_carried_takes(&a, &a, middle_of(&a, next)), "the other tab of its own window")
	testing.expect(t, !drag_carried_takes(&a, &a, middle_of(&a, tab)), "not its own place")
	testing.expect(t, !drag_carried_takes(&a, &a, {390, 290}), "not empty space")
	testing.expect(t, drag_carried_takes(&b, &a, middle_of(&b, other)), "a tab of another window")
	testing.expect(t, !drag_carried_takes(&b, &a, {390, 290}), "not that window's empty space")
	testing.expect(t, a.drag.target == target && len(fa.accepts) == accepted && len(fb.accepts) == 0 && !b.drag.active, "and nothing changed")
}

// While the platform carries a drag of ours with the loop waiting in pump,
// each event is handled where it arrives: back over its own strip the tabs
// part at once, and leaving puts them back. Inside a turn it is answered and
// left for the queue, with nothing changed.
@(test)
a_carried_tab_parts_its_strip_from_inside_the_carry :: proc(t: ^testing.T) {
	rt: Runtime(int, Dnd_Ext_Tab_Msg)
	defer delete(rt.ctxs)
	c := new(Surface_Ctx(Dnd_Ext_Tab_Msg))
	defer free(c)
	fake: Fake_Dnd
	defer delete(fake.accepts)
	tabs_open(&c.ui, &fake, 1)
	defer ui_destroy(&c.ui)
	c.surf = 1
	append(&rt.ctxs, c)
	tab, next := tabs_window(&c.ui, 1)
	carried_out(&c.ui, tab)
	testing.expect(t, c.ui.drag.compositor, "fixture: it left the window")
	after := middle_of(&c.ui, next) + {30, 0}

	handled, takes := own_drag_carry(&rt, platform.Ev_Drag_Enter{surface = 1, pos = after, own = true})
	testing.expect(t, !handled && takes, "inside a turn: answered, and left for the queue")
	testing.expect(t, !c.ui.drag.previewing && node_get(&c.ui.tree, tab).next == next, "…with nothing changed")

	rt.pumping = true
	handled, takes = own_drag_carry(&rt, platform.Ev_Drag_Enter{surface = 1, pos = after, own = true})
	testing.expect(t, handled && takes, "waiting in pump: handled there")
	handled, takes = own_drag_carry(&rt, platform.Ev_Drag_Motion{surface = 1, pos = after + {5, 0}})
	testing.expect(t, handled && takes)
	testing.expect(t, c.ui.drag.previewing && node_get(&c.ui.tree, next).next == tab, "the strip parted: the tab shows after its neighbour")
	testing.expect(t, rt.pumping, "and the loop is still waiting")

	handled, takes = own_drag_carry(&rt, platform.Ev_Drag_Leave{surface = 1})
	testing.expect(t, handled && !takes)
	testing.expect(t, !c.ui.drag.previewing && node_get(&c.ui.tree, tab).next == next, "out again, the tab is back in its place")
	testing.expect(t, c.ui.drag.active, "…and still carried")
	drag_ext_end(&c.ui, false)
}

// Without leaves_window a drag with no files stays in the window, released
// outside it or not. With files as well, letting go on nothing says so and
// names no files: they went nowhere. A source of files alone hears only of
// a drop, as it always has.
@(test)
only_a_source_that_leaves_hears_nowhere :: proc(t: ^testing.T) {
	ui: Ui(Dnd_Ext_Tab_Msg)
	fake: Fake_Dnd
	defer delete(fake.accepts)
	tabs_open(&ui, &fake, 1)
	defer ui_destroy(&ui)
	a, _ := tabs_window(&ui, 1, leaves = false)
	carried_out(&ui, a)
	testing.expect(t, ui.drag.active && !ui.drag.compositor && fake.started == 0)
	pointer_button(&ui, .Left, false, {440, 150})
	testing.expect_value(t, len(ui.msgs), 0)
	drag_end(&ui)

	a, _ = tabs_window(&ui, 1, leaves = false, files = row_files)
	carried_out(&ui, a)
	testing.expect(t, ui.drag.compositor && fake.items == 4)
	drag_ext_end(&ui, false, let_go = true)
	testing.expect_value(t, len(ui.msgs), 0)
	pointer_button(&ui, .Left, false, {440, 150})

	a, _ = tabs_window(&ui, 1, files = row_files)
	carried_out(&ui, a)
	testing.expect(t, ui.drag.compositor && fake.items == 5, "its files, and the form that is only ours")
	drag_ext_end(&ui, false, let_go = true)
	testing.expect_value(t, len(ui.msgs), 1)
	if len(ui.msgs) == 1 do testing.expect_value(t, ui.msgs[0], Dnd_Ext_Tab_Msg(Dnd_Ext_Out{tab = 1, nowhere = true}))
}

// A platform that does not carry drags is asked once, not on every move, and
// the release outside the window is heard here. Before it leaves, the tab has
// been along the strip: the place it last had there is not where it lands.
@(test)
where_drags_are_not_carried_a_release_outside_is_nowhere :: proc(t: ^testing.T) {
	ui: Ui(Dnd_Ext_Tab_Msg)
	fake: Fake_Dnd
	defer delete(fake.accepts)
	tabs_open(&ui, &fake, 1)
	defer ui_destroy(&ui)
	ui.pointer.press_serial = 0 // the fake refuses it
	a, b := tabs_window(&ui, 1)
	at := middle_of(&ui, a)
	pointer_button(&ui, .Left, true, at)
	pointer_move(&ui, at + {20, 0})
	over := middle_of(&ui, b)
	pointer_move(&ui, over + {20, 0})
	testing.expect(t, ui.drag.previewing, "fixture: it has been along the strip")
	pointer_move(&ui, {440, 150})
	pointer_move(&ui, {450, 160})
	testing.expect_value(t, fake.started, 1)
	testing.expect(t, ui.drag.active && !ui.drag.compositor)
	pointer_button(&ui, .Left, false, {450, 160})
	testing.expect_value(t, len(ui.msgs), 1)
	if len(ui.msgs) == 1 do testing.expect_value(t, ui.msgs[0], Dnd_Ext_Tab_Msg(Dnd_Ext_Out{tab = 1, nowhere = true}))
	testing.expect(t, !ui.drag.active)
}

// Items that reorder inside a container that takes the same drops: over the
// faded item in the slot it proposes, letting go lands it there, not in the
// container.
@(test)
a_reorder_inside_a_container_that_takes_drops :: proc(t: ^testing.T) {
	ui: Ui(Dnd_Ext_Tab_Msg)
	fake: Fake_Dnd
	defer delete(fake.accepts)
	tabs_open(&ui, &fake, 1)
	defer ui_destroy(&ui)
	a, b := tabs_window(&ui, 1)
	strip := node_parent(&ui.tree, a)
	drop_target(&ui, strip, proc(e: Ev(Drop)) -> Dnd_Ext_Tab_Msg { return Dnd_Ext_In{e.value.tag, 99, e.value.action} }, accepts = "tab")
	at, over := middle_of(&ui, a), middle_of(&ui, b) + {20, 0}
	pointer_button(&ui, .Left, true, at)
	pointer_move(&ui, at + {20, 0})
	pointer_move(&ui, over)
	frame(&ui.tree, {400, 300}) // the item has slid under the pointer
	testing.expect(t, ui.drag.previewing && drag_source_of(&ui, hit_test(&ui.tree, over)) == a, "fixture: over the item itself")
	pointer_move(&ui, over + {1, 0})
	testing.expect(t, ui.drag.previewing, "it stays in the slot")
	pointer_button(&ui, .Left, false, over + {1, 0})
	testing.expect_value(t, len(ui.msgs), 1)
	if len(ui.msgs) == 1 do testing.expect_value(t, ui.msgs[0], Dnd_Ext_Tab_Msg(Dnd_Ext_In{tab = 1, by = 2}))
}

} // when ODIN_TEST