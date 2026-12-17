/*
	SCROLLING PLAYFIELD: the screen scrolls down (fine scroll in $d011)
	only while a map section (levels/project.json, tools/editor.py: super tiles of 4 x 4
	characters) has to come into view; then it goes on until the section
	has left the screen and stops, aligned to the characters.

	FINE: yfine = $d011 bits 0-2 (3 = at rest). The main loop sets d011v;
	IRQ1 latches it into d011f at the top of the frame and every raster IRQ
	writes d011f, so the scroll never changes in the middle of a frame.
	COARSE: when yfine goes 7 -> 0 the playfield (rows 0-24, columns of the
	playfield, screen and colour RAM) moves one row down in the lower
	border (scroll_sync, unrolled code at $b000 / $c000) and the new top
	row comes from a buffer filled before (nr_chr / nr_col). The bullets are
	taken off the screen before the move (they are drawn again at their
	place). Empty cells are the backdrop (chars.asm), a far layer that
	moves on its own.

	The map is read from the bottom up: the first row to come in at the
	top is the last row of the section.
*/
// (tiles.asm: imported by game.asm before levels.asm)

// SCR_TOP (chars.asm): first row that scrolls
.var SCR_SPEED  = 128               // 256ths of a pixel a frame
.var SCR_TAIL   = 25-SCR_TOP        // empty rows after a section: out of view
.var zp_src     = $f7               // map row being read
.var zp_dst     = $f9               // codes of a super tile

yfine:	.byte 3
d011v:	.byte $1b                      // $d011 for the next frame
d011f:	.byte $1b                      // $d011 of this frame (all the IRQs)
sc_on:	.byte 0
sc_acc:	.byte 0
sc_rows:	.byte 0                    // character rows of the section still to come
sc_tail:	.byte 0                    // empty rows still to come
sc_k:	.byte 0                        // character row inside the super tile (3..0)
sc_lo:	.byte 0                        // map row being read
sc_hi:	.byte 0
sc_coarse:	.byte 0                    // a move waits for the lower border
sc_next:	.byte 0                    // section waiting + 1 (0: none)
nr_chr:	.fill PF_W, 32                 // the next top row
nr_col:	.fill PF_W, 0

// title: 25 rows. Playing: 24 rows (scroll_reset_play), so that the
// border hides the ragged edges of the scrolling playfield (the top and
// bottom 4 pixel lines, where rows come and go)
scroll_reset: {
	lda #$18
	.byte $2c                       // bit abs: skip the next lda #
}
scroll_reset_play: {
	lda #$10
	sta d011_base
	lda #0
	sta sc_on
	sta sc_coarse
	sta sc_next
	jsr turrets_reset
	lda #3
	sta yfine
	ora d011_base
	sta d011v
	rts
}
d011_base:	.byte $18                   // DEN, and RSEL (25 rows) or not

// colour of every row for each group of 4 columns (a super tile wide):
// the move writes colour RAM only where it changes (scroll_move.asm)
rc:	.fill 25*PF_TILES, 0

// A = colour RAM of the empty super tile (multicolour)
empty_colour: {
	ldy st_colour
	lda tm,y
	ora #8
	rts
}
// the playfield's colour RAM: all empty, and rc to match
pf_colour_init: {
	jsr empty_colour
	ldx #25*PF_TILES-1
!:
	sta rc,x
	dex
	bpl !-
	sta pc_v
	ldx #24
row:
	lda scr_lo,x
	sta zp_col
	lda scr_hi,x
	clc
	adc #COL_DELTA
	sta zp_col+1
	ldy #COL_LEFT
	lda pc_v
!:
	sta (zp_col),y
	iny
	cpy #COL_RIGHT+1
	bne !-
	dex
	bpl row
	rts
}
pc_v:	.byte 0

/*
	LEVEL CHARACTERS: every level has the free codes ($40-$af) for itself,
	only the tiles, turrets and blocks of its sections (tools/leveldata.py).
	X = level: copy its records (source, destination, length; 0 at the
	end): the characters, its super tiles' codes (st_chars), the wrecks
	(tt_wreck) and blocks (bk_info); then the tiles' multicolour copies.
	Only while no section is on the screen (next_stage waits).
*/
level_load: {
	stx ll_lv
	lda #0                          // bg_merge: hands off the old code
	sta bg_ready
	lda level_load_lo,x
	sta zp_src
	lda level_load_hi,x
	sta zp_src+1
rec:
	ldy #0
	lda (zp_src),y
	sta zp_ss
	iny
	lda (zp_src),y
	sta zp_ss+1
	ora zp_ss
	beq done
	iny
	lda (zp_src),y
	sta zp_sd
	iny
	lda (zp_src),y
	sta zp_sd+1
	iny
	lda (zp_src),y
	sta ll_n
	iny
	lda (zp_src),y
	tax                             // whole pages
	ldy #0
	cpx #0
	beq part
page:
	lda (zp_ss),y
	sta (zp_sd),y
	iny
	bne page
	inc zp_ss+1
	inc zp_sd+1
	dex
	bne page
part:
	ldx ll_n
	beq next
!:
	lda (zp_ss),y
	sta (zp_sd),y
	iny
	dex
	bne !-
next:
	lda zp_src
	clc
	adc #6
	sta zp_src
	bcc rec
	inc zp_src+1
	jmp rec
done:
	jsr tiles_mc                    // (from the charset as it is: no backdrop)
	ldx ll_lv
	jmp bg_gen
}
ll_n:	.byte 0
ll_lv:	.byte 0

