package baldr

// text_target: typing into a node the app draws itself — a page of a
// document, a cell of a sheet, a label on a drawing.
//
// The words, the caret, the selection and undo are the app's. What the node
// gets is everything else a text field has: typed text, dead keys, an input
// method composing at the caret, the keys that move and delete, and a
// screen reader that reads the text, follows the caret and can type.
//
// The app is told what to do to its own text and never where: `on_text`
// replaces the selection as the app knows it. Two letters can arrive before
// the view is built again, and a position worked out from the last build
// would put the second before the first.

import "core:strings"

// TEXT_TARGET_KEYS are the keys a text_target takes when it names none of
// its own: those that move a caret, delete and break a line. Tab is not
// among them, so that it still leaves; a node that takes it is left with
// Ctrl+Tab.
@(rodata)
TEXT_TARGET_KEYS := [?]Key{.Left, .Right, .Up, .Down, .Home, .End, .Page_Up, .Page_Down, .Backspace, .Delete, .Enter}

// Composition is what an input method is composing in a text_target, sent to
// `on_compose` whenever it changes: shown at the caret, underlined, and never
// part of the text. `text` is "" when it stops; it lives while the message is
// handled. `lo` and `hi` are the method's own cursor, bytes into `text`, with
// the part between them the one being chosen; both are -1 when it shows none.
Composition :: struct {
	text:   string,
	lo, hi: int,
}

// Delete_Around is text an input method takes back: `before` bytes ahead of
// the selection and `after` bytes past it. The selection itself stays.
Delete_Around :: struct {
	before, after: int,
}

// Text_Range is a selection asked for by a screen reader, in bytes of the
// text the text_target was given. Equal, they are a caret.
Text_Range :: struct {
	anchor, caret: int,
}

// Text_Target_State is what the tree keeps of a text_target.
@(private)
Text_Target_State :: struct {
	text:          string, // the app's paragraph (tree allocator)
	caret, anchor: int,
	paragraph:     u64,
	rev:           u64,    // moves on when `text` changes
	ahead:         Target_Ahead,
	rect:          Rect,   // the caret, from `host`'s corner
	host:          Node,   // the node the caret is measured from and drawn over
	ink:           Color,
	painted:       Rect,   // where the caret was last drawn, for the damage when it goes
	blink_from:    f64,
	keys:          [dynamic]Key,
	multiline:     bool,
	readonly:      bool,
	selects:       bool,   // the app takes a reader's selection, and so its edits
	follow:        bool,   // the person typed or moved: the caret is to be on screen
	told:          string, // the composition the app was last told of (tree allocator)
	told_lo, told_hi: int,
	was_role:      Role,   // what the node was before, for when it stops being one
	was_flags:     Node_Flags,
}

// Target_Ahead is what a reader has asked for that the app has not answered
// with a build yet, so its next question, in the same breath, is answered
// from the text it has just changed.
@(private)
Target_Ahead :: struct {
	on:            bool,
	text:          string, // tree allocator
	caret, anchor: int,
}

// Text_Target_Handlers are the app's side of a text_target.
@(private)
Text_Target_Handlers :: struct($Msg: typeid) {
	on_text:    Handler(Msg, string),
	on_key:     Handler(Msg, Key_Press),
	on_compose: Handler(Msg, Composition),
	on_delete:  Handler(Msg, Delete_Around),
	on_select:  Handler(Msg, Text_Range),
}

