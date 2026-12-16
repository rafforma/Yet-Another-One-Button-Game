/*
	BIG SHIPS (arcade prototype): ships made of characters (tools/
	make_ships.py) that scroll down one pixel every 2 frames.

	All the ships share the scroll phase (0..7): every step the current
	phase of each type on screen is copied into its reserved characters
	(the screen doesn't change); when the phase goes back to 0 every ship
	is redrawn one row lower. Ships of the same type, side by side too,
	use the same characters.

	A ship is made of parts (ship_parts_N): TURRETs fire and can be
	destroyed, the ship goes on; when every CORE is destroyed the whole
	ship explodes. The hull stops the bullets. The cells of a destroyed
	part turn black, of a hit one flash yellow.

	The characters are the boss's: boss_start puts the boss back.
*/
#import "ships.asm"

.var MAXS       = 4
.var SHIP_TOP   = 2                 // first row (rows 0-1: power bar)
.var SHIP_BOT   = 24
.var SHIP_FIRE  = 70                // frames between turret volleys
.var zp_src     = $f7
.var zp_dst     = $f9

s_on:	.fill MAXS, 0
s_type:	.fill MAXS, 0
s_col:	.fill MAXS, 0
s_row:	.fill MAXS, 0                  // signed: above the screen at first
s_pol:	.fill MAXS, 0
s_fire:	.fill MAXS, 0
s_alt:	.fill MAXS, 0
s_flash:	.fill MAXS, 0
s_fpart:	.fill MAXS, 0
s_php:	.fill MAXS*SHIP_MAXPARTS, 0    // hp of every part, 0 = destroyed
slot_base:	.fill MAXS, i*SHIP_MAXPARTS
ships_on:	.byte 0                    // ships on screen
sc_t:	.byte 0
sc_phase:	.byte 0

ships_clear: {
	ldx #MAXS-1
!:
	lda s_on,x
	beq next
	jsr ship_erase
	lda #0
	sta s_on,x
next:
	dex
	bpl !-
	lda #0
	sta ships_on
	rts
}

/*
	A = type, X = x from the timeline (bit 0: polarity). Keeps X.
*/
ship_spawn: {
	stx ss_x
	sta ss_t
	ldx #MAXS-1
!:
	lda s_on,x
	beq found
	dex
	bpl !-
	ldx ss_x
	rts
found:
	lda #1
	sta s_on,x
	inc ships_on
	lda ss_t
	sta s_type,x
	tay
	lda #SHIP_TOP                   // all above the screen
	sec
	sbc ship_rows,y
	sta s_row,x
	lda ss_x
	and #1
	sta s_pol,x
	lda ss_x
	sec
	sbc #24
	lsr
	lsr
	lsr
	sta s_col,x
	lda #40
	sta s_fire,x
	lda #0
	sta s_flash,x
	sta s_alt,x
	jsr part_ptr                    // hp of the parts
	lda ship_nparts,y
	sta ss_n
	lda slot_base,x
	tax
	ldy #5
!:
	lda (zp_src),y
	sta s_php,x
	inx
	tya
	clc
	adc #6
	tay
	dec ss_n
	bne !-
	ldx ss_x
	rts
}
ss_x:	.byte 0
ss_t:	.byte 0
ss_n:	.byte 0

// zp_src = parts table of the type of slot X, Y = type. Keeps X.
part_ptr: {
	ldy s_type,x
	lda ship_parts_lo,y
	sta zp_src
	lda ship_parts_hi,y
	sta zp_src+1
	rts
}

/*
	Every frame, from the main loop.
*/
ships_update: {
	lda ships_on
	bne !+
	rts
!:
	inc sc_t                        // one pixel every 2 frames
	lda sc_t
	and #1
	bne frame
	lda sc_phase
	clc
	adc #1
	and #7
	sta sc_phase
	jsr copy_phases
	lda sc_phase
	bne frame
	ldx #MAXS-1                     // phase 0: one row lower
!:
	lda s_on,x
	beq next
	jsr ship_erase
	inc s_row,x
	lda s_row,x
	bmi draw
	cmp #SHIP_BOT+1
	bcc draw
	lda #0                          // gone at the bottom
	sta s_on,x
	dec ships_on
	jmp next
draw:
	jsr ship_draw
next:
	dex
	bpl !-

frame:
	ldx #MAXS-1
loop:
	lda s_on,x
	beq skip
	lda s_flash,x                   // end of the flash
	beq !+
	dec s_flash,x
	bne !+
	jsr ship_draw
!:
	jsr ship_touch
	dec s_fire,x
	bne skip
	lda #SHIP_FIRE
	sta s_fire,x
	jsr ship_fire
skip:
	dex
	bpl loop
	rts
}

