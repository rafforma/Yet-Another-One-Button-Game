// the scrolling playfield's unrolled code (scroll.asm): imported at the end
// of game.asm, at $b000 and $c000
/*
	THE COPY (pf_copy_row): row r (0-23) of the shown screen into row r+1
	of the hidden one, the playfield's columns. 4 blocks of 6 rows (Y = 40
	* the row in the block, so abs,y reaches them), for each direction.
	~240 cycles a row.
*/
.pc = $b000 "Scroll copy"
.for (var d=0;d<2;d++) {
	.var from = d==0 ? SCREEN : SCREEN2
	.var to   = d==0 ? SCREEN2 : SCREEN
	.for (var b=0;b<4;b++) {
	cp_block(from+b*240+COL_LEFT, to+40+b*240+COL_LEFT)
	}
}
.macro cp_block(src, dst) {
	.for (var c=0;c<PF_W;c++) {
		lda src+c,y
		sta dst+c,y
	}
	rts
}
.var cp_len = PF_W*6+1
cp_lo:	.fill 8, <($b000+i*cp_len)
cp_hi:	.fill 8, >($b000+i*cp_len)
cp_end:

/*
	THE COLOUR RAM, one for both screens, moves a row down when they swap
	(lower border). From the top down, so that a swap that comes late (the
	main loop late, near the end of the frame) still has the top rows
	ready first: each row keeps its old colours in ct0 / ct1 for the row
	below. The colour is one per super tile (4 x 4 cells): rc keeps the
	colour of every row for each group of 4 columns, and a group is written
	only where it changes (only where a super tile begins). Row 0 from
	nr_col. ~40 raster lines; in two pieces ($c000, then after the copy).
*/
// row r: its new colours from src (stride: 1, or 4 for nr_col), its old
// ones into keep (not for the last row)
.macro colRow(r, src, stride, keep, last) {
	.for (var g=0;g<PF_TILES;g++) {
		lda rc+r*PF_TILES+g
		.if (!last) sta keep+g
		cmp src+g*stride
		beq !+
		lda src+g*stride
		sta rc+r*PF_TILES+g
		.for (var c=0;c<4;c++) sta $d800+r*40+COL_LEFT+g*4+c
	!:
	}
}
.var COL_SPLIT = 22                     // rows 0..COL_SPLIT at $c000
.pc = $c000 "Scroll colours (1)"
shift_colours: {
	colRow(0, nr_col, 4, ct0, false)
	.for (var r=1;r<=COL_SPLIT;r++) {
		colRow(r, mod(r,2)==1 ? ct0 : ct1, 1, mod(r,2)==1 ? ct1 : ct0, false)
	}
	jmp shift_colours2
}
.assert "scroll colours (1) under the I/O", * <= $d000, true
.pc = cp_end "Scroll colours (2)"
shift_colours2: {
	.for (var r=COL_SPLIT+1;r<=24;r++) {
		colRow(r, mod(r,2)==1 ? ct0 : ct1, 1, mod(r,2)==1 ? ct1 : ct0, r==24)
	}
	rts
}
ct0:	.fill PF_TILES, 0
ct1:	.fill PF_TILES, 0
.assert "scroll colours (2) under TILE_MC", * <= TILE_MC, true

// the bullets over the backdrop (chars.asm, BB_GLYPHS): ~1250 cycles
.pc = MERGE_BUF+$400 "Bullets over the backdrop"
bb_build: {
	.for (var k=0;k<8;k++) {
		lda CHARSET+CH_BGH*8+k
		tax
		.for (var i=0;i<BB_GLYPHS.size();i++) {
			.var g = bulletGlyph(BB_GLYPHS.get(i), k)
			.if (g == 0) {
				stx CHARSET+(BB_FIRST+i)*8+k
			} else {
				txa
				and #mcMask(g)
				ora #g
				sta CHARSET+(BB_FIRST+i)*8+k
			}
		}
	}
	rts
}
.assert "bullets over the backdrop: before $b000", * <= $b000, true
