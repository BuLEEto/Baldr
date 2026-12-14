package baldr

@(require) import "base:runtime"
@(require) import "core:mem"
@(require) import "core:strings"
@(require) import "core:sync"
@(require) import "core:testing"
@(require) import "core:time"

// Test files are part of the package, so everything that imports Baldr
// type-checks them too: behind this `when`, checking a program costs
// 1.0 GB instead of 9.2 GB. ODIN_TEST is set by `odin test`; BALDR_TESTS
// lets ./build.sh check look inside too.
when ODIN_TEST || #config(BALDR_TESTS, false) {

@(private="file")
JMsg :: union {
	JProgress,
	JDone,
}
@(private="file")
JProgress :: struct { n: int }
@(private="file")
JDone :: struct { cancelled: bool, tag: u64 }

@(private="file")
jdone :: proc(e: Ev(Job_Done)) -> JMsg { return JDone{e.value.cancelled, e.tag} }

// drain_until_idle pumps the mailbox the way the run loop does until every
// job was reaped (or two seconds passed).
@(private="file")
drain_until_idle :: proc(mb: ^Mailbox(JMsg), jobs: ^[dynamic]^Job(JMsg), out: ^[dynamic]JMsg) -> bool {
	start := time.tick_now()
	for time.tick_since(start) < 2 * time.Second {
		mailbox_drain(mb, jobs, out)
		if len(jobs) == 0 do return true
		time.sleep(time.Millisecond)
	}
	return false
}

@(private="file")
count_wake :: proc(user: rawptr) { sync.atomic_add((^int)(user), 1) }

@(private="file")
Job_Alloc_Msg :: struct { s: string }

// A job runs with the run's allocator, so what update hands it and what it
// posts back are made and freed by one allocator, a tracking one included:
// no leak reported for what the worker freed, and no bad free when update
// frees what the worker made.
@(test)
a_job_allocates_with_the_runs_allocator :: proc(t: ^testing.T) {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, runtime.heap_allocator()) // an app's debug main: the heap, tracked
	track.bad_free_callback = mem.tracking_allocator_bad_free_callback_add_to_array
	defer mem.tracking_allocator_destroy(&track)
	{
		context.allocator = mem.tracking_allocator(&track)
		mb: Mailbox(Job_Alloc_Msg)
		jobs: [dynamic]^Job(Job_Alloc_Msg)
		out: [dynamic]Job_Alloc_Msg
		data := new_clone(Job_Alloc_Msg{s = strings.clone("request")}) // made in update, freed by the worker
		work :: proc(j: ^Job(Job_Alloc_Msg)) {
			req := (^Job_Alloc_Msg)(j.data)
			delete(req.s)
			free(req)
			post(j, Job_Alloc_Msg{s = strings.repeat("result ", 40)}) // made by the worker, freed by update; not the request's size, so the heap cannot hand its block back
		}
		j := job_start(&mb, work, data, nil, 0)
		testing.expect(t, j != nil, "a thread should start")
		append(&jobs, j)
		start := time.tick_now()
		for len(jobs) > 0 && time.tick_since(start) < 2 * time.Second {
			mailbox_drain(&mb, &jobs, &out)
			time.sleep(time.Millisecond)
		}
		testing.expect_value(t, len(jobs), 0)
		testing.expect_value(t, len(out), 1)
		for m in out do delete(m.s)
		delete(out)
		delete(jobs)
		delete(mb.mail)
	}
	testing.expectf(t, len(track.allocation_map) == 0, "nothing left allocated (%d): the worker's frees went through the run's allocator", len(track.allocation_map))
	testing.expectf(t, len(track.bad_free_array) == 0, "no bad free (%d): the worker's allocations came from the run's allocator", len(track.bad_free_array))
}

// A finished job gives its temp memory back: its thread's arena takes its
// blocks from the run's allocator and is freed when the job ends, so jobs
// that each fill it leave nothing allocated, however many run.
@(test)
a_finished_job_gives_back_its_temp_memory :: proc(t: ^testing.T) {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, runtime.heap_allocator())
	track.bad_free_callback = mem.tracking_allocator_bad_free_callback_add_to_array
	defer mem.tracking_allocator_destroy(&track)
	{
		context.allocator = mem.tracking_allocator(&track)
		mb: Mailbox(JMsg)
		jobs: [dynamic]^Job(JMsg)
		out: [dynamic]JMsg
		work :: proc(j: ^Job(JMsg)) {
			scratch := make([]u8, 1 << 20, context.temp_allocator)
			scratch[len(scratch) - 1] = 1
		}
		for _ in 0 ..< 3 {
			j := job_start(&mb, work, nil, nil, 0)
			testing.expect(t, j != nil, "a thread should start")
			append(&jobs, j)
		}
		testing.expect(t, drain_until_idle(&mb, &jobs, &out), "the jobs should finish and be reaped")
		delete(out)
		delete(jobs)
		delete(mb.mail)
	}
	testing.expectf(t, track.total_memory_allocated >= 3 << 20, "the jobs' temp arenas come from the run's allocator (%d bytes seen)", track.total_memory_allocated)
	testing.expectf(t, len(track.allocation_map) == 0, "a finished job's temp arena is freed (%d allocation(s) left, %d bytes)", len(track.allocation_map), track.current_memory_allocated)
	testing.expectf(t, len(track.bad_free_array) == 0, "no bad free (%d)", len(track.bad_free_array))
}

