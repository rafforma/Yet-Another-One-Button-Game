/*
	BIG SHIPS (arcade prototype): ships made of characters (tools/
	make_ships.py) that scroll down one pixel every 2 frames.

	SCROLL: all the ships share the phase (0..7). Every step the new phase
	of each type on screen is copied into its characters in the HIDDEN
	charset (two copies: $a000 and $a800); at the end of the frame, in the
	lower border, $d018 shows it (no tearing) and, when the phase is back
	to 0, every ship is redrawn one row lower. Ships of the same type, also
	side by side, use the same characters.

	The HULL is background: no collisions, bullets fly over it (they put
	the ship's character back when they leave, ship_under). The PARTS are
	sprites fixed to the ship (MODEL_TURRET / MODEL_CORE, cb_part): they
	are hit, fire (kind bit 1) and touch the player. A destroyed part
	leaves black cells; when every core (kind bit 0) is gone the whole ship
	explodes; a ship without cores can't be destroyed.

	The characters are the boss's: boss_start puts the boss back.
*/
#import "ships.asm"

.var MAXS       = 4
.var SHIP_TOP   = 2                 // first row (rows 0-1: power bar)
.var SHIP_BOT   = 24
.var SHIP_FIRE  = 70                // frames between two shots of a part
.var zp_src     = $f7
.var zp_dst     = $f9
.var D018_A     = $18               // screen +$0400, charset +$2000
.var D018_B     = $1a               // screen +$0400, charset +$2800

s_on:	.fill MAXS, 0
s_type:	.fill MAXS, 0
s_col:	.fill MAXS, 0
s_row:	.fill MAXS, 0                  // signed: above the screen at first
s_pol:	.fill MAXS, 0
s_php:	.fill MAXS*SHIP_MAXPARTS, 0    // 0 = part destroyed
slot_base:	.fill MAXS, i*SHIP_MAXPARTS
ships_on:	.byte 0                    // ships on screen
sc_t:	.byte 0
sc_phase:	.byte 0                    // phase of the hidden charset
sc_shown:	.byte 0                    // phase on screen
cs_hidden:	.byte 8                    // + to the high byte: hidden charset
sync_flip:	.byte 0                    // a new phase waits for the border
sync_move:	.byte 0                    // and the ships go one row down
sc_ver:	.byte 0                        // + 1 every time the ships move
col_ships:	.fill 40, 0                // ships over each screen column
cp_from:	.byte 0                    // copy_phases: cells from..to-1, in
cp_to:	.byte 0                        // half a step each frame

ships_clear: {
	ldx #MAXS-1
!:
	lda s_on,x
	beq next
	jsr ship_erase
	jsr ship_off
next:
	dex
	bpl !-
	lda #0
	sta ships_on
	sta sync_flip
	sta sync_move
	lda #D018_A                     // charset A on screen, B hidden
	sta $d018
	lda #8
	sta cs_hidden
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
	stx ss_slot
	lda ships_on                    // the first one: phases in step
	bne !+
	lda sc_shown
	sta sc_phase
!:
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
	lda #1
	jsr ship_mark
	jsr part_ptr                    // the parts: hp and sprites
	lda ship_nparts,y
	sta ss_n
	lda #0
	sta ss_p
part:
	lda ss_p                        // y = part * 8
	asl
	asl
	asl
	tay
	lda (zp_src),y                  // kind
	sta ss_k
	tya
	clc
	adc #5
	tay
	lda (zp_src),y                  // hp
	sta ss_hp
	ldx ss_slot
	lda slot_base,x
	clc
	adc ss_p
	tax
	lda ss_hp
	sta s_php,x
	lda ss_k
	and #PART_CORE
	beq !+
	lda #MODEL_CORE
	.byte $2c                       // bit abs: skip the next lda
!:
	lda #MODEL_TURRET
	jsr model_alloc
	cmp #$ff
	beq next
	tax
	lda ss_slot
	sta sprite_var,x
	lda ss_p
	sta sprite_var2,x
	lda ss_hp
	sta sprite_hp,x
	ldy ss_slot
	lda s_pol,y
	sta sprite_pol,x
	lda ss_p                        // the parts don't fire together
	asl
	asl
	asl
	asl
	adc #30
	sta sprite_timeout,x
	jsr part_place
	lda sc_ver
	sta part_ver,x
	ldx ss_slot
	jsr part_ptr
next:
	inc ss_p
	dec ss_n
	bne part
	ldx ss_x
	rts
}
ss_x:	.byte 0
ss_t:	.byte 0
ss_n:	.byte 0
ss_p:	.byte 0
ss_k:	.byte 0
ss_hp:	.byte 0
ss_slot:	.byte 0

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
	Every frame, from the main loop: a scroll step every 2 frames (the new
	phase goes into the hidden charset, shown by ships_sync).
