package baldr

@(require) import "core:testing"

// Behind this `when` so a program importing Baldr does not type-check the
// test suite too, which costs gigabytes. ODIN_TEST is set by `odin test`;
// BALDR_TESTS lets ./build.sh check look inside too.
when ODIN_TEST || #config(BALDR_TESTS, false) {

Esc_Msg :: enum { None, End_Show, Close_Dialog, New }

@(private = "file")
esc_view :: proc(ui: ^Ui(Esc_Msg), dialog_open: bool) -> (play, inside: Node) {
	begin_view(ui)
	column(ui, padding = .lg, gap = .md)
	shortcut(ui, "Escape", Esc_Msg.End_Show)
	play = button(ui, "Play", Esc_Msg.None)
	tooltip(ui, play, "Start the show")
	if dialog(ui, dialog_open, Esc_Msg.Close_Dialog, title = "Settings") {
		inside = button(ui, "Reset", Esc_Msg.None)
		tooltip(ui, inside, "Put every setting back")
		end(ui)
	}
	end(ui)
	end_view(ui)
	frame(&ui.tree, {600, 400})
	return
}

// esc_press is what pressing Escape gets, as the run loop asks: the widgets
// first, then the window's shortcuts for a key none of them took.
@(private = "file")
esc_press :: proc(ui: ^Ui($Msg)) -> (taken_by_widget: bool) {
	taken_by_widget = key_event(ui, .Escape, true, {})
	if !taken_by_widget do shortcut_fire(ui, .Escape, true, {})
	return
}

@(test)
escape_puts_a_tip_away_and_carries_on :: proc(t: ^testing.T) {
	ui: Ui(Esc_Msg)
	ui_init(&ui)
	defer ui_destroy(&ui)
	set_viewport(&ui.tree, {600, 400})
	play, _ := esc_view(&ui, false)

	// The pointer rests on Play until its tip is up.
	pd := node_get(&ui.tree, play)
	ui_tick(&ui, 1000)
	pointer_move(&ui, {pd.abs.x + 3, pd.abs.y + 3})
	ui_tick(&ui, 1000)
	ui_tick(&ui, 1000 + TOOLTIP_DELAY_MS + 100)
	testing.expect_value(t, ui.tip_anchor, play)
	ui.needs_rebuild = false
	esc_view(&ui, false)

	// One press: the tip goes and the window's own Escape is heard.
	clear(&ui.msgs)
	testing.expect(t, !esc_press(&ui), "no widget keeps the press for a tip")
	testing.expect_value(t, ui.tip_anchor, NODE_NONE)
	testing.expect_value(t, len(ui.msgs), 1)
	if len(ui.msgs) == 1 do testing.expect_value(t, ui.msgs[0], Esc_Msg.End_Show)
	ui_tick(&ui, 9000)
	testing.expect_value(t, ui.tip_anchor, NODE_NONE) // and it stays away while the pointer rests there

	// A dialog with a tip up inside it closes on the same press, and the
	// window's Escape is not heard as well.
	ui.needs_rebuild = false
	_, inside := esc_view(&ui, true)
	esc_view(&ui, true)
	set_focus(&ui.tree, inside, true)
	ui_tick(&ui, 9100)
	testing.expect_value(t, ui.tip_anchor, inside)
	clear(&ui.msgs)
	testing.expect(t, esc_press(&ui), "the dialog takes it")
	testing.expect_value(t, ui.tip_anchor, NODE_NONE)
	testing.expect_value(t, len(ui.msgs), 1)
	if len(ui.msgs) == 1 do testing.expect_value(t, ui.msgs[0], Esc_Msg.Close_Dialog)
}

@(private = "file")
esc_bar_view :: proc(ui: ^Ui(Esc_Msg)) -> (bar, page: Node) {
	set_viewport(&ui.tree, {600, 400})
	begin_view(ui)
	column(ui)
	bar = menu_bar(ui)
	if menu_bar_menu(ui, "File") {
		menu_item(ui, "New", Esc_Msg.New)
		end(ui)
	}
	if menu_bar_menu(ui, "Edit") {
		menu_item(ui, "Undo", Esc_Msg.None)
		end(ui)
	}
	end(ui)
	page = button(ui, "Sheet", Esc_Msg.None)
	end(ui)
	end_view(ui)
	frame(&ui.tree, {600, 400})
	return
}

