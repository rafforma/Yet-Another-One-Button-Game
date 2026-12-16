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
	~5500 cycles. In two pieces ($b000 and $c000) so that $bfff, the byte
	the VIC shows outside the display window, stays 0.
*/
.var SWAP_LAST = 6

// colours of row r = those of row r-1, written only where they change
.macro colRow(r) {
	.for (var g=0;g<4;g++) {
		lda rc+(r-1)*4+g
		cmp rc+r*4+g
		beq !+
		sta rc+r*4+g
		.for (var c=0;c<4;c++) sta $d800+r*40+COL_LEFT+g*4+c
	!:
	}
}
.macro colRow0() {
	.for (var g=0;g<4;g++) {
		lda nr_col+g*4
		cmp rc+g
		beq !+
		sta rc+g
		.for (var c=0;c<4;c++) sta $d800+COL_LEFT+g*4+c
	!:
	}
}
.macro swapRow(r) {
	.for (var c=0;c<16;c++) {
		lda SCREEN+r*40+COL_LEFT+c
		ldy nr_chr+c
		sta nr_chr+c
		sty SCREEN+r*40+COL_LEFT+c
	}
}
.macro shiftRow(r) {
	.for (var c=0;c<16;c++) {
		lda SCREEN+(r-1)*40+COL_LEFT+c
		sta SCREEN+r*40+COL_LEFT+c
	}
}
.pc = $b000 "Scroll move (1)"
shift_rows: {
	.for (var r=24;r>=5;r--) colRow(r)
	jmp shift_rows2
}
.pc = $c000 "Scroll move (2)"
shift_rows2: {
	.for (var r=4;r>=1;r--) colRow(r)
	colRow0()
	.for (var r=SCR_TOP;r<=SWAP_LAST;r++) swapRow(r)
	.for (var r=24;r>=SWAP_LAST+2;r--) shiftRow(r)
	.for (var c=0;c<16;c++) {
		lda nr_chr+c
		sta SCREEN+(SWAP_LAST+1)*40+COL_LEFT+c
	}
	rts
}