// copy the current phase of every type on screen into its characters
copy_phases: {
	ldy #SHIP_TYPES-1
type:
	ldx #MAXS-1                     // a ship of this type on screen?
!:
	lda s_on,x
	beq !+
	tya
	cmp s_type,x
	beq copy
!:
	dex
	bpl !--
	jmp next
copy:
	sty cp_t
	lda ship_src_lo,y               // source = phase 0 + phase * cells*8
	sta zp_src
	lda ship_src_hi,y
	sta zp_src+1
	lda ship_cells,y
	sta cp_n
	ldx sc_phase
	beq !++
!:
	lda cp_n                        // + cells * 8
	asl
	asl
	asl
	php
	clc
	adc zp_src
	sta zp_src
	lda zp_src+1
	adc #0
	plp
	adc #0
	sta zp_src+1
	dex
	bne !-
!:
	lda ship_dlo_lo,y
	sta dlo+1
	lda ship_dlo_hi,y
	sta dlo+2
	lda ship_dhi_lo,y
	sta dhi+1
	lda ship_dhi_hi,y
	sta dhi+2
	ldx #0
	ldy #0
cell:
dlo:	lda $ffff,x
	sta zp_dst
dhi:	lda $ffff,x
	sta zp_dst+1
	.for (var k=0;k<8;k++) {
		lda (zp_src),y
		sta (zp_dst),y
		iny
	}
	inx
	cpx cp_n
	bne cell
	ldy cp_t
next:
	dey
	bmi !+
	jmp type
!:
	rts
}
cp_t:	.byte 0
cp_n:	.byte 0

/*
	Draw ship X (codes and colours). Only over empty cells, stars and
	ship characters. Keeps X.
*/
ship_draw: {
	stx sd_slot
	ldy s_type,x
	lda ship_codes_lo,y
	sta cod+1
	lda ship_codes_hi,y
	sta cod+2
	lda ship_cellpart_lo,y
	sta cpt+1
	lda ship_cellpart_hi,y
	sta cpt+2
	lda ship_cols,y
	sta sd_w
	lda ship_rows,y
	sta sd_h
	lda #0
	sta sd_r
	sta sd_i
row:
	ldx sd_slot
	lda s_row,x
	clc
	adc sd_r
	bmi off
	cmp #SHIP_TOP
	bcc off
	cmp #SHIP_BOT+1
	bcc visible
off:
	jmp skiprow
visible:
	setRow()
	ldx sd_slot
	lda s_col,x
	sta sd_y
	lda sd_w
	sta sd_c
cell:
	ldy sd_y
	lda (zp_scr),y
	cmp #32
	beq put
	tax
	lda ship_flag,x
	bne put
	txa
	and #$f8
	cmp #CH_STAR
	bne nocell
put:
	ldx sd_i
cod:	lda $ffff,x
	sta (zp_scr),y
cpt:	lda $ffff,x                    // colour: part state or polarity
	beq hull
	sec
	sbc #1
	sta sd_p
	ldx sd_slot
	lda slot_base,x
	clc
	adc sd_p
	tax
	lda s_php,x
	beq dead
	ldx sd_slot
	lda s_flash,x
	beq hull
	lda s_fpart,x
	cmp sd_p
	bne hull
	lda tm+7
	jmp colour
dead:
	lda tm+0
	jmp colour
hull:
	ldx sd_slot
	lda s_pol,x
	jsr pol_colour
colour:
	sta (zp_col),y
nocell:
	inc sd_i
	inc sd_y
	dec sd_c
	beq !+
	jmp cell
!:
	jmp nextrow
skiprow:
	lda sd_i                        // skip the row's cells
	clc
	adc sd_w
	sta sd_i
nextrow:
	inc sd_r
	lda sd_r
	cmp sd_h
	beq !+
	jmp row
!:
	ldx sd_slot
	rts
}
sd_slot:	.byte 0
sd_w:	.byte 0
sd_h:	.byte 0
sd_r:	.byte 0
sd_i:	.byte 0
sd_c:	.byte 0
sd_y:	.byte 0
sd_p:	.byte 0

