/*
	CHARACTER GRAPHICS
	- custom charset (ROM copy + our own chars) at bank+$2000
	- player and enemy bullets are characters, not sprites: the 8 hardware
	  sprites (x multiplexing) stay free for enemies and the boss
	- the backdrop (a far layer in parallax), walls, power bar, short messages
*/
.var BG          = 6                 // the background (tm: black)
.var CHARSET     = bank+$2000
.var SCR_TOP     = 0                 // first row of the scrolling playfield
.var SCREEN      = bank+$0400       // the first screen (title, texts)
.var SCREEN2     = bank              // the second (scroll.asm: shown in turn)
                                    // PF_TILES, PF_W, COL_LEFT, COL_RIGHT: game.asm

.var CH_BG       = $e0               // $e0-$e3: the backdrop (tools/leveldata.py:
                                    // the same)
.var CH_BGH      = $e4               // $e4-$e7: the holes' pattern, its quarters
                                    // (row half * 2 + column & 1, like CH_BG):
                                    // the tiles' characters all holes (bg_fix
                                    // picks the quarter); bg_merge reads them
.var CH_STAR     = $e8               // $e8-$ea: the starfield's layers (stars.asm)
.var CH_STARH    = $ad               // $ad-$af: the same in the holes (taken from
                                    // the tiles' codes; $eb free)
.var CH_WALL_L   = $f8
.var CH_WALL_R   = $f9
.var CH_WARN     = $fa               // boss laser: warning line
.var CH_BEAM     = $fb               // boss laser: beam
.var POOL_FIRST  = $b0               // $b0-$c2: characters made on the fly (bullets
.var POOL_N      = 19                // over the tiles, "software sprites")
.var BB_FIRST    = POOL_FIRST+POOL_N // $c3-$d7: the bullets over the backdrop (bb_build)
.var MERGE_BUF   = $a800             // bg_gen's code, after the charset: up to $abff
                                    // BG_MASKS: tiles.asm (the holes, 8 bytes a code)
.var TILE_MC     = $b800             // copies of the tile characters (tiles_mc)
.var TILE_MC_BASE = TILE_MC - $40*8  // ($40 .. POOL_FIRST-1), made at the start
.var zp_ss       = $22               // software sprites: source, destination (BASIC
                                    // temporaries: BASIC is off)
.var zp_sd       = $24
.var zp_sg       = $26               // glyph, mask of the bullet
.var zp_sm       = $28
.var CH_BULLET   = $f0               // $f0-$f7: small, 4 x offsets * 2 halves
.var CH_BULLET_M = $ec               // $ec-$ef: medium, 2 x offsets * 2 halves
.var CH_BULLET_L = $fc               // $fc-$fe: large (8 tall): whole, top part, bottom part
.var CH_EB       = $d8               // $d8-$dd: enemy bullet (multicolour), whole /
                                    // left part / right part * 2 halves

.var zp_scr      = $fb               // $fb/$fc screen pointer
.var zp_col      = $fd               // $fd/$fe colour pointer

custom_chars:
	// the backdrop (bg_phase), the stars (stars.asm), free
	.fill 12*8, 0
	// medium bullets: 4 pixels wide
	.var med = List().add(%0110, %1111, %1111, %1111)
	.for (var xo=0;xo<2;xo++) {
		.for (var half=0;half<2;half++) {
			.for (var k=0;k<8;k++) .byte (floor(k/4)==half) ? (med.get(mod(k,4)) << (4-xo*4)) : 0
		}
	}
	// player bullets: 2 pixels wide, half a char tall
	.for (var xo=0;xo<4;xo++) {
		.for (var half=0;half<2;half++) {
			.for (var k=0;k<8;k++) .byte (floor(k/4)==half) ? (%11000000 >> (xo*2)) : 0
		}
	}
	// walls: yellow stripe next to the red block
	.fill 8, %11100000
	.fill 8, %00000111
	// boss laser: dotted warning line, then the beam (2 chars wide)
	.byte %00011000,0,%00011000,0,%00011000,0,%00011000,0
	.fill 8, %11111111                // beam: solid, only its colour changes
	// large bullet: 6x8 energy ball. Between two rows it needs two chars:
	// $fc whole ball, $fd its top half in the lower part of a cell,
	// $fe its bottom half in the upper part of the next cell
	.var big = List().add(%00111100, %01111110, %01100110, %01111110,
	                      %01111110, %01111110, %01111110, %00111100)
	.for (var k=0;k<8;k++) .byte big.get(k)
	.for (var k=0;k<8;k++) .byte (k>=4) ? big.get(k-4) : 0
	.for (var k=0;k<8;k++) .byte (k<4) ? big.get(k+4) : 0
custom_chars_end:

/*
	ENEMY BULLET: multicolour, an 8x4 ball with a dark rim ($d022) and the
	polarity colour inside (colour RAM | 8). Half a character apart it needs
	two cells: right half of the ball, left half. 01 = rim, 11 = colour;
	10 ($d023) is the tile under it in a software sprite (eb_cell).
*/
.function ebGlyph(kind, half, k) {
	.var ball  = List().add(%00010100, %01111101, %01111101, %00010100)
	.var left  = List().add(%00000001, %00000111, %00000111, %00000001)  // ball cols 0-1 at 2-3
	.var right = List().add(%01000000, %11010000, %11010000, %01000000)  // ball cols 2-3 at 0-1
	.var g = kind==0 ? ball : kind==1 ? left : right
	.return (floor(k/4)==half) ? g.get(mod(k,4)) : 0
}
// 1 pair of bits -> 11 where the bullet is not (it covers the tile)
.function mcMask(b) {
	.var m = 0
	.for (var p=0;p<4;p++) .if (((b >> (p*2)) & 3) == 0) .eval m = m | (3 << (p*2))
	.return m
}
eb_chars:
	.for (var kind=0;kind<3;kind++) .for (var half=0;half<2;half++) .for (var k=0;k<8;k++) .byte ebGlyph(kind,half,k)

/*
	Software sprite tables for the bullet codes $d8-$ff: the glyph in
	multicolour and its mask. Enemy bullets are multicolour already; the
	player's hires glyphs become 11 (colour RAM) where a pair has a pixel.
*/
.function mc11(b) {
	.var m = 0
	.for (var p=0;p<4;p++) .if (((b >> (p*2)) & 3) != 0) .eval m = m | (3 << (p*2))
	.return m
}
.function bulletGlyph(c, k) {
	.if (c >= CH_EB && c < CH_EB+6) .return ebGlyph(floor((c-CH_EB)/2), mod(c-CH_EB,2), k)
	.var h = 0
	.if (c >= CH_BULLET_M && c < CH_BULLET_M+4) {
		.var med = List().add(%0110, %1111, %1111, %1111)
		.var xo = floor((c-CH_BULLET_M)/2)
		.var half = mod(c-CH_BULLET_M,2)
		.eval h = (floor(k/4)==half) ? (med.get(mod(k,4)) << (4-xo*4)) : 0
	}
	.if (c >= CH_BULLET && c < CH_BULLET+8) {
		.var xo = floor((c-CH_BULLET)/2)
		.var half = mod(c-CH_BULLET,2)
		.eval h = (floor(k/4)==half) ? (%11000000 >> (xo*2)) : 0
	}
	.if (c >= CH_BULLET_L && c < CH_BULLET_L+3) {
		.var big = List().add(%00111100, %01111110, %01100110, %01111110,
		                      %01111110, %01111110, %01111110, %00111100)
		.if (c == CH_BULLET_L) .eval h = big.get(k)
		.if (c == CH_BULLET_L+1) .eval h = (k>=4) ? big.get(k-4) : 0
		.if (c == CH_BULLET_L+2) .eval h = (k<4) ? big.get(k+4) : 0
	}
	.return mc11(h & $ff)
}
// rows with the bullet: 0 = rows 0-3, 1 = rows 4-7, 2 = all
.function bulletRows(c) {
	.var top = false
	.var bot = false
	.for (var k=0;k<8;k++) .if (bulletGlyph(c,k) != 0) {
		.if (k<4) .eval top = true
		.if (k>=4) .eval bot = true
	}
	.return (top && bot) ? 2 : bot ? 1 : 0
}
.var SP_FIRST = $d8
sp_glyph:
	.for (var c=SP_FIRST;c<256;c++) .for (var k=0;k<8;k++) .byte bulletGlyph(c,k)
