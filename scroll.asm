/*
	SCROLLING PLAYFIELD: the screen scrolls down (fine scroll in $d011)
	only while a map section (levels/project.json, tools/editor.py: super tiles of 4 x 4
	characters) has to come into view; then it goes on until the section
	has left the screen and stops, aligned to the characters.

	FINE: yfine = $d011 bits 0-2 (3 = at rest). The main loop sets d011v;
	IRQ1 latches it into d011f at the top of the frame and every raster IRQ
	writes d011f, so the scroll never changes in the middle of a frame.
	COARSE: TWO SCREENS. While the fine scroll goes on, the hidden screen
	gets the shown one a row down, a few rows a frame (pf_copy_step:
	whatever changes the shown one meanwhile goes there too, put_back,
	chars.asm). When yfine goes 7 -> 0 the bullets come off the screen,
	the copy is finished if it is not, the new top row (nr_chr) goes into
	the hidden screen, and in the lower border the screens swap
	(scroll_sync, scr_flip: $d018, the sprite pointers, the tables of the
	rows) and the colour RAM, one for both, moves a row down (unrolled,
	only where a super tile begins: scroll_move.asm). So the width costs
	no race with the beam. Empty cells are the backdrop (chars.asm), a far layer that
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
sc_next:	.byte 0
sc_pad:	.byte 0                    // section waiting + 1 (0: none)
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
	jsr screen_front0
	lda #0
	sta sc_on
	sta sc_coarse
	sta sc_next
	jsr turrets_reset
	lda #0                          // the first pattern
	jsr pat_set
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
	ldx #25*PF_TILES                // (up to 255 entries: not bpl)
!:
	sta rc-1,x
	dex
	bne !-
	sta pc_v
	ldx #24
row:
	lda scr_lo,x
	sta zp_col
	lda col_hi,x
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
	ldy #$6f                        // the quarters: 0 unless the level's
!:	sta BG_VAR,y                    // records say otherwise; no holes yet
	sta HOLEY,y
	dey
	bpl !-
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
	lda #1                          // its first row: aligned (next_row)
	sta sc_pad
	lda section_pat,y               // its backdrop (chars.asm: patterns)
	jsr pat_go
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
	jsr pf_copy_rest                // (if the frames were not enough)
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
	dec sc_tail
pad:
	jsr empty_colour
	ldx #PF_W-1
!:
	sta nr_col,x
	dex
	bpl !-
	ldx #PF_W-1
	lda #CH_BG
!:
	sta nr_chr,x
	dex
	bpl !-
	jmp back
map:
	lda sc_pad                      // a section's first row: on a row of
	beq !+                          // half 1 (bg_par 0 now), so that its tile
	lda bg_par                      // rows 0, 2 are half 0 like the quarters
	bne pad                         // of its characters (BG_VAR): else an
	sta sc_pad                      // empty row first
!:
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
	screens swap with the fine scroll back to 0. nowait: at once (the
	test flag :starttime, fast_forward).
*/
scroll_sync: {
	lda sc_coarse
	bne !+
	rts
!:
	lda #1
	.byte $2c                       // bit abs: skip the next lda #
nowait:
	lda #0
	sta ss_wait
	jsr pf_row0                     // the new top row, hidden
	lda ss_wait
	beq now
wait:
	lda $d011
	bmi now
	lda $d012
	cmp #250
	bcc wait
now:
	php                             // all at once for IRQ1's bg_phase: fine
	sei                             // scroll 0, the screens, the halves (a
	lda d011_base                   // 16 x 16 pattern 8 pixels off otherwise)
	sta d011v                       // fine scroll 0, at once and for the
	sta d011f                       // frames to come
	sta $d011
	jsr scr_flip
	lda bg_par                      // rows one down: the backdrop's halves
	eor #1
	sta bg_par
	plp
	jsr bg_phase                    // the backdrop for fine scroll 0
	jsr shift_colours
	jsr turrets_shift
	jsr stars_shift
	lda #0
	sta sc_coarse
	sta cp_row                      // the next copy
	rts
}
ss_wait:	.byte 0

