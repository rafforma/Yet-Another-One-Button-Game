// the scrolling playfield's move (scroll.asm): imported at the end of
// game.asm, its own memory at $b000 and $c000
/*
	THE MOVE, unrolled, from the lower border on. Every row takes the row
	above (screen and colour together); row 0 takes the new row (nr_chr /
	nr_col). The beam must not meet a row before it is done:
	1. rows 0..SWAP_LAST, from the top down: each swaps with the buffer,
	   which starts as the new row and ends as the old row SWAP_LAST. They
	   are done long before the beam comes to the top of the screen.
	2. rows 24..SWAP_LAST+2, from the bottom up: the row above is still old.
	3. row SWAP_LAST+1 takes the buffer.
	~7200 cycles. In two pieces ($b000 and $c000) so that $bfff, the byte
	the VIC shows outside the display window, stays 0.
*/
.var SWAP_LAST = 3

.macro swapRow(r) {
	.for (var c=0;c<16;c++) {
		lda SCREEN+r*40+COL_LEFT+c
		ldy nr_chr+c
		sta nr_chr+c
		sty SCREEN+r*40+COL_LEFT+c
		lda $d800+r*40+COL_LEFT+c
		ldy nr_col+c
		sta nr_col+c
		sty $d800+r*40+COL_LEFT+c
	}
}
.macro shiftRow(r) {
	.for (var c=0;c<16;c++) {
		lda SCREEN+(r-1)*40+COL_LEFT+c
		sta SCREEN+r*40+COL_LEFT+c
		lda $d800+(r-1)*40+COL_LEFT+c
		sta $d800+r*40+COL_LEFT+c
	}
}
.pc = $b000 "Scroll move (1)"
shift_rows: {
	.for (var r=SCR_TOP;r<=SWAP_LAST;r++) swapRow(r)
	.for (var r=24;r>=23;r--) shiftRow(r)
	jmp shift_rows2
}
.pc = $c000 "Scroll move (2)"
shift_rows2: {
	.for (var r=22;r>=SWAP_LAST+2;r--) shiftRow(r)
	.for (var c=0;c<16;c++) {
		lda nr_chr+c
		sta SCREEN+(SWAP_LAST+1)*40+COL_LEFT+c
		lda nr_col+c
		sta $d800+(SWAP_LAST+1)*40+COL_LEFT+c
	}
	rts
}
