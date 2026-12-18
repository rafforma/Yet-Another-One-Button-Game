/*
	STARFIELD (levels/project.json "stars", tools/leveldata.py: STARS,
	STAR_N, STAR_SPEEDS): three layers of STAR_N stars, far (blue, $d022),
	middle (light blue, $d023) and near (colour RAM: the empty tile's
	colour), each at its own speed, always, also while the map stands.

	A layer is one character (CH_STAR + layer) with one dot: all its stars
	share the dot's row, the layer's height mod 8. The layer's height T =
	its position (sl_py, pixels) - the fine scroll of the next frame, so the
	stars do not move with the map. Every 8 pixels (Q = T / 8 changes) its
	stars go one cell down. A star is at virtual row (st_c0 + Q) & 31: rows
	25-31 are off the screen; leaving it, a star takes a new column.

	Stars are drawn only on backdrop cells: tiles hide them. Every frame one
	layer is drawn again where its cells are backdrop (a star the map hid,
	or a bullet passed over: the bullets put the backdrop back, unstar).
	Like everything that writes the shown screen, also the hidden one
	(put_back). When the screens swap the stars went a row down with the
	rest (stars_shift).
*/
.var ST_N = STAR_N*3

.label st_col = $033c                   // column in the playfield (the tape buffer:
.label st_dr  = st_col+ST_N             // free); the screen row it is drawn at ($ff:
.assert "stars in the tape buffer", st_dr+ST_N <= $03fc, true   // none). stars_reset
st_c0:	.fill ST_N, mod(floor(mod(i,STAR_N)*32/STAR_N) + floor(i/STAR_N)*11, 32)
sl_fr:	.fill 3, 0                      // layer: fraction of a pixel
sl_py:	.fill 3, 0                      // its position, pixels (mod 256 = 32 rows)
sl_q:	.fill 3, $ff                    // its Q drawn ($ff: draw again)
sl_dotk:	.fill 3, $ff                // its character made for: the dot's row,
sl_bgk:	.fill 3, $ff                    // the backdrop's phase
sl_spd:	.byte STAR_SPEEDS.get(0), STAR_SPEEDS.get(1), STAR_SPEEDS.get(2)
sl_dot:	.byte %00010000, %00001000, %11000000   // pen 1, 2, 3, at fat pixels 1, 2, 0
sl_doth:	.byte %00010000, %00001000, %10000000  // in the holes (colour RAM: the
                                        // tile's colour): the near ones pen 2
sl_first:	.byte 0, STAR_N, STAR_N*2
st_l:	.byte 0
st_end:	.byte 0
st_dot:	.byte 0
st_ch:	.byte 0
st_row:	.byte 0
st_fr:	.byte 0
us_row:	.byte 0

// at the start of a level's playfield (bg_init): no star drawn, new columns
stars_reset: {
	ldx #ST_N-1
!:
	lda #$ff
	sta st_dr,x
	jsr st_newcol
	dex
	bpl !-
	lda #$ff
	sta sl_q
	sta sl_q+1
	sta sl_q+2
	lda bg_ver                      // made again
	eor #$80
	sta sl_bgk
	sta sl_bgk+1
	sta sl_bgk+2
	rts
}
// X = star: a random column
st_newcol: {
!:
	jsr rand8
	and #31
	cmp #PF_W
	bcs !-
	sta st_col,x
	rts
}

// the screens swapped: what was drawn went a row down
stars_shift: {
	.if (STARS != 0) {
	ldx #ST_N-1
!:
	lda st_dr,x
	cmp #25
	bcs next
	adc #1
	sta st_dr,x
next:
	dex
	bpl !-
	lda #$ff                        // every layer placed again
	sta sl_q
	sta sl_q+1
	sta sl_q+2
	}
	rts
}

// every frame, after the move (main loop)
stars_update: {
	.if (STARS != 0) {
	inc st_fr
	ldx pt_tgt                      // stars in the holes: a pattern with its
	lda pat_uni,x                   // quarters alike, not changing
	ldy pt_step
	beq !+
	lda #0
!:
	sta st_hok
	ldx #2
layer:
	stx st_l
	lda sl_fr,x
	clc
	adc sl_spd,x
	sta sl_fr,x
	lda sl_py,x
	adc #0
	sta sl_py,x
	lda d011v                       // T = position - fine scroll
	and #7
	sta st_row
	lda sl_py,x
	sec
	sbc st_row
	pha
	and #7                          // the dot's row: the layer's character,
	sta st_dot                      // made again if it or the backdrop moved
	lda bg_ver
	cmp sl_bgk,x
	bne whole
	lda st_dot
	cmp sl_dotk,x
	beq made
	lda sl_dotk,x                   // the dot moved: its old row, its new
	jsr st_byte
	lda st_dot
	sta sl_dotk,x
	jsr st_byte
	jmp made
whole:
	sta sl_bgk,x                    // the backdrop moved: all of it
	lda st_dot
	sta sl_dotk,x
	lda #7
!:
	pha
	jsr st_byte
	pla
	sec
	sbc #1
	bpl !-
made:
	pla
	lsr
	lsr
	lsr
	cmp sl_q,x
	beq !+
	sta sl_q,x
	jsr st_move
	jmp next
!:
	lda st_fr                       // a layer drawn again every 8 frames
	and #7
	cmp st_l
	bne next
	jsr st_redraw
next:
	ldx st_l
	dex
	bmi !+
	jmp layer
!:
	}
	rts
}

