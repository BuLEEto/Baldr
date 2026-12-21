// 40_page_editor — typing on a page the app draws itself. The words are the
// app's own, a list of paragraphs set with `typeset` and shown at a zoom with
// `typeset_view`; `text_target` makes the page somewhere to type. The app
// does what it is told to its text, and gets a blinking caret, the clipboard,
// input methods and screen readers with it.
//
// Click and drag to place the caret and select, type, press Enter to split a
// paragraph and Backspace at its start to join it to the one before. A real
// editor would add undo and selections over several paragraphs: both are the
// app's, as the text is.
//
//   ./build.sh example 40_page_editor run
package main

import "core:strings"
import "baldr:baldr"

PAGE_W :: f32(440) // the measure the text is set to, whatever the zoom
SIZE   :: f32(16)
ZOOM   :: f32(1.25)
PAPER  := baldr.rgb(0xFFFFFF)
INK    := baldr.rgb(0x1C1B1A)
WASH   := baldr.rgb(0xBCD7FF)

Para :: struct {
	id:    u64,
	text:  string,         // ours
	set:   baldr.Typeset,
	stale: bool,           // its words changed: set it again
	view:  baldr.Node,     // where it was drawn, to tell which one a press landed on
}

State :: struct {
	paras:         [dynamic]Para,
	at:            int,    // the paragraph the caret is in
	caret, anchor: int,    // bytes into it
	comp:          string, // what an input method is composing at the caret (ours)
	comp_at:       int,    // …and its cursor in that
	next_id:       u64,
	fonts:         bool,   // the installed fonts were known when the paragraphs were set
}

Msg :: union { Type, Press, Compose, Take_Back, Select, Point, Copy, Paste, Pasted }
Type      :: struct { text: string }
Press     :: struct { key: baldr.Key, mods: baldr.Mods }
Compose   :: struct { comp: baldr.Composition }
Take_Back :: struct { around: baldr.Delete_Around }
Select    :: struct { range: baldr.Text_Range }
Point     :: struct { view: baldr.Node, pos: [2]f32, press: bool }
Copy      :: struct { cut: bool }
Paste     :: struct {}
Pasted    :: struct { text: string }

add_para :: proc(s: ^State, i: int, text: string) {
	s.next_id += 1
	inject_at(&s.paras, i, Para{id = s.next_id, text = strings.clone(text), stale = true})
}

set_text :: proc(p: ^Para, parts: ..string) {
	now := strings.concatenate(parts)
	delete(p.text)
	p.text, p.stale = now, true
}

// put replaces the selection: every edit there is comes through here.
put :: proc(s: ^State, text: string) {
	lo, hi := min(s.caret, s.anchor), max(s.caret, s.anchor)
	rest := text
	for {
		p := &s.paras[s.at]
		nl := strings.index_byte(rest, '\n')
		if nl < 0 {
			set_text(p, p.text[:lo], rest, p.text[hi:])
			s.caret = lo + len(rest)
			break
		}
		add_para(s, s.at + 1, p.text[hi:]) // moves `paras`: `p` is taken again
		p = &s.paras[s.at]
		set_text(p, p.text[:lo], rest[:nl])
		rest = rest[nl + 1:]
		s.at, lo, hi = s.at + 1, 0, 0
	}
	s.anchor = s.caret
}

// go puts the caret at byte `to` of paragraph `at`, selecting on the way when
// `extend` holds and it stays in the paragraph.
go :: proc(s: ^State, at, to: int, extend := false) {
	extend := extend && at == s.at
	s.paras[s.at].stale |= len(s.comp) > 0 // what is being composed goes with the caret
	s.at = clamp(at, 0, len(s.paras) - 1)
	s.paras[s.at].stale |= len(s.comp) > 0
	s.caret = to
	if !extend do s.anchor = to
}

// hit is the byte of paragraph `i` nearest `pos`, past what is being composed
// there, which is shown but is not in its text.
hit :: proc(s: ^State, i: int, pos: [2]f32) -> int {
	at := baldr.typeset_hit(&s.paras[i].set, pos)
	if i == s.at && at > s.caret do at = max(at - len(s.comp), s.caret)
	return at
}