sp_mask:
	.for (var c=SP_FIRST;c<256;c++) .for (var k=0;k<8;k++) .byte mcMask(bulletGlyph(c,k))
sp_rows:
	.for (var c=SP_FIRST;c<256;c++) .byte bulletRows(c)

/*
	BULLETS OVER THE BACKDROP: a character for each bullet glyph = the
	backdrop as the holes show it (CH_BGH: no colour RAM pixels, they are
	the bullet's colour) masked, with the glyph in multicolour over it, as
	the software sprites over the tiles. bb_build (scroll_move.asm, at
	$ac00) makes them again when the backdrop's phase changes (bb_update,
	main loop: a frame late at most).
*/
.var BB_GLYPHS = List()
.for (var i=0;i<6;i++) .eval BB_GLYPHS.add(CH_EB+i)        // the balls first (eb_uncell)
.for (var i=0;i<4;i++) .eval BB_GLYPHS.add(CH_BULLET_M+i)
.for (var i=0;i<8;i++) .eval BB_GLYPHS.add(CH_BULLET+i)
.for (var i=0;i<3;i++) .eval BB_GLYPHS.add(CH_BULLET_L+i)
.assert "bullets over the backdrop: codes before the enemy balls", BB_FIRST+BB_GLYPHS.size() <= CH_EB, true
// glyph -> its character over the backdrop (0: none)
.function bbOf(c) {
	.for (var i=0;i<BB_GLYPHS.size();i++) .if (BB_GLYPHS.get(i)==c) .return BB_FIRST+i
	.return 0
}
bb_of:
	.for (var c=SP_FIRST;c<256;c++) .byte bbOf(c)
bb_k:	.byte $ff                       // the backdrop's phase they were made for
bb_t:	.byte 0
bb_y:	.byte 0
bb_update: {
	lda bg_k                        // the empty cells' phase, the version
	cmp bb_k
	beq !+
	sta bb_k
	jmp bb_build
!:
	rts
}
// a tile byte under a bullet: pairs 11 (colour RAM, now the bullet's
// colour) -> 10 ($d023, the structure)
tile_remap:
	.for (var b=0;b<256;b++) {
		.var m = b
		.for (var p=0;p<4;p++) .if (((b >> (p*2)) & 3) == 3) .eval m = m ^ (1 << (p*2))
		.byte m
	}

// big power bar slots: 16x16 rounded boxes made of 2x2 chars
.function rev8(b) {
	.var r = 0
	.for (var k=0;k<8;k++) .if ((b & (1<<k)) != 0) .eval r = r | (1<<(7-k))
	.return r
}

init_charset: {
	sei
	lda #$33                        // CPU sees the character ROM
	sta $01
	ldy #0
!:
	.for (var pg=0;pg<8;pg++) {
		lda $d000+pg*$100,y
		sta CHARSET+pg*$100,y
	}
	iny
	bne !-
	lda #$36                        // (no BASIC: RAM at $a000-$bfff)
	sta $01
	cli
	ldy #0
!:
	lda custom_chars,y
	sta CHARSET+CH_BG*8,y
	iny
	cpy #(custom_chars_end-custom_chars)
	bne !-
	ldx #0                          // OWN_MASK: every byte's pixel pairs
own:                                    // cleared where it has one (mcMask)
	stx om_t
	lda #$ff
	sta om_m
	.for (var p=0;p<4;p++) {
		lda om_t
		and #(3 << (p*2))
		beq !+
		lda om_m
		and #($ff ^ (3 << (p*2)))
		sta om_m
	!:
	}
	lda om_m
	sta OWN_MASK,x
	inx
	bne own
	ldy #6*8-1
!:
	lda eb_chars,y
	sta CHARSET+CH_EB*8,y
	dey
	bpl !-
	lda #$18                        // screen at +$0400, chars at +$2000
	sta $d018
	// multicolour characters: cells with colour RAM 8-15 (tiles, software
	// sprites, enemy bullets, the backdrop); text and walls stay hires
	lda $d016
	ora #$10
	sta $d016
	jsr colours_init                // $d020/$d021/$d022/$d023
	rts
}

// rows of the screen shown (scr_flip changes scr_hi), of the colour RAM
scr_lo:	.fill 25, <(SCREEN+i*40)
scr_hi:	.fill 25, >(SCREEN+i*40)
col_hi:	.fill 25, >($d800+i*40)
.var COL_DELTA = >($d800-SCREEN)       // (the first screen)

/*
	The hidden screen, one row down: bk_lo / bk_hi, row r -> the hidden
	screen's row r+1 (row 24: a scratch row). Whatever changes a cell of
	the playfield on the screen shown, but a bullet drawn, writes it there
	too (put_back), so that the copy made a few rows a frame (pf_copy_step,
	scroll.asm) stays right until the screens swap.
*/
bk_lo:	.fill 24, <(SCREEN2+(i+1)*40)
	.byte <bk_scratch
bk_hi:	.fill 24, >(SCREEN2+(i+1)*40)
	.byte >bk_scratch
bk_scratch:	.fill 40, 0
// A = character, X = row, Y = column: into the hidden screen, a row down.
// Keeps A, X, Y.
put_back: {
	pha
	lda bk_lo,x
	sta w+1
	lda bk_hi,x
	sta w+2
	pla
w:	sta $ffff,y
	rts
}

// A = row, Y = column -> zp_scr / zp_col point to the row; Y unchanged
.macro setRow() {
	tax
	lda scr_lo,x
	sta zp_scr
	sta zp_col
	lda scr_hi,x
	sta zp_scr+1
	lda col_hi,x
	sta zp_col+1
}

// on both screens
draw_walls: {
	jsr one                         // then once more, falling in
one:
	ldx #24
!:
	lda scr_lo,x
	sta zp_scr
	sta zp_col
	lda scr_hi,x
	eor #>(SCREEN^SCREEN2)          // the hidden screen, then the shown
	sta scr_hi,x
	sta zp_scr+1
	lda col_hi,x
	sta zp_col+1
	ldy #COL_LEFT-2
	lda #$a0
	sta (zp_scr),y
	lda tm+2
	sta (zp_col),y
	iny
	lda #CH_WALL_L
	sta (zp_scr),y
	lda tm+7
	sta (zp_col),y
	ldy #COL_RIGHT+1
	lda #CH_WALL_R
	sta (zp_scr),y
	lda tm+7
	sta (zp_col),y
	iny
	lda #$a0
	sta (zp_scr),y
	lda tm+2
	sta (zp_col),y
	dex
	bpl !-
	rts
}

