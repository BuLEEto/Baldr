package baldr

@(require) import "core:image"
@(require) import "core:testing"

// A CMYK JPEG shows its colours, opaque, not its inks.
when ODIN_TEST || #config(BALDR_TESTS, false) {

// Four patches of ink, three with black in them. The colours are Pillow's
// reading of the same file.
@(test)
a_cmyk_jpeg_shows_its_colours :: proc(t: ^testing.T) {
	data := #load("../assets/test/jpeg/cmyk.jpg")
	testing.expect(t, jpeg_adobe(data), "Photoshop's storage, as most CMYK JPEGs are")
	img, ok := image_load(data)
	defer image_destroy(&img)
	testing.expect(t, ok, "decoded")
	testing.expect(t, img.width == 64 && img.height == 16, "its size")
	want := [4][3]u8{{155, 33, 33}, {0, 255, 255}, {55, 55, 55}, {190, 146, 31}}
	for w, i in want {
		at := (8 * img.width + i * 16 + 8) * 4
		px := img.pixels[at:at + 4]
		for ch in 0 ..< 3 {
			testing.expectf(t, abs(int(px[ch]) - int(w[ch])) <= 4, "patch %d is %v, Pillow reads %v", i, px, w)
		}
		testing.expectf(t, px[3] == 255, "patch %d is opaque, not its black read as alpha (%v)", i, px)
	}
}

// Inverted or not, eight bits or sixteen: what is left of white once the
// ink and the black are laid down.
@(test)
cmyk_turns_into_rgb_both_ways_and_at_both_depths :: proc(t: ^testing.T) {
	testing.expect(t, !jpeg_adobe([]u8{0xFF, 0xD8, 0xFF, 0xDA, 0x00, 0x02}), "no APP14: not Adobe's")
	one :: proc(t: ^testing.T, inks: [4]u8, inverted: bool, want: [4]u8) {
		img := image.Image{width = 1, height = 1, channels = 4, depth = 8}
		defer delete(img.pixels)
		append(&img.pixels, inks[0], inks[1], inks[2], inks[3])
		cmyk_to_rgba(&img, inverted)
		got := [4]u8{img.pixels[0], img.pixels[1], img.pixels[2], img.pixels[3]}
		testing.expectf(t, got == want, "%v inverted %v: %v, want %v", inks, inverted, got, want)
	}
	one(t, {0, 200, 200, 100}, false, {155, 33, 33, 255})
	one(t, {255, 55, 55, 155}, true, {155, 33, 33, 255})
	one(t, {0, 0, 0, 0}, false, {255, 255, 255, 255}) // no ink: white
	one(t, {0, 0, 0, 255}, false, {0, 0, 0, 255})     // all black

	wide := image.Image{width = 1, height = 1, channels = 4, depth = 16}
	defer delete(wide.pixels)
	for v in ([4]u16{65535, 14135, 14135, 39835}) do append(&wide.pixels, u8(v), u8(v >> 8)) // inverted, as Adobe stores it
	cmyk_to_rgba(&wide, true)
	px := ([^]u16)(raw_data(wide.pixels))[:4]
	testing.expectf(t, abs(int(px[0]) - 39835) <= 1 && abs(int(px[1]) - 8592) <= 1 && px[3] == 65535, "sixteen bits: %v", px)
}

}
