/*
	THE BOSS: a giant face made of characters (data in panels.asm, drawn by
	tools/boss_art.py), as wide as the playfield. It rises from under the
	power bar, slides left and right (its sides go under the walls), blinks,
	lets enemies out of its eyes and fires a laser from its mouth: first a
	dotted warning line, then a 2 character wide beam down to the bottom.
	Player bullets hit it when they enter one of its characters (boss_flag
	table). No sprites are used.
*/
.var BOSS_TOP   = 2                  // screen row of its top: right under the power bar
.var BOSS_COL   = 12
.var BOSS_MAXX  = 3                  // slides -3..+3 columns
.var LASER_COL  = BOSS_COL+7         // laser columns at boss_x = 0 (mouth)
.var LASER_TOP  = BOSS_TOP+BOSS_H    // first row under the boss
.var LASER_BOT  = 24
.var WARN_TIME  = 32
.var BEAM_TIME  = 36

// states
.var BS_OFF   = 0
.var BS_ENTER = 1
.var BS_FIGHT = 2
.var BS_DIE   = 3

boss_start: {
	jsr ships_clear                 // the big ships use the boss characters:
	jsr panel_chars                 // put them back, in both charsets
	jsr charset_dup
	lda #BS_ENTER
	sta boss_on
	lda #BOSS_TOP-BOSS_H
	sta boss_row
	lda #BOSS_H
	sta boss_vis
	lda #0
	sta boss_frame
	sta boss_t
	sta boss_fire
	sta boss_flash
	sta boss_x
	sta boss_eye
	sta laser_state
	lda #1
	sta boss_dir
	lda #60
	sta boss_spawn
	lda #7
	sta boss_color
	lda boss_count                  // 24, 32, 40, 50 hits
	cmp #3
	bcc !+
	lda #3
!:
	tax
	lda boss_hp_table,x
	sta boss_hp
	inc boss_count
	lda #SFX_BOSS
	jmp sfx_play
}
boss_hp_table:
	.if (cmdLineVars.containsKey("bossweak")) .byte 1,1,1,1   // test: dies at once
	else .if (cmdLineVars.containsKey("bosstough")) .byte 255,255,255,255
	else .byte 24,32,40,50

boss_update: {
	lda boss_on
	bne !+
	rts
!:
	inc boss_t
	lda boss_flash                  // white flash after a hit
	beq !+
	dec boss_flash
	bne !+
	lda #7
	sta boss_color
	jsr boss_draw
!:
	lda boss_on
	cmp #BS_ENTER
	beq enter
	cmp #BS_DIE
	beq die

	// fight
	jsr eye_spawn
	lda laser_state
	beq move
	jmp laser_update
move:
	lda boss_t                      // blink every 32 frames
	and #31
	bne !+
	lda boss_frame
	eor #1
	sta boss_frame
	jsr boss_draw
!:
	lda boss_t                      // slide one column every 16 frames
	and #15
	bne charge
	lda boss_x
	clc
	adc boss_dir
	sta boss_x
	cmp #BOSS_MAXX
	beq turn
	cmp #-BOSS_MAXX
	bne draw
turn:
	lda #0
	sec
	sbc boss_dir
	sta boss_dir
draw:
	jsr boss_draw
charge:
	inc boss_fire                   // time for the laser?
	lda boss_rate
	asl
	cmp boss_fire
	bcs done
	lda #0
	sta boss_fire
	jmp laser_start
done:
	rts

enter:                              // come down from under the power bar
	lda boss_t
	and #7
	bne done
	inc boss_row
	jsr boss_draw
	lda boss_row
	cmp #BOSS_TOP
	bne done
	lda #BS_FIGHT
	sta boss_on
	rts

die:                                // crumble from the bottom, row by row
	lda boss_t
	and #3
	bne done
	lda boss_color                  // flicker while dying
	eor #6                          // 7 <-> 1
	sta boss_color
	lda boss_t
	and #7
	bne redraw
	lda #SFX_EXPLODE
	jsr sfx_play
	dec boss_vis
	bne redraw
	lda #BS_OFF
	sta boss_on
	jsr boss_draw
	jmp boss_drops
redraw:
	jmp boss_draw
}