// text_target makes node `n` a place to type, as a text field is one, while
// the app keeps the text and draws it. Call it every build with what is true
// now; a nil `on_text` stops it.
//
// `text` is the paragraph the caret is in, without what is being composed,
// with `caret` and `anchor` as bytes into it. An input method and a screen
// reader read it, so give the paragraph and not the whole document, and say
// which one it is with `paragraph`: when that changes the caret has moved to
// other words, where a change under the same number is an edit to be read
// out.
//
// While it has the keyboard, `on_text` hears text to put in place of the
// selection: typed, committed by an input method, or typed by a reader
// (whose deletions are a selection and then ""). `on_key` hears the `keys`
// it names, repeats included, or TEXT_TARGET_KEYS; any other goes on to the
// window, and so does a chord with Ctrl, Alt or Super that the window binds
// with `shortcut`. A letter in `keys` is heard only in such a chord: on its
// own it is text. `on_compose` and `on_delete` are an input method's, and
// `on_select` a reader's (without it a reader can read and not edit).
//
// `caret_rect` is where the caret is, measured from `caret_in`, a node built
// inside `n` (the page or paragraph it stands on), or from `n` itself. Named
// that way it needs no scroll offset and stays right as the view scrolls. It
// is where an input method puts its window; the toolkit draws the caret
// there, blinking as the desktop asks, and scrolls it into view when a key
// or typing moved it. A width of 0 is the theme's, `caret_ink` with no alpha
// the theme's colour: give one on a page of the app's own colour. With a
// height of 0 there is no caret, and the focus ring shows instead.
//
// `multiline` keeps line breaks in what a reader or an input method types.
// `readonly` takes the keys and is read, and takes no text. For clicks and
// drags use `pointer_samples`; a press on `n` gives it the keyboard.
//
//	page := baldr.typeset_view(ui, &p.set, scale = s.zoom)
//	baldr.text_target(ui, doc, p.text, s.caret, s.anchor, on_text = typed, on_key = key,
//		on_compose = composing, on_delete = take_back, on_select = select, paragraph = p.id,
//		caret_rect = caret_on(p, s), caret_in = page, label = s.title)
text_target :: proc(ui: ^Ui($Msg), n: Node, text: string, caret, anchor: int, on_text: Handler(Msg, string),
	on_key: Handler(Msg, Key_Press) = nil, keys: []Key = nil, on_compose: Handler(Msg, Composition) = nil,
	on_delete: Handler(Msg, Delete_Around) = nil, on_select: Handler(Msg, Text_Range) = nil, paragraph: u64 = 0,
	caret_rect: Rect = {}, caret_in: Node = NODE_NONE, caret_ink: Color = {}, multiline := true, readonly := false,
	disabled := false, label: string = "") {
	t := &ui.tree
	d := node_get(t, n)
	if d == nil do return
	if !handler_live(on_text) { // not `== nil`: see handler_live
		text_target_forget(ui, n)
		return
	}
	st, has := &t.text_targets[n]
	if !has {
		t.text_targets[n] = Text_Target_State{
			keys = make([dynamic]Key, t.allocator), host = n, blink_from = t.now_ms, told_lo = -1, told_hi = -1,
			was_role = d.access.role, was_flags = d.flags & {.Focusable, .Quiet, .Ring_Inside},
		}
		st = &t.text_targets[n]
	}
	ui.target_handlers[n] = Text_Target_Handlers(Msg){on_text, on_key, on_compose, on_delete, on_select}
	clear(&st.keys)
	append(&st.keys, ..(keys if keys != nil else TEXT_TARGET_KEYS[:]))

	target_ahead_drop(t, st)
	edited := st.text != text
	if edited {
		delete(st.text, t.allocator)
		st.text = strings.clone(text, t.allocator)
		st.rev += 1
	}
	c, a := clamp(caret, 0, len(text)), clamp(anchor, 0, len(text))
	host := caret_in if node_get(t, caret_in) != nil else n
	moved := edited || st.caret != c || st.anchor != a || st.paragraph != paragraph
	if moved || st.host != host || st.rect != caret_rect || st.ink != caret_ink {
		target_caret_dirty(t, st)
		if t.caret_hosts[st.host] == n do delete_key(&t.caret_hosts, st.host)
		st.caret, st.anchor, st.paragraph = c, a, paragraph
		st.host, st.rect, st.ink = host, caret_rect, caret_ink
		st.blink_from = t.now_ms // it starts a blink where it lands
		target_caret_dirty(t, st)
	}
	t.caret_hosts[host] = n
	st.multiline, st.readonly, st.selects = multiline, readonly, handler_live(on_select)

	d.access.role = .Text_Input
	d.access.value_text = st.text
	if readonly { d.access.states += {.Readonly} } else { d.access.states -= {.Readonly} }
	d.flags += {.Focusable, .Quiet} // Quiet: a page does not light up under the pointer
	if caret_rect.h > 0 { d.flags += {.Ring_Inside} } else if .Ring_Inside not_in st.was_flags { d.flags -= {.Ring_Inside} }
	set_disabled(t, n, disabled)
	if label != "" do set_name(t, n, label)
}

// text_target_forget makes a node that was a text_target what it was.
@(private)
text_target_forget :: proc(ui: ^Ui($Msg), n: Node) {
	delete_key(&ui.target_handlers, n)
	t := &ui.tree
	st, has := &t.text_targets[n]
	if !has do return
	if d := node_get(t, n); d != nil {
		d.access.role = st.was_role
		d.access.value_text = ""
		d.access.states -= {.Readonly}
		d.flags = d.flags - {.Focusable, .Quiet, .Ring_Inside} + st.was_flags
		target_caret_dirty(t, st)
	}
	text_target_free(t, n)
}

