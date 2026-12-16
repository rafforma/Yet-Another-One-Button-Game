/*
	CHARACTER GRAPHICS
	- custom charset (ROM copy + our own chars) at bank+$2000
	- player and enemy bullets are characters, not sprites: the 8 hardware
	  sprites (x multiplexing) stay free for enemies and the boss
	- scrolling star field, walls, power bar, short messages
*/
.var BG          = 6                 // blue
.var CHARSET     = bank+$2000
.var SCREEN      = bank+$0400
.var COL_LEFT    = 12                // first / last playfield column
.var COL_RIGHT   = 27

.var CH_STAR     = $e0               // $e0-$e7: star on pixel row 0..7
.var CH_WALL_L   = $e8
.var CH_WALL_R   = $e9
.var CH_WARN     = $ea               // boss laser: warning line
.var CH_BEAM     = $eb               // boss laser: beam
.var CH_BAR      = $c0               // $c0-$c3 empty slot, $c4-$c7 full slot (2x2 chars)
.var BAR_ROW     = 0
.var BAR_COL     = 13                // 5 slots, 2 chars + 1 gap: columns 13..26
.var CH_BULLET   = $f0               // $f0-$f7: small, 4 x offsets * 2 halves
.var CH_BULLET_M = $ec               // $ec-$ef: medium, 2 x offsets * 2 halves
.var CH_BULLET_L = $fc               // $fc-$fe: large (8 tall): whole, top part, bottom part
.var CH_EBULLET  = $f8               // $f8-$fb: 2 x offsets * 2 halves

.var zp_scr      = $fb               // $fb/$fc screen pointer
.var zp_col      = $fd               // $fd/$fe colour pointer

custom_chars:
	// stars
	.for (var r=0;r<8;r++) {
		.for (var k=0;k<8;k++) .byte (k==r) ? %00011000 : 0
	}
	// walls: yellow stripe next to the red block
	.fill 8, %11100000
	.fill 8, %00000111
	// boss laser: dotted warning line, then the beam (2 chars wide)
	.byte %00011000,0,%00011000,0,%00011000,0,%00011000,0
	.fill 8, %11111111                // beam: solid, only its colour changes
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
	// enemy bullets: 4x4 diamond
	.var dia = List().add(%0110, %1111, %1111, %0110)
	.for (var xo=0;xo<2;xo++) {
		.for (var half=0;half<2;half++) {
			.for (var k=0;k<8;k++) .byte (floor(k/4)==half) ? (dia.get(mod(k,4)) << (4-xo*4)) : 0
		}
	}
	// large bullet: 6x8 energy ball. Between two rows it needs two chars:
	// $fc whole ball, $fd its top half in the lower part of a cell,
	// $fe its bottom half in the upper part of the next cell
	.var big = List().add(%00111100, %01111110, %01100110, %01111110,
	                      %01111110, %01111110, %01111110, %00111100)
	.for (var k=0;k<8;k++) .byte big.get(k)
	.for (var k=0;k<8;k++) .byte (k>=4) ? big.get(k-4) : 0
	.for (var k=0;k<8;k++) .byte (k<4) ? big.get(k+4) : 0
custom_chars_end:

// big power bar slots: 16x16 rounded boxes made of 2x2 chars
.function rev8(b) {
	.var r = 0
	.for (var k=0;k<8;k++) .if ((b & (1<<k)) != 0) .eval r = r | (1<<(7-k))
	.return r
}
.var slot_empty = List().add(%00111111,%01000000,%10000000,%10000000,%10000000,%10000000,%10000000,%10000000,
                             %10000000,%10000000,%10000000,%10000000,%10000000,%10000000,%01000000,%00111111)
.var slot_full  = List().add(%00111111,%01000000,%10011111,%10111111,%10111111,%10111111,%10111111,%10111111,
                             %10111111,%10111111,%10111111,%10111111,%10111111,%10011111,%01000000,%00111111)
bar_chars:
	.for (var f=0;f<2;f++) {
		.var src = (f==0) ? slot_empty : slot_full
		.for (var k=0;k<8;k++) .byte src.get(k)              // top left
		.for (var k=0;k<8;k++) .byte rev8(src.get(k))        // top right
		.for (var k=0;k<8;k++) .byte src.get(k+8)            // bottom left
		.for (var k=0;k<8;k++) .byte rev8(src.get(k+8))      // bottom right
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
	lda #$37
	sta $01
	cli
	ldy #0
!:
	lda custom_chars,y
	sta CHARSET+CH_STAR*8,y
	iny
	cpy #(custom_chars_end-custom_chars)
	bne !-
	ldy #63
!:
	lda bar_chars,y
	sta CHARSET+CH_BAR*8,y
	dey
	bpl !-
	jsr panel_chars
	jsr charset_dup
	lda #$18                        // screen at +$0400, chars at +$2000
	sta $d018
	// multicolour characters: only cells with colour RAM 8-15 (the side
	// panels) use it, everything else keeps colours 0-7 and stays hires
	lda $d016
	ora #$10
	sta $d016
	lda theme_idx
	jsr set_theme                   // $d020/$d021/$d022/$d023
	rts
}

