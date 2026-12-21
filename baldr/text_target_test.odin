package baldr

@(require) import "core:strings"
@(require) import "core:testing"

when ODIN_TEST || #config(BALDR_TESTS, false) {

// Typing into a node of the app's own. The app here keeps one paragraph and
// does to it what it is told, so what these check is the words it ends up
// with, as an app would.

@(private = "file")
Target_Msg :: union { Tt_Text, Tt_Key, Tt_Compose, Tt_Delete, Tt_Select, Tt_Bound }
@(private = "file")
Tt_Text    :: struct { text: string }
@(private = "file")
Tt_Key     :: struct { press: Key_Press }
@(private = "file")
Tt_Compose :: struct { comp: Composition }
@(private = "file")
Tt_Delete  :: struct { around: Delete_Around }
@(private = "file")
Tt_Select  :: struct { range: Text_Range }
@(private = "file")
Tt_Bound   :: struct { which: int }

@(private = "file")
Tt_App :: struct {
	text:          string, // owned
	caret, anchor: int,
	paragraph:     u64,
	composing:     string, // owned
	keys:          []Key,
	readonly:      bool,
	no_select:     bool,
	off:           bool,
	caret_at:      Rect,
	page_top:      f32,    // how far down the view the page starts
	view_h:        f32,    // the scroll's height (0: 200)
	doc, page, after: Node,
	log:           [dynamic]Target_Msg, // as it came; strings in it are spent
}

@(private = "file")
tt_view :: proc(ui: ^Ui(Target_Msg), a: ^Tt_App) {
	begin_view(ui)
	shortcut(ui, "Ctrl+B", Tt_Bound{1})
	shortcut(ui, "s", Tt_Bound{2})
	shortcut(ui, "Delete", Tt_Bound{3})
	column(ui)
	scroll(ui, height = a.view_h if a.view_h > 0 else 200, width = 300, key = 1)
	a.doc = column(ui, key = 2)
	spacer_h := a.page_top
	if spacer_h > 0 {
		column(ui, height = spacer_h, key = 3)
		end(ui)
	}
	a.page = column(ui, height = 100, width = 200, key = 4)
	end(ui)
	end(ui)
	end(ui)
	a.after = button(ui, "After", Tt_Bound{4}, key = 5)
	end(ui)
	typed: Handler(Target_Msg, string) = proc(e: Ev(string)) -> Target_Msg { return Tt_Text{e.value} }
	picked: Handler(Target_Msg, Text_Range) = proc(e: Ev(Text_Range)) -> Target_Msg { return Tt_Select{e.value} }
	if a.off do typed = nil
	if a.no_select do picked = nil
	text_target(ui, a.doc, a.text, a.caret, a.anchor, on_text = typed, on_select = picked,
		on_key = proc(e: Ev(Key_Press)) -> Target_Msg { return Tt_Key{e.value} },
		on_compose = proc(e: Ev(Composition)) -> Target_Msg { return Tt_Compose{e.value} },
		on_delete = proc(e: Ev(Delete_Around)) -> Target_Msg { return Tt_Delete{e.value} },
		keys = a.keys, paragraph = a.paragraph, caret_rect = a.caret_at, caret_in = a.page, readonly = a.readonly, label = "Letter")
	end_view(ui)
	frame(&ui.tree, {400, 300})
}

// tt_replace puts `text` where bytes lo..hi of the paragraph are.
@(private = "file")
tt_replace :: proc(a: ^Tt_App, lo, hi: int, text: string) {
	now := strings.concatenate({a.text[:lo], text, a.text[hi:]})
	delete(a.text)
	a.text = now
}

