package main

// Tabs that leave their window. Drag one along the strip to reorder it, onto
// another window's strip to move it there, or out to the desktop for a
// window of its own. A middle-click closes one.
//
// `leaves_window` is what lets the drag out: another window of the app takes
// it with an ordinary `drop_target`, and let go on nothing it comes back as
// `on_drag_out`, with where that was on desktops that say. Every window is
// built by the same view and sends the same messages, so `update` asks
// `message_surface` which one it is hearing from. "Move to New Window" is
// the same thing without a pointer.
//
//	./build.sh example 39_tear_off run

import "core:fmt"
import "core:strings"
import "baldr:baldr"

Tab :: struct {
	id, window: u64,
	name:       string,
}

Window :: struct {
	id, front: u64, // the tab it shows
	at:        Maybe([2]i32),
}

State :: struct {
	tabs:    [dynamic]Tab, // every window's, in strip order
	windows: [dynamic]Window,
	last_id: u64,
}

Msg :: union { New_Tab, Show, Close_Tab, Put_Beside, Put_Last, Move_Out, Close_Window }
New_Tab      :: struct {}
Show         :: struct { tab: u64 }
Close_Tab    :: struct { tab: u64 }
Put_Beside   :: struct { tab, by: u64, before: bool }
Put_Last     :: struct { tab: u64 }
Move_Out     :: struct { tab: u64, at: Maybe([2]i32) }
Close_Window :: struct {}

NAMES := [?]string{"Alder", "Birch", "Cedar", "Damson", "Elm", "Fir", "Gorse", "Hazel"}

init :: proc() -> State {
	s: State
	w := window_open(&s, nil)
	for _ in 0 ..< 3 do tab_open(&s, w)
	window_of(&s, w).front = s.tabs[0].id
	return s
}

next_id :: proc(s: ^State) -> u64 {
	s.last_id += 1
	return s.last_id
}

window_open :: proc(s: ^State, at: Maybe([2]i32)) -> u64 {
	append(&s.windows, Window{id = next_id(s), at = at})
	return s.windows[len(s.windows) - 1].id
}

window_of :: proc(s: ^State, id: u64) -> ^Window {
	for &w in s.windows do if w.id == id do return &w
	return nil
}

tab_open :: proc(s: ^State, window: u64) {
	id := next_id(s)
	append(&s.tabs, Tab{id = id, window = window, name = NAMES[int(id) % len(NAMES)]})
	window_of(s, window).front = id
}

tab_index :: proc(s: ^State, id: u64) -> int {
	for t, i in s.tabs do if t.id == id do return i
	return -1
}

tab_count :: proc(s: ^State, window: u64) -> (n: int) {
	for t in s.tabs do if t.window == window do n += 1
	return
}

// tab_move takes a tab to `window`, in front there, at `to` in the strip.
tab_move :: proc(s: ^State, id, window: u64, to: int) {
	from := tab_index(s, id)
	if from < 0 do return
	t := s.tabs[from]
	t.window = window
	ordered_remove(&s.tabs, from)
	inject_at(&s.tabs, to - 1 if to > from else to, t)
	window_of(s, window).front = id
}

// tidy closes the windows left with no tabs, and shows another tab where the
// one in front has gone.
tidy :: proc(s: ^State) {
	#reverse for &w, i in s.windows {
		if tab_count(s, w.id) == 0 {
			ordered_remove(&s.windows, i)
			continue
		}
		front := tab_index(s, w.front)
		if front >= 0 && s.tabs[front].window == w.id do continue
		for t in s.tabs do if t.window == w.id do w.front = t.id
	}
}