// 8 bit pseudo random
rand8: {
	lda seed
	asl
	bcc !+
	eor #$1d
!:
	sta seed
	rts
}
seed:	.byte $5a

/*
	BACKDROP: every empty cell of the playfield (and every blank character
	of the tiles) shows the backdrop, one multicolour character drawn in
	the editor (4 x 8 pixels). The code has room for 2 x 2: CH_BG + half * 2
	+ (column & 1), half 0 = top characters; the generator repeats the one.
	A screen row r shows half (r + bg_par) & 1; every move of the playfield
	takes the rows one down, so bg_par flips and the new top row gets the
	other half (next_row).
	The IRQ at the top of the frame moves the backdrop BG_SPEED / 256
	pixels a frame, all the time, while the map moves only when a section
	comes (128): a far layer, parallax. Its pixels are shifted down
	bg_y - yfine + 8 * bg_par (mod 16) in the characters, so on the screen
	the pattern is at bg_y whatever the scroll: bg_phase writes the
	characters again when that changes. Every section picks its pattern
	(PATTERNS, below).
	THROUGH THE HOLES: the tile characters show it too, where the editor's
	transparency layer says (BG_MASKS, from level_load: 00 pixels can
	be solid black too). At the level's start bg_gen writes code at
	MERGE_BUF that ORs the backdrop into those bytes (only on the pixels
	BG_UNION may light: the backdrop lights its left column only, so that
	it stays short), one routine per row of the characters; every frame
	bg_merge (end of IRQ1) runs the rows whose backdrop row changed. The characters are
	the same in every cell, as the pattern is 8 pixels tall, like them.
*/
// the playfield empty, after clearscreen: backdrop cells, their colour RAM
bg_init: {
	jsr pf_colour_init
	ldx #24
row:
	lda scr_lo,x
	sta zp_scr
	lda scr_hi,x
	sta zp_scr+1
	txa                             // the half of this row
	clc
	adc bg_par
	and #1
	asl
	ora #CH_BG
	ldy #COL_LEFT                   // (even: column & 1 = y & 1)
!:
	sta (zp_scr),y
	eor #1
	iny
	cpy #COL_RIGHT+1
	bne !-
	dex
	bpl row
	lda #0                          // the hidden screen: copied again
	sta cp_row
	jsr stars_reset
	lda #$ff                        // the glyphs again
	sta bg_k
	sta bg_k2
	jmp bg_phase
}

// A = a character for the cell at column Y of a row of half bg_h:
// the backdrop's right one if it is CH_BG. Keeps X, Y.
bg_fix: {
	sta bf_t
	and #$f8                        // CH_BG or CH_BGH
	cmp #CH_BG
	bne out
	lda bf_t
	and #$fc
	sta bf_t
	tya
	and #1
	ora bg_h
	ora bf_t
	rts
out:
	lda bf_t
	rts
}
bf_t:	.byte 0
bg_h:	.byte 0                         // half * 2

// IRQ1, once a frame: the backdrop moves (the tiles' holes follow at its
// exit: bg_late)
bg_tick: {
	lda bg_fr                       // the empty cells: the first pattern
	clc
	adc bg_spd0
	sta bg_fr
	lda bg_y
	adc #0
	sta bg_y
	lda bg_fr2                      // the holes: the section's
	clc
	adc bg_spd
	sta bg_fr2
	lda bg_y2
	adc #0
	sta bg_y2
	lda pt_step                     // a pattern coming: a row a step
	beq !+
	jsr pat_step
!:
	jmp bg_phase
}
// bg_phase: patterns.asm (at $b000, after the scroll copy)
bg_p2:	.fill 16, 0                     // the empty cells' pattern, twice
bg_bh2:	.fill 16, 0                     // the same as the holes would show it
bg_q0:	.fill 32, 0                     // the holes' pattern: left characters,
bg_q1:	.fill 32, 0                     // right ones, 16 rows twice
bg_bbh:	.fill 8, 0                      // bb_build's backdrop: the empty cells' one
bg_spd0: .byte 0
bg_spd:	.byte 0
bg_bseq: .byte 0                        // 0 / 8
bg_hseq: .byte 0                        // 0-$70
bg_k2:	.byte $ff
bg_ver:	.byte 0
bg_fr2:	.byte 0
bg_y2:	.byte 0

/*
	PATTERNS (tiles.asm pat_p, pat_h, pat_spd; section_pat): the empty
	cells show the first one, always; the holes of the tiles (their
	transparency layer) the pattern of their section. When a section starts
	coming (scroll_start) its pattern takes the holes: the old one goes
	away a row of the character every 2 frames, then the new one comes the
	same way.
*/
// A = pattern of the holes: at once (a new game); the empty cells: the first
pat_set: {
	sta pt_tgt
	sta pt_cur
	lda #0
	sta pt_step
	ldx #7
!:
	jsr pat_row
	lda pat_p0,x
	sta bg_p2,x
	sta bg_p2+8,x
	lda pat_b0,x
	sta bg_bh2,x
	sta bg_bh2+8,x
	dex
	bpl !-
	lda bg_bseq
	eor #8
	sta bg_bseq
	lda pat_spd
	sta bg_spd0
	ldx pt_tgt
	lda pat_spd,x
	sta bg_spd
	jmp pat_bump
}
// A = pattern: from now on (keeps Y)
pat_go: {
	sta pt_tgt
	lda pt_step
	bne out                         // on its way: it ends with pt_tgt
	lda pt_tgt
	cmp pt_cur
	beq out
	lda #1
	sta pt_step
out:
	rts
}
// IRQ1: steps 1-8 clear rows 0-7, 9-16 make them those of pt_tgt
pat_step: {
	inc pt_div
	lda pt_div
	and #1
	bne out
	ldx pt_step
	inc pt_step
	dex
	cpx #8
	bcs fill
	lda #0
	sta bg_q0,x
	sta bg_q0+8,x
	sta bg_q0+16,x
	sta bg_q0+24,x
	sta bg_q1,x
	sta bg_q1+8,x
	sta bg_q1+16,x
	sta bg_q1+24,x
	jmp pat_bump
fill:
	bne !+
	ldy pt_tgt                      // step 9: its speed
	sty pt_cur
	lda pat_spd,y
	sta bg_spd
!:
	txa
	and #7
	tax
	jsr pat_row
	cpx #7
	bne pat_bump
	lda #0                          // the last row: done (another one
	sta pt_step                     // asked meanwhile: again)
	lda pt_tgt
	cmp pt_cur
	beq pat_bump
	lda #1
	sta pt_step
	jmp pat_bump
out:
	rts
}
// row X (and X + 8) of pattern pt_tgt into bg_q0 / bg_q1. Keeps X.
pat_row: {
	stx pt_t
	lda pt_tgt                      // 32 bytes a pattern (8 at most)
	asl
	asl
	asl
	asl
	asl
	clc
	adc pt_t
	tay
	lda pat_h,y
	sta bg_q0,x
	sta bg_q0+16,x
	lda pat_h+8,y
	sta bg_q0+8,x
	sta bg_q0+24,x
	lda pat_h+16,y
	sta bg_q1,x
	sta bg_q1+16,x
	lda pat_h+24,y
	sta bg_q1+8,x
	sta bg_q1+24,x
	rts
}
// a new version: bg_phase makes the characters again
pat_bump: {
	lda bg_hseq
	clc
	adc #16
	and #$70
	sta bg_hseq
	rts
}
pt_step: .byte 0
pt_div:	.byte 0
pt_tgt:	.byte 0
pt_cur:	.byte 0
pt_t:	.byte 0
.label bg_hole = CHARSET+CH_BGH*8

