/*
	THE BOSS: a giant face made of characters (data in panels.asm, drawn by
	tools/boss_art.py), as wide as the playfield. It rises from under the
	HUD, bobs up and down, blinks, and spits drool (enemy bullets) from its
	mouth. Player bullets hit it when they enter one of its characters
	(boss_flag table). No sprites are used.
*/
.var BOSS_TOP   = 2                  // screen row of its top: right under the power bar
.var BOSS_COL   = 12
.var BOSS_ROWS  = BOSS_H+2           // rows it can cover (bobbing 0..2)
.var BOSS_MOUTH = 6                  // map row of the mouth's lower lip

// states
.var BS_OFF   = 0
.var BS_ENTER = 1
.var BS_FIGHT = 2
.var BS_DIE   = 3

boss_start: {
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
	sta boss_shots
	sta boss_eye
	lda #3
	sta boss_kind
	lda #60
	sta boss_spawn
	lda #7
	sta boss_color
	lda boss_count                  // 12, 20, 30, 40 hits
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
	else .byte 12,20,30,40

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

	// fight: every 32 frames blink and move (bob 0,1,2,1)
	lda boss_t
	and #31
	bne attack
	lda boss_frame
	eor #1
	sta boss_frame
	lda boss_t
	lsr
	lsr
	lsr
	lsr
	lsr
	and #3
	tax
	lda bob_table,x
	clc
	adc #BOSS_TOP
	sta boss_row
	jsr boss_draw
attack:
	jsr eye_spawn
	inc boss_fire
	lda boss_fire
	cmp boss_rate
	bcc done
	lda #0
	sta boss_fire
	jsr rand8                       // one drop under the mouth...
	and #3
	clc
	adc #6
	jsr spit
	inc boss_shots                  // ...and every 4th time a volley of 3
	lda boss_shots
	and #3
	bne done
	lda #4
	jsr spit
	lda #11
	jsr spit
done:
	rts

enter:                              // rise out from under the HUD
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
bob_table:	.byte 0,1,2,1

// every 3x the shooting interval an enemy comes out of an eye (left, right
// in turn): skulls, and every 3rd time a bat. At most 6 sprites in play.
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
	lda #MODEL_SKULL                // every 3rd one a bat
	dec boss_kind
	bne !+
	lda #3
	sta boss_kind
	lda #MODEL_BAT
!:
	jsr model_alloc
	cmp #$ff
	beq out
	tax
	ldy boss_eye
	lda eye_x,y
	sta sprite_pos_x_lo,x
	lda boss_row
	clc
	adc #1
	asl
	asl
	asl
	adc #50
	sta sprite_pos_y_lo,x
out:
	rts
}
// sprite x of the eye centres (map pixels 40 and 88), sprite centred
eye_x:	.byte 24+BOSS_COL*8+40-12, 24+BOSS_COL*8+88-12

// A = map column: a drop of drool from the mouth row
spit: {
	clc
	adc #BOSS_COL
	asl
	asl
	asl
	clc
	adc #24
	pha
	lda boss_row
	clc
	adc #BOSS_MOUTH+1
	asl
	asl
	asl
	clc
	adc #50
	tay
	pla
	jmp spawn_ebullet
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
	lda #0
	sta boss_hp                     // no boss alive: the waves go on
	lda #BS_DIE
	sta boss_on
	lda #0
	sta boss_flash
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
	Draw the boss in rows BOSS_TOP .. BOSS_TOP+BOSS_ROWS-1 at boss_row,
	with boss_vis rows of its map, frame boss_frame, colour boss_color.
	Cells outside it that still hold boss characters are cleared.
*/
boss_draw: {
	lda #BOSS_TOP
	sta bd_r
row:
	lda bd_r
	setRow()                        // zp_scr / zp_col (uses X)
	lda bd_r
	sec
	sbc boss_row                    // map row (unsigned: <0 is big)
	cmp boss_vis
	bcs empty_row
	asl                             // * 16 = BOSS_W
	asl
	asl
	asl
	ldx boss_frame
	clc
	adc map_lo,x
	sta src+1
	lda map_hi,x
	adc #0
	sta src+2
	ldy #BOSS_COL
!:
src:	lda $ffff,y                     // map address - BOSS_COL
	cmp #32
	beq clear
	sta (zp_scr),y
	lda boss_color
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
	jmp row_done
empty_row:
	ldy #BOSS_COL
!:
	lda (zp_scr),y
	tax
	lda boss_flag,x
	beq !+
	lda #32
	sta (zp_scr),y
!:
	iny
	cpy #BOSS_COL+BOSS_W
	bne !--
row_done:
	inc bd_r
	lda bd_r
	cmp #BOSS_TOP+BOSS_ROWS
	bne row
	rts
}
map_lo:	.byte <(boss_map0-BOSS_COL), <(boss_map1-BOSS_COL)
map_hi:	.byte >(boss_map0-BOSS_COL), >(boss_map1-BOSS_COL)

boss_on:	.byte 0
boss_row:	.byte 0
boss_vis:	.byte 0
boss_frame:	.byte 0
boss_color:	.byte 7
boss_flash:	.byte 0
boss_t:		.byte 0
boss_fire:	.byte 0
boss_shots:	.byte 0
boss_spawn:	.byte 0
boss_eye:	.byte 0
boss_kind:	.byte 3
bd_r:		.byte 0
