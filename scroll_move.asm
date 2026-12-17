// the scrolling playfield's move (scroll.asm): imported at the end of
// game.asm, its own memory at $b000 and $c000
/*
	THE MOVE, unrolled, from the lower border on. Every row takes the row
	above; row 0 takes the new row (nr_chr / nr_col).

	Colour RAM: the colour is one per super tile (4 x 4 cells), so moving
	down one row changes it only where a super tile begins. rc keeps the
	colour of every row for each group of 4 columns; a group is written
	only if it differs from the one above (stars, bullets: no colour RAM
	of their own on the playfield when it moves).

	Characters, so that the beam never meets a row before it is done:
	1. rows 0..SWAP_LAST, from the top down: each swaps with the buffer,
	   which starts as the new row and ends as the old row SWAP_LAST;
	2. rows 24..SWAP_LAST+2, from the bottom up (the row above still old);
	3. row SWAP_LAST+1 takes the buffer.
	~6900 cycles for 20 columns (some 110 raster lines from 250 on: rows
	0-6 are done by line ~307, the rest bottom up ahead of the beam). In
	three pieces (below) so that $bfff, the byte the VIC shows outside the
	display window, stays 0.
*/
.var SWAP_LAST = 6

// colours of row r = those of row r-1, written only where they change
.macro colRow(r) {
	.for (var g=0;g<PF_TILES;g++) {
		lda rc+(r-1)*PF_TILES+g
		cmp rc+r*PF_TILES+g
		beq !+
		sta rc+r*PF_TILES+g
		.for (var c=0;c<4;c++) sta $d800+r*40+COL_LEFT+g*4+c
	!:
	}
}
.macro colRow0() {
	.for (var g=0;g<PF_TILES;g++) {
		lda nr_col+g*4
		cmp rc+g
		beq !+
		sta rc+g
		.for (var c=0;c<4;c++) sta $d800+COL_LEFT+g*4+c
	!:
	}
}
.macro swapRow(r) {
	.for (var c=0;c<PF_W;c++) {
		lda SCREEN+r*40+COL_LEFT+c
		ldy nr_chr+c
		sta nr_chr+c
		sty SCREEN+r*40+COL_LEFT+c
	}
}
.macro shiftRow(r) {
	.for (var c=0;c<PF_W;c++) {
		lda SCREEN+(r-1)*40+COL_LEFT+c
		sta SCREEN+r*40+COL_LEFT+c
	}
}
// colours of row r from a copy of row r-1 as it was (rc_t: row 6, rc_t2: row 7)
.macro colRowFrom(r, src) {
	.for (var g=0;g<PF_TILES;g++) {
		lda src+g
		cmp rc+r*PF_TILES+g
		beq !+
		sta rc+r*PF_TILES+g
		.for (var c=0;c<4;c++) sta $d800+r*40+COL_LEFT+g*4+c
	!:
	}
}

/*
	Order: the top first, so that rows 0-6 are done before the IRQ at the
	top of the frame (which may take some 40 lines) and the beam: colours
	of rows 6..0, the swap of rows 0-6; then row 7's colours, the
	characters of rows 24..8 bottom up and row 7; last the colours of rows
	24..8 (they change only where a super tile begins). rc_t / rc_t2 keep
	rows 6 and 7 of rc as they were.
	Three pieces: $8000-$83ff (VIC bank 2 before the screen: free),
	$c000-$cfff and $b000-$b7ff (TILE_MC from $b800).
*/
.pc = $8000 "Scroll move (1)"
shift_rows: {
	.for (var g=0;g<PF_TILES;g++) {
		lda rc+6*PF_TILES+g
		sta rc_t+g
		lda rc+7*PF_TILES+g
		sta rc_t2+g
	}
	.for (var r=6;r>=1;r--) colRow(r)
	colRow0()
	jmp mv_swap
}
rc_t:	.fill PF_TILES, 0
rc_t2:	.fill PF_TILES, 0
.assert "scroll move (1) under the screen", * <= SCREEN, true
.pc = $c000 "Scroll move (2)"
mv_swap: {
	.for (var r=SCR_TOP;r<=SWAP_LAST;r++) swapRow(r)
	colRowFrom(7, rc_t)
}
mv_shift: {
	.for (var r=24;r>=SWAP_LAST+2;r--) shiftRow(r)
	.for (var c=0;c<PF_W;c++) {
		lda nr_chr+c
		sta SCREEN+(SWAP_LAST+1)*40+COL_LEFT+c
	}
	jmp mv_col_low
}
.assert "scroll move (2) under the I/O", * <= $d000, true
.pc = $b000 "Scroll move (3)"
mv_col_low: {
	.for (var r=24;r>=9;r--) colRow(r)
	colRowFrom(8, rc_t2)
	rts
}
.assert "scroll move (3) under TILE_MC", * <= TILE_MC, true
