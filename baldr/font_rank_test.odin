package baldr

// How the fallback ranks faces (text_fallback.odin). These build the index
// by hand rather than reading the machine's fonts, so they assert the
// ranking itself and say the same thing on every OS, though the font sets
// they model are macOS's.

@(require) import "core:fmt"
@(require) import "core:strings"
@(require) import "core:testing"

when ODIN_TEST || #config(BALDR_TESTS, false) {

CJK_IDEOGRAPHS :: u8(59) // OS/2 bit for CJK Unified Ideographs

// claims returns ranges with `bits` set, as a face's OS/2 words would be.
@(private = "file")
claims :: proc(bits: ..u8) -> (r: [4]u32) {
	for b in bits do r[b / 32] |= u32(1) << (b % 32)
	return
}

// spread returns ranges claiming `n` blocks, for the breadth tests.
@(private = "file")
spread :: proc(n: int) -> (r: [4]u32) {
	for i in 0 ..< n do r[i / 32] |= u32(1) << u32(i % 32)
	return
}

@(private = "file")
rank_engine :: proc() -> Text_Engine {
	te: Text_Engine
	te.lang = "ja_JP"
	return te
}

// A face's size decides, not its name. macOS ships `.CJK Symbols Fallback`,
// a punctuation face that claims the ideograph block and holds a few hundred
// glyphs; scored by name, it would outrank every face that can draw a kanji.
@(test)
a_symbols_face_never_outranks_a_text_face :: proc(t: ^testing.T) {
	te := rank_engine()
	cjk := claims(CJK_IDEOGRAPHS)
	symbols := Font_Face_File{glyphs = 400, weight = 542, ranges = cjk}
	text := Font_Face_File{glyphs = 20_000, weight = 400, ranges = cjk}

	// macOS's own pairing, names and all
	sym_score := fallback_score(&te, ".CJK Symbols Fallback JA", symbols, CJK_IDEOGRAPHS)
	txt_score := fallback_score(&te, "Hiragino Sans", text, CJK_IDEOGRAPHS)
	testing.expectf(t, txt_score > sym_score,
		"a 20k-glyph text face must beat a 400-glyph symbols face: %d vs %d", txt_score, sym_score)

	// and the name must not be what decides it: swap them over and the
	// 20k-glyph face still wins, even called the symbols one.
	a := fallback_score(&te, ".CJK Symbols Fallback JA", text, CJK_IDEOGRAPHS)
	b := fallback_score(&te, "Hiragino Sans", symbols, CJK_IDEOGRAPHS)
	testing.expectf(t, a > b, "the glyph count decides, not the family name: %d vs %d", a, b)
}

// The locale's Han shapes are a preference between faces that both work, so
// it must never lift an unusable face above a usable one.
@(test)
the_han_variant_cannot_beat_real_coverage :: proc(t: ^testing.T) {
	te := rank_engine()
	cjk := claims(CJK_IDEOGRAPHS)
	tiny_ja := Font_Face_File{glyphs = 300, weight = 400, ranges = cjk}  // named for the locale, no kanji
	big_other := Font_Face_File{glyphs = 18_000, weight = 400, ranges = cjk}
	ja := fallback_score(&te, "Noto Sans CJK JP", tiny_ja, CJK_IDEOGRAPHS)
	other := fallback_score(&te, "Noto Sans CJK SC", big_other, CJK_IDEOGRAPHS)
	testing.expectf(t, other > ja, "coverage before the locale's shapes: %d vs %d", other, ja)
}

// Breadth is read off the face, not off a list of family names.
@(test)
a_broad_face_is_recognised_by_what_it_claims :: proc(t: ^testing.T) {
	testing.expect_value(t, blocks_claimed(Font_Face_File{ranges = claims(0, 1, 59)}), 3)
	testing.expect_value(t, blocks_claimed(Font_Face_File{ranges = spread(70)}), 70)
	testing.expect(t, fallback_broad(Font_Face_File{ranges = spread(FALLBACK_BROAD_BLOCKS)}), "claims enough blocks")
	testing.expect(t, !fallback_broad(Font_Face_File{ranges = spread(FALLBACK_BROAD_BLOCKS - 1)}), "one short")
	testing.expect(t, !fallback_broad(Font_Face_File{ranges = claims(CJK_IDEOGRAPHS)}), "a single-block face is not broad")
}