// At the exit of IRQ1 (bg_late, from retirq: after the sprites of the top
// are set, IRQ acknowledged, so a raster IRQ due meanwhile comes late, not
// lost), before the playfield shows: the rows of the characters whose
// backdrop row changed, merged again, in the same frame as the backdrop
// (a frame later the holes jumped a pixel each step). Not reentrant: IRQs
// only, they do not nest.
bg_late: {
	lda bg_due
	bne !+
	rts
!:
	lda #0
	sta bg_due
	jmp bg_merge
}
bg_due:	.byte 0

bg_merge: {
	lda bg_ready
	bne !+
	rts
!:
	ldx #0
row:
	.if (BG_BIG != 0) {
	ldy #0                          // any of the 4 quarters' row x changed
	.for (var v=0;v<4;v++) {
		lda bg_hole+v*8,x
		and #BG_UNION
		cmp bg_last+v*8,x
		beq !+
		sta bg_last+v*8,x
		iny
	!:
	}
	tya
	beq next
	} else {
	lda bg_hole,x
	and #BG_UNION
	cmp bg_last,x
	beq next
	sta bg_last,x
	}
	lda bm_lo,x
	sta jv
	lda bm_hi,x
	sta jv+1
	stx bm_j
	jsr call
	ldx bm_j
next:
	inx
	cpx #8
	bne row
	rts
call:
	jmp (jv)
}

/*
	After level_load (its charset fresh, X = the level): the code that
	merges the backdrop into the holes of its characters, at MERGE_BUF.
	For every row j of the characters, every character $40.. of the level
	with holes (00) where the backdrop may light (m = holes & BG_UNION):
	  lda bg_hole+j / and #m / tax              (when m changes)
	  stx char+j                                (a byte all holes)
	  txa / ora #byte / sta char+j              (the others)
	and rts. tools/leveldata.py merge_plan makes sure it fits.
*/
bg_gen: {
	lda level_ncodes,x
	sta bg_n
	lda #<MERGE_BUF
	sta zp_sd
	lda #>MERGE_BUF
	sta zp_sd+1
	ldx #0
row:
	stx bm_j
	lda zp_sd
	sta bm_lo,x
	lda zp_sd+1
	sta bm_hi,x
	lda #0                          // the mask in X: none yet
	sta bg_m
	sta bg_ci
	txa
	clc
	adc #<(CHARSET+$40*8)
	sta zp_ss
	lda #>(CHARSET+$40*8)
	adc #0
	sta zp_ss+1
	lda bg_n
	sta bg_c
	bne char
	jmp end                         // a level without characters of its own
char:
	ldy #0
	lda (zp_ss),y
	sta bg_b
	lda zp_ss                       // its holes: the same place in BG_MASKS
	sta zp_sg
	lda zp_ss+1
	clc
	adc #>(BG_MASKS-(CHARSET+$40*8))
	sta zp_sg+1
	lda (zp_sg),y
	and #BG_UNION
	beq skip
	ldy bg_ci                       // its quarter of the pattern (BG_VAR)
	pha
	lda #1
	sta HOLEY,y                     // (the software sprites: soft_sprite)
	pla
	ldx BG_VAR,y
	cmp bg_m
	bne new
	cpx bg_v
	beq same
new:
	sta bg_m
	stx bg_v
	lda #$ad                        // lda abs: bg_hole + quarter * 8 + j
	jsr emit
	lda bg_v
	asl
	asl
	asl
	clc
	adc bm_j
	adc #<bg_hole
	php
	jsr emit
	plp
	lda #>bg_hole
	adc #0
	jsr emit
	lda #$29                        // and #
	jsr emit
	lda bg_m
	jsr emit
	lda #$aa                        // tax
	jsr emit
same:
	lda bg_b
	bne ora_
	lda #$8e                        // stx abs
	jsr emit
	jmp addr
ora_:
	lda #$8a                        // txa
	jsr emit
	lda #$09                        // ora #
	jsr emit
	lda bg_b
	jsr emit
	lda #$8d                        // sta abs
	jsr emit
addr:
	lda zp_ss
	jsr emit
	lda zp_ss+1
	jsr emit
skip:
	inc bg_ci
	lda zp_ss
	clc
	adc #8
	sta zp_ss
	bcc !+
	inc zp_ss+1
!:
	dec bg_c
	beq end
	jmp char
end:
	lda #$60                        // rts
	jsr emit
	ldx bm_j
	lda #0                          // the characters: as yet without it
	sta bg_last,x
	sta bg_last+8,x
	sta bg_last+16,x
	sta bg_last+24,x
	inx
	cpx #8
	beq !+
	jmp row
!:
	lda #$ff                        // the next IRQ merges them all
	sta bg_ready
	rts
emit:
	ldy #0
	sta (zp_sd),y
	inc zp_sd
	bne !+
	inc zp_sd+1
!:
	rts
}
.assert "bg_gen's code above the charset", MERGE_BUF >= CHARSET+$800, true
bm_lo:	.fill 8, 0
bm_hi:	.fill 8, 0
bg_last: .fill 32, 0
bm_j:	.byte 0
jv:	.word 0
bg_ready: .byte 0
bg_n:	.byte 0
bg_c:	.byte 0
bg_b:	.byte 0
bg_m:	.byte 0
bg_v:	.byte 0
bg_ci:	.byte 0
.assert "BG_VAR under $c000", BG_VAR+$70 <= $c000, true
.assert "BG_MASKS: CHARSET+$200 apart by whole pages", <(BG_MASKS-(CHARSET+$40*8)), 0
.assert "BG_MASKS under $bfff", BG_MASKS+$70*8 <= $bfff, true

bg_fr:	.byte 0
bg_y:	.byte 0
bg_t:	.byte 0
bg_k:	.byte $ff
bg_par:	.byte 0

/*
	PLAYER BULLETS
	position: column + x offset (0..3, 2 pixels each) + y in half chars
*/
.var NB = 14
.var NEB = 20                       // enemy bullets
bullets_reset: {
	lda #0
	ldx #NB-1
!:
	sta pb_on,x
	dex
	bpl !-
	ldx #NEB-1
!:
	sta eb_on,x
	dex
	bpl !-
	jmp pool_init
}

// bullet kinds: 0 small (2 px), 1 medium (4 px), 2 large (6 px, 2 damage)
kind_base:	.byte CH_BULLET, CH_BULLET_M, CH_BULLET_L
kind_width:	.byte 2, 4, 6            // collision width
kind_damage:	.byte 1, 1, 2