press :: proc(s: ^State, key: baldr.Key, mods: baldr.Mods) {
	p := &s.paras[s.at]
	extend, word := .Shift in mods, .Ctrl in mods
	back := baldr.word_prev(p.text, s.caret) if word else baldr.grapheme_prev(p.text, s.caret)
	ahead := baldr.word_next(p.text, s.caret) if word else baldr.grapheme_next(p.text, s.caret)
	#partial switch key {
	case .Enter: put(s, "\n")
	case .Left:
		if s.caret > 0 { go(s, s.at, back, extend) } else if s.at > 0 { go(s, s.at - 1, len(s.paras[s.at - 1].text)) }
	case .Right:
		if s.caret < len(p.text) { go(s, s.at, ahead, extend) } else if s.at + 1 < len(s.paras) { go(s, s.at + 1, 0) }
	case .Up, .Down:
		r := baldr.typeset_caret(&p.set, s.caret)
		y := r.y - 1 if key == .Up else r.y + r.h + 1
		switch {
		case y >= 0 && y < p.set.size.y: go(s, s.at, hit(s, s.at, {r.x, y}), extend)
		case key == .Up && s.at > 0:
			go(s, s.at - 1, hit(s, s.at - 1, {r.x, s.paras[s.at - 1].set.size.y - 1}))
		case key == .Down && s.at + 1 < len(s.paras):
			go(s, s.at + 1, hit(s, s.at + 1, {r.x, 1}))
		}
	case .Home, .End:
		l := p.set.lines[baldr.typeset_line_of(&p.set, s.caret)]
		go(s, s.at, l.start if key == .Home else l.end, extend)
	case .Backspace, .Delete:
		if s.caret == s.anchor {
			if key == .Backspace && s.caret == 0 && s.at > 0 { // joined to the one before
				gone := s.paras[s.at]
				ordered_remove(&s.paras, s.at)
				go(s, s.at - 1, len(s.paras[s.at - 1].text))
				set_text(&s.paras[s.at], s.paras[s.at].text, gone.text)
				delete(gone.text)
				baldr.typeset_destroy(&gone.set)
				return
			}
			s.anchor = back if key == .Backspace else ahead
		}
		put(s, "")
	}
}

update :: proc(s: ^State, m: Msg) -> baldr.Cmd(Msg) {
	p := &s.paras[s.at]
	lo, hi := min(s.caret, s.anchor), max(s.caret, s.anchor)
	switch v in m {
	case Type:   put(s, v.text)
	case Pasted: put(s, v.text)
	case Press:  press(s, v.key, v.mods)
	case Select: go(s, s.at, v.range.anchor); go(s, s.at, v.range.caret, extend = true)
	case Compose:
		delete(s.comp)
		s.comp = strings.clone(v.comp.text)
		s.comp_at = v.comp.hi if v.comp.hi >= 0 else len(s.comp)
		p.stale = true
	case Take_Back:
		from := max(lo - v.around.before, 0)
		set_text(p, p.text[:from], p.text[lo:hi], p.text[min(hi + v.around.after, len(p.text)):])
		s.caret, s.anchor = s.caret - (lo - from), s.anchor - (lo - from)
	case Point:
		for &q, i in s.paras do if q.view == v.view {
			go(s, i, hit(s, i, v.pos / ZOOM), extend = !v.press)
			break
		}
	case Copy:
		if lo == hi do return {}
		cmd := baldr.copy_text(Msg, p.text[lo:hi])
		if v.cut do put(s, "")
		return cmd
	case Paste:
		return baldr.paste(Msg, proc(e: baldr.Ev(baldr.Pasted)) -> Msg { return Pasted{e.value.text} })
	}
	return {}
}