// tt_update is the app: it does what the messages say to its own text.
@(private = "file")
tt_update :: proc(ui: ^Ui(Target_Msg), a: ^Tt_App) {
	for m in ui.msgs {
		append(&a.log, m)
		lo, hi := min(a.caret, a.anchor), max(a.caret, a.anchor)
		switch v in m {
		case Tt_Text:
			tt_replace(a, lo, hi, v.text)
			a.caret = lo + len(v.text)
			a.anchor = a.caret
		case Tt_Delete:
			from := max(lo - v.around.before, 0)
			tt_replace(a, hi, min(hi + v.around.after, len(a.text)), "")
			tt_replace(a, from, lo, "")
			a.caret -= lo - from
			a.anchor -= lo - from
		case Tt_Select:
			a.anchor, a.caret = v.range.anchor, v.range.caret
		case Tt_Compose:
			delete(a.composing)
			a.composing = strings.clone(v.comp.text)
		case Tt_Key, Tt_Bound:
		}
	}
	clear(&ui.msgs)
}

@(private = "file")
tt_start :: proc(ui: ^Ui(Target_Msg), a: ^Tt_App, text: string) {
	ui_init(ui)
	a.text = strings.clone(text)
	a.caret, a.anchor = len(text), len(text)
	a.caret_at = {10, 20, 0, 16}
	tt_view(ui, a)
	set_focus(&ui.tree, a.doc, false)
}

@(private = "file")
tt_end :: proc(ui: ^Ui(Target_Msg), a: ^Tt_App) {
	a11y_test_reset()
	ui_destroy(ui)
	delete(a.text)
	delete(a.composing)
	delete(a.log)
}

@(private = "file")
tt_press :: proc(ui: ^Ui(Target_Msg), key: Key, mods: Mods = {}) -> bool {
	return key_event(ui, key, true, mods) || shortcut_fire(ui, key, true, mods)
}

@(test)
typing_reaches_the_apps_own_text :: proc(t: ^testing.T) {
	ui: Ui(Target_Msg)
	a: Tt_App
	tt_start(&ui, &a, "Dear ")
	defer tt_end(&ui, &a)
	d := node_get(&ui.tree, a.doc)
	testing.expect(t, d.access.role == .Text_Input && d.access.name == "Letter" && .Focusable in d.flags, "it is a place to type")

	// two letters before the view is built again land in the order typed
	testing.expect(t, text_target_text(&ui, "é"), "typed text is its")
	testing.expect(t, text_target_text(&ui, "x"))
	tt_update(&ui, &a)
	testing.expect_value(t, a.text, "Dear éx")
	tt_view(&ui, &a)

	testing.expect(t, !text_target_text(&ui, "\r"), "Enter is a key, and types nothing")

	a.anchor = 0 // a selection is replaced
	tt_view(&ui, &a)
	text_target_text(&ui, "A")
	tt_update(&ui, &a)
	testing.expect_value(t, a.text, "A")

	set_focus(&ui.tree, a.after, true)
	testing.expect(t, !text_target_text(&ui, "z"), "without the keyboard it hears nothing")

	// disabled, or no longer asked for: it takes nothing, and is what it was
	set_focus(&ui.tree, a.doc, false)
	a.off = true
	tt_view(&ui, &a)
	testing.expect(t, !text_target_text(&ui, "z"), "a nil on_text stops it")
	testing.expect(t, d.access.role != .Text_Input && .Focusable not_in d.flags, "and the node is a column again")
	testing.expect_value(t, len(ui.tree.caret_hosts), 0)
}

// A press on the page gives it the keyboard.
@(test)
a_press_on_the_page_gives_it_the_keyboard :: proc(t: ^testing.T) {
	ui: Ui(Target_Msg)
	a: Tt_App
	tt_start(&ui, &a, "")
	defer tt_end(&ui, &a)
	set_focus(&ui.tree, a.after, false)
	p := node_get(&ui.tree, a.page).abs
	pointer_move(&ui, {p.x + 5, p.y + 5})
	pointer_button(&ui, .Left, true, {p.x + 5, p.y + 5})
	pointer_button(&ui, .Left, false, {p.x + 5, p.y + 5})
	testing.expect_value(t, ui.tree.focus, a.doc)
	testing.expect_value(t, cursor_for(&ui), Cursor.Text)
}

