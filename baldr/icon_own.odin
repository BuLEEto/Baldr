package baldr

// An app's own icons. Each gets the next number after the last Lucide icon,
// so every `icon` parameter takes it as it takes a built-in one, and it is
// drawn the same way: in one colour, from the atlas, at any size.

import "base:runtime"
import "core:slice"
import "core:strings"
import "core:sync"

@(private)
Own_Icon :: struct {
	name: string,
	svg:  []u8,
}

// The program's, not a window's: an Icon means the same in every window, as
// a built-in one does. Added from any thread and read while drawing, so
// behind a lock; never removed, so an Icon handed out stays valid.
@(private)
own_icons: struct {
	lock: sync.Mutex,
	list: [dynamic]Own_Icon,
}

// icon_add makes `svg`, the bytes of an SVG file, an icon called `name`
// that any `icon` parameter takes. Like Lucide's icons it is drawn in one
// colour (the text's, or the colour it is given), so it follows the theme,
// a disabled control and high contrast: every painted part takes that
// colour and keeps its own opacity. The name and bytes are copied and kept
// for the rest of the run.
//
// Adding a name again gives the icon it already has if the drawing is the
// same, and fails if it is not. A file that does not parse, or draws
// nothing, fails. The number is this run's only: save the name, and find it
// again with icon_named.
icon_add :: proc(name: string, svg: []u8) -> (which: Icon, ok: bool) {
	if name == "" do return .None, false
	if !mask_has_ink(own_icon_mask(svg, 24, context.temp_allocator)) do return .None, false
	sync.guard(&own_icons.lock)
	for o, i in own_icons.list do if o.name == name {
		if string(o.svg) != string(svg) do return .None, false
		return own_icon(i), true
	}
	if len(Icon) + len(own_icons.list) > int(max(u16)) do return .None, false
	// The heap, not the caller's allocator: these outlive whatever context added them.
	heap := runtime.heap_allocator()
	if own_icons.list.allocator.procedure == nil do own_icons.list.allocator = heap
	append(&own_icons.list, Own_Icon{name = strings.clone(name, heap), svg = slice.clone(svg, heap)})
	return own_icon(len(own_icons.list) - 1), true
}

// icon_named finds an icon by name: the app's own first, then Lucide's (by
// the name lucide.dev gives it, as `folder-open`).
icon_named :: proc(name: string) -> (which: Icon, ok: bool) {
	if name == "" do return .None, false
	{
		sync.guard(&own_icons.lock)
		for o, i in own_icons.list do if o.name == name do return own_icon(i), true
	}
	for n, ic in ICON_NAMES do if ic != .None && n == name do return ic, true
	return .None, false
}

// icon_name is the name `which` was added or built in under; "" for .None
// or a number no icon has. Use it rather than ICON_NAMES, which holds only
// the built-in ones. The string is the toolkit's and lasts the whole run.
icon_name :: proc(which: Icon) -> string {
	if int(which) < len(Icon) do return ICON_NAMES[which]
	sync.guard(&own_icons.lock)
	if i := int(which) - len(Icon); i < len(own_icons.list) do return own_icons.list[i].name
	return ""
}

@(private)
own_icon :: proc(i: int) -> Icon {
	return Icon(len(Icon) + i)
}

// icon_mask draws `which` px × px as coverage, 0 to 255: nil for .None or a
// number no icon has.
@(private)
icon_mask :: proc(which: Icon, px: int, allocator := context.temp_allocator) -> []u8 {
	if which == .None || px <= 0 do return nil
	if int(which) < len(Icon) {
		scale := f32(px) / 24
		return svg_raster(svg_flatten(ICON_PATHS[which], scale, context.temp_allocator), px, px, 2 * scale, allocator)
	}
	svg: []u8
	{
		sync.guard(&own_icons.lock)
		if i := int(which) - len(Icon); i < len(own_icons.list) do svg = own_icons.list[i].svg
	}
	return own_icon_mask(svg, px, allocator) if svg != nil else nil
}

// own_icon_mask draws an SVG with every paint in one colour (GTK's rule for
// symbolic icons), so its alpha is the icon.
@(private)
own_icon_mask :: proc(svg: []u8, px: int, allocator := context.temp_allocator) -> []u8 {
	white := Color{1, 1, 1, 1}
	colors := Svg_Colors{text = white, highlight = white, positive = white, neutral = white, negative = white, symbolic = true}
	img, ok := svg_render(svg, px, px, &colors, nil, context.temp_allocator)
	if !ok do return nil
	mask := make([]u8, px * px, allocator)
	for &a, i in mask do a = img.pixels[i * 4 + 3]
	return mask
}

@(private)
mask_has_ink :: proc(mask: []u8) -> bool {
	for a in mask do if a > 0 do return true
	return false
}