// text_target_free gives back what the tree keeps for the text_target `n`,
// and for a caret drawn over `n`.
@(private)
text_target_free :: proc(t: ^Tree, n: Node) {
	delete_key(&t.caret_hosts, n)
	st, has := &t.text_targets[n]
	if !has do return
	if t.caret_hosts[st.host] == n do delete_key(&t.caret_hosts, st.host)
	target_ahead_drop(t, st)
	delete(st.text, t.allocator)
	delete(st.told, t.allocator)
	delete(st.keys)
	delete_key(&t.text_targets, n)
}

@(private)
text_targets_destroy :: proc(t: ^Tree) {
	for _, st in t.text_targets {
		delete(st.ahead.text, t.allocator)
		delete(st.text, t.allocator)
		delete(st.told, t.allocator)
		delete(st.keys)
	}
	delete(t.text_targets)
	delete(t.caret_hosts)
}

// target_focused is the text_target that has the keyboard, if one does:
// focused, enabled, and not behind a modal dialog.
@(private)
target_focused :: proc(t: ^Tree) -> (n: Node, st: ^Text_Target_State, ok: bool) {
	n = t.focus
	st, ok = &t.text_targets[n]
	if !ok || !focusable(t, n) do return n, st, false
	if t.modal != NODE_NONE && !node_within(t, n, t.modal) do return n, st, false
	return
}

// target_touched: the person did something in it, so the caret is shown, and
// followed when it moves.
@(private)
target_touched :: proc(t: ^Tree, st: ^Text_Target_State) {
	st.blink_from = t.now_ms
	st.follow = true
	mark_paint_dirty(t, st.host)
}

// ------------------------------------------------------------ keys and text

// text_target_key offers a key to the focused text_target. A key that types
// is left alone, as its character follows as text.
@(private)
text_target_key :: proc(ui: ^Ui($Msg), key: Key, mods: Mods) -> bool {
	t := &ui.tree
	n, st, ok := target_focused(t)
	if !ok do return false
	chord := mods & {.Ctrl, .Alt, .Super}
	if key_prints(key) {
		if chord == {} do return key == .Space && !st.readonly // …and Space presses nothing on the way
		if chord == {.Ctrl, .Alt} do return false // AltGr typing on Windows
		when ODIN_OS == .Darwin {
			if chord == {.Alt} do return false // Option types too
		}
	}
	if key == .Tab && .Ctrl in mods do return false // the way out, so the keyboard is never trapped
	when ODIN_OS != .Darwin {
		if window_nav(key, mods) do return false // Alt+Left …: the window's Back and Forward
	}
	named := false
	for k in st.keys do if k == key do named = true
	if !named do return false
	if chord != {} && shortcut_bound(ui, key, mods) do return shortcut_fire(ui, key, true, mods)
	h, has := ui.target_handlers[n]
	if !has || !handler_send(ui, h.on_key, Key_Press{key, mods}, n) do return false
	target_touched(t, st)
	return true
}

// text_target_text gives typed text to the focused text_target.
@(private)
text_target_text :: proc(ui: ^Ui($Msg), text: string) -> bool {
	n, _, ok := target_focused(&ui.tree)
	if !ok do return false
	clean := sanitize_input(text) // a key's own text is never a line break: Enter is a key
	if len(clean) == 0 do return false
	if !target_put(ui, n, clean) do return false
	ime_moved(&ui.tree)
	return true
}

// target_put sends text to replace what is selected in `n`. False when `n`
// is no text_target, or takes no text.
@(private)
target_put :: proc(ui: ^Ui($Msg), n: Node, text: string) -> bool {
	t := &ui.tree
	st, has := &t.text_targets[n]
	h, handled := ui.target_handlers[n]
	if !has || !handled || st.readonly || !focusable(t, n) do return false
	if !handler_send(ui, h.on_text, message_text(ui, n, text), n) do return false
	target_touched(t, st)
	return true
}

// target_clean is text from an input method or a reader as a text_target
// takes it: no control characters, and line breaks as "\n" where it holds
// them. The frame's temp memory, or `text` itself.
@(private)
target_clean :: proc(st: ^Text_Target_State, text: string) -> string {
	if !st.multiline || !strings.contains_any(text, "\r\n\t") do return sanitize_input(text)
	b := strings.builder_make(context.temp_allocator)
	for r, i in text {
		switch {
		case r == '\n' && i > 0 && text[i - 1] == '\r': // the second half of a "\r\n"
		case r == '\r' || r == '\n': strings.write_byte(&b, '\n')
		case r == '\t' || !is_control(r): strings.write_rune(&b, r)
		}
	}
	return strings.to_string(b)
}

