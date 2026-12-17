/*
	TURRETS on the map sections (made with the editor: tiles.asm has the
	types tt_* and the list of every section, section_tur_*).

	A char turret is 2 x 2 characters stamped on the map (tools/
	leveldata.py makes the super tiles with it); it lives here from the
	moment its top row comes in at the top: it can be shot, it shoots, and
	when destroyed its characters become the wreck. A sprite turret is a
	sprite (MODEL_TURRET / MODEL_CORE) that follows the map.

	next_row (scroll.asm) collects the turrets of the row it reads
	(turrets_row); after the move, turrets_shift brings them in at row 0 and
	moves the others one row down. turrets_update (every frame) places the
	sprites, fires and writes the wrecks; turret_hit (bullets_update) is
	the player's bullets against the char ones.
*/
.var TU_MAX = 8                       // at the same time (tools/leveldata.py)

tu_on:	.fill TU_MAX, 0
tu_type:	.fill TU_MAX, 0
tu_col:	.fill TU_MAX, 0                 // playfield column of its left
tu_row:	.fill TU_MAX, 0                 // screen row of its top
tu_hp:	.fill TU_MAX, 0
tu_pol:	.fill TU_MAX, 0
tu_timer:	.fill TU_MAX, 0
tu_spr:	.fill TU_MAX, 0                 // its sprite (sprite turrets)
tu_dead:	.fill TU_MAX, 0                 // destroyed: the wreck is drawn next frame
tp_n:	.byte 0                         // waiting for the move: from the row read
tp_col:	.fill 8, 0
tp_type:	.fill 8, 0
tp_pol:	.fill 8, 0
tu_ptr:	.word 0                         // the next turret of the section
tu_x:	.byte 0
tu_y:	.byte 0                         // sprite y of its top
tu_l:	.byte 0

turrets_reset: {
	lda #0
	ldx #TU_MAX-1
!:
	sta tu_on,x
	dex
	bpl !-
	sta tp_n
	rts
}

// Y = section starting (scroll_start): its list
turrets_section: {
	lda section_tur_lo,y
	sta tu_ptr
	lda section_tur_hi,y
	sta tu_ptr+1
	rts
}

// next_row, a map row read (sc_rows: rows left, this one too): the turrets
// whose top is this row wait for the move
turrets_row: {
	lda tu_ptr
	sta zp_dst
	lda tu_ptr+1
	sta zp_dst+1
loop:
	ldy #0
	lda (zp_dst),y
	cmp sc_rows
	bne out
	ldx tp_n
	cpx #8
	bcs skip
	iny
	lda (zp_dst),y
	sta tp_col,x
	iny
	lda (zp_dst),y
	sta tp_type,x
	iny
	lda (zp_dst),y
	sta tp_pol,x
	inc tp_n
skip:
	lda zp_dst
	clc
	adc #4
	sta zp_dst
	bcc loop
	inc zp_dst+1
	jmp loop
out:
	lda zp_dst
	sta tu_ptr
	lda zp_dst+1
	sta tu_ptr+1
	rts
}

// after the move (scroll_sync): one row down, the new ones in at row 0
turrets_shift: {
	ldx #TU_MAX-1
next:
	lda tu_on,x
	beq skip
	inc tu_row,x
	lda tu_row,x
	cmp #25
	bcc skip
	jsr tu_off
skip:
	dex
	bpl next
new:
	ldy tp_n
	beq done
	dey
	sty tp_n
	ldx #TU_MAX-1                   // a free place
!:
	lda tu_on,x
	beq found
	dex
	bpl !-
	bmi new                         // none: this one is not alive
found:
	lda tp_col,y
	sta tu_col,x
	lda tp_type,y
	sta tu_type,x
	lda tp_pol,y
	sta tu_pol,x
	lda #0
	sta tu_row,x
	sta tu_dead,x
	ldy tu_type,x
	lda tt_hp,y
	sta tu_hp,x
	lda tt_rate,y                   // the first shot: half a pause
	lsr
	adc #1
	sta tu_timer,x
	lda #1
	sta tu_on,x
	lda tt_kind,y
	beq new
	jsr tu_sprite
	jmp new
done:
	rts
}

// X = turret: its sprite
tu_sprite: {
	stx tu_x
	lda tt_model,y
	jsr model_alloc                 // (X lost, Y kept)
	ldx tu_x
	cmp #$ff
	bne !+
	lda #0                          // no sprite free: no turret
	sta tu_on,x
	rts
!:
	sta tu_spr,x
	tay
	lda tu_col,x
	asl
	asl
	asl
	clc
	adc #PLAY_MIN_X
	sta sprite_pos_x_lo,y
	jsr tu_top
	sta sprite_pos_y_lo,y
	lda tu_pol,x
	sta sprite_pol,y
	lda #0
	sta sprite_wp,y
	sty tu_l
	ldy tu_type,x
	lda tt_hp,y
	ldy tu_l
	sta sprite_hp,y
	rts
}

// X = turret: off (a sprite one: its sprite goes too)
tu_off: {
	lda #0
	sta tu_on,x
	ldy tu_type,x
	lda tt_kind,y
	beq out
	ldy tu_spr,x
	lda sprite_state,y
	beq out
	lda #4                          // dealloc
	sta sprite_state,y
out:
	rts
}