*/
ships_update: {
	lda ships_on
	beq out
	inc sc_t
	lda sc_t
	and #1
	bne second
	lda sc_phase                    // 1st frame: next phase, first half
	clc
	adc #1
	and #7
	sta sc_phase
	lda #0
	sta cp_from
	lda #$80                        // (cells / 2, per type)
	sta cp_to
	jmp copy_phases
second:
	lda sc_phase                    // 2nd frame: the rest, then the flip
	bne !+
	inc sync_move                   // back to 0: one row lower
!:
	lda #$80
	sta cp_from
	lda #$ff
	sta cp_to
	jsr copy_phases
	inc sync_flip
out:
	rts
}

/*
	End of the main loop: in the lower border show the hidden charset and
	move the ships, so that the screen never shows half a step.
*/
ships_sync: {
	lda sync_flip
	bne wait
	rts
wait:
	lda $d011                       // raster >= 256 or 250..255: border
	bmi now
	lda $d012
	cmp #250
	bcs now
	cmp #40                         // top border (late: the loop went past
	bcs wait                        // the frame): fine if no row to move,
	lda sync_move                   // the move needs the long lower border
	bne wait
now:
	lda #0
	sta sync_flip
	lda cs_hidden
	beq !+
	lda #D018_B
	sta $d018
	lda #0
	sta cs_hidden
	jmp moved
!:
	lda #D018_A
	sta $d018
	lda #8
	sta cs_hidden
moved:
	lda sc_phase
	sta sc_shown
	inc sc_ver                      // the parts follow
	lda sync_move
	beq out
	lda #0
	sta sync_move
	ldx #MAXS-1
loop:
	lda s_on,x
	beq next
	jsr ship_erase_top
	inc s_row,x
	lda s_row,x
	bmi draw
	cmp #SHIP_BOT+1
	bcc draw
	jsr ship_erase                  // gone at the bottom (its parts follow)
	jsr ship_off
	dec ships_on
	jmp next
draw:
	jsr ship_draw
next:
	dex
	bpl loop
out:
	rts
}

// copy the current phase of every type on screen into the hidden charset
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
	lda ship_cells,y                // cells from..to of this type
	sta cp_n
	lsr
	sta cp_half
	lda cp_n                        // end: all ($ff) or half ($80)
	ldx cp_to
	cpx #$80
	bne !+
	lda cp_half
!:
	sta cp_end
	lda cp_from
	beq !+
	lda cp_half
!:
	sta cp_start
	lda ship_src_lo,y               // source = phase 0 + phase * cells*8
	sta zp_src
	lda ship_src_hi,y
	sta zp_src+1
	ldx sc_phase
	beq dest
!:
	lda cp_n
	asl
	asl
	asl
	clc
	adc zp_src
	sta zp_src
	bcc !+
	inc zp_src+1
!:
	dex
	bne !--
dest:
	lda ship_dlo_lo,y
	sta dlo+1
	lda ship_dlo_hi,y
	sta dlo+2
	lda ship_dhi_lo,y
	sta dhi+1
	lda ship_dhi_hi,y
	sta dhi+2
	lda cp_start                    // y = first byte of the range
	asl
	asl
	asl
	tay
	ldx cp_start
	cpx cp_end
	beq done
cell:
dlo:	lda $ffff,x
	sta zp_dst
dhi:	lda $ffff,x
	clc
	adc cs_hidden                   // into the hidden charset
	sta zp_dst+1
	.for (var k=0;k<8;k++) {
		lda (zp_src),y
		sta (zp_dst),y
		iny
	}
	inx
	cpx cp_end
	bne cell
done:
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
cp_half:	.byte 0
cp_start:	.byte 0
cp_end:	.byte 0

// ship X leaves (keeps X): slot free, its columns too
ship_off: {
	lda #0
	sta s_on,x
	lda #$ff
}
// A = +1 / -1 on the columns of ship X. Keeps X.
ship_mark: {
	sta sm_d
	ldy s_type,x
	lda ship_cols,y
	sta sm_n
	ldy s_col,x
!:
	lda col_ships,y
	clc
	adc sm_d
	sta col_ships,y
	iny
	dec sm_n
	bne !-
	rts
}
sm_d:	.byte 0
sm_n:	.byte 0

