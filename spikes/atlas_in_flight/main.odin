package main

// atlas_in_flight — a picture that changes colour every frame, drawn after
// enough frosted glass that each frame stays on the GPU longer than the next
// takes to prepare, to show whether a frame can sample the pixels uploaded
// for the one after it.
//
// The picture alternates green and magenta, and beside it a square drawn in
// the colour the picture should be this frame. If an upload goes straight
// into the texture while the frame before is still sampling it, that frame
// shows next frame's colour beside its own square.
//
// Count the captures where the picture and the square differ: there should be
// none. On macOS, while it runs:
//
//	./build.sh spike atlas_in_flight run
//	screencapture -x shot.png        # a few, a beat apart

import "core:fmt"
import "baldr:baldr"

SIDE  :: 256
GLASS :: 20

GREEN   :: [4]u8{20, 200, 60, 255}
MAGENTA :: [4]u8{230, 20, 210, 255}

State :: struct {
	round: int,
	pic:   baldr.Image,
}

Msg :: enum { Tick }

subscriptions :: proc(s: ^State, out: ^[dynamic]baldr.Sub(Msg)) {
	append(out, baldr.every(Msg, 16, Msg.Tick))
}

colour_of :: proc(round: int) -> [4]u8 { return GREEN if round % 2 == 0 else MAGENTA }

update :: proc(s: ^State, m: Msg) -> baldr.Cmd(Msg) {
	s.round += 1
	c := colour_of(s.round)
	for i := 0; i < len(s.pic.pixels); i += 4 do s.pic.pixels[i], s.pic.pixels[i + 1], s.pic.pixels[i + 2], s.pic.pixels[i + 3] = c[0], c[1], c[2], c[3]
	baldr.image_touch(&s.pic, 0, 0, s.pic.width, s.pic.height)
	return {}
}

// square is drawn in this frame's colour from vertices alone: what the
// picture beside it should match.
square :: proc(p: ^baldr.Painter) {
	c := colour_of((^State)(p.user).round)
	baldr.draw_rect(p, p.rect, baldr.rgba(f32(c[0]) / 255, f32(c[1]) / 255, f32(c[2]) / 255))
}

view :: proc(s: ^State, ui: ^baldr.Ui(Msg)) {
	baldr.column(ui, flex = 1, gap = .sm, padding = .md); defer baldr.end(ui)
	// Each card blurs everything drawn before it: the frame's GPU time.
	baldr.wrap(ui, gap = .xs); {
		defer baldr.end(ui)
		for i in 0 ..< GLASS {
			baldr.card(ui, glass = true, width = 110); {
				defer baldr.end(ui)
				baldr.text(ui, fmt.tprintf("%d", i))
			}
		}
	}
	// Keyed by the round, so the picture and the square are drawn afresh.
	baldr.row(ui, gap = .md); {
		defer baldr.end(ui)
		baldr.image(ui, &s.pic, width = SIDE, height = SIDE, key = u64(s.round) + 1)
		baldr.custom(ui, square, s, width = SIDE, height = SIDE, key = u64(s.round) + 1)
	}
}

init :: proc() -> State {
	s: State
	px := make([]u8, SIDE * SIDE * 4, context.temp_allocator)
	s.pic, _ = baldr.image_from_rgba(SIDE, SIDE, px)
	return s
}

main :: proc() {
	err := baldr.run(baldr.App(State, Msg){init = init, update = update, view = view, subscriptions = subscriptions,
		title = "atlas in flight", size = {760, 560}, app_id = "baldr.atlas_in_flight"})
	if err != .None do fmt.eprintln("exit:", err)
}
