// the scrolling playfield's move (scroll.asm): imported at the end of
// game.asm, its own memory at $b000 and $c000
/*
	THE MOVE, unrolled: rows 24..3 take the row above (screen and colour
	together, from the bottom up, ahead of the beam), then the new row 2.
	~5900 cycles. In two pieces ($b000 and $c000) so that $bfff, the byte
	the VIC shows outside the display window, stays 0.
*/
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
	.for (var r=24;r>=14;r--) shiftRow(r)
	jmp shift_rows2
}
.pc = $c000 "Scroll move (2)"
shift_rows2: {
	.for (var r=13;r>SCR_TOP;r--) shiftRow(r)
	.for (var c=0;c<16;c++) {
		lda nr_chr+c
		sta SCREEN+SCR_TOP*40+COL_LEFT+c
		lda nr_col+c
		sta $d800+SCR_TOP*40+COL_LEFT+c
	}
	rts
}