/*
	Draw ship X (codes and colours). Only over empty cells, stars and
	ship characters (a bullet on it puts the ship back when it leaves).
	Keeps X.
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
	lda s_pol,x                     // hull colour
	jsr pol_colour
	sta sd_hull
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
cpt:	lda $ffff,x                    // part cell: black once destroyed
	beq hull
	sec
	sbc #1
	ldx sd_slot
	clc
	adc slot_base,x
	tax
	lda s_php,x
	bne hull
	lda tm+0
	jmp colour
hull:
	lda sd_hull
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
sd_hull:	.byte 0

// clear the ship characters of ship X (ship_erase_top: only its top row,
// before a move: ship_draw writes over the rest). Keeps X.
ship_erase_top: {
	lda #1
	.byte $2c                       // bit abs: skip the lda #0
}
ship_erase: {
	lda #0
	stx sd_slot
	ldy s_type,x
	pha
	lda ship_cols,y
	sta sd_w
	pla
	bne !+
	lda ship_rows,y
!:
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
	A bullet leaves the cell at column Y of row A (zp_scr / zp_col point
	to the row): the ship's character and colour if a ship is there,
	otherwise a space. Keeps X and Y.
*/
ship_under: {
	sta su_row
	sty su_y
	stx su_sx
	lda col_ships,y                 // no ship over this column: a space
	beq empty
	ldx #MAXS-1
find:
	lda s_on,x
	beq next
	ldy s_type,x
	lda su_y
	sec
	sbc s_col,x
	cmp ship_cols,y
	bcs next
	sta su_c
	lda su_row
	sec
	sbc s_row,x
	cmp ship_rows,y
	bcc found
next:
	dex
	bpl find
empty:
	ldx su_row                      // a star there: back
	ldy su_y
	tya
	cmp star_at,x
	bne !+
	jsr star_put
	ldx su_sx
	rts
!:
	lda #32
	sta (zp_scr),y
	ldx su_sx
	rts
found:
	sta su_r                        // cell = row * cols + col
	lda ship_cols,y
	sta su_w
	lda ship_codes_lo,y
	sta cod+1
	lda ship_codes_hi,y
	sta cod+2
	lda ship_cellpart_lo,y
	sta cpt+1
	lda ship_cellpart_hi,y
	sta cpt+2
	lda su_c
	ldy su_r
	beq !++
!:
	clc
	adc su_w
	dey
	bne !-
!:
	sta su_i
	tay
cod:	lda $ffff,y
	ldy su_y
	sta (zp_scr),y
	ldy su_i
cpt:	lda $ffff,y
	beq hull
	sec
	sbc #1
	clc
	adc slot_base,x
	tay
	lda s_php,y
	bne hull
	lda tm+0
	jmp colour
hull:
	lda s_pol,x
	jsr pol_colour
colour:
	ldy su_y
	sta (zp_col),y
	ldx su_sx
	rts
}
su_row:	.byte 0
su_y:	.byte 0
su_sx:	.byte 0
su_c:	.byte 0
su_r:	.byte 0
su_w:	.byte 0
su_i:	.byte 0

/*
	The part sprites (MODEL_TURRET, MODEL_CORE): sprite_var = ship slot,
	sprite_var2 = part number (bit 7: its death already counted, bit 6:
	next shot aimed or fan), sprite_timeout = frames to the next shot.
*/
cb_part: {
	lda sc_ver                      // the ship moved: follow it
	cmp part_ver,x
	beq !+
	sta part_ver,x
	jsr part_place
!:
	lda sprite_anim_id,x
	cmp #ANIM_DIE
	bne alive
	lda sprite_var2,x               // destroyed: once for the ship
	bmi out
	ora #$80
	sta sprite_var2,x
	jmp part_dead
alive:
	ldy sprite_var,x                // the ship is gone: so is the part
	lda s_on,y
	bne !+
	lda #4
	sta sprite_state,x
	rts
!:
	lda sprite_pol,x                // colour of the ship's polarity
	jsr pol_colour
	sta sprite_color,x
	lda sprite_anim_id,x
	cmp #ANIM_WALK
	bne out
	lda sprite_pos_y_lo,x           // not on screen yet
	cmp #40
	bcc out
	ldy #4                          // touched: a life
	lda #16
	jsr touch_player
	bcc !+
	jmp player_hit
!:
	dec sprite_timeout,x
	bne out
	lda #SHIP_FIRE
	sta sprite_timeout,x
	jsr part_kind
	and #PART_FIRES
	beq out
	ldy playerid                    // only at the ship from above
	lda sprite_pos_y_lo,x
	clc
	adc #24
	cmp sprite_pos_y_lo,y
	bcs out
	lda sprite_var2,x               // aimed and fans of 3 in turn
	eor #$40
	sta sprite_var2,x
	and #$40
	beq !+
	jmp enemy_aim
!:
	jmp enemy_fan3
out:
	rts
}