scr_lo:	.fill 25, <(SCREEN+i*40)
scr_hi:	.fill 25, >(SCREEN+i*40)
.var COL_DELTA = >($d800-SCREEN)

// A = row, Y = column -> zp_scr / zp_col point to the row; Y unchanged
.macro setRow() {
	tax
	lda scr_lo,x
	sta zp_scr
	sta zp_col
	lda scr_hi,x
	sta zp_scr+1
	clc
	adc #COL_DELTA
	sta zp_col+1
}

/*
	SIDE PANELS (pictures left of the playfield and under the HUD),
	data generated by tools/make_panels.py into panels.asm
*/
// copy the panel characters into the charset (each has its own code)
panel_chars: {
	lda #<panel_char_data
	sta zp_col
	lda #>panel_char_data
	sta zp_col+1
	ldx #0
next:
	lda panel_char_codes,x          // destination = CHARSET + code*8
	sta zp_scr
	lda #0
	asl zp_scr
	rol
	asl zp_scr
	rol
	asl zp_scr
	rol
	clc
	adc #>CHARSET
	sta zp_scr+1
	ldy #7
!:
	lda (zp_col),y
	sta (zp_scr),y
	dey
	bpl !-
	lda zp_col
	clc
	adc #8
	sta zp_col
	bcc !+
	inc zp_col+1
!:
	inx
	cpx #PANEL_CHARS
	bne next
	rts
}

.macro drawPanel(scr, col, x0, y0, w, h) {
	ldx #0
row:
	stx dp_row
	txa
	clc
	adc #y0
	setRow()
	ldy #0
!:
	lda dp_src:scr,y
	sta dp_tmp
	tya
	pha
	clc
	adc #x0
	tay
	lda dp_tmp
	sta (zp_scr),y
	pla
	tay
	lda dp_csrc:col,y
	and #7
	tax
	lda tm,x
	ora #8
	pha
	tya
	clc
	adc #x0
	tay
	pla
	sta (zp_col),y
	tya
	sec
	sbc #x0
	tay
	iny
	cpy #w
	bne !-
	lda dp_src                      // next row of the map
	clc
	adc #w
	sta dp_src
	bcc *+5
	inc dp_src+1
	lda dp_csrc
	clc
	adc #w
	sta dp_csrc
	bcc *+5
	inc dp_csrc+1
	ldx dp_row
	inx
	cpx #h
	bne row
	// restore the self-modified addresses for the next call
	lda #<scr
	sta dp_src
	lda #>scr
	sta dp_src+1
	lda #<col
	sta dp_csrc
	lda #>col
	sta dp_csrc+1
}

draw_panels: {
	drawPanel(panel_left_scr, panel_left_col, PANEL_LEFT_COL, PANEL_LEFT_ROW, PANEL_LEFT_W, PANEL_LEFT_H)
	drawPanel(panel_right_scr, panel_right_col, PANEL_RIGHT_COL, PANEL_RIGHT_ROW, PANEL_RIGHT_W, PANEL_RIGHT_H)
	rts
}
dp_row:	.byte 0
dp_tmp:	.byte 0

