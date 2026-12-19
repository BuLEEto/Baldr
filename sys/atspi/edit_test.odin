#+build linux
package atspi

// EditableText: an object that can be typed into says so and takes the call,
// and one that only holds text does neither.

@(require) import "core:testing"
@(require) import "baldr:dbus"

// Test files are part of the package, so everything that imports it would
// type-check them too: they sit behind this `when` (see baldr/canvas_test.odin).
when ODIN_TEST || #config(BALDR_TESTS, false) {

@(private = "file")
Edit_Fake :: struct {
	editable: bool,
	calls:    int,
	from, to: int,
	text:     string,
}

@(private = "file")
edit_fake_provider :: proc(f: ^Edit_Fake) -> Provider {
	return {
		user = f,
		node = proc(user: rawptr, id: u64) -> (Node, bool) {
			return {id = id, role = .Entry, has_text = true, editable = (^Edit_Fake)(user).editable}, true
		},
		text = proc(user: rawptr, id: u64) -> (Text_Info, bool) {
			return {text = "café au lait", editable = (^Edit_Fake)(user).editable}, true
		},
		edit = proc(user: rawptr, id: u64, from, to: int, text: string) -> bool {
			f := (^Edit_Fake)(user)
			f.calls += 1
			f.from, f.to, f.text = from, to, text
			return true
		},
	}
}

@(private = "file")
edit_says :: proc(b: ^Bridge, id: u64) -> bool {
	for v in interfaces_of(id, node_of(b, id)).(dbus.Array).items {
		if s, is_s := dbus.as_string(v); is_s && s == "org.a11y.atspi.EditableText" do return true
	}
	return false
}

@(test)
a_reader_can_type_into_a_field :: proc(t: ^testing.T) {
	conn: dbus.Connection // not connected: the replies go nowhere
	f := Edit_Fake{editable = true}
	b := Bridge{conn = &conn, provider = edit_fake_provider(&f)}
	testing.expect(t, edit_says(&b, 7), "it offers EditableText")

	call := dbus.method_call(":1.1", path_of(7), "org.a11y.atspi.EditableText", "InsertText", {i32(4), "s", i32(1)})
	testing.expect(t, on_call(&conn, &call, &b), "and answers it")
	testing.expect_value(t, f.calls, 1)
	testing.expect_value(t, f.from, 5) // the fifth byte: "é" takes two
	testing.expect_value(t, f.to, 5)
	testing.expect_value(t, f.text, "s")

	call = dbus.method_call(":1.1", path_of(7), "org.a11y.atspi.EditableText", "DeleteText", {i32(4), i32(2)})
	on_call(&conn, &call, &b)
	testing.expectf(t, f.from == 2 && f.to == 5 && f.text == "", "a range given backwards is put in order: %v..%v", f.from, f.to)

	f = {editable = false}
	testing.expect(t, !edit_says(&b, 7), "text that is only read does not offer it")
	testing.expect(t, on_call(&conn, &call, &b), "asked anyway, it answers no")
	testing.expect_value(t, f.calls, 0)
}

}
