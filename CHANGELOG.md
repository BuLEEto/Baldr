# Changelog

Baldr follows [semantic versioning](https://semver.org). Until 1.0, a minor
version may break the API; every break is listed here.

## Unreleased

### Added

- `italic` on `text` and `button_options`.
- `muted` on `tree_item`: muted ink, otherwise an ordinary row.
- `tag` on `open_files`, `save_file` and `split`, returned as the `Ev`'s tag.
- Completion that answers later: `editor_complete(on_ask, open_on)` sends a
  `Complete_Ask`, and `editor_completions` passes the answer back. Stale
  answers are dropped; the last one narrows as you type.
- `on_word_click` on `code_editor`: Ctrl+click (Cmd+click on macOS) on a
  word, with the word underlined while the key is held.
- `editor_bar` opens and closes a code editor's Find, Replace and Go to
  Line bars from the app, as their keys do; `editor_bar_shown` reads which
  is open.
- The caret follows the desktop's blink settings (GNOME, Windows):
  `A11y_Prefs` gains `steady_caret`, `caret_blink_ms` and
  `caret_blink_timeout_ms`.
- `on_context` on `styled_text` and on `md_view_options`: a right-click or
  the Menu key in read-only text sends an `Editor_Context`, as in an
  editor. A right-click on the selection keeps it; elsewhere it drops it.
  `styled_text` also takes `tag`.
- `editor_action` and `editor_actions` take a `text_input`, a `styled_text`
  or a `markdown_view` as well as an editor, so one menu's Cut, Copy, Paste,
  Select All, Undo and Redo work in all of them.
- A table whose columns are wider together than it is scrolls sideways. The
  header pans with the rows and the vertical bar stays in view; the wheel,
  the horizontal bar, Left and Right in the body, and a header cell taking
  the keyboard all reach the far columns.
- `angle` on the painter's `draw_text`, for a chart's axis labels: text
  turned about where it starts. Off a right angle its glyphs are
  rasterised at twice the size, so a 45° label stays crisp.
- `leaves_window` on `draggable`, and `drag_leaves` on `table` and
  `icon_view`: a drag with no files can leave its window. Another window of
  the app takes it as the same drag; let go outside on nothing, `on_drag_out`
  hears a `Drop` with `nowhere`, and `desktop` where the platform knows the
  place, so a tab can be torn off into a window of its own. Escape is never
  `nowhere`. On Wayland the compositor has to say the button came up: where it
  does not, the drag just ends. On Windows such a drag is not shown outside the
  window, and cannot be dropped on another one yet. `examples/39_tear_off`
  shows it all.
- `on_middle_click` on `clickable`, as `button` has.
- `no_kerning` and `no_ligatures` on `Typeset_Run`: a document that has them
  off, as some word processors do until asked, can end its lines where the
  program that made it does.
- `scale` on `typeset_view` and `typeset_view_line_at`: a page set once and
  drawn at any zoom, its glyphs rasterised at the size they show.
- `text_target` makes a node the app draws itself somewhere to type: a
  document's page, a sheet's cell. The app keeps the text and hears what to put
  in, take back or select, from the keyboard, an input method or a screen
  reader; the toolkit draws the caret, blinks it and keeps it in view.
  `examples/40_page_editor` is one.
- `pressed` on `clickable`: a control the app draws itself can say it is on or
  off, as a `button` can.
- Lucide's icon set: 1,821 icons by the names lucide.dev gives them
  (`chart-pie` is `.Chart_Pie`), where 0.1.0 had 188. The ones there already
  keep their numbers and drawings. `icon_named` finds one by name and
  `icon_name` gives the name back.
- `icon_add`: an app's own SVG as an icon, taken wherever a Lucide one is
  (`icon`, buttons, menus, cells, tiles, `draw_icon`, the tray) and drawn in
  one colour the same way, so it follows the theme.
- `html` on `paste`: `Pasted.html` is what was copied as formatted text, from a
  word processor, a browser or `copy_html`, as UTF-8 and without the heading
  Windows programs put before it.
- `steppers = .Stacked` on `number_input`: its buttons one over the other inside
  the field, for a narrow panel.
- `draw_typeset` for a custom widget's painter: lines of a `Typeset` drawn as
  `typeset_view` draws them, each run in its own face, slant, weight and ink,
  and turned by `angle` as `draw_text` is. A grid of a thousand cells, each in
  its own typeface, can be one widget.
- `stretch` on `Typeset_Run`: its letters set wider or narrower than the face
  draws them, no taller, as a word processor's character scale does (1% to
  600%). Their advances widen with them; tracking does not.