draw_walls: {
	jsr draw_panels
	ldx #24
!:
	lda scr_lo,x
	sta zp_scr
	sta zp_col
	lda scr_hi,x
	sta zp_scr+1
	clc
	adc #COL_DELTA
	sta zp_col+1
	ldy #10
	lda #$a0
	sta (zp_scr),y
	lda tm+2
	sta (zp_col),y
	iny
	lda #CH_WALL_L
	sta (zp_scr),y
	lda tm+7
	sta (zp_col),y
	ldy #28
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
	STARS
*/
/*
	STARS: fixed cells, animated characters. At most one star per row
	(star_at = column, $ff = none); the dot scrolls down inside the
	character (both charsets), so the field seems to move for ~100 cycles a
	frame. Four characters: CH_STAR+0/1 slow (half a pixel a frame,
	purple), CH_STAR+2/3 fast (one pixel, white), each pair half a
	character apart. A cleared star comes back: ship_under puts it back
	under a bullet, and every frame one row is checked (stars_repair).
*/
.var STAR_DOT = %00011000
stars_init: {
	ldx #24
!:
	lda #$ff                        // about 3 rows out of 5 have a star
	sta star_at,x
	jsr rand8
	cmp #154
	bcs next
	jsr rand8
	and #15
	clc
	adc #COL_LEFT
	sta star_at,x
	jsr rand8
	and #3
	sta star_kind,x
next:
	dex
	bpl !-
	ldx #3                          // the four glyphs: empty, dot on row 0
!:
	lda #0
	sta st_dot,x
	dex
	bpl !-
	ldy #4*8-1
	lda #0
!:
	sta CHARSET+CH_STAR*8,y
	sta CHARSET+$800+CH_STAR*8,y
	dey
	bpl !-
	lda #STAR_DOT
	.for (var k=0;k<4;k++) {
		sta CHARSET+(CH_STAR+k)*8
		sta CHARSET+$800+(CH_STAR+k)*8
	}
	ldx #24                         // all on screen now
!:
	stx st_rep
	jsr stars_repair
	ldx st_rep
	dex
	bpl !-
	rts
}

stars_update: {
	inc st_t
	ldx #3
glyph:
	lda st_t                        // row of the dot: t/2 (slow) or t
	cpx #2
	bcs !+
	lsr
!:
	clc
	adc st_ofs,x
	and #7
	cmp st_dot,x
	beq next
	pha
	lda st_base,x                   // old row off, new row on
	ora st_dot,x
	tay
	lda #0
	sta CHARSET+CH_STAR*8,y
	sta CHARSET+$800+CH_STAR*8,y
	pla
	sta st_dot,x
	ora st_base,x
	tay
	lda #STAR_DOT
	sta CHARSET+CH_STAR*8,y
	sta CHARSET+$800+CH_STAR*8,y
next:
	dex
	bpl glyph
	ldx st_rep                      // one row a frame: the star back
	dex
	bpl !+
	ldx #24
!:
	stx st_rep
	jmp stars_repair
}

// star of row X back if its cell is empty
stars_repair: {
	ldy star_at,x
	bmi out
	txa
	setRow()
	ldx st_rep
	lda (zp_scr),y
	cmp #32
	bne out
	jmp star_put
out:
	rts
}

// star of row X at (zp_scr / zp_col),Y
star_put: {
	lda star_kind,x
	ora #CH_STAR
	sta (zp_scr),y
	lda star_kind,x
	cmp #2
	lda tm+1                        // fast stars white, slow ones purple
	bcs !+                          // (colours 0-7 only: 8-15 are multicolour)
	lda tm+4
!:
	sta (zp_col),y
	rts
}
st_t:	.byte 0
st_rep:	.byte 0
st_dot:	.fill 4, 0                     // row of the dot of each glyph
st_ofs:	.byte 0, 4, 0, 4               // the two of a pair half a char apart
st_base:	.byte 0, 8, 16, 24             // glyph * 8
star_at:	.fill 25, $ff
star_kind:	.fill 25, 0

// A = character under a bullet: Z set if it is a big ship's hull (only
// while there are ships: the boss uses the same characters). Keeps A, X, Y.
over_ship: {
	stx os_x
	sta os_a
	ldx ships_on
	beq no
	tax
	lda ship_flag,x
	beq no
	lda os_a
	ldx os_x
	cmp os_a                        // Z = 1
	rts
no:
	lda os_a
	ldx os_x
	cmp #$ff                        // never a ship code: Z = 0 (A < $ff)
	rts
}
os_x:	.byte 0
os_a:	.byte 0

// the second charset ($a800), the same as the first: the big ships write
// their next phase in the hidden one (bigships.asm)
charset_dup: {
	sei                             // the CPU reads BASIC ROM at $a000:
	lda #$36                        // switch it off to read the charset
	sta $01
	ldy #0
!:
	.for (var pg=0;pg<8;pg++) {
		lda CHARSET+pg*$100,y
		sta CHARSET+$800+pg*$100,y
	}
	iny
	bne !-
	lda #$37
	sta $01
	cli
	rts
}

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
	rts
}

// bullet kinds: 0 small (2 px), 1 medium (4 px), 2 large (6 px, 2 damage)
kind_base:	.byte CH_BULLET, CH_BULLET_M, CH_BULLET_L
kind_width:	.byte 2, 4, 6            // collision width
kind_damage:	.byte 1, 1, 2

