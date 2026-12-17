package baldr

@(require) import "core:testing"

// Test files are part of the package, so everything that imports Baldr
// type-checks them too: they sit behind this `when` so an app does not pay
// for them (see canvas_test.odin).
when ODIN_TEST || #config(BALDR_TESTS, false) {

// A text area that grows with its text, as a chat box does, is exactly as tall
// as the lines it wraps to, up to `max_lines`: none hidden, none empty.
@(test)
a_text_area_is_as_tall_as_the_lines_it_wraps_to :: proc(t: ^testing.T) {
	te: Text_Engine
	if !text_engine_init(&te) do testing.fail_now(t, "text_engine_init: the embedded fonts failed to load")
	defer text_engine_destroy(&te)
	text := "Will it fit? A message grows a word at a time, and the box it is typed in should grow with it: no line hidden, none left empty. WWW MMM iiiii lllll."
	MAX :: 5
	wrong, total, short := 0, 0, 0
	for width := 160; width <= 480; width += 40 {
		ui: Ui(int)
		ui_init(&ui)
		defer ui_destroy(&ui)
		tree_use_text_engine(&ui.tree, &te)
		doc := document_make("")
		defer document_destroy(&doc)
		for cut := 0; cut <= len(text); cut += 3 {
			document_set_text(&doc, text[:cut])
			set_viewport(&ui.tree, {600, 600})
			begin_view(&ui)
			column(&ui, padding = .lg)
			n := text_area(&ui, &doc, label = "Message", width = f32(width))
			editor_options(&ui, n, min_lines = 1, max_lines = MAX)
			end(&ui)
			end_view(&ui)
			frame(&ui.tree, {600, 600})
			s := &ui.tree.areas[n]
			d := node_get(&ui.tree, n)
			p := d.layout.padding
			want := clamp(len(block_spans(&ui.tree, s, 0)), 1, MAX)
			got := (d.abs.h - p[0] - p[2]) / s.line_h
			total += 1
			if abs(got - f32(want)) > 0.01 do wrong += 1
			if got < f32(want) - 0.01 do short += 1
		}
		free_all(context.temp_allocator)
	}
	testing.expectf(t, wrong == 0, "%d of %d text areas are not as tall as their text, %d of them too short", wrong, total, short)
}

} // when ODIN_TEST
