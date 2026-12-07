package main

// colour_parity — one sRGB colour drawn four ways, which must all look the
// same: a square drawn from vertices, a picture, an sRGB canvas, and a linear
// canvas holding the same colour's linear values. A picture or canvas that
// is decoded the wrong number of times shows lighter or darker than the
// square beside it.
//
//	./build.sh spike colour_parity run
//	(capture the window; the four squares' middles should read the same)

import "core:fmt"
import "core:math"
import "baldr:baldr"

SIDE :: 160
C    :: [3]u8{20, 200, 60} // sRGB

State :: struct {
	g:     baldr.Gpu,
	pic:   baldr.Image,
	srgb:  baldr.Canvas,
	lin:   baldr.Canvas,
	ready: bool,
}

Msg :: union { baldr.Gpu }

srgb_decode :: proc(c: u8) -> f32 {
	v := f32(c) / 255
	return v / 12.92 if v <= 0.04045 else math.pow((v + 0.055) / 1.055, 2.4)
}

update :: proc(s: ^State, m: Msg) -> baldr.Cmd(Msg) {
	switch v in m {
	case baldr.Gpu:
		s.g = v
		ok1, ok2: bool
		s.srgb, ok1 = baldr.canvas_create(v, {SIDE, SIDE}, .RGBA8, .sRGB)
		s.lin, ok2 = baldr.canvas_create(v, {SIDE, SIDE}, .RGBA16, .Linear)
		fmt.eprintfln("colour_parity: canvases made %v %v", ok1, ok2)
		baldr.canvas_fill(v, s.srgb, 0, 0, SIDE, SIDE, {f32(C[0]) / 255, f32(C[1]) / 255, f32(C[2]) / 255, 1})
		baldr.canvas_fill(v, s.lin, 0, 0, SIDE, SIDE, {srgb_decode(C[0]), srgb_decode(C[1]), srgb_decode(C[2]), 1})
		s.ready = true
	}
	return {}
}

square :: proc(p: ^baldr.Painter) {
	baldr.draw_rect(p, p.rect, baldr.rgb(u32(C[0]) << 16 | u32(C[1]) << 8 | u32(C[2])))
}

view :: proc(s: ^State, ui: ^baldr.Ui(Msg)) {
	baldr.row(ui, flex = 1, padding = .md, gap = .md, align = .Start); defer baldr.end(ui)
	names := [4]string{"vertices", "picture", "canvas sRGB 8", "canvas linear 16"}
	for name, i in names {
		baldr.column(ui, gap = .xs, key = u64(i + 1)); defer baldr.end(ui)
		baldr.text(ui, name, role = .Caption)
		switch i {
		case 0: baldr.custom(ui, square, width = SIDE, height = SIDE)
		case 1: baldr.image(ui, &s.pic, width = SIDE, height = SIDE)
		case 2: if s.ready do baldr.canvas(ui, s.g, s.srgb, width = SIDE, height = SIDE, label = name)
		case 3: if s.ready do baldr.canvas(ui, s.g, s.lin, width = SIDE, height = SIDE, label = name)
		}
	}
}

init :: proc() -> State {
	s: State
	px := make([]u8, SIDE * SIDE * 4, context.temp_allocator)
	for i := 0; i < len(px); i += 4 do px[i], px[i + 1], px[i + 2], px[i + 3] = C[0], C[1], C[2], 255
	s.pic, _ = baldr.image_from_rgba(SIDE, SIDE, px)
	return s
}

main :: proc() {
	baldr.run(baldr.App(State, Msg){
		title = "Colour parity", app_id = "dev.baldr.colour_parity", size = {4 * (SIDE + 16) + 32, SIDE + 80},
		init = init,
		start = proc(s: ^State) -> baldr.Cmd(Msg) { return baldr.gpu_open(Msg, proc(e: baldr.Ev(baldr.Gpu)) -> Msg { return e.value }) },
		update = update,
		view = view,
	})
}