// ------------------------------------------------------------ input methods

// text_target_commit is an input method's text for `n`. False when `n` is no
// text_target.
@(private)
text_target_commit :: proc(ui: ^Ui($Msg), n: Node, text: string) -> bool {
	st, has := &ui.tree.text_targets[n]
	if !has do return false
	if clean := target_clean(st, text); len(clean) > 0 do target_put(ui, n, clean)
	return true
}

// text_target_delete_around is an input method taking text back. False when
// `n` is no text_target.
@(private)
text_target_delete_around :: proc(ui: ^Ui($Msg), n: Node, before, after: int) -> bool {
	t := &ui.tree
	st, has := &t.text_targets[n]
	if !has do return false
	h, handled := ui.target_handlers[n]
	if !handled || st.readonly || !focusable(t, n) do return true
	if handler_send(ui, h.on_delete, Delete_Around{max(before, 0), max(after, 0)}, n) do target_touched(t, st)
	return true
}

// text_target_compose tells the app what is being composed in `n`, when that
// is not what it was last told.
@(private)
text_target_compose :: proc(ui: ^Ui($Msg), n: Node) {
	t := &ui.tree
	st, has := &t.text_targets[n]
	if !has do return
	text, lo, hi, _ := ime_preedit(t, n)
	if st.readonly do text, lo, hi = "", -1, -1
	if st.told == text && st.told_lo == lo && st.told_hi == hi do return
	delete(st.told, t.allocator)
	st.told = strings.clone(text, t.allocator)
	st.told_lo, st.told_hi = lo, hi
	if h, handled := ui.target_handlers[n]; handled && handler_send(ui, h.on_compose, Composition{message_text(ui, n, text), lo, hi}, n) {
		target_touched(t, st)
	}
}

// text_target_tick ends a composition whose field the keyboard has left.
// Every other change is told as it arrives (ime_apply), in order with the
// text committed beside it.
@(private)
text_target_tick :: proc(ui: ^Ui($Msg)) {
	for n, st in ui.tree.text_targets do if len(st.told) > 0 do text_target_compose(ui, n)
}

// text_target_ime is what an input method is told of the text_target `n`.
@(private)
text_target_ime :: proc(t: ^Tree, n: Node, d: ^Node_Data, st: ^Text_Target_State, info: ^Ime_Info) {
	if st.readonly do return
	info.on = true
	info.hints = {.Multiline, .Spellcheck} if st.multiline else {}
	info.surrounding, info.cursor, info.anchor = ime_window(st.text, st.caret, st.anchor)
	r, _ := target_caret_at(t, st)
	seen := rect_clip(ancestor_clip(t, n), d.abs) // a caret scrolled away leaves the method's window at the view's edge
	r.x = clamp(r.x, seen.x, seen.x + seen.w)
	r.y = clamp(r.y, seen.y, seen.y + seen.h)
	info.caret = r
}

// ---------------------------------------------------------------- the caret

// target_caret_at is where the caret is, in the tree's coordinates, and
// whether there is one to draw. Its corner is the view's own without one.
@(private)
target_caret_at :: proc(t: ^Tree, st: ^Text_Target_State) -> (r: Rect, ok: bool) {
	hd := node_get(t, st.host)
	if hd == nil do return
	r = {hd.abs.x + st.rect.x, hd.abs.y + st.rect.y, st.rect.w, st.rect.h}
	if r.w <= 0 do r.w = field_look(&t.theme).caret_width
	return r, st.rect.h > 0
}

// target_caret_dirty repaints the caret's place: the node it is drawn over,
// and where it was drawn, which may be a pixel or two outside that.
@(private)
target_caret_dirty :: proc(t: ^Tree, st: ^Text_Target_State) {
	mark_paint_dirty(t, st.host)
	if st.painted.w > 0 do damage_add(t, st.painted)
	st.painted = {}
}

// target_focus_moved: the keyboard arrived at `n` or left it.
@(private)
target_focus_moved :: proc(t: ^Tree, n: Node) {
	st, has := &t.text_targets[n]
	if !has do return
	st.blink_from = t.now_ms
	target_caret_dirty(t, st)
}

// host_caret is the caret node `n` is drawn with, when `n` is what a focused
// text_target measures its caret from.
@(private)
host_caret :: proc(t: ^Tree, n: Node) -> (r: Rect, st: ^Text_Target_State, ok: bool) {
	target, hosts := t.caret_hosts[n]
	if !hosts || target != t.focus do return
	d := node_get(t, target)
	if d == nil || .Disabled in d.flags do return
	st = &t.text_targets[target]
	if st == nil do return
	r, ok = target_caret_at(t, st)
	return
}

