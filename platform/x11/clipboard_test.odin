#+build linux
package x11

@(require) import "core:testing"
@(require) import "baldr:platform"

when ODIN_TEST || #config(BALDR_TESTS, false) {

// An owner that has not got a form says so at once, with no property. Read as
// anything else, every form it lacks costs the paste its whole wait.
@(test)
a_refusal_is_an_answer :: proc(t: ^testing.T) {
	CLIPBOARD, HTML, TEXT, MINE, THEIRS :: Atom(100), Atom(101), Atom(102), Atom(103), Atom(104)
	e := Selection_Notify_Event{selection = CLIPBOARD, target = HTML, property = MINE}
	testing.expect(t, answers(&e, CLIPBOARD, HTML, MINE), "what was asked for")
	e.property = ATOM_NONE
	testing.expect(t, answers(&e, CLIPBOARD, HTML, MINE), "…refused")
	testing.expect(t, !answers(&e, CLIPBOARD, TEXT, MINE), "an earlier form's answer, come late")
	e.property = THEIRS
	testing.expect(t, !answers(&e, CLIPBOARD, HTML, MINE), "written somewhere else")
	e.selection = ATOM_PRIMARY
	testing.expect(t, !answers(&e, CLIPBOARD, HTML, MINE), "the other selection")
}

// …and so for a drop, which would otherwise be waited for a minute.
@(test)
a_refused_drop_is_answered_at_once :: proc(t: ^testing.T) {
	x: X11
	x.atoms.xdnd_selection, x.atoms.baldr_drop = Atom(100), Atom(101)
	defer delete(x.queue)
	x.xdnd.waiting = true
	paste := Selection_Notify_Event{selection = Atom(7), property = ATOM_NONE}
	testing.expect(t, !drop_answered(&x, &paste) && x.xdnd.waiting, "a paste's refusal is not the drop's")
	e := Selection_Notify_Event{selection = Atom(100), property = ATOM_NONE}
	testing.expect(t, drop_answered(&x, &e) && !x.xdnd.waiting, "the drop's is")
	testing.expect_value(t, len(x.queue), 1)
	if len(x.queue) == 1 {
		got, is := x.queue[0].(platform.Ev_Drag_Data)
		testing.expect(t, is && !got.ok, "and the app hears there is nothing")
	}
}

// What a paste may take of each form.
@(test)
the_formatted_form_has_limits_of_its_own :: proc(t: ^testing.T) {
	for mime in ([]string{"text/html", "Text/HTML;charset=utf-8"}) {
		bytes, ms := platform.transfer_limits(mime)
		testing.expect(t, bytes == platform.HTML_MAX_BYTES && ms == platform.HTML_DEADLINE_MS, mime)
	}
	bytes, ms := platform.transfer_limits("text/plain")
	testing.expect(t, bytes == platform.TRANSFER_MAX_BYTES && ms == platform.TRANSFER_DEADLINE_MS)
}

} // when ODIN_TEST