// every 3x the shooting interval an eye sprite comes out of one of the
// boss's eyes (left, right in turn): it fires once, then drops.
// At most 6 enemies in play.
eye_spawn: {
	dec boss_spawn
	bne out
	lda boss_rate
	asl
	adc boss_rate
	sta boss_spawn
	jsr count_active
	cmp #6+3                        // player + 2 HUD sprites + 6
	bcs out
	lda boss_eye                    // left / right eye in turn
	eor #1
	sta boss_eye
	lda #MODEL_EYE
	jsr model_alloc
	cmp #$ff
	beq out
	tax
	lda #3                          // eye: last shooting phase -> one shot,
	sta sprite_var2,x               // then it drops
	lda #25
	sta sprite_var,x
	lda boss_x                      // x = eye centre + boss_x*8
	asl
	asl
	asl
	ldy boss_eye
	clc
	adc eye_x,y
	sta sprite_pos_x_lo,x
	lda #50+(BOSS_TOP+1)*8
	sta sprite_pos_y_lo,x
	lda boss_eye                    // left eye light, right eye dark
	sta sprite_pol,x
out:
	rts
}
// sprite x of the eye centres (map pixels 40 and 88), sprite centred
eye_x:	.byte 24+BOSS_COL*8+40-12, 24+BOSS_COL*8+88-12

/*
	LASER from the mouth: WARN_TIME frames of dotted line, then BEAM_TIME
	frames of beam. It only draws on empty / star cells and only erases
	its own characters. The boss stands still meanwhile.
*/
laser_start: {
	lda boss_x
	clc
	adc #LASER_COL
	sta laser_col
	lda #1
	sta laser_state
	lda #WARN_TIME
	sta laser_time
	lda #CH_WARN
	sta laser_ch
	lda #2                          // red warning
	sta laser_c
	lda #SFX_TAP
	jsr sfx_play
	jmp laser_draw
}

laser_update: {
	dec laser_time
	bne going
	lda laser_state
	cmp #1
	bne stop
	lda #2                          // warning over: fire
	sta laser_state
	lda #BEAM_TIME
	sta laser_time
	lda #CH_BEAM
	sta laser_ch
	lda #1                          // starts white
	sta laser_c
	lda #SFX_LASER
	jsr sfx_play
	jmp laser_draw
stop:
	jmp laser_off
going:
	lda laser_state
	cmp #2
	bne out
	lda boss_t                      // beam colour: white / cyan / yellow,
	and #3                          // changing every 4 frames
	bne hit
	lda boss_t
	lsr
	lsr
	and #3
	tax
	lda beam_cols,x
	sta laser_c
	jsr laser_draw
hit:
	// hit test: the ship spans x+4 .. x+20, the beam col*8+24 .. +16
	ldy playerid
	lda laser_col
	asl
	asl
	asl
	clc
	adc #24-20                      // beam left - 20
	cmp sprite_pos_x_lo,y           // ship right edge > beam left ?
	bcs out
	adc #16+20-4                    // beam right - 4
	cmp sprite_pos_x_lo,y           // ship left edge < beam right ?
	bcc out
	beq out
	jsr laser_off
	jmp player_hit
out:
	rts
}
beam_cols:	.byte 1,3,7,3

// draw laser_ch in colour laser_c on the laser columns
laser_draw: {
	lda #LASER_TOP
	sta ld_r
row:
	lda ld_r
	setRow()
	ldy laser_col
	jsr cell
	iny
	jsr cell
	inc ld_r
	lda ld_r
	cmp #LASER_BOT+1
	bne row
	rts
cell:
	lda (zp_scr),y
	cmp #32
	beq put
	cmp #CH_WARN
	beq put
	cmp #CH_BEAM
	beq put
	and #$f8
	cmp #CH_STAR
	bne skip
put:
	lda laser_ch
	sta (zp_scr),y
	ldx laser_c
	lda tm,x
	sta (zp_col),y
skip:
	rts
}

// remove the laser (any phase)
laser_off: {
	lda laser_state
	beq out
	lda #0
	sta laser_state
	sta boss_fire
	lda #LASER_TOP
	sta ld_r
row:
	lda ld_r
	setRow()
	ldy laser_col
	jsr cell
	iny
	jsr cell
	inc ld_r
	lda ld_r
	cmp #LASER_BOT+1
	bne row
out:
	rts
cell:
	lda (zp_scr),y
	cmp #CH_WARN
	beq clr
	cmp #CH_BEAM
	bne !+
clr:
	lda #32
	sta (zp_scr),y
!:
	rts
}