// A menu opened with the pointer gives the keys back to what had them on
// Escape, as on choosing an item; one opened from the keyboard gives them to
// its title, so the bar can be walked on.
@(test)
escape_from_a_menu_bar_gives_the_keys_back_where_they_came_from :: proc(t: ^testing.T) {
	ui: Ui(Esc_Msg)
	ui_init(&ui)
	defer ui_destroy(&ui)
	tr := &ui.tree
	bar, page := esc_bar_view(&ui)
	file := ui.menu_bars[bar].titles[0]
	set_focus(tr, page, false) // the sheet has the keyboard

	fd := node_get(tr, file)
	p := [2]f32{fd.abs.x + 10, fd.abs.y + 10}
	pointer_move(&ui, p)
	pointer_button(&ui, .Left, true, p)
	pointer_button(&ui, .Left, false, p)
	ui.needs_rebuild = false
	esc_bar_view(&ui)
	testing.expect_value(t, ui.menu_bars[bar].open, 0)
	testing.expect_value(t, node_get(tr, tr.focus).access.name, "New")
	testing.expect(t, esc_press(&ui))
	ui.needs_rebuild = false
	esc_bar_view(&ui)
	testing.expect_value(t, ui.menu_bars[bar].open, -1)
	testing.expect_value(t, tr.focus, page)

	// The same after moving along the bar: it was still the pointer's.
	pointer_move(&ui, p)
	pointer_button(&ui, .Left, true, p)
	pointer_button(&ui, .Left, false, p)
	ui.needs_rebuild = false
	esc_bar_view(&ui)
	testing.expect(t, key_event(&ui, .Right, true, {}))
	ui.needs_rebuild = false
	esc_bar_view(&ui)
	testing.expect_value(t, ui.menu_bars[bar].open, 1)
	testing.expect(t, esc_press(&ui))
	ui.needs_rebuild = false
	esc_bar_view(&ui)
	testing.expect_value(t, ui.menu_bars[bar].open, -1)
	testing.expect_value(t, tr.focus, page)
	ui_tick(&ui, 5000)

	// Sliding the pointer along the bar and choosing an item gives them back
	// too.
	pointer_move(&ui, p)
	pointer_button(&ui, .Left, true, p)
	pointer_button(&ui, .Left, false, p)
	ui.needs_rebuild = false
	esc_bar_view(&ui)
	ed := node_get(tr, ui.menu_bars[bar].titles[1])
	pointer_move(&ui, {ed.abs.x + 10, ed.abs.y + 10})
	ui.needs_rebuild = false
	esc_bar_view(&ui)
	testing.expect_value(t, ui.menu_bars[bar].open, 1)
	testing.expect_value(t, node_get(tr, tr.focus).access.name, "Undo")
	undo := node_get(tr, tr.focus)
	u := [2]f32{undo.abs.x + 10, undo.abs.y + 5}
	pointer_move(&ui, u)
	pointer_button(&ui, .Left, true, u)
	pointer_button(&ui, .Left, false, u)
	ui.needs_rebuild = false
	esc_bar_view(&ui)
	testing.expect_value(t, ui.menu_bars[bar].open, -1)
	testing.expect_value(t, tr.focus, page)
	ui_tick(&ui, 9000)

	// F10 and Down: Escape lands on the title, and Right walks on from it.
	testing.expect(t, key_event(&ui, .F10, true, {}))
	testing.expect_value(t, tr.focus, file)
	testing.expect(t, key_event(&ui, .Down, true, {}))
	ui.needs_rebuild = false
	esc_bar_view(&ui)
	testing.expect_value(t, ui.menu_bars[bar].open, 0)
	testing.expect(t, esc_press(&ui))
	ui.needs_rebuild = false
	esc_bar_view(&ui)
	testing.expect_value(t, ui.menu_bars[bar].open, -1)
	testing.expect_value(t, tr.focus, file)
	testing.expect(t, key_event(&ui, .Right, true, {}))
	testing.expect_value(t, tr.focus, ui.menu_bars[bar].titles[1])
}

}