@(test)
job_posts_in_order_then_done :: proc(t: ^testing.T) {
	wakes: int
	mb := Mailbox(JMsg){wake = count_wake, wake_user = &wakes}
	defer delete(mb.mail)
	jobs := make([dynamic]^Job(JMsg)); defer delete(jobs)
	out := make([dynamic]JMsg); defer delete(out)

	work :: proc(j: ^Job(JMsg)) {
		for i in 1 ..= 3 do post(j, JProgress{i})
	}
	j := job_start(&mb, work, nil, jdone, 7)
	testing.expect(t, j != nil, "a thread should start")
	append(&jobs, j)
	testing.expect(t, drain_until_idle(&mb, &jobs, &out), "the job should finish and be reaped")

	testing.expect_value(t, len(out), 4)
	for i in 0 ..< 3 {
		p, ok := out[i].(JProgress)
		testing.expect(t, ok && p.n == i + 1, "progress arrives in the order it was posted")
	}
	d, ok := out[3].(JDone)
	testing.expect(t, ok, "the done message comes last")
	testing.expect(t, !d.cancelled, "not cancelled")
	testing.expect_value(t, d.tag, 7)
	testing.expect(t, sync.atomic_load(&wakes) >= 1, "posting wakes the loop")
	testing.expect_value(t, len(jobs), 0)
}

@(test)
job_cancel_is_reported_in_done :: proc(t: ^testing.T) {
	mb: Mailbox(JMsg)
	defer delete(mb.mail)
	jobs := make([dynamic]^Job(JMsg)); defer delete(jobs)
	out := make([dynamic]JMsg); defer delete(out)

	work :: proc(j: ^Job(JMsg)) {
		for !cancelled(j) do time.sleep(time.Millisecond) // a worker that runs until told to stop
		post(j, JProgress{-1})
	}
	j := job_start(&mb, work, nil, jdone, 3)
	append(&jobs, j)
	time.sleep(5 * time.Millisecond)
	mailbox_drain(&mb, &jobs, &out)
	testing.expect_value(t, len(out), 0) // nothing yet: the worker is waiting
	job_stop(j) // what the cancel command does
	testing.expect(t, drain_until_idle(&mb, &jobs, &out), "a cancelled worker returns")
	testing.expect_value(t, len(out), 2)
	d, ok := out[1].(JDone)
	testing.expect(t, ok && d.cancelled, "done reports the cancellation")
}

@(test)
jobs_shutdown_stops_workers :: proc(t: ^testing.T) {
	mb: Mailbox(JMsg)
	defer delete(mb.mail)
	jobs := make([dynamic]^Job(JMsg)); defer delete(jobs)
	work :: proc(j: ^Job(JMsg)) {
		for !cancelled(j) do time.sleep(time.Millisecond)
	}
	for tag in 1 ..= 3 do append(&jobs, job_start(&mb, work, nil, nil, u64(tag)))
	start := time.tick_now()
	jobs_shutdown(&mb, &jobs)
	testing.expect_value(t, len(jobs), 0)
	testing.expect(t, time.tick_since(start) < JOB_QUIT_GRACE, "workers that listen end at once")
}

@(test)
batch_and_cancel_build_commands :: proc(t: ^testing.T) {
	work :: proc(j: ^Job(JMsg)) {}
	one := job(JMsg, work, tag = 1)
	testing.expect_value(t, one.kind, Cmd_Kind.Job)
	testing.expect_value(t, batch(JMsg, one).kind, Cmd_Kind.Job) // one command is itself
	b := batch(JMsg, one, cancel(JMsg, 1))
	testing.expect_value(t, b.kind, Cmd_Kind.Batch)
	testing.expect_value(t, len(b.list), 2)
	testing.expect_value(t, b.list[1].kind, Cmd_Kind.Cancel)
	testing.expect_value(t, b.list[1].tag, 1)
}

} // when ODIN_TEST