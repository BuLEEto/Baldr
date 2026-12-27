#+build !darwin
package gpu

// A group faded as one picture (Group_Begin / Group_End): what it draws goes
// into a picture of the target's size, cleared over the group's area, and is
// laid on at the group's opacity by a KIND_GROUP quad sampling GROUP_PAGE +
// its depth. A picture per depth, made the first time a group that deep is
// drawn and kept while groups go on being drawn.

import vk "vendor:vulkan"

// How many frames a target draws without a group before its pictures are let
// go: a fade every few seconds keeps them, a window that faded once does not.
@(private) GROUP_KEEP_FRAMES :: 300

// Drawing_On is what the frame is drawing into: the target's image, or a
// group's picture, and the area its pass covers.
@(private)
Drawing_On :: struct {
	image: vk.Image,
	view:  vk.ImageView,
	area:  vk.Rect2D,
}

// group_ensure gives the picture for groups at `level`, made (or made again
// for a new size) on the way. Inside command recording, so it only creates.
@(private)
group_ensure :: proc(r: ^Renderer, ts: ^Target_State, level: int) -> (^Sampled_Image, bool) {
	if level < 0 || level >= MAX_GROUPS { return nil, false }
	g := &ts.groups[level]
	if g.image != 0 && g.size == ts.extent { return g, true }
	if g.image != 0 { vk.DeviceWaitIdle(r.device); sampled_image_destroy(r, g) } // the frame in flight may still sample it
	format := SCENE_FORMAT if ts.transparent else ts.format.format // the pipeline's, as the target is drawn in
	if !sampled_image_create(r, g, ts.extent, format, {.COLOR_ATTACHMENT, .SAMPLED}) {
		sampled_image_destroy(r, g)
		return nil, false
	}
	return g, true
}

// groups_idle counts a frame drawn without a group and lets the pictures go
// once there have been GROUP_KEEP_FRAMES of them. That many frames on, this
// slot's fence, already waited, is past the last frame that sampled them.
@(private)
groups_idle :: proc(r: ^Renderer, ts: ^Target_State, used: bool) {
	if used {
		ts.group_idle = 0
		return
	}
	ts.group_idle += 1
	if ts.group_idle <= GROUP_KEEP_FRAMES { return }
	for &g in ts.groups { if g.image != 0 { sampled_image_destroy(r, &g) } }
}

// groups_destroy frees every group picture. Caller guarantees the device is
// idle.
@(private)
groups_destroy :: proc(r: ^Renderer, ts: ^Target_State) {
	for &g in ts.groups { sampled_image_destroy(r, &g) }
	ts.group_idle = 0
}

// drawing_begin opens a pass on `on`: cleared to nothing for a group's
// picture, keeping what is there for anything drawn into before. Reopened,
// the image was written by the pass before, so the barrier declares that
// read as well as the write.
@(private)
drawing_begin :: proc(r: ^Renderer, cb: vk.CommandBuffer, on: Drawing_On, clear: bool) {
	if !clear {
		image_barrier(cb, on.image, .COLOR_ATTACHMENT_OPTIMAL, .COLOR_ATTACHMENT_OPTIMAL,
			{.COLOR_ATTACHMENT_OUTPUT}, {.COLOR_ATTACHMENT_OUTPUT}, {.COLOR_ATTACHMENT_WRITE}, {.COLOR_ATTACHMENT_READ, .COLOR_ATTACHMENT_WRITE})
	}
	attach := vk.RenderingAttachmentInfo{
		sType       = .RENDERING_ATTACHMENT_INFO,
		imageView   = on.view,
		imageLayout = .COLOR_ATTACHMENT_OPTIMAL,
		loadOp      = .CLEAR if clear else .LOAD,
		storeOp     = .STORE,
		clearValue  = {color = {float32 = {0, 0, 0, 0}}},
	}
	ri := vk.RenderingInfo{
		sType                = .RENDERING_INFO,
		renderArea           = on.area,
		layerCount           = 1,
		colorAttachmentCount = 1,
		pColorAttachments    = &attach,
	}
	begin_rendering(r, cb, &ri)
}