- `fade_as_one` on `Style`: a node and everything in it fade as one picture,
  drawn on their own and laid on at its opacity, so a label over a photograph
  never shows the photograph through itself half way through a fade. It takes
  the node's opacity, its enter and exit fades and the fades around it, on
  Vulkan and Metal.
- `turn`, `grow` and `about` on `Style`: a node and everything in it drawn
  turned and grown as one picture, about a point that stays put, for a slide's
  spin or grow. Paint only, so set every frame it moves without a layout; the
  pointer and a screen reader keep it where it stands.
- `bars` on `scroll`, `list`, `table` and `icon_view`: `.Always` keeps a
  dimmed bar in view along each way there is more to scroll to, so a view cut
  off shows there is more before anyone touches it.
- The desktop's "always show scroll bars" is followed on GNOME, Windows and
  macOS (`A11y_Prefs.scroll_bars`): every scroll keeps its bars in view, as
  `bars = .Always` does.

### Changed

- Wrapped text breaks later in places: the space after a word no longer needs
  room, so a word that fits stays on its line. Right-aligned and centred text
  lines up by its words, not by that space.
- A symbol Unicode shows as an emoji by default, such as ⚡ or ⬜, is drawn in
  colour where the text's own face has it too. U+FE0E after it asks for the
  plain one.
- Baldr needs Odin dev-2026-12a. CMYK JPEGs still show their colours: Baldr
  turns them into RGB, since the decoder now hands them back as stored.
- In a table whose rows drag, a row is dragged by its name (a cell's text or
  icon), and a drag from the rest of the row draws a rubber band, as it does
  where rows do not drag. A long list of files can be band-selected now.
- A caret stops blinking, shown, after 10 seconds without input, and stays
  steady under reduced motion. A blink repaints only the caret.
- A file dialog's `Ev.tag` is the command's `tag` (0 by default), where it
  was an internal token.
- On macOS a rich editor's link follows on Cmd+click, as well as Ctrl+click.
- A menu's labels line up: once any row has a tick, dot or icon, every row
  keeps one leading slot. A toggle shows its state there rather than its
  icon.
- An unticked check item shows an empty box, and screen readers hear check
  and radio items as check and radio menu items, ticked or not.
- Asking for a code editor's open bar again (Ctrl+F while Find is open)
  puts the keyboard back in its field; reopened, the old query is selected.
- Chart bars are placed by their x, not their index: a missing category
  leaves a gap, series of different lengths line up, and labels sit under
  their bars.

### Fixed

- A panel's menu item that opened a popover put a focus ring on the panel's
  first button behind it, when nothing in the panel had focus and only the
  pointer was used. The keyboard moving from one of a panel's popups to
  another, or back to the panel, is no longer taken for the keyboard
  arriving.
- On Windows a change in Settings to reduced motion or the caret's blink was
  followed only at the next light or dark switch. Any settings change now
  reads them again.
- On macOS every change of cursor read as the pointer leaving the window and
  coming back. Hover was dropped each time, and a drag that can leave its
  window (a tab, rows with files) left it as it began, so it could not be
  reordered inside the window.
- On macOS a drag of the app's own carried back over one of its windows was
  let go on nothing, because the app could not say it would take it while the
  system carried it. It lands where a drop there would: its own strip, or
  another window's.
- On macOS a closed window stayed on the screen, transparent.
- On macOS a tab carried back over its own strip, or onto another window's,
  showed nothing of where it would land until it was let go. The strip now
  parts for it, or shows the line, as it does while the tab is still inside its
  window.
- Escape with a tooltip showing puts the tip away and goes on to whatever else
  wants it: a dialog, a find bar, the window's own Escape. It took a press of its
  own.
- Escape in a menu bar's menu opened with the pointer gives the keyboard back to
  what had it, as choosing an item does. It went to the menu's title, so what
  was typed next went nowhere and Enter opened the menu again. Opened from the
  keyboard, Escape still goes to the title, so the bar can be walked on. After
  sliding along the bar to another menu, choosing an item lost the keyboard
  altogether.
- A `typeset_view`, and a run with an ink of its own in it, fades with what
  holds it. It stayed at full strength while a slide faded in under it.