/*
	TWO SCREENS: SCREEN ($8400, the first: title, texts) and SCREEN2
	($8000). scr_front: the one shown (1: SCREEN2).
*/
.var CP_ROWS = 4                        // rows copied a frame (24: 6 frames)
scr_front:	.byte 0
cp_row:	.byte 0                         // next row of the shown screen to copy
cp_n:	.byte 0

// every frame while the map scrolls: CP_ROWS rows of the copy
pf_copy_step: {
	lda sc_on
	beq out
	lda #CP_ROWS
	sta cp_n
loop:
	lda cp_row
	cmp #24
	bcs out
	jsr pf_copy_row
	inc cp_row
	dec cp_n
	bne loop
out:
	rts
}
// the copy to its end
pf_copy_rest: {
	lda cp_row
	cmp #24
	bcs out
	jsr pf_copy_row
	inc cp_row
	jmp pf_copy_rest
out:
	rts
}
// A = row (0-23) of the shown screen into the hidden one, a row down
pf_copy_row: {
	tax
	ldy cp_y,x
	lda cp_blk,x
	ldx scr_front
	beq !+
	ora #4
!:
	tax
	lda cp_lo,x
	sta go+1
	lda cp_hi,x
	sta go+2
go:	jmp $ffff
}
cp_y:	.fill 24, mod(i,6)*40
cp_blk:	.fill 24, floor(i/6)

// nr_chr: the hidden screen's top row
pf_row0: {
	ldx #PF_W-1
	lda scr_front
	bne s1
!:
	lda nr_chr,x
	sta SCREEN2+COL_LEFT,x
	dex
	bpl !-
	rts
s1:
!:
	lda nr_chr,x
	sta SCREEN+COL_LEFT,x
	dex
	bpl !-
	rts
}

// the hidden screen is shown: $d018, the sprite pointers (the multiplexer
// writes them at ds0-7.ptr, game.asm: both screens have them), the rows
scr_flip: {
	php
	sei
	lda scr_front
	eor #1
	sta scr_front
	tax
	lda d018_tab,x
	sta $d018
	lda ptr_hi_tab,x
	sta hw_draw_sprite.ds0.ptr+2
	sta hw_draw_sprite.ds1.ptr+2
	sta hw_draw_sprite.ds2.ptr+2
	sta hw_draw_sprite.ds3.ptr+2
	sta hw_draw_sprite.ds4.ptr+2
	sta hw_draw_sprite.ds5.ptr+2
	sta hw_draw_sprite.ds6.ptr+2
	sta hw_draw_sprite.ds7.ptr+2
	sta hw_draw_sprite.ds8.ptr+2
	sta hw_draw_sprite.ds9.ptr+2
	sta hw_draw_sprite.ds10.ptr+2
	sta hw_draw_sprite.ds11.ptr+2
	sta hw_draw_sprite.ds12.ptr+2
	sta hw_draw_sprite.ds13.ptr+2
	sta hw_draw_sprite.ds14.ptr+2
	sta hw_draw_sprite.ds15.ptr+2
	cpx #0
	beq to0
	ldy #7
!:
	lda SCREEN+$3f8,y
	sta SCREEN2+$3f8,y
	dey
	bpl !-
	bmi rows
to0:
	ldy #7
!:
	lda SCREEN2+$3f8,y
	sta SCREEN+$3f8,y
	dey
	bpl !-
rows:
	plp
	ldx #24
!:
	lda scr_hi,x
	eor #>(SCREEN^SCREEN2)
	sta scr_hi,x
	dex
	bpl !-
	ldx #23
!:
	lda bk_hi,x
	eor #>(SCREEN^SCREEN2)
	sta bk_hi,x
	dex
	bpl !-
	rts
}
d018_tab:	.byte $18, $08              // screen +$0400 / +$0000, chars +$2000
ptr_hi_tab:	.byte >(SCREEN+$3f8), >(SCREEN2+$3f8)

// the first screen shown (title, texts): the second one copied into it
screen_front0: {
	lda scr_front
	beq out
	ldy #0
!:
	.for (var p=0;p<4;p++) {
		lda SCREEN2+p*$100,y
		sta SCREEN+p*$100,y
	}
	iny
	bne !-
	jmp scr_flip
out:
	rts
}