// A = x in sprite coordinates, fb_kind = kind. Keeps X.
// Shots that would start inside a wall are not fired.
fire_bullet: {
	.if (cmdLineVars.containsKey("nofire")) {  // test flag :nofire=1
		rts
	}
	stx fb_save
	ldx #NB-1
!:
	ldy pb_on,x
	beq found
	dex
	bpl !-
	ldx fb_save
	rts
found:
	sec
	sbc #24
	sta fb_rel
	lsr
	lsr
	lsr
	cmp #COL_LEFT
	bcc wall
	cmp #COL_RIGHT+1
	bcs wall
	sta pb_col,x
	asl                             // left pixel of the char
	asl
	asl
	adc #24
	sta pb_px,x
	lda fb_kind
	sta pb_kind,x
	beq small
	cmp #1
	beq medium
	lda #0                          // large: one position, ball starts 1 px in
	sta pb_xo,x
	inc pb_px,x
	jmp placed
medium:
	lda fb_rel
	and #4
	lsr
	lsr
	sta pb_xo,x
	beq placed
	lda pb_px,x
	clc
	adc #4
	sta pb_px,x
	jmp placed
small:
	lda fb_rel
	and #7
	lsr
	sta pb_xo,x
	asl
	clc
	adc pb_px,x
	sta pb_px,x
placed:
	ldy playerid                    // from the ship's current height
	lda sprite_pos_y_lo,y
	sec
	sbc #6+50
	lsr
	lsr
	sta pb_hy,x
	lda #$ff                        // not drawn yet
	sta pb_dhy,x
	lda #1
	sta pb_on,x
wall:
	ldx fb_save
	rts
}
fb_save:	.byte 0
fb_rel:	.byte 0
fb_kind:	.byte 0

// list of enemies that can be hit this frame
build_targets: {
	ldx #0
	ldy #0
!:
	lda sprite_state,x
	beq skip
	lda sprite_type,x
	cmp #TYPE_ENEMY
	bne skip
	lda sprite_anim_id,x
	cmp #ANIM_WALK
	bne skip
	lda sprite_model_id,x           // the boss: boss_hit, its box first
	cmp #MODEL_BOSS
	beq skip
	txa
	sta target_list,y
	iny
skip:
	inx
	cpx #max_sprites
	bne !-
	sty target_num
	rts
}
target_list:	.fill max_sprites,0
target_num:	.byte 0

bullets_update: {
	jsr build_targets
	inc pb_tog
	ldx #NB-1
next:
	stx bu_i
	lda pb_on,x
	bne !+
	jmp skip
!:
	lda #0                          // erase
	sta pp_mode
	jsr pb_put
	lda pb_tog                      // 1.5 half chars per frame: 6 pixels
	and #1
	clc
	adc #1
	sta bu_step
	lda pb_hy,x
	sec
	sbc bu_step
	sta pb_hy,x
	bpl !+
	lda #0
	sta pb_on,x
	jmp skip
!:
	asl                             // y in pixels
	asl
	clc
	adc #50
	sta bu_py

	ldy pb_kind,x                   // horizontal extent of this bullet
	lda pb_px,x
	sta bu_l
	clc
	adc kind_width,y
	sta bu_r
	lda kind_damage,y
	sta dmg

	ldy target_num                  // hit an enemy?
hit_loop:
	dey
	bmi draw
	lda target_list,y
	tax
	lda bu_py
	cmp sprite_pos_y_lo,x
	bcc hit_loop
	sbc #21
	bcc !+
	cmp sprite_pos_y_lo,x
	bcs hit_loop
!:
	lda sprite_pos_x_lo,x           // overlap: ex < r and ex+24 > l
	cmp bu_r
	bcs hit_loop
	adc #24
	cmp bu_l
	bcc hit_loop
	beq hit_loop
	lda sprite_state,x              // may have died from another bullet
	beq hit_loop
	lda sprite_anim_id,x
	cmp #ANIM_WALK
	bne hit_loop
	jsr enemy_damage
	ldx bu_i
	lda #0
	sta pb_on,x
	jmp skip

draw:
	lda boss_on                     // the sprite boss
	beq !+
	jsr boss_hit
	bcc !+
	jsr enemy_damage
	ldx bu_i
	lda #0
	sta pb_on,x
	jmp skip
!:
	jsr turret_hit                  // the map's char turrets
	bcs !+
	jsr block_hit                   // its destructible blocks
!:
	ldx bu_i
	bcc plain
	lda #0
	sta pb_on,x
	jmp skip
plain:
	ldx bu_i
	lda #1
	sta pp_mode
	jsr pb_put
skip:
	ldx bu_i
	dex
	bmi done
	stx bu_i
	jmp next
done:
	rts
}
// A = char for bullet X
/*
	Erase (pp_mode 0) or draw (pp_mode 1) bullet X; a large bullet
	between two rows uses two cells. Keeps X.
	Draws only on empty or backdrop cells, erases only its own chars.
*/
pb_put: {
	stx pp_x
	lda pp_mode                     // drawing: where the scrolled playfield
	beq !+                          // shows its real height
	jsr fine_half
	sta pp_row
	lda pb_hy,x
	sec
	sbc pp_row
	sta pb_dhy,x
!:
	lda pb_dhy,x
	cmp #50                         // (also < 0): not on the screen
	bcc !+
	lda #$ff
	sta pb_dhy,x
	rts
!:
	lsr
	sta pp_row
	jsr pb_char
	sta pp_ch
	lda #0
	sta pp_part
	jsr cell
	ldx pp_x
	lda pb_kind,x
	cmp #2
	bne done
	lda pb_dhy,x
	and #1
	beq done
	inc pp_row
	lda pp_row
	cmp #25
	bcs done
	lda #CH_BULLET_L+2
	sta pp_ch
	lda #NB
	sta pp_part
	jsr cell
done:
	ldx pp_x
	rts
cell:                               // pp_part: 0 / NB (second cell)
	lda pp_row
	setRow()
	ldx pp_x
	ldy pb_col,x
	txa
	clc
	adc pp_part
	tax
	lda pp_mode
	beq erase
	lda #0
	sta pb_ud,x
	sta pb_pc,x
	lda (zp_scr),y
	jsr drawable
	bcc out                         // text or a bullet there: invisible
	sta pb_uc,x
	lda (zp_col),y
	sta pb_ucol,x
	lda #1
	sta pb_ud,x
	lda pb_uc,x                     // on a tile: a software sprite
	cmp #$40
	bcc plain
	cmp #CH_STARH
	bcc !+
	jsr hole_src                    // a hole of the section's pattern:
	bcc onbg                        // a software sprite over it too
!:
	sta ss_src
	jsr pool_get
	beq plain
	sta pb_pc,x
	sta ss_dst
	lda pp_ch
	sta ss_glyph
	jsr soft_sprite
	lda pb_pc,x
	sta (zp_scr),y
	lda tm+7
	ora #8                          // multicolour
	sta (zp_col),y
	rts
onbg:                                   // on the backdrop: its character with
	sty bb_y                        // the bullet (bb_build)
	ldy pp_ch
	lda bb_of-SP_FIRST,y
	ldy bb_y
	cmp #0
	beq plain
	sta (zp_scr),y
	lda tm+7
	ora #8                          // multicolour
	sta (zp_col),y
	rts
plain:
	lda pp_ch
	sta (zp_scr),y
	lda tm+7
	sta (zp_col),y
out:
	rts
erase:                              // what was under it back
	lda pb_ud,x
	beq out
	lda #0
	sta pb_ud,x
	lda pb_pc,x
	beq glyph
	jsr pool_put
	lda (zp_scr),y
	cmp pb_pc,x
	php
	lda #0
	sta pb_pc,x
	plp
	bne out
	beq back
glyph:
	lda (zp_scr),y
	cmp pp_ch
	beq back
	sta bb_t                        // or its character over the backdrop
	sty bb_y
	ldy pp_ch
	lda bb_of-SP_FIRST,y
	ldy bb_y
	cmp bb_t
	bne out
back:
	lda pp_row
	sta us_row
	lda pb_uc,x
	jsr unstar
	sta (zp_scr),y
	stx pp_x2
	ldx pp_row
	jsr put_back
	ldx pp_x2
	lda pb_ucol,x
	sta (zp_col),y
	rts
}
pp_x2:	.byte 0
pp_part:	.byte 0
pb_ud:	.fill NB*2,0                    // its cells (2 for a large one): drawn?
pb_pc:	.fill NB*2,0                    // software sprite character (0: none)
pb_uc:	.fill NB*2,0                    // what was under them
pb_ucol:	.fill NB*2,0
pp_x:	.byte 0
pp_row:	.byte 0
pp_ch:	.byte 0
pp_mode:	.byte 0

