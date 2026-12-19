package baldr

// What a message points into: a field's text, a drag's kind, the pointer's
// samples.
//
// A message is handled in `update` some time after it was made. One sent by
// the ticks after `update` (a rename committed by clicking away, a drag at
// rest, a canvas's samples) waits for the next turn, and by then the view has
// been built, which may have freed the widget it came from, and the turn's
// temp memory has gone. So what it borrows is copied here, and stays until
// the queue it was in has been handled.
//
// A message made while the turn's events are read is handled in that same
// turn, before any build, so temp memory or the widget's own does for what it
// points into, as long as no later event can change it. A field's buffer is
// changed by the next key, so its text always goes here.

import "base:runtime"
import "core:mem"
import "core:strings"

@(private)
Message_Memory :: struct {
	arena:   mem.Dynamic_Arena,
	secrets: [dynamic][]u8, // the passwords in it, zeroed as they are let go
	on:      bool, // it is set up, which the first allocation does: most windows never need one
}

// A block holds a turn's worth of typing, drag kinds and samples; what is
// bigger is allocated by itself and freed with the rest.
@(private) MESSAGE_MEMORY_BLOCK :: 16 * 1024
@(private) MESSAGE_MEMORY_LARGE :: 4 * 1024

@(private)
message_memory_allocator :: proc(m: ^Message_Memory, backing: runtime.Allocator) -> runtime.Allocator {
	if !m.on {
		mem.dynamic_arena_init(&m.arena, backing, backing, MESSAGE_MEMORY_BLOCK, MESSAGE_MEMORY_LARGE)
		m.secrets = make([dynamic][]u8, backing)
		m.on = true
	}
	return mem.dynamic_arena_allocator(&m.arena)
}

// message_allocator is where what a message of this window's points into goes.
@(private)
message_allocator :: proc(ui: ^Ui($Msg)) -> runtime.Allocator {
	return message_memory_allocator(&ui.msg_memory, ui.allocator)
}

// message_text is field `n`'s text as a message carries it. A password's is
// zeroed once it has been handled, as the field zeroes what it outgrows.
@(private)
message_text :: proc(ui: ^Ui($Msg), n: Node, text: string) -> string {
	out := strings.clone(text, message_allocator(ui))
	if s, is_field := ui.tree.inputs[n]; is_field && s.password do append(&ui.msg_memory.secrets, transmute([]u8)out)
	return out
}

// message_memory_reset lets go of what the messages pointed into. Only for a
// queue that is empty.
@(private)
message_memory_reset :: proc(m: ^Message_Memory) {
	if !m.on do return
	for s in m.secrets do mem.zero_explicit(raw_data(s), len(s))
	clear(&m.secrets)
	mem.dynamic_arena_reset(&m.arena)
}

@(private)
message_memory_destroy :: proc(m: ^Message_Memory) {
	if !m.on do return
	message_memory_reset(m)
	delete(m.secrets)
	mem.dynamic_arena_destroy(&m.arena)
	m^ = {}
}