@(test)
the_page_takes_the_keys_that_edit :: proc(t: ^testing.T) {
	ui: Ui(Target_Msg)
	a: Tt_App
	tt_start(&ui, &a, "words")
	defer tt_end(&ui, &a)
	took :: proc(ui: ^Ui(Target_Msg), a: ^Tt_App, key: Key, mods: Mods = {}) -> bool {
		clear(&a.log)
		tt_press(ui, key, mods)
		tt_update(ui, a)
		if len(a.log) != 1 do return false
		k, is_key := a.log[0].(Tt_Key)
		return is_key && k.press == {key, mods}
	}
	for k in TEXT_TARGET_KEYS do testing.expectf(t, took(&ui, &a, k), "%v", k)
	testing.expect(t, took(&ui, &a, .Left, {.Ctrl, .Shift}), "with its modifiers")

	// a chord the window binds is the window's; the keys that edit are not
	// for a shortcut to take from under a person typing
	clear(&a.log)
	tt_press(&ui, .B, {.Ctrl})
	tt_press(&ui, .Delete)
	tt_press(&ui, .S)
	tt_update(&ui, &a)
	testing.expect_value(t, len(a.log), 2)
	testing.expect_value(t, a.log[0], Target_Msg(Tt_Bound{1}))
	testing.expect_value(t, a.log[1], Target_Msg(Tt_Key{{.Delete, {}}}))

	when ODIN_OS != .Darwin do testing.expect(t, !took(&ui, &a, .Left, {.Alt}), "Alt+Left is the window's Back")

	// Tab leaves, until it is named; then Ctrl+Tab does
	tt_press(&ui, .Tab)
	testing.expect_value(t, ui.tree.focus, a.after)
	set_focus(&ui.tree, a.doc, false)
	own := []Key{.Tab, .Enter, .B, .I}
	a.keys = own
	tt_view(&ui, &a)
	testing.expect(t, took(&ui, &a, .Tab), "a named Tab is its")
	testing.expect(t, took(&ui, &a, .I, {.Ctrl}), "a named letter, in a chord")
	testing.expect(t, !took(&ui, &a, .I), "and on its own is text")
	testing.expect(t, !took(&ui, &a, .I, {.Ctrl, .Alt}), "as AltGr is")
	testing.expect(t, !took(&ui, &a, .Left), "a key it does not name goes on")
	tt_press(&ui, .Tab, {.Ctrl})
	testing.expect_value(t, ui.tree.focus, a.after)

	// read only: the keys move, a plain-letter shortcut works, nothing types
	set_focus(&ui.tree, a.doc, false)
	a.keys, a.readonly = nil, true
	tt_view(&ui, &a)
	testing.expect(t, took(&ui, &a, .Down), "a reader's keys")
	testing.expect(t, !text_target_text(&ui, "z"), "and no typing")
	clear(&a.log)
	tt_press(&ui, .S)
	tt_update(&ui, &a)
	testing.expect_value(t, len(a.log), 1)
}