pb_char: {
	lda pb_xo,x
	asl
	sta bu_tmp
	lda pb_dhy,x
	and #1
	ora bu_tmp
	sty pc_y                        // callers use Y as the column
	ldy pb_kind,x
	clc
	adc kind_base,y
	ldy pc_y
	rts
}
pc_y:	.byte 0
bu_l:	.byte 0
bu_r:	.byte 0
pb_kind:	.fill NB,0
bu_i:	.byte 0
bu_step:	.byte 0
bu_py:	.byte 0
bu_tmp:	.byte 0
pb_tog:	.byte 0
pb_on:	.fill NB,0
pb_col:	.fill NB,0
pb_xo:	.fill NB,0
pb_hy:	.fill NB,0
pb_dhy:	.fill NB,$ff                    // half row where it is drawn ($ff: nowhere)
pb_px:	.fill NB,0

/*
	ENEMY BULLETS (fall 4 pixels per frame)
*/
// A = x, Y = y (sprite coordinates). Keeps X.
spawn_ebullet: {
	stx es_save
	cpy #50
	bcc out
	sta es_x
	tya
	sec
	sbc #50
	lsr
	lsr
	sta es_hy
	ldx #NEB-1
!:
	lda eb_on,x
	beq found
	dex
	bpl !-
	jmp out
found:
	lda es_hy
	sta eb_hy,x
	lda #$ff                        // not drawn yet
	sta eb_dhy,x
	lda es_x
	sec
	sbc #24
	pha
	lsr
	lsr
	lsr
	sta eb_col,x
	asl
	asl
	asl
	clc
	adc #24
	sta eb_px,x
	pla
	and #4
	lsr
	lsr
	sta eb_xo,x
	beq !+
	lda eb_px,x
	clc
	adc #4
	sta eb_px,x
!:
	lda es_pol
	sta eb_pol,x
	lda #$80                        // half a pixel: rounds the position
	sta eb_fr,x
	lda es_vl
	sta eb_vl,x
	lda es_vh
	sta eb_vh,x
	lda #1
	sta eb_on,x
	lda #SFX_ESHOT
	jsr sfx_play
out:
	lda #0
	sta es_vl
	sta es_vh
	ldx es_save
	rts
}
es_save:	.byte 0
es_pol:	.byte 0                         // polarity of the next enemy bullet
eb_pol:	.fill NEB, 0
es_vl:	.byte 0                         // x speed of the next bullet (8.8),
es_vh:	.byte 0                         // back to 0 after every spawn
es_x:	.byte 0
es_hy:	.byte 0

/*
	Speed: a step (4 pixels down, plus the sideways speed) on EB_SPEED/256
	of the frames, the same for every bullet: slower bullets keep their
	path, aimed ones still go where the ship was.
*/
.var EB_SPEED = cmdLineVars.containsKey("ebspeed") ? cmdLineVars.get("ebspeed").asNumber() : 160
eb_acc:	.byte 0

ebullets_update: {
	lda eb_acc
	clc
	adc #EB_SPEED
	sta eb_acc
	bcs step
	rts
step:
	ldx #NEB-1
next:
	stx bu_i
	lda eb_on,x
	bne !+
	jmp skip
!:
	jsr eb_erase
	lda eb_vl,x                     // sideways (aimed / fan bullets)
	ora eb_vh,x
	beq vert
	lda eb_fr,x
	clc
	adc eb_vl,x
	sta eb_fr,x
	lda eb_px,x
	adc eb_vh,x
	sta eb_px,x
	cmp #COL_LEFT*8+24              // out of the playfield: gone
	bcc gone
	cmp #COL_RIGHT*8+24+4
	bcs gone
	sec                             // column and half-char offset
	sbc #24
	pha
	lsr
	lsr
	lsr
	sta eb_col,x
	pla
	and #4
	lsr
	lsr
	sta eb_xo,x
vert:
	inc eb_hy,x
	lda eb_hy,x
	cmp #50
	bcc !+
gone:
	lda #0
	sta eb_on,x
	jmp skip
!:
	asl                             // hit the ship?
	asl
	clc
	adc #50
	ldy playerid
	sec
	sbc sprite_pos_y_lo,y
	clc
	adc #3
	cmp #14
	bcs draw
	lda eb_px,x                     // the ball's middle: px+2..px+5
	clc
	adc #5
	cmp sprite_pos_x_lo,y
	bcc draw
	lda sprite_pos_x_lo,y
	clc
	adc #12
	cmp eb_px,x
	bcc draw
	lda eb_pol,x                    // own polarity: absorbed
	cmp pol
	bne !+
	lda #0
	sta eb_on,x
	jsr absorb
	jmp skip
!:
	jmp player_hit                  // clears all enemy bullets
draw:
	jsr fine_half                   // where the scrolled playfield shows it
	sta bu_tmp
	lda eb_hy,x
	sec
	sbc bu_tmp
	sta eb_dhy,x
	cmp #50                         // (also < 0): not drawn
	bcc !+
	lda #$ff
	sta eb_dhy,x
	jmp skip
!:
	jsr eb_draw
skip:
	ldx bu_i
	dex
	bmi done
	stx bu_i
	jmp next
done:
	rts
}
/*
	Bullets on the scrolling playfield: the fine scroll moves the characters
	up to 3 pixels up / 4 down. A bullet is drawn on the half character
	nearest to its real height (dhy = hy - fine_half, at most 2 pixels
	off) and erased where it was drawn; hits use the real height.
*/
// A = the fine scroll of the next frame in half characters (-1, 0, +1)
fine_half: {
	lda d011v
	and #7
	tay
	lda fh_tab,y
	rts
}
fh_tab:	.byte $ff, $ff, 0, 0, 0, 1, 1, 1