// row A of layer X's characters (CH_STAR + X over the backdrop, CH_STARH
// + X over its hole version), the dot on row st_dot. Keeps X.
st_byte: {
	sta st_row
	txa
	asl
	asl
	asl
	adc st_row
	tay
	stx st_bx
	ldx st_row
	lda CHARSET+CH_BG*8,x
	sta CHARSET+CH_STAR*8,y
	lda CHARSET+CH_BGH*8,x
	sta CHARSET+CH_STARH*8,y
	ldx st_bx
	lda st_row
	cmp st_dot
	bne !+
	lda CHARSET+CH_STAR*8,y
	ora sl_dot,x
	sta CHARSET+CH_STAR*8,y
	lda CHARSET+CH_STARH*8,y
	ora sl_doth,x
	sta CHARSET+CH_STARH*8,y
!:
	rts
}
st_bx:	.byte 0

// the stars of layer st_l to the rows for sl_q: off the old cell (if
// still theirs), on the new one (if backdrop); both screens
st_move: {
	jsr st_range
loop:
	lda st_c0,x
	clc
	ldy st_l
	adc sl_q,y
	and #31
	cmp st_dr,x
	beq next
	pha
	lda st_dr,x
	cmp #25
	bcs !+
	jsr st_row_at                   // the old cell: the backdrop back
	lda (zp_scr),y
	cmp st_ch
	beq bg
	cmp st_chh
	bne !+
	tya                             // its quarter of the holes' pattern
	and #1
	ora st_bgc
	ora #CH_BGH-CH_BG
	bne put
bg:
	tya
	and #1
	ora st_bgc
put:
	sta (zp_scr),y
	jsr st_bk
!:
	pla
	sta st_dr,x
	cmp #25
	bcc !+
	bne next
	jsr st_newcol                   // just off the screen: a new column
	jmp next
!:
	jsr st_put
next:
	inx
	cpx st_end
	bne loop
	rts
}
st_redraw: {
	jsr st_range
!:
	lda st_dr,x
	cmp #25
	bcs next
	jsr st_put
next:
	inx
	cpx st_end
	bne !-
	rts
}
// A = row (< 25), star X: on it if the cell is backdrop
st_put: {
	jsr st_row_at
	lda (zp_scr),y
	cmp st_chh
	beq star
	and #$fc
	cmp #CH_BGH
	beq hole
	cmp #CH_BG
	bne out
	lda st_ch
	bne put                         // (never 0)
hole:
	lda st_hok                      // in a hole: only if the pattern's
	beq out                         // quarters are alike
	lda st_chh
put:
	sta (zp_scr),y
	jmp st_bk
star:
	lda st_hok                      // already there: it goes if they are not
	bne out
	tya
	and #1
	ora st_bgc
	ora #CH_BGH-CH_BG
	bne put
out:
	rts
}
st_hok:	.byte 0                         // stars in the holes allowed
// A = row (< 25), star X: zp_scr, the hidden screen's row below (st_bk),
// st_bgc = the backdrop's character there (even column), Y = the column
st_row_at: {
	tay
	lda scr_lo,y
	sta zp_scr
	lda scr_hi,y
	sta zp_scr+1
	lda bk_lo,y
	sta st_bk.w+1
	lda bk_hi,y
	sta st_bk.w+2
	tya
	clc
	adc bg_par
	and #1
	asl
	ora #CH_BG
	sta st_bgc
	lda st_col,x
	clc
	adc #COL_LEFT
	tay
	rts
}
// A at the column Y of the hidden screen's row (put_back, inline). Keeps X, Y
st_bk: {
w:	sta $ffff,y
	rts
}
st_bgc:	.byte 0
st_chh:	.byte 0
// X = the layer's first star, st_end past its last, st_ch its character
st_range: {
	ldx st_l
	lda #CH_STAR
	clc
	adc st_l
	sta st_ch
	lda #CH_STARH
	clc
	adc st_l
	sta st_chh
	lda sl_first,x
	clc
	adc #STAR_N
	sta st_end
	lda sl_first,x
	tax
	rts
}

// A = a character put back on the screen (us_row, column Y): a star
// becomes the backdrop (the star may be elsewhere now). Keeps X, Y.
unstar: {
	cmp #CH_STARH
	bcc out
	cmp #CH_STARH+3
	bcc hole
	cmp #CH_STAR
	bcc out
	cmp #CH_STAR+3
	bcs out
	lda #CH_BG
	.byte $2c                       // bit abs: skips the lda # (2 bytes)
hole:
	lda #CH_BGH                     // in a hole: its quarter
	pha
	lda us_row
	clc
	adc bg_par
	and #1
	asl
	sta bg_h
	pla
	jmp bg_fix
out:
	rts
}
