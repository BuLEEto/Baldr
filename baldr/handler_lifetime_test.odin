package baldr

@(require) import "core:testing"

// A handler lasts as long as the app gives it: a build that gives none stops
// it, and a widget that goes takes it along.

when ODIN_TEST || #config(BALDR_TESTS, false) {

@(private = "file")
Hl_Msg :: enum { Close, Picked, Graph, Emoji }

@(private = "file")
Hl_Points := [3]Chart_Point{{0, 10}, {1, 30}, {2, 20}}

// hl_build is a window with a title bar, a chart, a node graph and an emoji
// picker, whose handlers are there when `hears`; without `widgets`, nothing.
@(private = "file")
hl_build :: proc(ui: ^Ui(Hl_Msg), hears: bool, widgets := true) {
	set_viewport(&ui.tree, {600, 1200})
	begin_view(ui)
	column(ui, flex = 1)
	if widgets {
		window_chrome(ui, "Notes", key = 1)
		if hears { window_buttons(ui, on_close = Hl_Msg.Close) } else { window_buttons(ui) }
		end(ui)
		on_select: Handler(Hl_Msg, Chart_Hit)
		on_event: Handler(Hl_Msg, Graph_Event)
		on_pick: Handler(Hl_Msg, string)
		if hears do on_select, on_event, on_pick = Hl_Msg.Picked, Hl_Msg.Graph, Hl_Msg.Emoji
		chart(ui, []Chart_Series{{name = "Sales", points = Hl_Points[:]}}, label = "Sales", height = 200, on_select = on_select, key = 2)
		graph(ui, []Graph_Node{{id = 1, title = "In"}}, nil, on_event = on_event, label = "Chain", height = 200, key = 3)
		emoji_picker(ui, on_pick, key = 4)
	}
	end(ui)
	end_view(ui)
	frame(&ui.tree, {600, 1200})
}

@(private = "file")
hl_use :: proc(ui: ^Ui(Hl_Msg)) {
	for n, b in ui.tree.chrome_btn do if b == .Close do chrome_click(ui, n)
	for n in ui.tree.charts do chart_send(ui, n, 0, 1)
	for n in ui.tree.graphs do graph_send(ui, n, Graph_Activated{node = 1})
	for n, &st in ui.emoji {
		st.cursor = 0
		emoji_send(ui, n, &st)
	}
}

@(test)
a_handler_the_app_stops_giving_is_not_called :: proc(t: ^testing.T) {
	ui: Ui(Hl_Msg)
	ui_init(&ui)
	defer ui_destroy(&ui)
	closed := 0
	ui.tree.window = {user = &closed, close = proc(user: rawptr, surface: u32) { (^int)(user)^ += 1 }}

	hl_build(&ui, true)
	hl_use(&ui)
	testing.expectf(t, len(ui.msgs) == 4, "each is heard: %v", ui.msgs[:])
	testing.expect_value(t, closed, 0) // the app closes its own window when it asked to be told

	clear(&ui.msgs)
	hl_build(&ui, false)
	hl_use(&ui)
	testing.expectf(t, len(ui.msgs) == 0, "none is, once the app gives none: %v", ui.msgs[:])
	testing.expect_value(t, closed, 1) // …and the window closes as the desktop's own close does
}

@(test)
a_widget_that_goes_takes_its_handlers_along :: proc(t: ^testing.T) {
	ui: Ui(Hl_Msg)
	ui_init(&ui)
	defer ui_destroy(&ui)
	hl_build(&ui, true)
	begin_view(&ui)
	split(&ui, 200, Hl_Msg.Close, key = 9)
	pane(&ui); end(&ui)
	pane(&ui); end(&ui)
	end(&ui)
	end_view(&ui)
	hl_build(&ui, true, widgets = false)
	testing.expect_value(t, len(ui.chart_select), 0)
	testing.expect_value(t, len(ui.graph_event), 0)
	testing.expect_value(t, len(ui.chrome_close), 0)
	testing.expect_value(t, len(ui.split_change), 0)
	testing.expect_value(t, len(ui.emoji_picks), 0)
}

}