update :: proc(s: ^State, m: Msg) -> baldr.Cmd(Msg) {
	here, _ := baldr.message_surface()
	switch v in m {
	case New_Tab:
		tab_open(s, here)
	case Show:
		window_of(s, here).front = v.tab
	case Close_Tab:
		if i := tab_index(s, v.tab); i >= 0 do ordered_remove(&s.tabs, i)
	case Put_Beside:
		if i := tab_index(s, v.by); i >= 0 && v.by != v.tab do tab_move(s, v.tab, here, i if v.before else i + 1)
	case Put_Last:
		tab_move(s, v.tab, here, len(s.tabs))
	case Move_Out:
		// The only tab of its window is in a window of its own already.
		if i := tab_index(s, v.tab); i >= 0 && tab_count(s, s.tabs[i].window) > 1 {
			tab_move(s, v.tab, window_open(s, v.at), len(s.tabs))
		}
	case Close_Window:
		#reverse for t, i in s.tabs do if t.window == here do ordered_remove(&s.tabs, i)
	}
	tidy(s)
	if len(s.windows) == 0 do return baldr.quit(Msg)
	return {}
}

surfaces :: proc(s: ^State, out: ^[dynamic]baldr.Surface_Desc(Msg)) {
	for w in s.windows {
		names := make([dynamic]string, context.temp_allocator)
		for t in s.tabs do if t.window == w.id do append(&names, t.name)
		append(out, baldr.Surface_Desc(Msg){
			tag = w.id, title = strings.join(names[:], ", ", context.temp_allocator),
			size = {520, 300}, position = w.at, on_close = Msg(Close_Window{}),
		})
	}
}

view :: proc(s: ^State, ui: ^baldr.Ui(Msg)) {
	here := ui.surface.tag
	w := window_of(s, here)
	if w == nil do return
	th := ui.theme
	baldr.column(ui)
	defer baldr.end(ui)

	baldr.row(ui, align = .Center, gap = .xs, padding = .xs, bg = th.color.surface_variant)
	for t in s.tabs do if t.window == here {
		front := t.id == w.front
		tab := baldr.row(ui, align = .Center, padding = .sm, radius = th.radius.md, key = t.id,
			bg = th.color.surface if front else baldr.Color{})
		baldr.text(ui, t.name, role = .Label, muted = !front, nowrap = true)
		baldr.end(ui)
		baldr.clickable(ui, tab, Msg(Show{t.id}), label = t.name, tag = t.id, on_middle_click = Msg(Close_Tab{t.id}))
		baldr.draggable(ui, tab, "tab", tag = t.id, leaves_window = true,
			on_drag_out = proc(e: baldr.Ev(baldr.Drop)) -> Msg { return Move_Out{e.value.tag, e.value.desktop} })
		baldr.drop_target(ui, tab, proc(e: baldr.Ev(baldr.Drop)) -> Msg {
			return Put_Beside{tab = e.value.tag, by = e.tag, before = e.value.position == .Before}
		}, accepts = "tab", positions = {.Before, .After}, tag = t.id)
	}
	baldr.button(ui, "New tab", Msg(New_Tab{}), variant = .Ghost, icon = .Plus, icon_only = true)
	// The rest of the strip takes a tab too, as the last one.
	rest := baldr.row(ui, flex = 1, height = 32)
	baldr.end(ui)
	baldr.drop_target(ui, rest, proc(e: baldr.Ev(baldr.Drop)) -> Msg { return Put_Last{e.value.tag} }, accepts = "tab")
	baldr.end(ui)

	baldr.column(ui, padding = .lg, gap = .md, align = .Start, flex = 1)
	if i := tab_index(s, w.front); i >= 0 do baldr.text(ui, s.tabs[i].name, role = .Title)
	baldr.text(ui, fmt.tprintf("Window %d. Drag a tab out to the desktop, or onto another window's tabs.", here), muted = true)
	baldr.button(ui, "Move to New Window", Msg(Move_Out{tab = w.front}), disabled = tab_count(s, here) < 2)
	baldr.end(ui)
}

main :: proc() {
	baldr.run(baldr.App(State, Msg){
		title = "Tabs", app_id = "dev.baldr.tear_off",
		init = init, update = update, view = view, surfaces = surfaces,
	})
}