// paint_host_caret draws the caret over `n` and what is in it.
@(private)
paint_host_caret :: proc(t: ^Tree, n: Node, l: ^Layer, r: Rect, st: ^Text_Target_State) {
	st.painted = {r.x - 1, r.y - 1, r.w + 2, r.h + 2}
	if !caret_shown(t, n, &st.blink_from) do return
	ink := st.ink if st.ink.a > 0 else field_look(&t.theme).caret
	ink.a *= t.paint_opacity
	append(&l.cmds, Draw_Rect{rect = r, color = ink})
}

// text_target_follow scrolls the caret into view after the person typed or
// moved it. True when it scrolled, so another frame is wanted. A caret whose
// page is not built yet is followed when it is.
@(private)
text_target_follow :: proc(t: ^Tree) -> bool {
	st, has := &t.text_targets[t.focus]
	if !has || !st.follow do return false
	r, ok := target_caret_at(t, st)
	if !ok do return false
	st.follow = false
	return scroll_rect_into_view(t, st.host, r)
}

// ----------------------------------------------------------- screen readers

// target_told is the text a reader is given, with what it has just asked for
// already in it.
@(private)
target_told :: proc(st: ^Text_Target_State) -> (text: string, caret, anchor: int) {
	if st.ahead.on do return st.ahead.text, st.ahead.caret, st.ahead.anchor
	return st.text, st.caret, st.anchor
}

@(private)
target_ahead_set :: proc(t: ^Tree, st: ^Text_Target_State, text: string, caret, anchor: int) {
	owned := strings.clone(text, t.allocator)
	target_ahead_drop(t, st)
	st.ahead = {on = true, text = owned, caret = caret, anchor = anchor}
}

// target_ahead_drop goes back to what the app says.
@(private)
target_ahead_drop :: proc(t: ^Tree, st: ^Text_Target_State) {
	delete(st.ahead.text, t.allocator)
	st.ahead = {}
}

// text_target_select asks the app for the selection a reader wants.
@(private)
text_target_select :: proc(ui: ^Ui($Msg), n: Node, anchor, caret: int) -> bool {
	t := &ui.tree
	st, has := &t.text_targets[n]
	h, handled := ui.target_handlers[n]
	if !has || !handled || !handler_live(h.on_select) || !focusable(t, n) do return false
	text, c0, a0 := target_told(st)
	a := grapheme_snap(text, clamp(anchor, 0, len(text)))
	c := grapheme_snap(text, clamp(caret, 0, len(text)))
	if a == a0 && c == c0 do return true
	if !handler_send(ui, h.on_select, Text_Range{anchor = a, caret = c}, n) do return false
	target_ahead_set(t, st, text, c, a)
	target_touched(t, st)
	return true
}

// text_target_edit is a reader's edit: the selection it means, then the text
// for it, so the app has one way in for both.
@(private)
text_target_edit :: proc(ui: ^Ui($Msg), n: Node, from, to: int, text: string) -> bool {
	t := &ui.tree
	st, has := &t.text_targets[n]
	if !has || st.readonly do return false
	if !text_target_select(ui, n, from, to) do return false
	clean := target_clean(st, text)
	now, c, a := target_told(st)
	lo, hi := min(a, c), max(a, c)
	if lo == hi && len(clean) == 0 do return true
	if !target_put(ui, n, clean) do return false
	after := strings.concatenate({now[:lo], clean, now[hi:]}, context.temp_allocator)
	target_ahead_set(t, st, after, lo + len(clean), lo + len(clean))
	return true
}

// text_target_clip cuts, copies or pastes for a reader.
@(private)
text_target_clip :: proc(ui: ^Ui($Msg), n: Node, act: A11y_Clip) -> bool {
	t := &ui.tree
	st, has := &t.text_targets[n]
	if !has do return false
	text, c, a := target_told(st)
	lo, hi := min(a, c), max(a, c)
	switch act {
	case .Copy, .Cut:
		if act == .Cut && st.readonly do return false
		if lo == hi || t.clipboard.set == nil do return false
		if !t.clipboard.set(t.clipboard.user, text[lo:hi]) do return false
		return act == .Copy || text_target_edit(ui, n, lo, hi, "")
	case .Paste:
		if st.readonly || t.clipboard.get == nil do return false
		pasted, got := t.clipboard.get(t.clipboard.user, context.temp_allocator)
		if !got || len(target_clean(st, pasted)) == 0 do return false
		return text_target_edit(ui, n, a, c, pasted)
	}
	return false
}