/*
	A = section: start scrolling it into view. While the rows of another
	one are still coming it waits (one only) and comes right after them,
	joined; while the other one only scrolls out, it starts at once.
*/
scroll_start: {
	ldy sc_on
	beq load
	ldy sc_rows
	beq load                        // the other one's tail: at once
	ldy sc_next
	bne out                         // a third one: ignored
	clc
	adc #1
	sta sc_next
	rts
load:
	tay
	jsr turrets_section
	lda section_lo,y                // last row: lo + (rows-1)*PF_TILES
	sta sc_lo
	lda section_hi,y
	sta sc_hi
	lda section_rows,y
	sta sc_rows
	sec
	sbc #1
	sta nr_tmp
	.for (var i=1;i<PF_TILES;i++) {  // (rows-1)*PF_TILES < 256: leveldata.py checks
		clc
		adc nr_tmp
	}
	clc
	adc sc_lo
	sta sc_lo
	bcc !+
	inc sc_hi
!:
	asl sc_rows                     // in character rows
	asl sc_rows
	lda #3
	sta sc_k
	lda #SCR_TAIL
	sta sc_tail
	lda #1
	sta sc_on
out:
	rts
}

/*
	Every frame: one pixel every 256/SCR_SPEED frames. When the fine scroll
	wraps, the next row is prepared and the move is left to scroll_sync.
*/
scroll_update: {
	lda sc_on
	beq out
	lda sc_coarse                   // the last move not done yet
	bne out
	lda sc_acc
	clc
	adc #SCR_SPEED
	sta sc_acc
	bcc out
	lda yfine
	clc
	adc #1
	and #7
	sta yfine
	bne fine
	jsr next_row                    // 7 -> 0: one row down
	jsr bullets_hide
	jsr ebullets_hide
	inc sc_coarse
	rts
fine:
	ora d011_base
	sta d011v
	lda yfine
	cmp #3                          // at rest again, all out: stop
	bne out
	lda sc_rows
	ora sc_tail
	bne out
	sta sc_on
out:
	rts
}

// the next top row into nr_chr / nr_col: from the map, or empty
next_row: {
	lda sc_rows
	bne map
	lda sc_next                     // a section waiting: joined to this one
	beq empty
	sec
	sbc #1
	ldy #0
	sty sc_next
	jsr scroll_start.load
	jmp map
empty:
	jsr empty_colour
	ldx #PF_W-1
!:
	sta nr_col,x
	dex
	bpl !-
	dec sc_tail
	ldx #PF_W-1
	lda #CH_BG
!:
	sta nr_chr,x
	dex
	bpl !-
	jmp back
map:
	lda sc_lo
	sta zp_src
	lda sc_hi
	sta zp_src+1
	ldx #0                          // column
tile:
	txa                             // super tile of this column
	lsr
	lsr
	tay
	lda (zp_src),y
	tay
	lda st_ptr_lo,y
	sta zp_dst
	lda st_ptr_hi,y
	sta zp_dst+1
	lda st_colour,y
	tay
	lda tm,y
	ora #8                          // multicolour
	sta nr_tmp
	lda sc_k                        // codes of row k: k*4 .. k*4+3
	asl
	asl
	tay
	.for (var c=0;c<4;c++) {
		lda (zp_dst),y
		sta nr_chr+c,x
		lda nr_tmp
		sta nr_col+c,x
		.if (c<3) iny
	}
	txa
	clc
	adc #4
	tax
	cpx #PF_W
	bne tile
	jsr turrets_row                 // turrets with their top in this row
	dec sc_rows
	dec sc_k                        // next row of the super tile, upwards
	bpl back
	lda #3
	sta sc_k
	lda sc_lo
	sec
	sbc #PF_TILES
	sta sc_lo
	bcs back
	dec sc_hi
back:                                   // its backdrop cells: the half of row 0
	lda bg_par                      // after the move (bg_par flips then)
	eor #1
	asl
	sta bg_h
	ldy #PF_W-1
!:
	lda nr_chr,y
	jsr bg_fix
	sta nr_chr,y
	dey
	bpl !-
	rts
}
nr_tmp:	.byte 0

/*
	End of the main loop: a move waits for the lower border, then the
	playfield goes one row down with the fine scroll back to 0.
*/
scroll_sync: {
	lda sc_coarse
	bne wait
	rts
wait:
	lda $d011
	bmi now
	lda $d012
	cmp #250
	bcc wait
now:
	lda d011_base                   // fine scroll 0, at once and for the
	sta d011v                       // frames to come
	sta d011f
	sta $d011
	lda bg_par                      // rows one down: the backdrop's halves
	eor #1
	sta bg_par
	jsr bg_phase                    // the backdrop for fine scroll 0
	jsr shift_rows
	jsr turrets_shift
	lda #0
	sta sc_coarse
	rts
}

