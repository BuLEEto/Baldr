package baldr

// Print-ready JPEGs are often CMYK. Odin's decoder returns the inks as
// stored, labelled in the image's metadata, so they are turned into RGB here.

import "core:image"

// jpeg_adobe says whether a JPEG has Adobe's APP14 segment. Its CMYK is
// stored inverted, as Photoshop writes it: 255 is no ink. Only the headers
// before the first scan are read.
@(private)
jpeg_adobe :: proc(d: []u8) -> bool {
	for i := 2; i + 4 <= len(d); {
		if d[i] != 0xFF do return false
		m := d[i + 1]
		switch {
		case m == 0xFF:                                        i += 1 // fill
		case m == 0xD8 || m == 0x01 || (m >= 0xD0 && m <= 0xD7): i += 2 // no length
		case m == 0xDA || m == 0xD9:                           return false // the scan: no headers after it
		case:
			n := int(d[i + 2]) << 8 | int(d[i + 3])
			if n < 2 || i + 2 + n > len(d) do return false
			if m == 0xEE && n >= 7 && string(d[i + 4:i + 9]) == "Adobe" do return true
			i += 2 + n
		}
	}
	return false
}

// cmyk_to_rgba turns a decoded CMYK image's four channels into RGB with an
// opaque alpha, in place: each colour is what is left of white once its ink
// and the black are laid down. `inverted` is Adobe's storage (jpeg_adobe).
@(private)
cmyk_to_rgba :: proc(img: ^image.Image, inverted: bool) {
	if img.channels != 4 do return
	switch img.depth {
	case 8:
		px := img.pixels[:]
		for i := 0; i + 4 <= len(px); i += 4 {
			c, m, y, k := u32(px[i]), u32(px[i + 1]), u32(px[i + 2]), u32(px[i + 3])
			if !inverted do c, m, y, k = 255 - c, 255 - m, 255 - y, 255 - k
			px[i], px[i + 1], px[i + 2], px[i + 3] = u8((c * k + 127) / 255), u8((m * k + 127) / 255), u8((y * k + 127) / 255), 255
		}
	case 16:
		px := ([^]u16)(raw_data(img.pixels))[:len(img.pixels) / 2]
		for i := 0; i + 4 <= len(px); i += 4 {
			c, m, y, k := u64(px[i]), u64(px[i + 1]), u64(px[i + 2]), u64(px[i + 3])
			if !inverted do c, m, y, k = 65535 - c, 65535 - m, 65535 - y, 65535 - k
			px[i], px[i + 1], px[i + 2], px[i + 3] = u16((c * k + 32767) / 65535), u16((m * k + 32767) / 65535), u16((y * k + 32767) / 65535), 65535
		}
	}
}