// clear the ship characters of ship X. Keeps X.
ship_erase: {
	stx sd_slot
	ldy s_type,x
	lda ship_cols,y
	sta sd_w
	lda ship_rows,y
	sta sd_h
	lda #0
	sta sd_r
row:
	ldx sd_slot
	lda s_row,x
	clc
	adc sd_r
	bmi next
	cmp #SHIP_TOP
	bcc next
	cmp #SHIP_BOT+1
	bcs next
	setRow()
	ldx sd_slot
	lda s_col,x
	tay
	lda sd_w
	sta sd_c
cell:
	lda (zp_scr),y
	tax
	lda ship_flag,x
	beq !+
	lda #32
	sta (zp_scr),y
!:
	iny
	dec sd_c
	bne cell
next:
	inc sd_r
	lda sd_r
	cmp sd_h
	bne row
	ldx sd_slot
	rts
}

/*
	A player bullet entered a ship character at sh_col, sh_row.
*/
ship_hit: {
	ldx #MAXS-1
find:
	lda s_on,x
	beq next
	ldy s_type,x
	lda sh_col
	sec
	sbc s_col,x
	cmp ship_cols,y
	bcs next
	sta sh_rc
	lda sh_row
	sec
	sbc s_row,x
	cmp ship_rows,y
	bcc found
next:
	dex
	bpl find
	rts
found:
	sta sh_rr                       // cell = rr * cols + rc
	ldy s_type,x
	lda ship_cols,y
	sta sh_w
	lda sh_rc
	ldy sh_rr
	beq !++
!:
	clc
	adc sh_w
	dey
	bne !-
!:
	tay
	stx sh_slot
	lda s_type,x
	tax
	lda ship_cellpart_lo,x
	sta zp_src
	lda ship_cellpart_hi,x
	sta zp_src+1
	ldx sh_slot
	lda (zp_src),y
	bne part
hull:
	rts                             // the hull stops it
part:
	sec
	sbc #1
	sta sh_p
	lda slot_base,x
	clc
	adc sh_p
	tay
	lda s_php,y
	beq hull                        // already destroyed
	lda dmg                         // damage, double for the other polarity
	sta sh_d
	lda s_pol,x
	cmp pol
	beq !+
	asl sh_d
!:
	lda s_php,y
	sec
	sbc sh_d
	beq destroyed
	bcc destroyed
	sta s_php,y
	lda #4                          // flash the part
	sta s_flash,x
	lda sh_p
	sta s_fpart,x
	jsr ship_draw
	lda #SFX_TAP
	jmp sfx_play
destroyed:
	lda #0
	sta s_php,y
	lda #$10
	jsr add_score
	lda #SFX_EXPLODE
	jsr sfx_play
	lda sh_col                      // explosion on the hit cell
	ldy sh_row
	jsr boom
	jsr ship_draw                   // the part turns black
	jsr part_ptr                    // a core? all cores gone: it explodes
	lda sh_p
	asl
	sta sh_t
	asl
	adc sh_t                        // * 6
	tay
	lda (zp_src),y
	cmp #PART_CORE
	bne out
	jsr part_ptr
	lda ship_nparts,y
	sta sh_n
	lda slot_base,x
	sta sh_t
	ldy #0
cores:
	lda (zp_src),y
	cmp #PART_CORE
	bne !+
	stx sh_slot
	ldx sh_t
	lda s_php,x
	ldx sh_slot
	cmp #0
	bne out                         // a core still alive
!:
	inc sh_t
	tya
	clc
	adc #6
	tay
	dec sh_n
	bne cores
	jmp ship_destroy
out:
	rts
}
sh_col:	.byte 0
sh_row:	.byte 0
sh_rc:	.byte 0
sh_rr:	.byte 0
sh_slot:	.byte 0
sh_p:	.byte 0
sh_d:	.byte 0
sh_t:	.byte 0
sh_n:	.byte 0
sh_w:	.byte 0