/*
	Bullets fly over everything on the playfield but text and other
	bullets: what was under them is kept and put back when they leave.
	A = character of a cell: carry set if a bullet may be drawn on it.
	Keeps A, X, Y.
*/
drawable: {
	cmp #32
	beq yes
	cmp #$40                        // text
	bcc no
	cmp #POOL_FIRST                 // tiles
	bcc yes
	cmp #CH_BG                      // software sprites, enemy bullets
	bcc no
	cmp #CH_BG+12                   // the backdrop, the stars; then player bullets, walls
	bcc yes
no:
	clc
	rts
yes:
	sec
	rts
}

// enemy bullet X (= bu_i) at half row eb_dhy (< 50): one cell, or two
// when it is half a character to the right
eb_draw: {
	lda eb_pol,x
	jsr pol_colour
	ora #8                          // multicolour
	sta ed_col
	lda eb_dhy,x
	and #1
	sta ed_half
	lda eb_dhy,x
	lsr
	setRow()
	ldx bu_i
	stx ec_i
	ldy eb_col,x
	lda eb_xo,x
	bne split
	lda #CH_EB                      // the whole ball
	ora ed_half
	jsr eb_cell
	lda bu_i                        // no second cell
	clc
	adc #NEB
	tax
	lda #0
	sta eb_ud,x
	ldx bu_i
	rts
split:
	lda #CH_EB+2                    // left half of the ball, on the right
	ora ed_half
	jsr eb_cell
	lda bu_i
	clc
	adc #NEB
	sta ec_i
	iny
	lda #CH_EB+4
	ora ed_half
	jsr eb_cell
	ldx bu_i
	rts
}
/*
	A = glyph into the cell at column Y (zp_scr / zp_col), ec_i = cell slot.
	On a space or the backdrop: the glyph itself. On a tile: a SOFTWARE SPRITE, a
	character of the pool made now = the tile in multicolour (its pixels
	in $d023) under the bullet (mask, then or). Pool empty: the glyph.
*/
eb_cell: {
	sta ec_ch
	ldx ec_i
	lda #0
	sta eb_ud,x
	sta eb_pc,x
	cpy #COL_RIGHT+1                // not on the wall
	bcs out
	lda (zp_scr),y
	jsr drawable
	bcc out
	sta eb_uc,x
	lda (zp_col),y
	sta eb_ucol,x
	lda eb_uc,x
	cmp #$40                        // space: no need
	bcc plain
	cmp #CH_STARH
	bcc !+
	jsr hole_src                    // a hole of the section's pattern:
	bcc onbg                        // a software sprite over it too
!:
	sta ss_src
	jsr pool_get
	beq plain
	sta eb_pc,x
	sta ss_dst
	lda ec_ch
	sta ss_glyph
	jsr soft_sprite
	lda eb_pc,x
	jmp put
onbg:                                   // the backdrop: its character with the ball
	sty bb_y
	ldy ec_ch
	lda bb_of-SP_FIRST,y
	ldy bb_y
	cmp #0
	bne put
plain:
	lda ec_ch
put:
	sta (zp_scr),y
	lda ed_col
	sta (zp_col),y
	lda #1
	sta eb_ud,x
out:
	rts
}

// A = a character >= CH_STARH under a bullet: carry set and A = the
// quarter of CH_BGH to draw on if it shows the holes' pattern (a star in
// a hole: the first, they are all alike then), else carry clear
hole_src: {
	cmp #POOL_FIRST
	bcc star
	cmp #CH_BGH
	bcc no
	cmp #CH_BGH+4
	bcs no
	rts                             // (carry set)
star:
	lda #CH_BGH
	sec
	rts
no:
	clc
	rts
}

.label OWN_MASK = $0400                 // 256 bytes (free RAM: the VIC is in bank 2)
om_t:	.byte 0
om_m:	.byte 0
ss_hole: .byte 0
ss_own:	.fill 8, 0
ss_tsrc: .fill 8, 0
.label HOLEY = $0500                    // $70: the codes with holes the pattern shows

/*
	SOFTWARE SPRITE: pool character ss_dst = tile ss_src (its multicolour
	copy, TILE_MC) masked, with the bullet glyph ss_glyph ($d8-$ff) over it.
	Unrolled; only the rows with the bullet are masked: ~230 cycles.
	Keeps X, Y.
*/
soft_sprite: {
	stx ss_x
	sty ss_y
	lda #0
	sta ss_hole
	lda ss_src                      // source
	cmp #CH_BGH
	bcc !+
	inc ss_hole
	jsr mul8                        // a hole: the pattern as it is now
	sta zp_ss
	txa
	clc
	adc #>CHARSET
	sta zp_ss+1
	bne dst
!:
	sec                             // a tile with holes the pattern shows
	sbc #$40                        // in (HOLEY, bg_gen): from the charset,
	tay                             // merged, its accents as structure
	lda HOLEY,y
	beq copy
	lda #2                          // (ss_hole 2: a tile with holes)
	sta ss_hole
	lda ss_src
	jsr mul8
	sta zp_ss
	txa
	clc
	adc #>CHARSET
	sta zp_ss+1
	ldy #7
!:
	lda (zp_ss),y
	tax
	lda tile_remap,x
	sta ss_tsrc,y
	dey
	bpl !-
	lda #<ss_tsrc
	sta zp_ss
	lda #>ss_tsrc
	sta zp_ss+1
	bne dst
copy:
	lda ss_src
	jsr mul8
	sta zp_ss
	txa
	clc
	adc #>TILE_MC_BASE
	sta zp_ss+1
dst:
	lda ss_dst                      // destination
	jsr mul8
	sta zp_sd
	txa
	clc
	adc #>CHARSET
	sta zp_sd+1
	lda ss_glyph                    // glyph and mask
	sec
	sbc #SP_FIRST
	jsr mul8
	clc
	adc #<sp_glyph
	sta zp_sg
	txa
	adc #>sp_glyph
	sta zp_sg+1
	lda zp_sg
	clc
	adc #<(sp_mask-sp_glyph)
	sta zp_sm
	lda zp_sg+1
	adc #>(sp_mask-sp_glyph)
	sta zp_sm+1
	lda ss_hole                     // over the pattern: no outline, only
	beq !+++                        // the glyph's own pixels cleared
	cmp #2
	bne whole
	lda ss_src                      // a tile with holes: the outline on its
	jsr mul8                        // pixels, in its holes only the glyph's
	clc                             // own (BG_MASKS: the holes)
	adc #<(BG_MASKS-$40*8)
	sta bgm+1
	txa
	adc #>(BG_MASKS-$40*8)
	sta bgm+2
	ldy #7
!:
	lda (zp_sg),y
	tax
	lda OWN_MASK,x
bgm:	and $ffff,y
	ora (zp_sm),y
	sta ss_own,y
	dey
	bpl !-
	bmi own
whole:
	ldy #7
!:
	lda (zp_sg),y
	tax
	lda OWN_MASK,x
	sta ss_own,y
	dey
	bpl !-
own:
	lda #<ss_own
	sta zp_sm
	lda #>ss_own
	sta zp_sm+1
!:
	ldx ss_glyph
	lda sp_rows-SP_FIRST,x
	bne !+
	jmp top
!:
	cmp #1
	bne !+
	jmp bottom
!:
	ssRows(0,7)
	jmp done
top:
	ssRows(0,3)
	jmp done
bottom:
	ssRows(4,7)
done:
	ldx ss_x
	ldy ss_y
	rts
}
.macro ssRows(lo, hi) {
	.for (var k=0;k<8;k++) {
		ldy #k
		lda (zp_ss),y
		.if (k>=lo && k<=hi) {
			and (zp_sm),y
			ora (zp_sg),y
		}
		sta (zp_sd),y
	}
}
// A = code -> A = (code*8) & $ff, X = code*8 >> 8
mul8: {
	pha
	lsr
	lsr
	lsr
	lsr
	lsr
	tax
	pla
	asl
	asl
	asl
	rts
}
ss_x:	.byte 0
ss_y:	.byte 0
ss_src:	.byte 0
ss_dst:	.byte 0
ss_glyph:	.byte 0

