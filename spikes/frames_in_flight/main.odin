package main

// frames_in_flight — two windows redrawn back to back on every tick, to show
// whether a frame can be drawn from vertices written for another one while it
// was still on the GPU.
//
// A is a frosted card over a grid of small red squares on white: thousands of
// vertices, read only after the card's blur passes, so its frame stays on the
// GPU a while. B is one blue square filling the window. If a renderer writes
// a vertex buffer the GPU is still reading, B's vertices land under A's frame
// and blue shows in A (or A's land in B and B loses its blue).
//
// Count the screen's blue: it should be B's area and nothing else, in every
// capture. On macOS, while it runs:
//
//	./build.sh spike frames_in_flight run
//	screencapture -x shot.png        # a few, a beat apart

import "core:fmt"
import "baldr:baldr"

WIN_A :: u64(1)
WIN_B :: u64(2)

BLUE :: 0x1440FF
RED  :: 0xE61414

State :: struct {
	round: int,
}

Msg :: enum { Tick, Quit }

surfaces :: proc(s: ^State, out: ^[dynamic]baldr.Surface_Desc(Msg)) {
	append(out, baldr.Surface_Desc(Msg){tag = WIN_A, title = "A: red grid", size = {640, 480}, position = [2]i32{80, 120}, fixed_size = true, on_close = Msg.Quit})
	append(out, baldr.Surface_Desc(Msg){tag = WIN_B, title = "B: blue", size = {320, 240}, position = [2]i32{800, 120}, fixed_size = true, on_close = Msg.Quit})
}

subscriptions :: proc(s: ^State, out: ^[dynamic]baldr.Sub(Msg)) {
	append(out, baldr.every(Msg, 250, Msg.Tick))
}

update :: proc(s: ^State, m: Msg) -> baldr.Cmd(Msg) {
	switch m {
	case .Tick: s.round += 1
	case .Quit: return baldr.quit(Msg)
	}
	return {}
}

grid :: proc(p: ^baldr.Painter) {
	for y := p.rect.y; y + 6 <= p.rect.y + p.rect.h; y += 8 {
		for x := p.rect.x; x + 6 <= p.rect.x + p.rect.w; x += 8 {
			baldr.draw_rect(p, {x, y, 6, 6}, baldr.rgb(RED))
		}
	}
}

fill :: proc(p: ^baldr.Painter) {
	baldr.draw_rect(p, p.rect, baldr.rgb(BLUE))
}

view :: proc(s: ^State, ui: ^baldr.Ui(Msg)) {
	// Keyed by the round, so both windows are rebuilt and redrawn on every tick.
	switch ui.surface.tag {
	case WIN_A:
		baldr.column(ui, flex = 1, gap = .sm, padding = .md); defer baldr.end(ui)
		baldr.card(ui, glass = true, width = 200); {
			defer baldr.end(ui)
			baldr.text(ui, fmt.tprintf("round %d", s.round))
		}
		baldr.custom(ui, grid, flex = 1, key = u64(s.round) + 1)
	case WIN_B:
		baldr.column(ui, flex = 1); defer baldr.end(ui)
		baldr.custom(ui, fill, flex = 1, key = u64(s.round) + 1)
	}
}

main :: proc() {
	err := baldr.run(baldr.App(State, Msg){update = update, view = view, surfaces = surfaces, subscriptions = subscriptions, app_id = "baldr.frames_in_flight"})
	if err != .None do fmt.eprintln("exit:", err)
}