- A node that draws less than it did repaints what it drew before, and a node
  hidden, faded out or destroyed repaints what everything inside it drew too.
  A comma hung past a page's margin stayed after the page was turned, until
  something else painted there.
- A `segmented` with nothing picked (`selected` outside its segments) shows no
  pill. It lit the first segment as if picked. Picked from nothing, the pill
  fades in where it lands, and back to nothing it fades where it was. From
  nothing, Right and Down pick the first and Left and Up the last, where Left
  picked the one before last. A `radio` or `segmented` with nothing picked
  shows the focus ring round the whole control, where it showed none, and a
  screen reader is told of no picked item rather than the one picked before.
- A popup closing with the keyboard on one of its items lets it go when nothing
  had it before, rather than leaving it on an item that is fading out.
- A press on a scroll bar, one that closed a popover, and one on a split's
  divider or the window's edge were also given to a `pointer_samples` or
  `pointer_track` node under them: dragging the bar over a document selected in
  it, and closing a menu over a canvas drew on it.
- A `select`, `date_field` and `color_field` tell a screen reader what they are
  set to. It heard the label and no more. A `time_field`'s answer could be
  garbage, read from memory the frame had let go of.
- A `select`'s chevron and a table's sort arrow are in the middle of their box
  and header. They sat a few pixels low pointing down and high pointing up, being
  characters of the text's font. A theme's field `icon_size` sizes a `select`'s
  now, as it does a `color_field`'s.
- On X11 `paste` held the app for a second for every form the clipboard did not
  have: three seconds for plain text, five for an empty clipboard. A drop its
  source refused was waited for a minute.
- A `search_field`'s border did not show that it had the keyboard until
  something else had the view built again.
- On macOS the value a screen reader is given for a field or an editor was always
  empty. It is the text now, and a paragraph's is its words.
- A `terminal` offers its screen to screen readers as text. It was never listed
  as having any.
- Text over 512 device pixels an em was not drawn at all, nor was a glyph wider
  than an atlas page: a large clock on a dense screen, a title zoomed into.
- A bar's popover, menu or submenu could fail to open, or open and not be drawn,
  until something else woke the app: up to a second later, or at the next input.
  The bar drawing a frame in the same moment was taken to have dealt with the
  popup too. A highlight in such a menu could wait the same way.
- A submenu or a tooltip could fail to open if its delay ran out while a frame
  was being drawn.
- An `icon_view` drawn over a wallpaper could keep the halo its names wear while
  nothing is measured, when the compositor's map of the wallpaper came after the
  view was built. The names follow the map whenever it comes, and a view that
  reads `backdrop_mapped` is built again for the first one.
- A name selected in such a view keeps the selection's ink, where it took the
  one picked for the wallpaper.
- A surface that stops measuring its backdrop and starts again gets a new map;
  it went on using the old one.
- On Linux a screen reader or a dictation tool can type into a field or an
  editor, and cut, copy and paste in it. The calls were never answered.
- A `chart`'s `on_select`, a `graph`'s `on_event`, an `emoji_picker`'s `on_pick`
  and `window_buttons`' `on_close` stop when a build gives none. The old one went
  on being called: a window that had once asked to hear of its close button could
  no longer be closed by it.
- What a message points into is there when `update` reads it. It could be freed
  first: a rename committed by clicking away to another page could reach the app
  as garbage, as could a paste asked for from a button or a menu, a refused
  `open_url` or `open_path`, a `Drag_Rest` or `Drag_Over`'s `kind`, and the
  samples of a canvas that had just gone. Two changes to a field in one turn
  could both bring the later text.
- Escape calls off a drag in the window while a `terminal` has the keyboard. It
  went to the program in the terminal, and the drag carried on.
- On X11, Escape while a drag was outside the window ended it in the app only:
  letting go still dropped the files on whatever was under the pointer.
- On X11 a drag that left its window and came back could not be dropped
  there.
- On X11 the app stopped hearing clicks when the window a drag came from closed
  as it was dropped.
- On Windows a drag interrupted with the button still down (Alt+Tab) was
  dropped where the pointer was. It is cancelled now.
- An item being reordered inside a container that also takes its drops went to
  the container when let go over itself, and the preview flickered.
- In a wrapped `text_area` or `code_editor`, clicks, selections, Home, End,
  Up and Down went to the wrong place on the lines after an emoji made of
  several characters (a heart, a flag, a skin tone), a ligature or a composed
  accent. Where a line starts was counted from its glyphs, and those draw
  fewer than they have characters.