// a player bullet entered a boss character: damage in dmg
boss_hit: {
	lda boss_on
	cmp #BS_DIE
	beq out
	lda boss_hp
	sec
	sbc dmg
	beq dead
	bcc dead
	sta boss_hp
	lda #1
	sta boss_color
	lda #3
	sta boss_flash
	jsr boss_draw
	lda #SFX_CLINK
	jmp sfx_play
dead:
	jsr laser_off
	lda #0
	sta boss_hp                     // no boss alive: the waves go on
	sta boss_flash
	lda #BS_DIE
	sta boss_on
	lda #SFX_BOSS_DIE
	jsr sfx_play
	lda #$50
	jmp add_score
out:
	rts
}

boss_drops: {
	lda #24+18*8
	sta si_x
	lda #50+(BOSS_TOP+3)*8
	sta si_y
	lda #MODEL_HEART
	jsr spawn_item_xy
	lda #24+15*8
	sta si_x
	lda #MODEL_POWER
	jsr spawn_item_xy
	lda #24+21*8
	sta si_x
	lda #MODEL_POWER
	jmp spawn_item_xy
}

/*
	Draw the boss in rows BOSS_TOP .. BOSS_TOP+BOSS_H-1, shifted by boss_x
	columns and clipped to the playfield, with boss_vis rows of its map
	(row boss_row on top), frame boss_frame, colour boss_color. Cells that
	still hold boss characters but are no longer covered are cleared.
*/
boss_draw: {
	lda #BOSS_COL                   // first screen column of the map
	clc
	adc boss_x
	sta bd_lo
	clc
	adc #BOSS_W
	sta bd_hi
	lda #BOSS_TOP
	sta bd_r
row:
	lda bd_r
	setRow()                        // zp_scr / zp_col (uses X)
	lda bd_r
	sec
	sbc boss_row                    // map row (unsigned: <0 is big)
	cmp boss_vis
	bcc in_map
	lda #0                          // empty row: clear everything
	sta bd_lo2
	sta bd_hi2
	jmp cols
in_map:
	asl                             // * 16 = BOSS_W
	asl
	asl
	asl
	ldx boss_frame
	clc
	adc map_lo,x
	sta bd_ptr
	lda map_hi,x
	adc #0
	sta bd_ptr+1
	lda bd_ptr                      // src = map row - first column
	sec
	sbc bd_lo
	sta src+1
	lda bd_ptr+1
	sbc #0
	sta src+2
	lda bd_lo
	sta bd_lo2
	lda bd_hi
	sta bd_hi2
cols:
	ldy #BOSS_COL
!:
	cpy bd_lo2
	bcc clear
	cpy bd_hi2
	bcs clear
src:	lda $ffff,y
	cmp #32
	beq clear
	sta (zp_scr),y
	ldx boss_color
	lda tm,x
	sta (zp_col),y
	jmp next
clear:
	lda (zp_scr),y
	tax
	lda boss_flag,x
	beq next
	lda #32
	sta (zp_scr),y
next:
	iny
	cpy #BOSS_COL+BOSS_W
	bne !-
	inc bd_r
	lda bd_r
	cmp #BOSS_TOP+BOSS_H
	beq !+
	jmp row
!:
	rts
}
map_lo:	.byte <boss_map0, <boss_map1
map_hi:	.byte >boss_map0, >boss_map1

boss_on:	.byte 0
boss_row:	.byte 0
boss_vis:	.byte 0
boss_frame:	.byte 0
boss_color:	.byte 7
boss_flash:	.byte 0
boss_t:		.byte 0
boss_fire:	.byte 0
boss_x:		.byte 0
boss_dir:	.byte 1
boss_spawn:	.byte 0
boss_eye:	.byte 0
bd_r:		.byte 0
bd_lo:		.byte 0
bd_hi:		.byte 0
bd_lo2:		.byte 0
bd_hi2:		.byte 0
bd_ptr:		.word 0
laser_state:	.byte 0
laser_time:	.byte 0
laser_col:	.byte 0
laser_ch:	.byte 0
laser_c:	.byte 0
ld_r:		.byte 0
