package baldr

// Field_Frame is the frame of a field built of parts (a search field, a number
// field with its buttons stacked inside): `outer` draws it round the quiet
// `text_input` and whatever sits beside it. The border follows the keyboard as
// focus moves, not at the next build: nothing else may ask for one.
@(private)
Field_Frame :: struct {
	outer:                  Node,
	border, focus_border:   Color,
	border_w, focus_width:  f32,
}

// field_frame_set gives `outer` the frame a text field with `lk` draws itself.
@(private)
field_frame_set :: proc(t: ^Tree, outer, field: Node, lk: ^Field_Look, disabled: bool) {
	fr := Field_Frame{outer, lk.border, lk.border if disabled else lk.focus_border, lk.border_width, lk.border_width if disabled else lk.focus_border_width}
	st := node_get(t, outer).style
	st.bg, st.radius = lk.fill, lk.radius
	if disabled {
		a := t.theme.state.disabled_alpha
		st.bg.a *= a
		fr.border.a *= a
		fr.focus_border.a *= a
	}
	t.field_frames[field] = fr
	field_frame_paint(t, fr, st, t.focus == field)
}

// field_frame_drop takes it away again, for a field that draws its own now.
@(private)
field_frame_drop :: proc(t: ^Tree, outer, field: Node) {
	if field not_in t.field_frames do return
	delete_key(&t.field_frames, field)
	st := node_get(t, outer).style
	st.bg, st.border, st.border_w, st.radius = {}, {}, 0, 0
	set_style(t, outer, st)
}

// field_frame_focus: `field` got the keyboard, or lost it.
@(private)
field_frame_focus :: proc(t: ^Tree, field: Node, focused: bool) {
	fr, framed := t.field_frames[field]
	if !framed do return
	if d := node_get(t, fr.outer); d != nil do field_frame_paint(t, fr, d.style, focused)
}

@(private = "file")
field_frame_paint :: proc(t: ^Tree, fr: Field_Frame, style: Style, focused: bool) {
	st := style
	st.border = fr.focus_border if focused else fr.border
	st.border_w = fr.focus_width if focused else fr.border_w
	set_style(t, fr.outer, st)
}