- In a font that joins letters such as "fi" into one glyph, an editor's and
  read-only text's caret had no place between them: one press of Left or
  Right moved nothing on screen, a click could not reach it, and a selection
  ending there drew wrong. The joined letters now share the glyph's width.
- A `text_input` whose text held such a pair placed its caret without the
  kerning, up to 3 px from where the next character went.
- In every editor, End on a line that wraps put the caret at the start of the
  next line, and so did a click past the line's end; Up and Down past a short
  line went to the wrong line. All of them stay on their line now. Where a line
  wraps at a space, End stops before it, so typing goes on from the word there.
- Spaces typed at the end of a full line in a rich editor took the caret out of
  the box.
- A `text_area` that grows with its text could be a line too short, hiding one,
  or a line too tall: its height was a guess that was never corrected.
- "❤️" was the text face's black heart, "❤️‍🔥" and "👨‍❤️‍👨" came out in pieces
  and "1️⃣" never formed: an emoji's font was chosen a character at a time. It is
  chosen for the whole emoji now.
- Vowel signs, tone marks and accents with no composed letter were drawn one
  letter too far right, in Hindi and Thai among others, depending on the font.
- A letter and its accent could come from two fonts, with the accent drawn
  beside the letter. One font draws both wherever one has them.
- A Persian word with a zero-width non-joiner, or a word with a soft hyphen, had
  its halves swapped in a line that runs the other way.
- A word too wide for its line could be cut between a letter and its accent.
- A word in a script from the machine's own fonts could be shared between two of
  them, so that Arabic letters did not join, and a script could change face
  while the app ran. The font that has most of a script draws all of it now, in
  a plain style before a bookish one: Arabic, Hebrew, Georgian and mathematics
  may look different from before.
- On Windows some mathematical operators, shapes and symbols were empty boxes
  though Segoe UI Symbol has them: it came too far down the list to be tried.
- One letter with thousands of accents took seconds to lay out.
- Hindi, Bengali, Tamil and the other Indic scripts (runa 1.6.0): in an
  editor and read-only text, clicks, the caret and line breaks went to the
  wrong letters after the first joined pair, and a vowel sign drawn on the
  left of its letter could be drawn before the space ahead of it.
- A finished job kept its thread's temp memory: every job leaked its temp
  arena, 4 MB at least, so an app running jobs grew without end. The arena
  is freed when the job ends, and takes its blocks from the run's allocator,
  as the job's other memory does.
- On macOS glyph and picture uploads went straight into a texture that a
  frame still on the GPU could be sampling, so a picture changed every frame,
  such as video, could show in the frame before its own. They are copied on
  the next frame's command buffer now, ahead of its draws, as on Linux and
  Windows.
- On macOS pictures, colour emoji and theme icons were drawn lighter than on
  Linux and Windows, as were canvases in sRGB, Display P3 or Adobe RGB: their
  colours were gamma-encoded twice. They now match the other platforms.
- On macOS a window could be drawn with another window's shapes, or a frame
  with the next one's: the Metal renderer kept one vertex buffer for every
  window and refilled it while the GPU was still drawing from it. Each window
  now has one per frame in flight, refilled once the GPU is done with it.
- A job's worker allocated from the plain heap, whatever allocator the app
  ran with. With a tracking allocator, what `update` handed a job was
  reported as leaked and what the job posted back was a bad free; with any
  other allocator it was a crash. A job now runs with the allocator `update`
  runs with, which must be safe to use from two threads at once.
- In a table whose rows drag, a press on a row's blank part that moved a
  few pixels left a rubber band that followed the pointer once the button
  was up, selecting rows as it went.
- A chart rebuilt with unchanged data drew its labels from freed memory.
- A node graph drew its titles from freed memory, did not repaint when its
  nodes changed, and leaked its ports on every build.
- With several bar series, the pointer reads the bar it is over, not always
  the first; the readout names the series.
- With a code editor's find bar open, typing in the code moved the
  keyboard to the find field and the caret to a match.
- A field given `on_context` heard a right-click but not the Menu key or
  Shift+F10.
- A layer surface sized to its content (`FIT`) and opened from `update`
  was not drawn until something else woke the app, up to a second later
  under a clock that ticks once a second; it is drawn as soon as the
  compositor answers. A compositor that never answers a new length no
  longer leaves the frame waiting.