// A = kind of the part of sprite X. Keeps X.
part_kind: {
	stx pk_x
	lda sprite_var,x
	tax
	jsr part_ptr
	ldx pk_x
	lda sprite_var2,x
	and #$0f
	asl
	asl
	asl
	tay
	lda (zp_src),y
	rts
}
pk_x:	.byte 0

/*
	Sprite X on its part of the ship: x = col*8 + 24 + cx - 12,
	y = row*8 + 50 + phase + cy - 10 (16 bit: above the screen it waits at
	y = 12, hidden by the border). Keeps X.
*/
part_place: {
	stx pp_save
	lda sprite_var,x
	tax
	jsr part_ptr
	stx pp_slot
	ldx pp_save
	lda sprite_var2,x
	and #$0f
	asl
	asl
	asl
	ora #6                          // cx
	tay
	ldx pp_slot
	lda s_col,x
	asl
	asl
	asl
	clc
	adc #24-12
	adc (zp_src),y
	ldx pp_save
	sta sprite_pos_x_lo,x
	iny                             // cy
	ldx pp_slot
	lda #0
	sta pp_hi
	lda s_row,x                     // row * 8, signed
	bpl !+
	dec pp_hi
!:
	asl
	rol pp_hi
	asl
	rol pp_hi
	asl
	rol pp_hi
	clc
	adc #50-10
	bcc !+
	inc pp_hi
!:
	clc
	adc sc_shown
	bcc !+
	inc pp_hi
!:
	clc
	adc (zp_src),y
	bcc !+
	inc pp_hi
!:
	ldx pp_hi                       // above the screen: parked at 12, in the
	bne park                        // border (under 10 the sprite is freed)
	cmp #12
	bcs !+
park:
	lda #12
!:
	ldx pp_save
	sta sprite_pos_y_lo,x
	lda #0
	sta sprite_dir_x,x
	sta sprite_dir_y,x
	rts
}
part_ver:	.fill max_sprites, 0       // sc_ver at the last part_place
pp_save:	.byte 0
pp_slot:	.byte 0
pp_hi:	.byte 0

// part of sprite X destroyed: black cells; all the cores gone: boom
part_dead: {
	stx pd_x
	lda sprite_var,x
	tay
	lda s_on,y
	beq out
	lda sprite_var2,x
	and #$0f
	clc
	adc slot_base,y
	tay
	lda #0
	sta s_php,y
	lda sprite_var,x
	tax
	stx pd_slot
	jsr ship_draw                   // the part's cells turn black
	jsr part_ptr                    // every core destroyed?
	lda ship_nparts,y
	sta pd_n
	lda slot_base,x
	sta pd_hp
	ldy #0
	lda #0
	sta pd_cores
loop:
	lda (zp_src),y
	and #PART_CORE
	beq next
	inc pd_cores
	ldx pd_hp
	lda s_php,x
	bne out                         // a core still alive
next:
	inc pd_hp
	tya
	clc
	adc #8
	tay
	dec pd_n
	bne loop
	lda pd_cores
	beq out                         // no cores: can't be destroyed
	ldx pd_slot
	jsr ship_destroy
out:
	ldx pd_x
	rts
}
pd_x:	.byte 0
pd_slot:	.byte 0
pd_n:	.byte 0
pd_hp:	.byte 0
pd_cores:	.byte 0

// ship X explodes: explosions down its middle, its parts too, points
ship_destroy: {
	stx sx_slot
	jsr ship_erase
	lda #$50
	jsr add_score
	lda #SFX_EXPLODE
	jsr sfx_play
	ldy s_type,x
	lda ship_rows,y
	sta sx_n
	dec sx_n
	lda s_row,x
	sta sx_r
!:
	lda s_col,x
	clc
	adc #1
	ldy sx_r
	jsr boom
	inc sx_r
	dec sx_n
	bne !-
	ldx #max_sprites-1              // the parts still alive explode
parts:
	lda sprite_state,x
	beq next
	lda sprite_model_id,x
	cmp #MODEL_TURRET
	beq part
	cmp #MODEL_CORE
	bne next
part:
	lda sprite_var,x
	cmp sx_slot
	bne next
	lda sprite_anim_id,x
	cmp #ANIM_DIE
	beq next
	lda sprite_var2,x               // no part_dead for these
	ora #$80
	sta sprite_var2,x
	lda #ANIM_DIE
	jsr model_set_anim
next:
	dex
	bpl parts
	ldx sx_slot
	jsr ship_off
	dec ships_on
	rts
}
sx_slot:	.byte 0
sx_n:	.byte 0
sx_r:	.byte 0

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