// copies of the tile characters for the software sprites, with the
// accents (11) as structure (10): see tile_remap
tiles_mc: {
	lda #<(CHARSET+$40*8)
	sta zp_ss
	lda #>(CHARSET+$40*8)
	sta zp_ss+1
	lda #<TILE_MC
	sta zp_sd
	lda #>TILE_MC
	sta zp_sd+1
	ldx #4                          // 4 pages: 128 characters (some not tiles)
	ldy #0
!:
	lda (zp_ss),y
	sty ss_y
	tay
	lda tile_remap,y
	ldy ss_y
	sta (zp_sd),y
	iny
	bne !-
	inc zp_ss+1
	inc zp_sd+1
	dex
	bne !-
	rts
}

// the pool of characters for the software sprites: a stack of free codes
pool_init: {
	ldx #POOL_N-1
!:
	txa
	clc
	adc #POOL_FIRST
	sta pool_stack,x
	dex
	bpl !-
	lda #POOL_N
	sta pool_sp
	rts
}
// A = a free code (Z clear), or 0 (Z set) if none. Keeps X, Y
pool_get: {
	stx pg_x
	ldx pool_sp
	beq none
	dex
	stx pool_sp
	lda pool_stack,x
	ldx pg_x
	cmp #0                          // Z from A, not from X
	rts
none:
	ldx pg_x
	lda #0
	rts
}
// A = code back to the pool. Keeps X, Y
pool_put: {
	stx pg_x
	ldx pool_sp
	sta pool_stack,x
	inc pool_sp
	ldx pg_x
	rts
}
pg_x:	.byte 0
pool_sp:	.byte 0
pool_stack:	.fill POOL_N, 0
// enemy bullet X (= bu_i) off the screen: what was under it back
eb_erase: {
	lda eb_dhy,x
	cmp #50
	bcs out
	lsr
	sta er_row
	setRow()
	ldx bu_i
	stx ec_i
	ldy eb_col,x
	jsr eb_uncell
	lda bu_i
	clc
	adc #NEB
	sta ec_i
	iny
	jsr eb_uncell
	ldx bu_i
out:
	rts
}
eb_uncell: {
	ldx ec_i
	lda eb_ud,x
	beq out
	lda #0
	sta eb_ud,x
	lda eb_pc,x                     // a software sprite: its character back
	beq glyph                       // to the pool
	sta uc_code
	jsr pool_put
	lda #0
	sta eb_pc,x
	lda (zp_scr),y                  // still ours (a message may have
	cmp uc_code                     // been printed over it)
	bne out
	jmp back
glyph:
	lda (zp_scr),y
	cmp #BB_FIRST                   // over the backdrop (bb_build: the balls first)
	bcc out
	cmp #BB_FIRST+6
	bcc back
	cmp #CH_EB
	bcc out
	cmp #CH_EB+6
	bcs out
back:
	lda er_row
	sta us_row
	lda eb_uc,x
	jsr unstar
	sta (zp_scr),y
	stx pp_x2
	ldx er_row
	jsr put_back
	ldx pp_x2
	lda eb_ucol,x
	sta (zp_col),y
out:
	rts
}
er_row:	.byte 0
uc_code:	.byte 0
ec_i:	.byte 0
ec_ch:	.byte 0
ed_col:	.byte 0
ed_half:	.byte 0


// before the playfield moves: every bullet off the screen (they stay in
// their lists and are drawn again by the next update)
bullets_hide: {
	ldx #NB-1
!:
	lda pb_on,x
	beq next
	lda #0                          // erase
	sta pp_mode
	jsr pb_put
next:
	dex
	bpl !-
	rts
}
ebullets_hide: {
	ldx #NEB-1
next:
	lda eb_on,x
	beq skip
	stx bu_i
	jsr eb_erase
	ldx bu_i
skip:
	dex
	bpl next
	rts
}

// remove every enemy bullet from screen and list
ebullets_clear: {
	stx ec_save
	sty ec_savey
	ldx #NEB-1
next:
	lda eb_on,x
	beq skip
	stx bu_i
	jsr eb_erase
	ldx bu_i
	lda #0
	sta eb_on,x
skip:
	dex
	bpl next
	ldx ec_save
	ldy ec_savey
	rts
}
ec_save:	.byte 0
ec_savey:	.byte 0
eb_on:	.fill NEB,0
eb_col:	.fill NEB,0
eb_xo:	.fill NEB,0
eb_hy:	.fill NEB,0
eb_dhy:	.fill NEB,$ff                   // half row where it is drawn ($ff: nowhere)
eb_ud:	.fill NEB*2,0                   // its two cells: drawn?
eb_pc:	.fill NEB*2,0                   // software sprite character (0: none)
eb_uc:	.fill NEB*2,0                   // what was under them (character, colour)
eb_ucol:	.fill NEB*2,0
eb_px:	.fill NEB,0
eb_fr:	.fill NEB,0                     // x fraction
eb_vl:	.fill NEB,0                     // x speed, 8.8 signed: fraction
eb_vh:	.fill NEB,0                     //                      pixels

/*
	POWER: 5 pips under "Level" in the HUD sprite (rows 16-20 of its
	frame): the playfield scrolls under it, the characters would move.
	Weapon level 0..4 -> 1..5 full pips; drawn only when it changes.
*/
.var PIPS_DATA = bank+$800+(F_HUD_C-SPR_BASE)*64+16*3
draw_power: {
	lda power
	cmp pw_shown
	beq out
	sta pw_shown
	cmp #5
	bcc !+
	lda #4
!:
	tax                             // table offset: level * 15
	lda pips_off,x
	tax
	ldy #0
!:
	lda pips,x
	sta PIPS_DATA,y
	inx
	iny
	cpy #15
	bne !-
out:
	rts
}
pw_shown:	.byte $ff                  // $ff: draw again (hud_spawn)
pips_off:	.fill 5, i*15
pips:
	.for (var n=1;n<=5;n++) {
		.for (var r=0;r<5;r++) {
			.var v = 0
			.for (var k=0;k<5;k++) {
				.var bits = (k<n || r==0 || r==4) ? %1111 : %1001
				.eval v = v | (bits << (20-5*k))
			}
			.byte (v>>16)&255, (v>>8)&255, v&255
		}
	}