- A click on a completion row puts it in, as Enter does; it closed the list
  and took the keyboard out of the editor.
- A closing modal dialog no longer takes focus back from where the app put
  it.
- `set_focus` on an editor's builder node focuses its text, where it did
  nothing; `BALDR_DEBUG_EVENTS` reports a refused `set_focus`.
- Editors no longer take the window's chords: their Ctrl+letter commands
  need Ctrl alone (so Ctrl+Shift+F reaches the window), and Alt or Super with
  an arrow goes to the window from fields and editors, except on macOS.

## 0.1.0 — 2026-11-17

The first public release.

### Added

- **The app model.** One `State`, one `Msg`, an `update` and a `view`, built
  with scoped builders. The view runs after a message, not every frame; the
  reconciler keeps the node tree, and layout, paint and render redo only what
  changed. An idle window draws nothing and uses no CPU.
- **About 80 widgets** and some 25 modifiers that add to any node. That
  covers buttons and toggles, text, number, date, time and colour fields and
  pickers, lists, tables and tree views (virtualised, with rows of any
  height), icon views, tabs, menus and menu bars, dialogs, popovers, toasts
  and tooltips, split panes, a code editor, a rich-text and markdown editor,
  a markdown view, a terminal, charts, node graphs and an emoji picker.
  `custom` is a widget of your own that sizes and paints itself.
- **Text** through runa: shaping, bidi, line breaking, OpenType features,
  font fallback, variable fonts, colour emoji with skin tones, and rich text
  with inline objects.
- **Theming** that follows the desktop by default: light and dark, accent,
  contrast, fonts and text size, a KDE colour scheme, and a Windows contrast
  theme in the person's own colours. There are three layers: global tokens,
  a style for each widget kind (every field optional, deriving from the
  tokens), and a subtree with a theme of its own. Density can be compact or
  spacious, and the smallest target size is set by the theme.
- **Accessibility** on all three platforms: AT-SPI2, NSAccessibility and UI
  Automation, from one mapping. Every interactive widget has a role, a name,
  keyboard operation and a focus ring, and `baldr.lint` reports a control
  left without a name. Any form control can be marked invalid or required. The desktop's text size, reduce motion and reduce
  transparency are followed.
- **Locale** from the desktop: dates, times, numbers, day names and the first
  day of the week.
- **Desktop integration**: window icons and windows that belong to
  another, notifications, tray and status items, file dialogs, the clipboard and primary selection, drag and drop between apps,
  opening URLs and revealing files, the OS keychain, single-instance
  relaunch and keep-awake.
- **Async work** as commands from `update` (jobs on threads, delays, file
  IO, the clipboard) and subscriptions (timers, file watches).
- **A GPU canvas** an app draws into, with its own shaders, blur chains and
  recovery from a lost device. Video frames from an app's decoder go to a
  canvas, or are imported as GPU buffers on Linux.
- **Pictures**: PNG, JPEG, GIF, WebP, BMP, ICO, QOI, TGA, netpbm, SVG and
  XPM decoded in Odin. Animated GIF and WebP play by themselves, JPEG
  photos are turned upright by their EXIF orientation, and PNG is written.
- **Audio** playback and capture of PCM on PulseAudio, WASAPI and CoreAudio.
- **Bounds on untrusted input**: a picture's claimed size is checked before
  it is decoded, and an SVG's work is capped. Pastes and drops are capped
  in size and time. `open_path` refuses files a desktop would run, and
  `open_url` refuses mail links that attach files. Notification bodies are
  escaped, and a D-Bus message that will not decode costs only itself.
  Screen-reader actions reach only what a reader is shown, and the
  single-instance channel is private to the user.
- **Shell surfaces** on Wayland: layer surfaces for bars, docks and
  launchers, applet embedding, the session lock, toplevel and workspace
  management, and backdrop blur.
- **Backends** for Wayland, X11, Windows and macOS, drawn with Vulkan, or
  Metal on macOS. No C is compiled into the tree.
- **Headless tests**: layout, reconciliation, paint and accessibility run
  without a window or a GPU.
- **40 examples** and a gallery, a guide, a per-widget reference and a
  generated API reference.
- **Development aids**: per-frame timings, memory growth by source line,
  damage and drawing-bounds checks (`BALDR_DEBUG_*`), and a test gate that
  fails on a leak or on a widget drawing outside its box.