// A = x in sprite coordinates, fb_kind = kind. Keeps X.
// Shots that would start inside a wall are not fired.
fire_bullet: {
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
	lda boss_on                     // entering a boss character: a hit
	beq plain
	ldx bu_i
	lda pb_hy,x
	lsr
	setRow()
	ldx bu_i
	ldy pb_col,x
	lda (zp_scr),y
	tax
	lda boss_flag,x
	beq plain
	jsr boss_hit
	ldx bu_i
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
	Draws only on empty or star cells, erases only its own chars.
*/
pb_put: {
	stx pp_x
	lda pb_hy,x
	lsr
	sta pp_row
	jsr pb_char
	sta pp_ch
	jsr cell
	ldx pp_x
	lda pb_kind,x
	cmp #2
	bne done
	lda pb_hy,x
	and #1
	beq done
	inc pp_row
	lda pp_row
	cmp #25
	bcs done
	lda #CH_BULLET_L+2
	sta pp_ch
	jsr cell
done:
	ldx pp_x
	rts
cell:
	lda pp_row
	setRow()
	ldx pp_x
	ldy pb_col,x
	lda pp_mode
	beq erase
	lda (zp_scr),y
	cmp #32
	beq !+
	jsr over_ship                   // flies over the big ships' hulls
	beq !+
	and #$f8
	cmp #CH_STAR
	bne out                         // text there: stay invisible
!:
	lda pp_ch
	sta (zp_scr),y
	lda tm+7
	sta (zp_col),y
out:
	rts
erase:
	lda (zp_scr),y
	cmp pp_ch
	bne out
	lda pp_row                      // the ship's character back, or space
	jmp ship_under
}
pp_x:	.byte 0
pp_row:	.byte 0
pp_ch:	.byte 0
pp_mode:	.byte 0

pb_char: {
	lda pb_xo,x
	asl
	sta bu_tmp
	lda pb_hy,x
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
	lda eb_hy,x
	lsr
	ldy eb_col,x
	setRow()
	ldx bu_i
	jsr eb_char
	cmp (zp_scr),y
	bne !+
	lda eb_hy,x                     // the ship's character back, or space
	lsr
	jsr ship_under
!:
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
	lda eb_px,x
	clc
	adc #3
	cmp sprite_pos_x_lo,y
	bcc draw
	lda sprite_pos_x_lo,y
	clc
	adc #14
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
	lda eb_hy,x
	lsr
	ldy eb_col,x
	setRow()
	ldx bu_i
	lda (zp_scr),y
	cmp #32
	beq !+
	jsr over_ship
	beq !+
	and #$f8
	cmp #CH_STAR
	bne skip
!:
	jsr eb_char
	sta (zp_scr),y
	lda eb_pol,x
	jsr pol_colour
	sta (zp_col),y
skip:
	ldx bu_i
	dex
	bmi done
	stx bu_i
	jmp next
done:
	rts
}
eb_char: {
	lda eb_xo,x
	asl
	sta bu_tmp
	lda eb_hy,x
	and #1
	ora bu_tmp
	ora #CH_EBULLET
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
	lda eb_hy,x
	lsr
	ldy eb_col,x
	setRow()
	ldx bu_i
	jsr eb_char
	cmp (zp_scr),y
	bne !+
	lda eb_hy,x
	lsr
	jsr ship_under
!:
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
eb_px:	.fill NEB,0
eb_fr:	.fill NEB,0                     // x fraction
eb_vl:	.fill NEB,0                     // x speed, 8.8 signed: fraction
eb_vh:	.fill NEB,0                     //                      pixels

/*
	MESSAGES ("POWER-UP!") above the ship, and the power bar
*/
.var MSG_ROW = 19
// A/Y = lo/hi of a scrText table. Keeps X.
show_msg: {
	stx sm_save
	pha
	tya
	pha
	jsr msg_clear
	pla
	sta $03
	pla
	sta $02
	jsr print_strings
	lda #60
	sta msg_timer
	ldx sm_save
	rts
}
sm_save:	.byte 0

msg_update: {
	lda msg_timer
	beq !+
	dec msg_timer
	bne !+
	jmp msg_clear
!:
	rts
}

msg_clear: {
	ldy #COL_RIGHT-COL_LEFT
	lda #32
!:
	sta SCREEN+MSG_ROW*40+COL_LEFT,y
	dey
	bpl !-
	rts
}
msg_timer:	.byte 0

// big power bar, top centre of the playfield: weapon level 0..4 -> 1..5 full slots
draw_power: {
	.for (var i=0;i<5;i++) {
		.var a = SCREEN+BAR_ROW*40+BAR_COL+i*3
		.var c = $d800+BAR_ROW*40+BAR_COL+i*3
		ldy #CH_BAR
		lda power
		cmp #i
		bcc !+
		ldy #CH_BAR+4
	!:
		sty a
		iny
		sty a+1
		iny
		sty a+40
		iny
		sty a+41
		lda tm+7
		sta c
		sta c+1
		sta c+40
		sta c+41
	}
	rts
}

.encoding "screencode_upper"
msg_power:
	scrText(MSG_ROW,15,1,"POWER-UP!")
	.word $ffff
msg_max:
	scrText(MSG_ROW,15,1,"MAX POWER!")
	.word $ffff
msg_pdown:
	scrText(MSG_ROW,15,2,"POWER DOWN")
	.word $ffff
msg_chain:
	scrText(MSG_ROW,16,1,"CHAIN!")
	.word $ffff
msg_life:
	scrText(MSG_ROW,14,1,"EXTRA LIFE!")
	.word $ffff