// ship X explodes: explosions down its middle, points. Keeps X.
ship_destroy: {
	jsr ship_erase
	lda #0
	sta s_on,x
	dec ships_on
	lda #$50
	jsr add_score
	lda #SFX_EXPLODE
	jsr sfx_play
	ldy s_type,x
	lda ship_rows,y
	sta sh_n
	dec sh_n
	lda s_row,x
	sta sh_t
!:
	lda s_col,x
	clc
	adc #1
	ldy sh_t
	jsr boom
	inc sh_t
	dec sh_n
	bne !-
	rts
}

// explosion sprite centred on cell (A = column, Y = row). Keeps X.
boom: {
	stx bm_x
	cpy #SHIP_TOP
	bcc out
	cpy #SHIP_BOT+1
	bcs out
	asl                             // x = col*8 + 24 - 8
	asl
	asl
	clc
	adc #16
	sta bm_px
	tya                             // y = row*8 + 50 - 6
	asl
	asl
	asl
	clc
	adc #44
	sta bm_py
	lda #MODEL_SKULL
	jsr model_alloc
	cmp #$ff
	beq out
	tax
	lda bm_px
	sta sprite_pos_x_lo,x
	lda bm_py
	sta sprite_pos_y_lo,x
	lda #ANIM_DIE
	jsr model_set_anim
out:
	ldx bm_x
	rts
}
bm_x:	.byte 0
bm_px:	.byte 0
bm_py:	.byte 0

// every live turret of ship X fires: aimed and fans of 3 in turn. Keeps X.
ship_fire: {
	lda s_alt,x
	eor #1
	sta s_alt,x
	jsr part_ptr
	lda ship_nparts,y
	sta sf_n
	lda slot_base,x
	sta sf_hp
	ldy #0
part:
	lda (zp_src),y
	cmp #PART_TURRET
	bne next
	stx sf_slot
	ldx sf_hp
	lda s_php,x
	ldx sf_slot
	cmp #0
	beq next
	iny                             // muzzle: under the turret
	lda (zp_src),y                  // x = (col + c0)*8 + 24 + 4
	clc
	adc s_col,x
	asl
	asl
	asl
	clc
	adc #28
	sta ea_x
	iny                             // y = (row + r0 + 1)*8 + 50 + phase
	lda (zp_src),y
	sec
	adc s_row,x
	dey
	dey
	cmp #$80                        // above the screen
	bcs next
	cmp #SHIP_TOP
	bcc next
	cmp #SHIP_BOT
	bcs next
	asl
	asl
	asl
	clc
	adc #50
	adc sc_phase
	sta ea_y
	lda s_pol,x
	sta es_pol
	sty sf_y
	lda s_alt,x
	beq !+
	jsr aim_xy
	jmp fired
!:
	jsr fan3_xy
fired:
	ldy sf_y
next:
	inc sf_hp
	tya
	clc
	adc #6
	tay
	dec sf_n
	bne part
	rts
}
sf_n:	.byte 0
sf_hp:	.byte 0
sf_slot:	.byte 0
sf_y:	.byte 0

// the ship touches the player: a life lost. Keeps X.
ship_touch: {
	ldy playerid
	lda s_col,x                     // x0 = col*8 + 24
	asl
	asl
	asl
	clc
	adc #24
	sta st_x
	lda sprite_pos_x_lo,y           // ship centre - x0 < width
	clc
	adc #8
	sec
	sbc st_x
	sta st_x
	lda s_row,x                     // y0 = row*8 + 50 + phase
	asl
	asl
	asl
	clc
	adc #50
	adc sc_phase
	sta st_y
	lda sprite_pos_y_lo,y
	clc
	adc #5
	sec
	sbc st_y
	sta st_y
	ldy s_type,x
	lda ship_cols,y
	asl
	asl
	asl
	cmp st_x
	bcc out
	beq out
	lda ship_rows,y
	sec
	sbc #1
	asl
	asl
	asl
	cmp st_y
	bcc out
	beq out
	stx st_save
	jsr player_hit
	ldx st_save
out:
	rts
}
st_x:	.byte 0
st_y:	.byte 0
st_save:	.byte 0
