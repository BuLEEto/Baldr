package baldr

@(require) import "core:testing"
@(require) import "baldr:gpu"

// Test files are part of the package, so everything that imports Baldr
// type-checks them too: they sit behind this `when` so an app does not pay
// for them. ODIN_TEST is set by `odin test`; BALDR_TESTS lets ./build.sh
// check look inside too.
when ODIN_TEST || #config(BALDR_TESTS, false) {

// An app's own icons. The list is the program's, and tests run side by
// side, so each test adds names no other test uses.

// Two colours and a translucent disc on a 32-unit box: drawn at 32 px a
// unit is a pixel.
@(private = "file")
OWN_TWO_COLOURS :: `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 32 32">
<circle cx="16" cy="16" r="14" fill="#3b82f6" opacity="0.3"/>
<path d="M12 6v20M20 6v20" fill="none" stroke="#ef4444" stroke-width="2.5"/>
</svg>`

@(private = "file")
Own_Icon_Msg :: struct {}

@(test)
an_apps_own_icon_is_drawn_in_one_colour :: proc(t: ^testing.T) {
	which, ok := icon_add("test-own-two-colours", transmute([]u8)string(OWN_TWO_COLOURS))
	testing.expect(t, ok)
	testing.expect(t, int(which) >= len(Icon), "numbered after the built-in icons")
	testing.expect_value(t, icon_name(which), "test-own-two-colours")
	found, named := icon_named("test-own-two-colours")
	testing.expect(t, named && found == which)

	// Every paint becomes coverage: the strokes are solid, the disc keeps its 30%, its colours are gone.
	mask := icon_mask(which, 32)
	testing.expect_value(t, len(mask), 32 * 32)
	testing.expect_value(t, mask[16 * 32 + 12], 255) // on a stroke
	testing.expect(t, abs(int(mask[22 * 32 + 24]) - 77) <= 3, "the disc's own opacity")
	testing.expect_value(t, mask[1 * 32 + 1], 0) // outside the disc

	// It goes where a built-in icon goes, and draws in the colour given.
	ui: Ui(Own_Icon_Msg)
	ui_init(&ui)
	defer ui_destroy(&ui)
	te: Text_Engine
	text_engine_init(&te)
	defer text_engine_destroy(&te)
	tree_use_text_engine(&ui.tree, &te)
	red := Color{0.8, 0.1, 0.1, 1}
	begin_view(&ui)
	row(&ui, gap = .sm)
	icon(&ui, which, size = 24, color = red)
	button(&ui, "Own", Own_Icon_Msg{}, icon = which)
	end(&ui)
	end_view(&ui)
	frame(&ui.tree, {400, 100})
	icons := 0
	for c in draw_list(&ui.tree) do if v, is := c.(Draw_Icon); is && v.icon == which do icons += 1
	testing.expect_value(t, icons, 2)
	cmds := make([dynamic]gpu.Cmd, context.temp_allocator)
	render_prepare(&ui.tree, 1, nil, &cmds)
	in_red := 0
	for c in cmds do if g, is := c.(gpu.Glyph); is && g.color == red do in_red += 1
	testing.expect_value(t, in_red, 1)
	for key, e in te.icons do if key.icon == which do testing.expect(t, e.ok, "in the atlas")

	// A tray item takes it too.
	pixmaps := tray_pixmaps(which, {1, 1, 1, 1}, context.temp_allocator)
	inked := 0
	for p in pixmaps do for argb in p.argb do if argb >> 24 > 0 { inked += 1; break }
	testing.expect_value(t, inked, len(pixmaps))
}

@(test)
an_icon_added_again_keeps_its_number :: proc(t: ^testing.T) {
	svg := transmute([]u8)string(OWN_TWO_COLOURS)
	first, ok1 := icon_add("test-own-again", svg)
	second, ok2 := icon_add("test-own-again", svg)
	testing.expect(t, ok1 && ok2)
	testing.expect_value(t, second, first)
	// The same name for another drawing is a mistake, not a replacement.
	other := `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><rect x="4" y="4" width="16" height="16"/></svg>`
	third, ok3 := icon_add("test-own-again", transmute([]u8)string(other))
	testing.expect(t, !ok3)
	testing.expect_value(t, third, Icon.None)
	// The bytes were copied: what the caller does with its own after does not matter.
	buf := make([]u8, len(svg))
	defer delete(buf)
	copy(buf, svg)
	copied, ok4 := icon_add("test-own-copied", buf)
	testing.expect(t, ok4)
	for &b in buf do b = 0
	testing.expect(t, mask_has_ink(icon_mask(copied, 24)), "still drawn from its own copy")
}

@(test)
an_icon_that_cannot_be_drawn_is_refused :: proc(t: ^testing.T) {
	not_svg, ok1 := icon_add("test-own-not-svg", transmute([]u8)string("not a picture"))
	testing.expect(t, !ok1 && not_svg == .None)
	empty := `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"></svg>`
	blank, ok2 := icon_add("test-own-blank", transmute([]u8)string(empty))
	testing.expect(t, !ok2 && blank == .None)
	unnamed, ok3 := icon_add("", transmute([]u8)string(OWN_TWO_COLOURS))
	testing.expect(t, !ok3 && unnamed == .None)
	_, found := icon_named("test-own-blank")
	testing.expect(t, !found, "a refused icon is not listed")
}

@(test)
icons_are_found_by_their_lucide_names :: proc(t: ^testing.T) {
	pie, ok := icon_named("chart-pie")
	testing.expect(t, ok)
	testing.expect_value(t, pie, Icon.Chart_Pie)
	testing.expect_value(t, icon_name(.Folder_Open), "folder-open")
	_, missing := icon_named("no-such-icon")
	testing.expect(t, !missing)
	_, none := icon_named("")
	testing.expect(t, !none)
	// A number no icon has: no name, nothing drawn, nothing in the atlas.
	stray := Icon(60000)
	testing.expect_value(t, icon_name(stray), "")
	testing.expect(t, icon_mask(stray, 24) == nil)
	te: Text_Engine
	text_engine_init(&te)
	defer text_engine_destroy(&te)
	_, drawn := icon_slot(&te, stray, 24)
	testing.expect(t, !drawn)
}

} // when ODIN_TEST