// set_para sets a paragraph whose words changed, with what is being composed
// shown in it, underlined, though it is no part of the text.
set_para :: proc(s: ^State, ui: ^baldr.Ui(Msg), p: ^Para, composing: bool) {
	if !p.stale do return
	p.stale = false
	baldr.typeset_destroy(&p.set)
	comp := s.comp if composing else ""
	at := s.caret if composing else 0
	shown := strings.concatenate({p.text[:at], comp, p.text[at:]}, context.temp_allocator)
	runs := []baldr.Typeset_Run{{end = at}, {end = at + len(comp), underline = true}, {end = len(shown)}}
	p.set, _ = baldr.typeset(&ui.tree, shown, {size = SIZE, wrap_width = PAGE_W, runs = runs})
}

view :: proc(s: ^State, ui: ^baldr.Ui(Msg)) {
	baldr.shortcut(ui, "Ctrl+C", Copy{})
	baldr.shortcut(ui, "Ctrl+X", Copy{cut = true})
	baldr.shortcut(ui, "Ctrl+V", Paste{})
	baldr.scroll(ui, flex = 1, padding = .xl, align = .Center); defer baldr.end(ui)
	if ready := baldr.fonts_ready(&ui.tree); ready != s.fonts { // a letter set before its font was found is a box until it is set again
		s.fonts = ready
		for &p in s.paras do p.stale = true
	}
	page := baldr.column(ui, padding = 40, gap = 10, bg = PAPER, width = PAGE_W * ZOOM + 80); defer baldr.end(ui)
	for &p, i in s.paras {
		set_para(s, ui, &p, i == s.at)
		baldr.stack(ui, key = p.id); defer baldr.end(ui)
		if i == s.at do for r, k in baldr.typeset_rects(&p.set, s.caret, s.anchor, context.temp_allocator) {
			baldr.column(ui, offset = {r.x * ZOOM, r.y * ZOOM}, width = r.w * ZOOM, height = r.h * ZOOM, bg = WASH, key = u64(k) + 1)
			baldr.end(ui)
		}
		p.view = baldr.typeset_view(ui, &p.set, ink = INK, scale = ZOOM)
		baldr.pointer_samples(ui, p.view, on_samples)
	}
	p := &s.paras[s.at]
	c := baldr.typeset_caret(&p.set, s.caret + s.comp_at)
	baldr.text_target(ui, page, p.text, s.caret, s.anchor, on_text = on_text, on_key = on_key,
		on_compose = on_compose, on_delete = on_delete, on_select = on_select, paragraph = p.id,
		caret_rect = {c.x * ZOOM, c.y * ZOOM, 0, c.h * ZOOM}, caret_in = p.view, caret_ink = INK, label = "Letter")
}

on_text    :: proc(e: baldr.Ev(string)) -> Msg { return Type{e.value} }
on_key     :: proc(e: baldr.Ev(baldr.Key_Press)) -> Msg { return Press{e.value.key, e.value.mods} }
on_compose :: proc(e: baldr.Ev(baldr.Composition)) -> Msg { return Compose{e.value} }
on_delete  :: proc(e: baldr.Ev(baldr.Delete_Around)) -> Msg { return Take_Back{e.value} }
on_select  :: proc(e: baldr.Ev(baldr.Text_Range)) -> Msg { return Select{e.value} }

on_samples :: proc(e: baldr.Ev(baldr.Pointer_Samples)) -> Msg {
	out := Point{view = e.node}
	for q in e.value.samples do if .Left in q.buttons { // a drag's last place, and whether it began here
		out.pos = q.pos
		if q.kind == .Press do out.press = true
	}
	return out if out.pos != {} else nil
}

main :: proc() {
	baldr.run(baldr.App(State, Msg){
		title = "Page editor", app_id = "baldr.page_editor", size = {760, 620},
		init = proc() -> (s: State) {
			add_para(&s, 0, "Dear Ada,")
			add_para(&s, 1, "The words on this page are the app's own: it keeps them, sets them and draws them. Click anywhere and type; what you type, an input method composes or a screen reader dictates comes to the app as text to put in.")
			add_para(&s, 2, "Yours, Charles")
			return
		},
		update = update,
		view = view,
	})
}