// An input method composes at the caret: the app is told what to show, what
// to put in and what to take back, in the order they mean something, and what
// the method is told of the text is what the app has made of it.
@(test)
an_input_method_composes_in_the_apps_text :: proc(t: ^testing.T) {
	ui: Ui(Target_Msg)
	a: Tt_App
	tt_start(&ui, &a, "ab日c")
	defer tt_end(&ui, &a)
	Told :: struct { info: Ime_Info, count: int, text: [64]u8 }
	told: Told
	ui.tree.ime.hook = {user = &told, set = proc(user: rawptr, surface: u32, info: Ime_Info) {
		w := (^Told)(user)
		w.info = info
		w.count += 1
		n := copy(w.text[:], info.surrounding)
		w.info.surrounding = string(w.text[:n])
	}}
	a.caret, a.anchor = 5, 5 // after 日
	tt_view(&ui, &a)
	ui_after_events(&ui, 0)
	testing.expect(t, told.info.on && .Multiline in told.info.hints, "a place to compose")
	testing.expect_value(t, told.info.surrounding, "ab日c")
	testing.expect_value(t, told.info.cursor, 5)
	page := node_get(&ui.tree, a.page).abs
	testing.expect(t, told.info.caret.x == page.x + 10 && told.info.caret.y == page.y + 20 && told.info.caret.h == 16, "its window goes by the caret")

	ime_apply(&ui, Ime_Event{preedit = "に", cursor_begin = 0, cursor_end = 3})
	tt_update(&ui, &a)
	testing.expect_value(t, a.composing, "に")
	testing.expect_value(t, a.text, "ab日c") // …and the text has none of it

	clear(&a.log)
	ime_apply(&ui, Ime_Event{delete_before = 3, commit = "二本", preedit = "ご", cursor_begin = -1, cursor_end = -1})
	testing.expect_value(t, len(ui.msgs), 3)
	tt_update(&ui, &a)
	testing.expect_value(t, a.text, "ab二本c")
	testing.expect_value(t, a.caret, 2 + len("二本"))
	testing.expect_value(t, a.composing, "ご")

	// the method hears of its own change once, as its own
	ui.build_pending = true
	before := told.count
	ui_after_events(&ui, 0)
	testing.expect_value(t, told.count, before) // nothing about text the app has not shown yet
	tt_view(&ui, &a)
	ui_after_build(&ui)
	testing.expect_value(t, told.count, before + 1)
	testing.expect_value(t, told.info.cause, Ime_Cause.Input_Method)
	testing.expect_value(t, told.info.surrounding, "ab二本c")

	// the keyboard goes elsewhere: what was being composed is no more
	set_focus(&ui.tree, a.after, false)
	ui_after_events(&ui, 0)
	tt_update(&ui, &a)
	testing.expect_value(t, a.composing, "")

	a.readonly = true
	set_focus(&ui.tree, a.doc, false)
	tt_view(&ui, &a)
	ui_after_events(&ui, 0)
	testing.expect(t, !told.info.on, "nothing to compose in what cannot be typed into")
}

@(private = "file")
tt_carets :: proc(ui: ^Ui(Target_Msg), ink: Color) -> (n: int, at: Rect) {
	for c in draw_list(&ui.tree) do if r, is := c.(Draw_Rect); is && r.color == ink && r.rect.h == 16 {
		n += 1
		at = r.rect
	}
	return
}

// The caret is drawn over the page it is measured from, while the node has
// the keyboard, and stays with the page when that moves.
@(test)
the_caret_is_drawn_on_the_page_it_stands_on :: proc(t: ^testing.T) {
	ui: Ui(Target_Msg)
	a: Tt_App
	tt_start(&ui, &a, "words")
	defer tt_end(&ui, &a)
	ink := field_look(&ui.tree.theme).caret
	a.caret_at = {200, 20, 0, 16} // at the page's very edge: drawn past it, and cleared from there
	tt_view(&ui, &a)
	page := node_get(&ui.tree, a.page).abs
	n, at := tt_carets(&ui, ink)
	testing.expect_value(t, n, 1)
	testing.expect_value(t, [2]f32{at.x, at.y}, [2]f32{page.x + 200, page.y + 20})
	testing.expect_value(t, len(ui.tree.bounds_faults), 0)

	a.page_top = 40
	tt_view(&ui, &a)
	n, at = tt_carets(&ui, ink)
	testing.expect(t, n == 1 && at.y == page.y + 60, "it goes where its page goes")

	// half a blink later it is hidden, and only its own place is presented
	clear(&ui.tree.damage)
	mark_blink_dirty(&ui.tree, a.page)
	anim_tick(&ui.tree, ui.tree.now_ms + CARET_BLINK_MS + 5)
	frame(&ui.tree, {400, 300})
	n, _ = tt_carets(&ui, ink)
	testing.expect_value(t, n, 0)
	area: f32
	for r in ui.tree.damage do area += r.w * r.h
	testing.expectf(t, area > 0 && area < 200, "a blink presents the caret and not the page: %v px", area)

	// …and a key shows it again
	tt_press(&ui, .Left)
	frame(&ui.tree, {400, 300})
	n, _ = tt_carets(&ui, ink)
	testing.expect_value(t, n, 1)

	clear(&ui.tree.damage)
	set_focus(&ui.tree, a.after, false)
	frame(&ui.tree, {400, 300})
	n, _ = tt_carets(&ui, ink)
	testing.expect_value(t, n, 0)
	gone := false
	for r in ui.tree.damage do if r.x <= at.x && r.x + r.w >= at.x + at.w && r.y <= at.y && r.y + r.h >= at.y + at.h do gone = true
	testing.expect(t, gone, "and its pixels are cleared when the keyboard leaves")
}

