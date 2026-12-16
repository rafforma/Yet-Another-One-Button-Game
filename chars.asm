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
.var CH_SLOT     = $ea
.var CH_SLOT_ON  = $eb
.var CH_BULLET   = $f0               // $f0-$f7: 4 x offsets * 2 halves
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
	// power slots
	.byte %01111110,%10000001,%10000001,%10000001,%10000001,%10000001,%10000001,%01111110
	.byte %01111110,%10000001,%10111101,%10111101,%10111101,%10111101,%10000001,%01111110
	// leave $ec-$ef as they are
	.fill 32, 0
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
custom_chars_end:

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
	lda #$18                        // screen at +$0400, chars at +$2000
	sta $d018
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

draw_walls: {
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
	lda #2
	sta (zp_col),y
	iny
	lda #CH_WALL_L
	sta (zp_scr),y
	lda #7
	sta (zp_col),y
	ldy #28
	lda #CH_WALL_R
	sta (zp_scr),y
	lda #7
	sta (zp_col),y
	iny
	lda #$a0
	sta (zp_scr),y
	lda #2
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
.var NSTARS = 14
stars_init: {
	ldx #NSTARS-1
!:
	jsr rand8
	and #15
	clc
	adc #COL_LEFT
	sta star_col,x
	jsr rand8
	cmp #200
	bcc *+4
	lda #100
	sta star_y,x
	txa
	and #1
	clc
	adc #1
	sta star_spd,x
	dex
	bpl !-
	rts
}

stars_update: {
	ldx #NSTARS-1
next:
	stx st_i
	lda star_y,x                    // erase
	lsr
	lsr
	lsr
	ldy star_col,x
	setRow()
	ldx st_i
	lda (zp_scr),y
	cmp #CH_STAR
	bcc moved
	cmp #CH_STAR+8
	bcs moved
	lda #32
	sta (zp_scr),y
moved:
	lda star_y,x
	clc
	adc star_spd,x
	cmp #200
	bcc !+
	jsr rand8
	and #15
	clc
	adc #COL_LEFT
	sta star_col,x
	lda #0
!:
	sta star_y,x
	lsr                             // draw on empty cells only
	lsr
	lsr
	ldy star_col,x
	setRow()
	ldx st_i
	lda (zp_scr),y
	cmp #32
	bne skip
	lda star_y,x
	and #7
	ora #CH_STAR
	sta (zp_scr),y
	lda star_spd,x
	cmp #2
	lda #1                          // fast stars white, slow ones light blue
	bcs !+
	lda #14
!:
	sta (zp_col),y
skip:
	dex
	bmi !+
	jmp next
!:
	rts
}
st_i:	.byte 0
star_col:	.fill NSTARS,0
star_y:	.fill NSTARS,0
star_spd:	.fill NSTARS,0

/*
	PLAYER BULLETS
	position: column + x offset (0..3, 2 pixels each) + y in half chars
*/
.var NB = 10
bullets_reset: {
	lda #0
	ldx #NB-1
!:
	sta pb_on,x
	sta eb_on,x
	dex
	bpl !-
	rts
}

// A = x in sprite coordinates. Keeps X.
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
	sta pb_px,x
	sec
	sbc #24
	pha
	lsr
	lsr
	lsr
	sta pb_col,x
	pla
	and #7
	lsr
	sta pb_xo,x
	lda #(PLAYER_Y-6-50)/4
	sta pb_hy,x
	lda #1
	sta pb_on,x
	ldx fb_save
	rts
}
fb_save:	.byte 0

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
	lda pb_hy,x                     // erase
	lsr
	ldy pb_col,x
	setRow()
	ldx bu_i
	jsr pb_char
	cmp (zp_scr),y
	bne !+
	lda #32
	sta (zp_scr),y
!:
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
	ldx bu_i
	lda pb_px,x
	ldx target_list,y
	cmp sprite_pos_x_lo,x
	bcc hit_loop
	sbc #24
	bcc !+
	cmp sprite_pos_x_lo,x
	bcs hit_loop
!:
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
	ldx bu_i
	lda pb_hy,x
	lsr
	ldy pb_col,x
	setRow()
	ldx bu_i
	lda (zp_scr),y
	cmp #32
	beq !+
	and #$f8
	cmp #CH_STAR
	bne skip                        // text there: stay invisible
!:
	jsr pb_char
	sta (zp_scr),y
	lda #7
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
// A = char for bullet X
pb_char: {
	lda pb_xo,x
	asl
	sta bu_tmp
	lda pb_hy,x
	and #1
	ora bu_tmp
	ora #CH_BULLET
	rts
}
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
	ldx #NB-1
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
	lda #1
	sta eb_on,x
	lda #SFX_ESHOT
	jsr sfx_play
out:
	ldx es_save
	rts
}
es_save:	.byte 0
es_x:	.byte 0
es_hy:	.byte 0

ebullets_update: {
	ldx #NB-1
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
	lda #32
	sta (zp_scr),y
!:
	inc eb_hy,x
	lda eb_hy,x
	cmp #50
	bcc !+
	lda #0
	sta eb_on,x
	jmp skip
!:
	asl                             // hit the ship?
	asl
	clc
	adc #50
	cmp #PLAYER_Y-3
	bcc draw
	cmp #PLAYER_Y+11
	bcs draw
	ldy playerid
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
	and #$f8
	cmp #CH_STAR
	bne skip
!:
	jsr eb_char
	sta (zp_scr),y
	lda #1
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
	ldx #NB-1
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
	lda #32
	sta (zp_scr),y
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
eb_on:	.fill NB,0
eb_col:	.fill NB,0
eb_xo:	.fill NB,0
eb_hy:	.fill NB,0
eb_px:	.fill NB,0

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

draw_power: {
	ldx #0
!:
	lda #CH_SLOT
	cpx power
	bcs *+4
	lda #CH_SLOT_ON
	sta SCREEN+14*40+31,x
	lda #7
	sta $d800+14*40+31,x
	inx
	cpx #5
	bne !-
	rts
}

.encoding "screencode_upper"
msg_power:
	scrText(MSG_ROW,15,1,"POWER-UP!")
	.word $ffff
msg_max:
	scrText(MSG_ROW,15,1,"MAX POWER!")
	.word $ffff
msg_life:
	scrText(MSG_ROW,14,10,"EXTRA LIFE!")
	.word $ffff