// X = turret -> A, tu_y: sprite y of its top (row, fine scroll)
tu_top: {
	lda tu_row,x
	asl
	asl
	asl
	clc
	adc yfine
	adc #50-3
	sta tu_y
	rts
}

// every frame: sprites on the map, shots, wrecks
turrets_update: {
	ldx #TU_MAX-1
next:
	lda tu_on,x
	bne !+
	jmp skip
!:
	jsr tu_top
	ldy tu_type,x
	lda tt_kind,y
	beq chr
	ldy tu_spr,x                    // sprite: alive?
	lda sprite_state,y
	beq gone
	lda sprite_anim_id,y
	cmp #ANIM_DIE
	beq gone
	lda tu_y
	sta sprite_pos_y_lo,y
	sty tu_l
	lda tu_pol,x                    // the colour of its polarity
	jsr pol_colour
	ldy tu_l
	sta sprite_color,y
	lda #10                         // shots from its middle, as the enemies'
	sta tu_l
	lda #20
	jmp fire
gone:
	lda #0
	sta tu_on,x
	jmp skip
chr:
	lda tu_dead,x
	beq !+
	jsr tu_wreck
	jmp skip
!:
	lda #4
	sta tu_l
	lda #16
fire:
	ldy tu_type,x
	pha
	lda tt_fire,y
	bne !+
	pla
	jmp skip
!:
	dec tu_timer,x
	beq !+
	pla
	jmp skip
!:
	lda tt_rate,y
	sta tu_timer,x
	pla
	clc
	adc tu_y
	cmp #200                        // not from the bottom of the screen
	bcs skip
	sta ea_y
	lda tu_col,x
	asl
	asl
	asl
	clc
	adc #PLAY_MIN_X
	adc tu_l
	sta ea_x
	lda tu_pol,x
	sta es_pol
	stx tu_x
	lda tt_fire,y
	cmp #2
	bcc f1
	beq f2
	cmp #3
	beq f3
	jsr fan5_xy
	jmp fired
f1:	jsr shoot_xy
	jmp fired
f2:	jsr aim_xy
	jmp fired
f3:	jsr fan3_xy
fired:
	ldx tu_x
skip:
	dex
	bmi done
	jmp next
done:
	rts
}

// X = char turret destroyed: its wreck on the screen (the bullets off it
// first, so that they don't put the turret back when they move)
tu_wreck: {
	stx tu_x
	jsr bullets_hide
	jsr ebullets_hide
	ldx tu_x
	lda #0
	sta tu_on,x
	lda tu_type,x
	asl
	asl
	sta tu_l                        // its wreck codes
	ldy tu_row,x
	jsr half
	ldx tu_x
	inc tu_l
	inc tu_l
	ldy tu_row,x
	iny
	cpy #25
	bcs out
half:
	lda scr_lo,y
	sta zp_scr
	lda scr_hi,y
	sta zp_scr+1
	tya                             // its backdrop half
	clc
	adc bg_par
	and #1
	asl
	sta bg_h
	ldx tu_x
	lda tu_col,x
	clc
	adc #COL_LEFT
	tay
	ldx tu_l
	lda tt_wreck,x
	jsr bg_fix
	sta (zp_scr),y
	iny
	lda tt_wreck+1,x
	jsr bg_fix
	sta (zp_scr),y
out:
	rts
}

/*
	bullets_update: the bullet (bu_py, bu_l - bu_r, dmg) against the char
	turrets. C = 1: hit.
*/
turret_hit: {
	ldx #TU_MAX-1
next:
	lda tu_on,x
	beq skip
	lda tu_dead,x
	bne skip
	ldy tu_type,x
	lda tt_kind,y
	bne skip
	jsr tu_top
	lda bu_py                       // tu_y <= y < tu_y + 16
	cmp tu_y
	bcc skip
	sbc #16
	bcc !+
	cmp tu_y
	bcs skip
!:
	lda tu_col,x                    // tx < r and tx + 16 > l
	asl
	asl
	asl
	adc #PLAY_MIN_X
	cmp bu_r
	bcs skip
	adc #16
	cmp bu_l
	bcc skip
	beq skip
	jsr damage
	sec
	rts
skip:
	dex
	bpl next
	clc
	rts

damage:
	lda dmg                         // other polarity: double damage
	sta tu_l
	lda tu_pol,x
	cmp pol
	beq !+
	asl tu_l
!:
	lda tu_hp,x
	sec
	sbc tu_l
	beq kill
	bcc kill
	sta tu_hp,x
	lda #SFX_CLINK
	jmp sfx_play
kill:
	lda #1
	sta tu_dead,x
	stx tu_x
	ldy tu_type,x
	lda tt_points,y
	jsr add_score
	lda #SFX_EXPLODE
	jsr sfx_play
	lda #MODEL_CORE                 // the explosion: a sprite that dies at once
	jsr model_alloc
	cmp #$ff
	beq out
	tay
	ldx tu_x
	lda tu_col,x
	asl
	asl
	asl
	adc #PLAY_MIN_X-4
	sta sprite_pos_x_lo,y
	lda tu_y
	sec
	sbc #2
	sta sprite_pos_y_lo,y
	lda #0
	sta sprite_wp,y
	tya
	tax
	lda #ANIM_DIE
	jsr model_set_anim
out:
	ldx tu_x
	rts
}