// A caret typed or moved out of sight is brought back. A click's or the
// app's own move is not: nothing jumps under the pointer.
@(test)
typing_keeps_the_caret_in_view :: proc(t: ^testing.T) {
	ui: Ui(Target_Msg)
	a: Tt_App
	tt_start(&ui, &a, "words")
	defer tt_end(&ui, &a)
	ui.tree.theme.motion.reduce = true
	a.page_top = 400 // the page, and its caret, below the fold
	tt_view(&ui, &a)
	testing.expect(t, !text_target_follow(&ui.tree), "the app moved it")

	tt_press(&ui, .Down)
	tt_update(&ui, &a)
	tt_view(&ui, &a)
	testing.expect(t, text_target_follow(&ui.tree), "a key moved it")
	frame(&ui.tree, {400, 300})
	r, _ := target_caret_at(&ui.tree, &ui.tree.text_targets[a.doc])
	testing.expectf(t, r.y >= 0 && r.y + r.h <= 200, "it is in view: %v", r)
	testing.expect(t, !text_target_follow(&ui.tree), "once")
}

// What a reader hears: the paragraph and the caret in it, a letter typed as
// a letter typed, and another paragraph as a move and not an edit.
@(test)
a_reader_follows_the_apps_text :: proc(t: ^testing.T) {
	ui: Ui(Target_Msg)
	a: Tt_App
	tt_start(&ui, &a, "naïve")
	defer tt_end(&ui, &a)
	said := make([dynamic]A11y_Said, context.temp_allocator)
	a11y_test_window(&ui.tree)
	a11y_test_watch(&said)
	id, _ := a11y_id(0, a.doc)
	obj, ok := a11y_obj(id)
	testing.expect(t, ok && obj.has_text && obj.editable && obj.role == .Document, "text it can read and type into")
	testing.expect(t, .Multi_Line in obj.flags && .Editable in obj.flags, "of many lines")
	info, _ := a11y_obj_text(id)
	testing.expect_value(t, info.text, "naïve")
	testing.expect_value(t, a11y_char_off(info.text, info.caret), 5)

	a11y_events()
	clear(&said)
	text_target_text(&ui, "s")
	tt_update(&ui, &a)
	tt_view(&ui, &a)
	a11y_events()
	edits, carets := 0, 0
	for s in said {
		#partial switch v in s {
		case Said_Text_Edit:
			edits += 1
			testing.expect(t, v.inserted && v.at == 5 && v.count == 1 && v.text == "s", "the letter that was typed")
		case Said_Caret:
			carets += 1
		}
	}
	testing.expect(t, edits == 1 && carets == 1, "one letter, one move")

	// down to the next paragraph, which happens to put the caret as far in
	clear(&said)
	a.paragraph = 7
	tt_replace(&a, 0, len(a.text), "naïves again")
	tt_view(&ui, &a)
	a11y_events()
	edits, carets = 0, 0
	for s in said {
		#partial switch v in s {
		case Said_Text_Edit: edits += 1
		case Said_Caret:     carets += 1
		}
	}
	testing.expect(t, edits == 0 && carets == 1, "the caret moved, and nothing was typed or deleted")
}

@(private = "file")
Tt_Acting :: struct { ui: ^Ui(Target_Msg) }

@(private = "file", thread_local)
tt_acting: Tt_Acting

@(private = "file")
tt_window :: proc(ui: ^Ui(Target_Msg)) {
	a11y_test_window(&ui.tree)
	tt_acting = {ui = (^Ui(Target_Msg))(rawptr(ui))}
	a11y.windows[0].user = &tt_acting
	a11y.windows[0].act = proc(user: rawptr, n: Node, what: A11y_Act) -> bool {
		ui := (^Tt_Acting)(user).ui
		switch what {
		case .Click:  return click(ui, n)
		case .Focus:  return set_focus(&ui.tree, n, true)
		case .Edit:   return a11y_apply_edit(ui, n)
		case .Clip:   return a11y_apply_clip(ui, n)
		case .Select: return a11y_apply_select(ui, n)
		case .Wake:   return true
		}
		return false
	}
}