// One collection must not take the whole budget: `CJKSymbolsFallback.ttc`
// holds ten faces, and all ten at the top of the list would spend
// `FALLBACK_TRIES` before a face that can draw Japanese was loaded.
@(test)
one_family_cannot_fill_the_candidate_list :: proc(t: ^testing.T) {
	te := rank_engine()
	defer fallback_destroy(&te)
	te.font_index.allocator = context.allocator
	te.font_index.families = make(map[string][dynamic]Font_Face_File)
	defer {
		for _, files in te.font_index.families do delete(files)
		delete(te.font_index.families)
	}
	cjk := claims(CJK_IDEOGRAPHS)
	add :: proc(idx: ^Font_Index, family: string, n: int, glyphs: int, ranges: [4]u32) {
		files := make([dynamic]Font_Face_File)
		for i in 0 ..< n do append(&files, Font_Face_File{path = "x.ttc", face = i, glyphs = glyphs, weight = 400, ranges = ranges})
		idx.families[family] = files
	}
	// ten faces of one symbols collection, as macOS has, and two ordinary
	// text families besides
	add(&te.font_index, ".CJK Symbols Fallback", 10, 400, cjk)
	add(&te.font_index, "Arial Unicode MS", 1, 50_000, cjk)
	add(&te.font_index, "Songti SC", 1, 25_000, cjk)
	te.font_index.built = true

	list := fallback_ranked(&te, CJK_IDEOGRAPHS)
	testing.expect(t, len(list) > 0, "candidates")

	// no family may hold more than its share
	per := make(map[string]int, context.temp_allocator)
	for file in list {
		for family, files in te.font_index.families do for f in files {
			if f.path == file.path && f.face == file.face && f.glyphs == file.glyphs do per[family] += 1
		}
	}
	for family, n in per {
		testing.expectf(t, n <= FALLBACK_PER_FAMILY, "%q took %d of the list, cap is %d", family, n, FALLBACK_PER_FAMILY)
	}

	// and the faces that can actually draw a kanji are inside the budget
	found := 0
	for file, i in list {
		if i >= FALLBACK_TRIES do break
		if file.glyphs >= 25_000 do found += 1
	}
	testing.expectf(t, found >= 2, "both text faces must be tried within the first %d, found %d", FALLBACK_TRIES, found)
}

// rank_files makes an index of files that claim `bit`, which need not be what
// they say.
@(private = "file")
Rank_File :: struct { family, path: string, glyphs: int }

@(private = "file")
rank_files :: proc(te: ^Text_Engine, bit: u8, files: []Rank_File) {
	te.font_index.allocator = context.allocator
	te.font_index.families = make(map[string][dynamic]Font_Face_File)
	for f in files {
		faces := make([dynamic]Font_Face_File)
		append(&faces, Font_Face_File{path = f.path, glyphs = f.glyphs, weight = 400, ranges = claims(bit)})
		te.font_index.families[f.family] = faces
	}
	te.font_index.built = true
}

@(private = "file")
rank_files_destroy :: proc(te: ^Text_Engine) {
	fallback_destroy(te)
	for _, faces in te.font_index.families do delete(faces)
	delete(te.font_index.families)
	free_all(context.temp_allocator)
}

@(private = "file") BOX_DRAWING :: u8(43)
@(private = "file") FEW_BOXES :: #directory + "/../assets/fonts/InterVariable.ttf"
@(private = "file") ALL_BOXES :: #directory + "/../assets/fonts/JetBrainsMono-Variable.ttf"

// Of two faces that claim a block, the one that has it comes first, however
// many glyphs the other has elsewhere.
@(test)
the_face_that_has_the_block_comes_first :: proc(t: ^testing.T) {
	te := rank_engine()
	defer rank_files_destroy(&te)
	rank_files(&te, BOX_DRAWING, {{"Large", FEW_BOXES, 60_000}, {"Whole", ALL_BOXES, 1_000}, {"Unread", "no such file.ttf", 90_000}})
	list := fallback_ranked(&te, BOX_DRAWING)
	if !testing.expect_value(t, len(list), 3) do return
	testing.expectf(t, list[0].path == ALL_BOXES, "first is %q", list[0].path)
	testing.expectf(t, list[2].path == "no such file.ttf", "last is %q, not the one that cannot be read", list[2].path)
}

// A symbols face is small and claims little: it is found behind more large
// faces than are ever tried.
@(test)
a_small_face_is_found_behind_many_large_ones :: proc(t: ^testing.T) {
	te := rank_engine()
	defer rank_files_destroy(&te)
	files := make([dynamic]Rank_File, context.temp_allocator)
	for i in 0 ..< 3 * FALLBACK_TRIES do append(&files, Rank_File{fmt.tprintf("Large %d", i), FEW_BOXES, 60_000})
	append(&files, Rank_File{"Symbols", ALL_BOXES, 300})
	rank_files(&te, BOX_DRAWING, files[:])
	list := fallback_ranked(&te, BOX_DRAWING)
	testing.expectf(t, len(list) > 0 && list[0].path == ALL_BOXES, "the face with the block is first of %d", len(list))
}

}