// A reader, or somebody dictating to one, types and deletes through the app,
// and is answered from what it has just done though the app has not run yet.
@(test)
a_reader_types_into_the_apps_text :: proc(t: ^testing.T) {
	ui: Ui(Target_Msg)
	a: Tt_App
	tt_start(&ui, &a, "one three")
	defer tt_end(&ui, &a)
	tt_window(&ui)
	id, _ := a11y_id(0, a.doc)

	testing.expect(t, a11y_edit(id, 4, 4, "two "), "a word put in")
	info, _ := a11y_obj_text(id)
	testing.expect_value(t, info.text, "one two three")
	testing.expect(t, a11y_edit(id, len(info.text), len(info.text), "\r\nfour\x07"), "another, in the same breath")
	testing.expect(t, a11y_edit(id, 0, 4, ""), "and one taken out")
	tt_update(&ui, &a)
	testing.expect_value(t, a.text, "two three\nfour")
	testing.expect_value(t, a.caret, 0)
	tt_view(&ui, &a)
	info, _ = a11y_obj_text(id)
	testing.expect_value(t, info.text, a.text)

	testing.expect(t, a11y_set_caret(id, 3), "the caret moved for them")
	testing.expect(t, a11y_select_range(id, 0, 3), "a word selected")
	info, _ = a11y_obj_text(id)
	testing.expect(t, info.sel_lo == 0 && info.sel_hi == 3, "and already so when asked")
	tt_update(&ui, &a)
	testing.expect(t, a.anchor == 0 && a.caret == 3, "in the app")
	tt_view(&ui, &a)

	// an app that says no is believed at its next build
	testing.expect(t, a11y_edit(id, 0, 0, "never "))
	clear(&ui.msgs)
	tt_view(&ui, &a)
	info, _ = a11y_obj_text(id)
	testing.expect_value(t, info.text, "two three\nfour")

	a.no_select = true
	tt_view(&ui, &a)
	obj, _ := a11y_obj(id)
	testing.expect(t, obj.has_text && !obj.editable, "without on_select it is read")
	testing.expect(t, !a11y_edit(id, 0, 0, "x") && !a11y_set_caret(id, 1), "and not changed")
	a.no_select, a.readonly = false, true
	tt_view(&ui, &a)
	testing.expect(t, !a11y_edit(id, 0, 0, "x"), "nor is what is read only")
	testing.expect(t, a11y_set_caret(id, 1), "where the caret still moves")
	testing.expect_value(t, len(ui.msgs), 1)
	clear(&ui.msgs)
}

// The clipboard for a reader: what is selected goes out, and what comes in
// replaces it.
@(test)
a_reader_cuts_and_pastes_in_the_apps_text :: proc(t: ^testing.T) {
	ui: Ui(Target_Msg)
	a: Tt_App
	tt_start(&ui, &a, "one two")
	defer tt_end(&ui, &a)
	tt_window(&ui)
	Board :: struct { text: string }
	board: Board
	ui.tree.clipboard = {
		user = &board,
		get = proc(user: rawptr, allocator := context.allocator) -> (string, bool) { return strings.clone((^Board)(user).text, allocator), true },
		set = proc(user: rawptr, text: string) -> bool { (^Board)(user).text = strings.clone(text, context.temp_allocator); return true },
	}
	id, _ := a11y_id(0, a.doc)
	testing.expect(t, !a11y_clip(id, .Copy), "nothing selected, nothing copied")
	a11y_select_range(id, 0, 4)
	testing.expect(t, a11y_clip(id, .Cut), "cut")
	testing.expect_value(t, board.text, "one ")
	a11y_set_caret(id, 3)
	testing.expect(t, a11y_clip(id, .Paste), "and pasted after what was left")
	tt_update(&ui, &a)
	testing.expect_value(t, a.text, "twoone ")
}

}
