/*
	MODELS: every object in the game (player, bullets, enemies, pickups, boss)
	is a "model". Each model has one modelDef per animation (spawn/die/walk)
	and a callback that runs every frame with X = sprite id.
*/

// sprite frames: hires data copied to bank+$800 -> pointer 32 onwards.
// Order must match tools/make_sprites.py
.var SPR_BASE   = 32
.var F_SHIP0    = SPR_BASE+0
.var F_SHIP1    = SPR_BASE+1
.var F_CAP0     = SPR_BASE+2
.var F_CAP3     = SPR_BASE+5
.var F_HEART    = SPR_BASE+6
.var F_SKULL0   = SPR_BASE+7
.var F_SKULL1   = SPR_BASE+8
.var F_BAT0     = SPR_BASE+9
.var F_BAT1     = SPR_BASE+10
.var F_BEETLE0  = SPR_BASE+11
.var F_BEETLE1  = SPR_BASE+12
.var F_EYE0     = SPR_BASE+13
.var F_EYE1     = SPR_BASE+14
.var F_EXPL0    = SPR_BASE+15
.var F_EXPL4    = SPR_BASE+19
.var F_SPARK0   = SPR_BASE+20
.var F_SPARK2   = SPR_BASE+22
.var F_TURRET0  = SPR_BASE+23        // big ships: turret (2 frames), core (2)
.var F_CORE0    = SPR_BASE+25
.var F_PDOWN0   = SPR_BASE+27
.var F_PDOWN1   = SPR_BASE+28
.var F_HUD_L    = SPR_BASE+29        // "Lives" + 1 digit, drawn by hud_update
.var F_HUD_R    = SPR_BASE+30        // "Score" + 4 digits
.var F_HUD_C    = SPR_BASE+31        // "Level" + 2 digits
.var C_HUD      = 7

// colours: everything yellow line-art on blue
.var C_SPR      = 7
.var C_SPARK    = 1
.var C_HEART    = 10
.var C_PDOWN    = 8                  // orange: avoid it!

// hordes: wave patterns (wave_pat)
.var WAVE_SNAKE = 0                 // narrow snake
.var WAVE_WIDE  = 1                 // slow snake across the whole playfield
.var WAVE_LOOP  = 2                 // loops on the way down
.var WAVE_RIPPLE = 3                // a row that sways
.var WAVE_DIVE  = 4                 // fast snake
.var WAVE_Y0    = 30               // paths start above the screen
.var GROUND     = 213            // y where enemies and pickups land
.var PLAYER_Y   = 222
.var PLAY_MIN_X = COL_LEFT*8+24  // inside of the walls (sprite x)
.var PLAY_MAX_X = (COL_RIGHT+1)*8 // for 24 pixel wide objects

/*
	model definitions: modelDef(type, first frame, last frame (exclusive),
	frame delay, callback, colour). first == last -> single static frame.
*/
.macro modelDef(model_type,first_frame,last_frame,fps,callback,color) {
	.byte model_type
	.byte first_frame
	.byte last_frame
	.byte fps
	.byte <callback
	.byte >callback
	.byte color
	.byte 0
}

game_sprite_state_table_lo:
	.byte <game_sprite_anim_spawn,<game_sprite_anim_die,<game_sprite_anim_walk
game_sprite_state_table_hi:
	.byte >game_sprite_anim_spawn,>game_sprite_anim_die,>game_sprite_anim_walk

game_sprite_anim_spawn:
	modelDef(TYPE_PLAYER, F_SHIP0,   F_SHIP0,     1, cb_none,  C_SPR)    // PLAYER
	modelDef(TYPE_ENEMY,  F_SPARK0,  F_SPARK2+1,  4, cb_enemy, C_SPARK)  // SKULL
	modelDef(TYPE_COIN,   F_CAP0,    F_CAP0,      1, cb_item,  C_SPR)    // POWER
	modelDef(TYPE_COIN,   F_HEART,   F_HEART,     1, cb_item,  C_HEART)  // HEART
	modelDef(TYPE_ENEMY,  F_SPARK0,  F_SPARK2+1,  4, cb_enemy, C_SPARK)  // BAT
	modelDef(TYPE_ENEMY,  F_SPARK0,  F_SPARK2+1,  4, cb_enemy, C_SPARK)  // BEETLE
	modelDef(TYPE_ENEMY,  F_SPARK0,  F_SPARK2+1,  4, cb_enemy, C_SPARK)  // EYE
	modelDef(TYPE_ENEMY,  F_SPARK0,  F_SPARK2+1,  6, cb_none,  C_SPARK)  // BOSS (char boss: timeline marker only)
	modelDef(TYPE_ENEMY,  F_SPARK0,  F_SPARK2+1,  4, cb_enemy, C_SPARK)  // SWOOP L
	modelDef(TYPE_ENEMY,  F_SPARK0,  F_SPARK2+1,  4, cb_enemy, C_SPARK)  // SWOOP R
	modelDef(TYPE_ENEMY,  F_TURRET0, F_TURRET0,   1, cb_none,  C_SPR)    // TURRET (big ships)
	modelDef(TYPE_COIN,   F_PDOWN0,  F_PDOWN0,    1, cb_item,  C_PDOWN)  // POWER DOWN
	modelDef(TYPE_HUD,    F_HUD_L,   F_HUD_L,     1, cb_none,  C_HUD)    // HUD LIVES
	modelDef(TYPE_HUD,    F_HUD_R,   F_HUD_R,     1, cb_none,  C_HUD)    // HUD SCORE
	modelDef(TYPE_HUD,    F_HUD_C,   F_HUD_C,     1, cb_none,  C_HUD)    // HUD LEVEL
	modelDef(TYPE_ENEMY,  F_CORE0,   F_CORE0,     1, cb_none,  C_SPR)    // CORE (big ships)
	modelDef(TYPE_ENEMY,  BF0,       BF0,         1, cb_none,  C_SPR)    // BOSS (sprite bosses: boss.asm)

game_sprite_anim_die:
	modelDef(TYPE_PLAYER, F_SHIP0,   F_SHIP0,     1, cb_none,  C_SPR)
	modelDef(TYPE_ENEMY,  F_EXPL0,   F_EXPL4+1,   3, cb_enemy, C_SPR)
	modelDef(TYPE_COIN,   F_SPARK0,  F_SPARK2+1,  3, cb_item,  C_SPARK)
	modelDef(TYPE_COIN,   F_SPARK0,  F_SPARK2+1,  3, cb_item,  C_HEART)
	modelDef(TYPE_ENEMY,  F_EXPL0,   F_EXPL4+1,   3, cb_enemy, C_SPR)
	modelDef(TYPE_ENEMY,  F_EXPL0,   F_EXPL4+1,   3, cb_enemy, C_SPR)
	modelDef(TYPE_ENEMY,  F_EXPL0,   F_EXPL4+1,   3, cb_enemy, C_SPR)
	modelDef(TYPE_ENEMY,  F_EXPL0,   F_EXPL4+1,   5, cb_none,  C_SPR)
	modelDef(TYPE_ENEMY,  F_EXPL0,   F_EXPL4+1,   3, cb_enemy, C_SPR)
	modelDef(TYPE_ENEMY,  F_EXPL0,   F_EXPL4+1,   3, cb_enemy, C_SPR)
	modelDef(TYPE_ENEMY,  F_EXPL0,   F_EXPL4+1,   4, cb_none,  C_SPR)
	modelDef(TYPE_COIN,   F_SPARK0,  F_SPARK2+1,  3, cb_item,  C_PDOWN)
	modelDef(TYPE_HUD,    F_HUD_L,   F_HUD_L,     1, cb_none,  C_HUD)
	modelDef(TYPE_HUD,    F_HUD_R,   F_HUD_R,     1, cb_none,  C_HUD)
	modelDef(TYPE_HUD,    F_HUD_C,   F_HUD_C,     1, cb_none,  C_HUD)
	modelDef(TYPE_ENEMY,  F_EXPL0,   F_EXPL4+1,   4, cb_none,  C_SPR)
	modelDef(TYPE_ENEMY,  F_EXPL0,   F_EXPL4+1,   4, cb_none,  C_SPR)

game_sprite_anim_walk:
	modelDef(TYPE_PLAYER, F_SHIP0,   F_SHIP1+1,   3, cb_none,  C_SPR)
	modelDef(TYPE_ENEMY,  F_SKULL0,  F_SKULL1+1, 10, cb_enemy, C_SPR)
	modelDef(TYPE_COIN,   F_CAP0,    F_CAP3+1,    5, cb_item,  C_SPR)
	modelDef(TYPE_COIN,   F_HEART,   F_HEART,     1, cb_item,  C_HEART)
	modelDef(TYPE_ENEMY,  F_BAT0,    F_BAT1+1,    6, cb_enemy, C_SPR)
	modelDef(TYPE_ENEMY,  F_BEETLE0, F_BEETLE1+1, 8, cb_enemy, C_SPR)
	modelDef(TYPE_ENEMY,  F_EYE0,    F_EYE1+1,    8, cb_enemy, C_SPR)
	modelDef(TYPE_ENEMY,  F_SKULL0,  F_SKULL0,    1, cb_none,  C_SPR)    // (boss marker)
	modelDef(TYPE_ENEMY,  F_BAT0,    F_BAT1+1,    5, cb_enemy, C_SPR)    // SWOOP L
	modelDef(TYPE_ENEMY,  F_BAT0,    F_BAT1+1,    5, cb_enemy, C_SPR)    // SWOOP R
	modelDef(TYPE_ENEMY,  F_TURRET0, F_TURRET0+2, 6, cb_none,  C_SPR)    // TURRET
	modelDef(TYPE_COIN,   F_PDOWN0,  F_PDOWN1+1,  8, cb_item,  C_PDOWN)
	modelDef(TYPE_HUD,    F_HUD_L,   F_HUD_L,     1, cb_none,  C_HUD)
	modelDef(TYPE_HUD,    F_HUD_R,   F_HUD_R,     1, cb_none,  C_HUD)
	modelDef(TYPE_HUD,    F_HUD_C,   F_HUD_C,     1, cb_none,  C_HUD)
	modelDef(TYPE_ENEMY,  F_CORE0,   F_CORE0+2,   8, cb_none,  C_SPR)    // CORE
	modelDef(TYPE_ENEMY,  BF0,       BF0,         1, cb_none,  C_SPR)    // BOSS

//                PLY SKL POW HRT BAT BTL EYE BOS SWL SWR TUR PDN HUD HUD HUD COR BSP
model_hp:       // (turrets and cores: hp from the ship's part table; boss: its parts)
	.byte          0,  1,  0,  0,  1,  3,  2,  1,  2,  2,  1,  0,  0,  0,  0,  1,  1
model_points:   // BCD
	.byte          0,  1,  0,  0,  2,  3,  3,  0,  4,  4,$10,  0,  0,  0,  0,$30,  0

/*
	CALLBACKS
*/
cb_none: {
	rts
}

// Falling enemies: skull (straight), bat (zig-zag), beetle (slow, armoured),
// eye (stops, shoots three times, then drops).
cb_enemy: {
	lda sprite_anim_id,x
	cmp #ANIM_WALK
	beq walk
	lda #0                          // spawning / exploding: stand still
	sta sprite_dir_x,x
	sta sprite_dir_y,x
	rts
walk:
	lda sprite_wp,x                 // in a horde: the wave path
	beq !+
	jmp wave
!:
	lda sprite_model_id,x
	cmp #MODEL_BAT
	beq bat
	cmp #MODEL_BEETLE
	beq beetle
	cmp #MODEL_EYE
	bne !+
	jmp eye
!:
	cmp #MODEL_SWOOP_L
	beq swoop
	cmp #MODEL_SWOOP_R
	beq swoop
	lda skull_vy                    // skull
	sta sprite_dir_y,x
	jmp ground
beetle:
	lda slow_vy
	sta sprite_dir_y,x
	lda sprite_var,x                // one fan of 3 halfway down
	bne !+
	lda sprite_pos_y_lo,x
	cmp #110
	bcc !+
	inc sprite_var,x
	jsr enemy_fan3
!:
	jmp ground

bat:
	lda slow_vy
	sta sprite_dir_y,x
	lda sprite_dir_x,x
	bne !+
	lda #2
	sta sprite_dir_x,x
!:
	inc sprite_var,x                // reverse every 16 frames
	lda sprite_var,x
	and #15
	bne !+
	lda #0
	sec
	sbc sprite_dir_x,x
	sta sprite_dir_x,x
!:
	lda sprite_pos_x_lo,x           // bounce on the walls
	cmp #PLAY_MIN_X+2
	bcs !+
	lda #2
	sta sprite_dir_x,x
!:
	lda sprite_pos_x_lo,x
	cmp #PLAY_MAX_X-2
	bcc !+
	lda #-2
	sta sprite_dir_x,x
!:
	jmp ground

// swoopers follow swoop_path: segments of (frames, dx, dy, fire);
// the right one mirrors dx. sprite_var = segment*4, var2 = frames left
swoop:
	lda sprite_var2,x
	bne sw_run
	ldy sprite_var,x
	lda swoop_path,y
	bne !+
	jmp ground                      // end: keep going (out at the bottom)
!:
	sta sprite_var2,x
	lda swoop_path+1,y
	sta sw_dx
	lda sprite_model_id,x
	cmp #MODEL_SWOOP_R
	bne !+
	lda #0
	sec
	sbc sw_dx
	sta sw_dx
!:
	lda sw_dx
	sta sprite_dir_x,x
	lda swoop_path+2,y
	sta sprite_dir_y,x
	lda swoop_path+3,y              // 1 straight, 2 aimed, 3 fan of 3
	beq !+
	jsr enemy_fire
!:
	lda sprite_var,x
	clc
	adc #4
	sta sprite_var,x
sw_run:
	dec sprite_var2,x
	jmp ground

eye:
	lda sprite_var2,x               // phase: 0 descend, 1-3 shooting, 4 drop
	beq eye_descend
	cmp #4
	bcs eye_drop
	lda #0
	sta sprite_dir_y,x
	dec sprite_var,x
	bne ground
	lda eye_rate
	sta sprite_var,x
	inc sprite_var2,x
	lda sprite_var2,x               // aimed, fan of 5, aimed
	cmp #3
	bne !+
	jsr enemy_fan5
	jmp ground
!:
	jsr enemy_aim
	jmp ground
eye_descend:
	lda #2
	sta sprite_dir_y,x
	lda sprite_pos_y_lo,x
	cmp #80
	bcc ground
	lda #1
	sta sprite_var2,x
	lda #25
	sta sprite_var,x
	jmp ground
eye_drop:
	lda #2
	sta sprite_dir_y,x
	jmp ground


ground:
	lda sprite_pol,x                // colour of its polarity
	jsr pol_colour
	sta sprite_color,x
	lda sprite_pos_y_lo,x           // arcade: enemies leave at the bottom
	cmp #250
	bcc touch
	lda #4
	sta sprite_state,x
	rts
touch:
	ldy #2
	lda #20
	jsr touch_player
	bcc done
	jmp player_hit
done:
	rts

/*
	HORDES: a wave path, as in the old coin-ops. x = centre + A sin(phase),
	y = a straight descent (8.8) + B cos(phase) (B: loops). The pattern
	(wave_pat, 8 bytes) also says where in the phase to shoot.
	sprite_wp = pattern*8 + 1, sprite_var = phase.
*/
wave:
	lda #0
	sta sprite_dir_x,x
	sta sprite_dir_y,x
	ldy sprite_wp,x
	dey
	sty wv_p
	lda sprite_wyh,x                // first frame: the descent starts so
	bne go                          // that the path begins at y = WAVE_Y0
	lda wave_pat+4,y
	sta wv_sh
	lda sprite_var,x
	jsr wave_cos
	sta wv_t
	lda #WAVE_Y0
	sec
	sbc wv_t
	sta sprite_wyh,x
	lda #0
	sta sprite_wyl,x
	ldy wv_p
go:
	lda sprite_var,x                // phase on
	sta wv_old
	clc
	adc wave_pat+0,y
	sta sprite_var,x
	lda sprite_wyl,x                // descent
	clc
	adc wave_pat+2,y
	sta sprite_wyl,x
	lda sprite_wyh,x
	adc wave_pat+3,y
	sta sprite_wyh,x
	bcs out                         // past the bottom
	lda wave_pat+4,y                // y: + B cos(phase)
	sta wv_sh
	lda sprite_var,x
	jsr wave_cos
	clc
	adc sprite_wyh,x
	cmp #250
	bcs out
	sta sprite_pos_y_lo,x
	ldy wv_p                        // x: centre + A sin(phase)
	lda wave_pat+1,y
	sta wv_sh
	lda sprite_var,x
	jsr wave_sin
	clc
	adc sprite_wx,x
	sta sprite_pos_x_lo,x
	ldy wv_p                        // shoot when the phase passes the point
	lda wave_pat+5,y
	sec
	sbc wv_old
	cmp wave_pat+0,y                // (point - old) < step: passed now
	bcs wv_g
	jsr rand8
	ldy wv_p
	cmp wave_pat+7,y
	bcs wv_g
	lda sprite_pos_y_lo,x           // not from the bottom of the screen
	cmp #180
	bcs wv_g
	lda wave_pat+6,y
	jsr enemy_fire
	jmp ground
out:
	lda #250
	sta sprite_pos_y_lo,x
wv_g:
	jmp ground
}

/*
	ENEMY FIRE. The *_xy routines shoot from (ea_x, ea_y) with polarity
	es_pol, so that the turrets of the big ships can use them too; the
	enemy_* ones take the position and polarity of sprite X. All keep X.
*/
enemy_origin: {
	lda sprite_pol,x
	sta es_pol
	lda sprite_pos_x_lo,x
	clc
	adc #10
	sta ea_x
	lda sprite_pos_y_lo,x
	clc
	adc #20
	sta ea_y
	rts
}
enemy_shoot: {
	jsr enemy_origin
	jmp shoot_down
}
enemy_aim: {
	jsr enemy_origin
	jmp aim_xy
}
enemy_fan3: {
	jsr enemy_origin
	jmp fan3_xy
}
enemy_fan5: {
	jsr enemy_origin
	jmp fan5_xy
}
// A = fire code: 1 straight, 2 aimed, 3 fan of 3
enemy_fire: {
	cmp #2
	bne !+
	jmp enemy_aim
!:
	cmp #3
	bne !+
	jmp enemy_fan3
!:
	jmp enemy_shoot
}

shoot_down: {
	lda #0
	sta es_vl
	sta es_vh
}
shoot_xy: {
	lda ea_x
	ldy ea_y
	jmp spawn_ebullet
}

/*
	AIMED SHOT: bullets fall 4 pixels a frame, so the x speed is
	4 * dx / dy pixels a frame (8.8), dx clamped to dy (45 degrees).
	q = |dx| * 256 / dy by shift and subtract, speed = q * 4.
*/
aim_xy: {
	ldy playerid
	lda sprite_pos_y_lo,y           // dy = ship y - origin y
	sec
	sbc ea_y
	bcc straight                    // ship above
	cmp #8
	bcs !+
straight:
	jmp shoot_down                  // too close: straight down
!:
	sta ea_dy
	lda sprite_pos_x_lo,y           // dx = (ship x + 8) - origin x
	clc
	adc #8
	sec
	sbc ea_x
	sta ea_neg                      // sign in bit 7
	bpl !+
	eor #$ff
	clc
	adc #1
!:
	cmp ea_dy                       // at most 45 degrees
	bcc !+
	lda ea_dy
	sec
	sbc #1
!:
	sta ea_rem
	lda #0
	sta ea_q
	ldy #8
div:
	asl ea_q
	asl ea_rem
	bcs sub
	lda ea_rem
	cmp ea_dy
	bcc next
sub:
	lda ea_rem
	sec
	sbc ea_dy
	sta ea_rem
	inc ea_q
next:
	dey
	bne div
	lda ea_q                        // speed = q * 4 (8.8)
	asl
	sta es_vl
	lda #0
	rol
	sta es_vh
	asl es_vl
	rol es_vh
	lda ea_neg
	bpl !+
	lda #0                          // negative: 0 - speed
	sec
	sbc es_vl
	sta es_vl
	lda #0
	sbc es_vh
	sta es_vh
!:
	jmp shoot_xy
}
ea_x:	.byte 0
ea_y:	.byte 0
ea_dy:	.byte 0
ea_neg:	.byte 0
ea_rem:	.byte 0
ea_q:	.byte 0

// fans: n bullets with the x speeds of the table (8.8)
fan3_xy: {
	ldy #0
	lda #3
	jmp fan_xy
}
fan5_xy: {
	ldy #3
	lda #5
	jmp fan_xy
}
fan_xy: {
	sta ef_n
	sty ef_i
loop:
	ldy ef_i
	lda fan_vl,y
	sta es_vl
	lda fan_vh,y
	sta es_vh
	jsr shoot_xy
	inc ef_i
	dec ef_n
	bne loop
	rts
}
ef_n:	.byte 0
ef_i:	.byte 0
.var FAN = List().add(-256, 0, 256, -384, -192, 0, 192, 384)   // 3, then 5
fan_vl:	.fill FAN.size(), <FAN.get(i)
fan_vh:	.fill FAN.size(), >FAN.get(i)

// A = phase -> A = sine of the phase >> wv_sh ($ff: 0). Signed.
wave_cos: {
	clc
	adc #64
}
wave_sin: {
	ldy wv_sh
	bmi zero
	tay
	lda sine,y
	ldy wv_sh
	beq out
!:
	cmp #$80                        // arithmetic shift right
	ror
	dey
	bne !-
out:
	rts
zero:
	lda #0
	rts
}
wv_p:	.byte 0
wv_sh:	.byte 0
wv_t:	.byte 0
wv_old:	.byte 0
sprite_wp:	.fill max_sprites+1, 0   // pattern*8+1 (0: no wave)
sprite_wx:	.fill max_sprites+1, 0   // centre x
sprite_wyl:	.fill max_sprites+1, 0   // descent, 8.8 (0: not started)
sprite_wyh:	.fill max_sprites+1, 0
sine:	.fill 256, round(52*sin(toRadians(i*360/256))) & $ff

/*
	Wave patterns: phase step, x amplitude (shift of 52: 0 = 52, 1 = 26,
	2 = 13, $ff none), descent 8.8 (lo, hi), y amplitude (same as x: loops),
	phase where it shoots, fire (1 straight, 2 aimed, 3 fan), chance /256.
*/
wave_pat:
	.byte 3, 1,   0, 1, $ff,  64, 2,  70
	.byte 2, 0, 192, 0, $ff, 192, 1,  90
	.byte 4, 1,  32, 1,   1, 128, 2,  80
	.byte 4, 2, 128, 0, $ff,  64, 1,  45
	.byte 5, 1, 192, 1, $ff,   0, 1,  40

sw_dx:	.byte 0
swoop_path:     // frames, dx, dy, fire (1 straight, 2 aimed, 3 fan)
	.byte 20,  0, 2, 0
	.byte 16,  1, 2, 2
	.byte 24,  2, 1, 0
	.byte 16,  1, 0, 3
	.byte 10,  0, 1, 0
	.byte 1, -1, 2, 2
	.byte 0

// power capsule (+1 power, +5 points) and heart (+1 life, max 5) fall
// off the bottom; the power-down lands and stays a while
cb_item: {
	lda sprite_anim_id,x
	cmp #ANIM_DIE
	bne !+
	lda #0
	sta sprite_dir_y,x
	rts
!:
	lda #1
	sta sprite_dir_y,x
	lda sprite_pos_y_lo,x
	cmp #250                        // under the bottom border: gone
	bcc touch
	lda #4                          // free the slot
	sta sprite_state,x
	rts
land:
	lda sprite_pos_y_lo,x
	cmp #GROUND
	bcc touch
	lda #GROUND
	sta sprite_pos_y_lo,x
	lda #0
	sta sprite_dir_y,x
	sta sprite_frame_delay,x        // landed: animation stops (the capsule
	lda sprite_first_frame,x        // shine would look like still falling)
	sta sprite_cur_frame,x
	dec sprite_timeout,x
	bne touch
	lda #ANIM_DIE
	jmp model_set_anim
touch:
	ldy #7
	lda #16
	jsr touch_player
	bcc done
	lda sprite_model_id,x
	cmp #MODEL_HEART
	beq heart
	cmp #MODEL_PDOWN
	bne !+
	jsr power_down
	jmp gone
!:
	lda #$05
	jsr add_score
	jsr power_up
	jmp gone
heart:
	lda lives
	cmp #5
	bcs gone
	inc lives
	lda #SFX_LIFE
	jsr sfx_play
gone:
	lda #ANIM_DIE
	jmp model_set_anim
done:
	rts
}

/*
	X = object, A = right edge offset, Y = left edge offset.
	Carry set when the object overlaps the player's ship horizontally.
*/
touch_player: {
	sty tp_left
	pha
	ldy playerid                    // vertical overlap first
	lda sprite_pos_y_lo,x
	sec
	sbc sprite_pos_y_lo,y
	bcs !+
	eor #$ff
	adc #1
!:
	cmp #14
	bcc ok_y
	pla
	clc
	rts
ok_y:
	pla
	clc
	adc sprite_pos_x_lo,x
	ldy playerid
	cmp sprite_pos_x_lo,y
	bcc no
	lda sprite_pos_x_lo,y
	clc
	adc #14
	sec
	sbc tp_left
	cmp sprite_pos_x_lo,x
	bcc no
	sec
	rts
no:
	clc
	rts
}
tp_left:
	.byte 0

// A = model, X = object whose position is used. Keeps X.
spawn_item: {
	stx si_save
	pha
	lda sprite_pos_x_lo,x
	sta si_x
	lda sprite_pos_y_lo,x
	sta si_y
	pla
	jmp spawn_item_xy.go
}
// A = model at si_x, si_y. Keeps X.
spawn_item_xy: {
	stx si_save
go:
	jsr model_alloc
	cmp #$ff
	beq out
	tax
	lda si_x
	sta sprite_pos_x_lo,x
	lda si_y
	sta sprite_pos_y_lo,x
	lda #150                        // seconds on the ground before vanishing
	sta sprite_timeout,x
out:
	ldx si_save
	rts
}
si_save:	.byte 0
si_x:		.byte 0
si_y:		.byte 0

// A = BCD points
add_score: {
	sed
	clc
	adc score+1
	sta score+1
	lda score
	adc #0
	sta score
	cld
	rts
}

/*
	A bullet hit enemy X. Keeps X.
*/
enemy_damage: {
	lda sprite_model_id,x           // a sprite boss: its part takes it
	cmp #MODEL_BOSS
	bne !+
	jmp boss_damage
!:
	lda dmg                         // other polarity: double damage
	sta ed_dmg
	lda sprite_pol,x
	cmp pol
	beq !+
	asl ed_dmg
!:
	lda sprite_hp,x
	sec
	sbc ed_dmg
	beq kill
	bcc kill
	sta sprite_hp,x
	lda #4                          // armour: flash white
	sta sprite_flash,x
	lda #SFX_CLINK
	jmp sfx_play
kill:
	jsr chain_kill
	ldy sprite_model_id,x
	lda model_points,y
	jsr add_score
	lda #SFX_EXPLODE
	jsr sfx_play
	lda #ANIM_DIE
	jsr model_set_anim

	dec heart_ctr                   // drops: a heart every 30 kills,
	bne coin                        // a power capsule every 7
	lda #30
	sta heart_ctr
	lda lives
	cmp #5
	bcs coin
	lda #MODEL_HEART
	jmp spawn_item
coin:
	dec coin_ctr
	bne done
	lda #7
	sta coin_ctr
	dec pdown_ctr                   // every 3rd capsule is a power-down
	bne !+
	lda #3
	sta pdown_ctr
	lda #MODEL_PDOWN
	jmp spawn_item
!:
	lda #MODEL_POWER
	jmp spawn_item
done:
	rts


}
ed_save:	.byte 0
ed_dmg:	.byte 0
dmg:	.byte 1                         // damage of the bullet that hit



/*
	Player touched an enemy or an enemy bullet: lose a life, blow up every
	normal enemy and remove enemy bullets. The boss survives.
*/
.const INVULN_TIME = 75
player_hit: {
.if (cmdLineVars.containsKey("god")) {  // test flag :god=1: invulnerable
	rts
}
	lda invuln                      // just hit: invulnerable for a while
	beq !+
	rts
!:
	lda #INVULN_TIME
	sta invuln
	stx hit_savex
	lda #SFX_HIT
	jsr sfx_play
	lda #10
	sta hit_flash
	dec lives
	bne !+
	lda #1
	sta gameover
!:
	lsr power                       // lose half of the power
	jsr ebullets_clear
	ldx #0
next:
	lda sprite_state,x
	beq skip
	lda sprite_type,x
	cmp #TYPE_ENEMY
	bne skip
	lda sprite_model_id,x
	cmp #MODEL_BOSS_TL
	beq skip
	cmp #MODEL_BOSS                 // the sprite boss stays
	beq skip
	cmp #MODEL_TURRET               // the big ships' parts stay
	beq skip
	cmp #MODEL_CORE
	beq skip
	lda sprite_anim_id,x
	cmp #ANIM_DIE
	beq skip
	lda #ANIM_DIE
	jsr model_set_anim
skip:
	inx
	cpx #max_sprites
	bne next
	ldx hit_savex
	rts
}
hit_savex:
	.byte 0
invuln:	.byte 0

/*
	PLAYER (arcade prototype): the joystick moves in 8 directions, the gun
	fires on its own, the button switches the polarity (light / dark).
	Bullets of the ship's own polarity are absorbed, the others kill.
*/
.var PLAY_MIN_Y = 120
.var SHIP_SPEED = 2
update_player: {
	ldy playerid
	lda #0
	sta sprite_dir_x,y
	sta sprite_dir_y,y
	lda joy                         // bits: 0 up 1 down 2 left 3 right 4 fire
	lsr
	bcc !+
	pha
	lda sprite_pos_y_lo,y
	cmp #PLAY_MIN_Y+SHIP_SPEED
	bcc no_up
	lda #-SHIP_SPEED
	sta sprite_dir_y,y
no_up:
	pla
!:
	lsr
	bcc !+
	pha
	lda sprite_pos_y_lo,y
	cmp #PLAYER_Y
	bcs no_dn
	lda #SHIP_SPEED
	sta sprite_dir_y,y
no_dn:
	pla
!:
	lsr
	bcc !+
	pha
	lda sprite_pos_x_lo,y
	cmp #PLAY_MIN_X+SHIP_SPEED
	bcc no_l
	lda #-SHIP_SPEED
	sta sprite_dir_x,y
no_l:
	pla
!:
	lsr
	bcc !+
	lda sprite_pos_x_lo,y
	cmp #PLAY_MIN_X+PF_W*8-16
	bcs !+
	lda #SHIP_SPEED
	sta sprite_dir_x,y
!:
	lda pol                         // colour of the polarity
	jsr pol_colour
	ldx invuln                      // invulnerable: blinks
	beq !+
	dec invuln
	txa
	and #4
	beq !+
	lda tm+6                        // background colour: invisible
!:
	sta sprite_color,y

	lda joy                         // button: new press switches polarity
	and #$10
	bne down
	sta fire_down
	jmp autofire
down:
	lda fire_down
	bne autofire
	lda #1
	sta fire_down
	lda pol
	eor #1
	sta pol
	lda #SFX_TAP
	jsr sfx_play

autofire:
	ldx power
	lda pressed_time
	cmp fire_delay,x
	bcc none
	lda #0
	sta pressed_time
	ldx power                       // weapon table: kind and x offsets
	lda weapon_kind,x
	sta fb_kind
	lda weapon_shots,x
	sta ws_n
	lda weapon_first,x
	tax
shot:
	ldy playerid
	lda sprite_pos_x_lo,y
	clc
	adc weapon_dx,x
	jsr fire_bullet
	inx
	dec ws_n
	bne shot
none:
	rts
}
fire_down:	.byte 0

/*
	POLARITY: 0 light, 1 dark. pol = the ship's, sprite_pol = enemies',
	eb_pol (chars.asm) = enemy bullets'.
*/
pol:	.byte 0
sprite_pol:	.fill max_sprites, 0
// A = polarity -> A = colour (X and Y kept)
pol_colour: {
	stx pc_x
	tax
	lda pol_cols,x
	tax
	lda tm,x
	ldx pc_x
	rts
}
pc_x:	.byte 0
pol_cols:	.byte 1, 2                 // light: white, dark: red

/*
	CHAIN: three kills of the same polarity in a row give a bonus that
	grows with every chain (10, 20, ... 90 points); a kill of the other
	polarity starts again.
*/
chain_kill: {
	lda sprite_pol,x
	cmp chain_pol
	beq same
	sta chain_pol
	lda #0
	sta chain_n
same:
	inc chain_n
	lda chain_n
	cmp #3
	bcc out
	lda #0
	sta chain_n
	lda chain_lv
	cmp #9
	bcs !+
	inc chain_lv
!:
	lda chain_lv                    // BCD bonus: chain_lv * 10
	asl
	asl
	asl
	asl
	jsr add_score
	lda #SFX_LIFE
	jsr sfx_play
out:
	rts
}
chain_pol:	.byte $ff
chain_n:	.byte 0
chain_lv:	.byte 0

// a bullet of the ship's polarity was absorbed: every ABSORB_FOR_POWER
// a weapon level
.var ABSORB_FOR_POWER = 12
absorb: {
	lda #1
	jsr add_score
	inc absorbed
	lda absorbed
	cmp #ABSORB_FOR_POWER
	bcc out
	lda #0
	sta absorbed
	jmp power_up
out:
	rts
}
absorbed:	.byte 0

/*
	WEAPONS, one per power level (0..4):
	  0  one small shot          3  two separate shots
	  1  one bigger shot         4  three separate shots
	  2  one large shot (2 damage)
*/
.var MAX_POWER = 4
fire_delay:     // frames between shots
	.byte 11,10,10,9,9
weapon_kind:    // 0 small, 1 medium, 2 large (chars.asm)
	.byte 0,1,2,1,1
weapon_shots:
	.byte 1,1,1,2,3
weapon_first:   // index in weapon_dx
	.byte 0,1,2,3,5
weapon_dx:      // x of each shot, from the ship's x (ship is 16 px wide)
	.byte 7                         // small: centre
	.byte 6                         // medium
	.byte 4                         // large
	.byte 0,12                      // two shots
	.byte -6,6,18                   // three shots (outer ones may hit a wall)
ws_n:	.byte 0

// capsule collected
power_up: {
	lda #SFX_POWER
	jsr sfx_play
	lda power
	cmp #MAX_POWER
	bcs max
	inc power
max:
	rts
}

// power-down capsule collected
power_down: {
	lda #SFX_PDOWN
	jsr sfx_play
	lda power
	beq !+
	dec power
!:
	rts
}

/*
	TIMELINE
*/
// start the timeline for the current mode / level
start_timeline: {
	lda #0
	sta game_time_hi
	sta game_time_lo
	sta time_frac
	sta stage_done
	ldx level_idx
	lda level_table_lo,x
	sta timeline_lo
	lda level_table_hi,x
	sta timeline_hi
	lda timeline_lo
	sta game_idx_lo
	lda timeline_hi
	sta game_idx_hi
	rts
}

/*
	DIFFICULTY: everything depends on the level number (level_n, 0 = level 1).
	From level 16 on it stays at the maximum.
*/
.var MAX_DIFF = 15
set_difficulty: {
	lda level_n
	cmp #MAX_DIFF
	bcc !+
	lda #MAX_DIFF
!:
	tax
	lda diff_speed,x
	sta speed_frac
	lda diff_skull,x
	sta skull_vy
	lda diff_slow,x
	sta slow_vy
	lda diff_eye,x
	sta eye_rate
	lda diff_boss,x
	sta boss_rate
	rts
}
//  level:      1   2   3   4   5   6   7   8   9  10  11  12  13  14  15  16+
diff_speed:     // timeline speed in 1/128: 128 = the pace the levels were written for
	.byte      76, 86, 96,106,116,128,140,152,165,178,192,206,220,234,246,255
diff_skull:     // skull fall speed (pixels per frame)
	.byte       1,  1,  1,  2,  2,  2,  2,  2,  3,  3,  3,  3,  3,  3,  3,  3
diff_slow:      // beetle and bat fall speed
	.byte       1,  1,  1,  1,  1,  1,  1,  1,  1,  2,  2,  2,  2,  2,  2,  2
diff_eye:       // frames between eye shots
	.byte      80, 74, 68, 62, 56, 50, 46, 42, 38, 34, 30, 28, 26, 24, 22, 20
diff_boss:      // boss pace: laser every 2x, an eye every 3x these frames
	.byte      44, 42, 40, 38, 36, 34, 32, 30, 28, 26, 24, 22, 20, 18, 16, 16

skull_vy:	.byte 1
slow_vy:	.byte 1
eye_rate:	.byte 50
boss_rate:	.byte 36
level_n:	.byte 0

// A = sprites in use
count_active: {
	ldx #0
	ldy #0
!:
	lda sprite_state,x
	beq skip
	iny
skip:
	inx
	cpx #max_sprites
	bne !-
	tya
	rts
}

game_put_enemy:{
	lda boss_on                     // boss fight: the timeline waits, the
	beq cont                        // only enemies come out of its eyes
	rts
cont:
	lda game_idx_lo
	sta $04
	lda game_idx_hi
	sta $05

	ldy #1
	lda ($04),y
	cmp #$ff
	bne check
	dey
	lda ($04),y
	cmp #$ff
	bne check

	lda #1                          // end of the level: the next one follows
	sta stage_done                  // (after the boss, if there is one)
	rts

check:
	ldy #1
	lda game_time_hi
	cmp ($04),y
	bcc wait
	bne spawn
	dey
	lda game_time_lo
	cmp ($04),y
	bcs spawn
wait:
	jmp leave

spawn:
	ldy #2
	lda ($04),y
	cmp #MODEL_SECTION0             // map section: scroll it into view
	bcc !+
	sbc #MODEL_SECTION0
	jsr scroll_start
	jmp advance
!:
	cmp #MODEL_BOSS_TL              // the sprite boss (x byte: its kind)
	bne normal
	iny
	lda ($04),y
	jsr boss_start
	bcc !+
	jmp leave                       // not yet: too many sprites around
!:
	jmp advance
normal:
	ldy ff_on                       // fast forward (test): no enemies
	beq !+                          // (A: the model, keep it)
	jmp advance
!:
	jsr model_alloc
	cmp #$ff
	beq leave
	tax
	ldy #3
	lda ($04),y
	sta sprite_pos_x_lo,x
	and #1                          // bit 0 of x: polarity
	sta sprite_pol,x
	iny
	lda #0                          // a horde: y byte = $80 + phase/32 * 16
	sta sprite_wp,x                 // + pattern
	lda ($04),y
	sta sprite_pos_y_lo,x
	bpl advance
	and #$70
	asl
	sta sprite_var,x                // phase
	lda ($04),y
	and #$0f
	asl
	asl
	asl
	ora #1
	sta sprite_wp,x
	lda sprite_pos_x_lo,x
	sta sprite_wx,x
	lda #0
	sta sprite_wyh,x
	lda #WAVE_Y0
	sta sprite_pos_y_lo,x

advance:
	lda game_idx_lo
	clc
	adc #5
	sta game_idx_lo
	lda game_idx_hi
	adc #0
	sta game_idx_hi
	jmp cont

leave:                              // clock: speed_frac/128 ticks per frame
	.for (var k=0;k<2;k++) {
		lda time_frac
		clc
		adc speed_frac
		sta time_frac
		bcc !+
		inc game_time_lo
		bne !+
		inc game_time_hi
	!:
	}
	rts
}

/*
	Test flag :starttime=T (the level editor): the timeline runs at once up
	to tick T, without enemies; the map sections scroll on as they would,
	so the playfield is the one of tick T.
*/
ff_on:	.byte 0
.var FF_T = cmdLineVars.containsKey("starttime") ? cmdLineVars.get("starttime").asNumber() : 0
fast_forward: {
	inc ff_on
loop:
	lda game_time_hi
	cmp #>FF_T
	bcc step
	bne done
	lda game_time_lo
	cmp #<FF_T
	bcs done
step:
	jsr game_put_enemy
	lda stage_done
	bne done
	jsr scroll_update
	lda sc_coarse
	beq loop
	jsr scroll_sync.nowait          // the move, without waiting for the border
	jmp loop
done:
	dec ff_on
	rts
}
game_idx_lo:	.byte 0
game_idx_hi:	.byte 0
game_time_hi:	.byte 0
game_time_lo:	.byte 0
timeline_lo:	.byte 0
timeline_hi:	.byte 0
time_frac:	.byte 0
speed_frac:	.byte 0
level_idx:	.byte 0

boss_hp:	.byte 0
boss_on:	.byte 0                    // (the sprite bosses will set it)
boss_count:	.byte 0
coin_ctr:	.byte 7
pdown_ctr:	.byte 3
power:	.byte 0
heart_ctr:	.byte 30

/*
	HUD: two sprites at the top of the playfield, under the power bar.
	The labels are in the sprite data; the bold digits are drawn here
	(rows 8-14) whenever the score or the lives change.
*/
#import "hud_font.asm"
.var HUD_L_DATA = bank+$800+(F_HUD_L-SPR_BASE)*64+8*3
.var HUD_R_DATA = bank+$800+(F_HUD_R-SPR_BASE)*64+8*3
.var HUD_C_DATA = bank+$800+(F_HUD_C-SPR_BASE)*64+8*3
.var HUD_Y      = 50+16              // char row 2

hud_spawn: {
	lda #MODEL_HUD_L
	jsr model_alloc
	sta hud_ids
	tay
	lda #24+(COL_LEFT+1)*8
	sta sprite_pos_x_lo,y
	lda #HUD_Y
	sta sprite_pos_y_lo,y
	lda #MODEL_HUD_R
	jsr model_alloc
	sta hud_ids+1
	tay
	lda #24+27*8-24
	sta sprite_pos_x_lo,y
	lda #HUD_Y
	sta sprite_pos_y_lo,y
	lda #MODEL_HUD_C
	jsr model_alloc
	sta hud_ids+2
	tay
	lda #(24+(COL_LEFT+1)*8 + 24+27*8-24 + 24)/2-12   // centred between the two
	sta sprite_pos_x_lo,y
	lda #HUD_Y
	sta sprite_pos_y_lo,y
	lda #$ff                        // force a redraw
	sta pw_shown
	sta hud_lives
	sta hud_level
	sta hud_force
	jmp hud_update
}

hud_update: {
	lda tm+C_HUD                    // white over the (yellow) boss
	ldx boss_on
	beq !+
	lda tm+1
!:
	ldx hud_ids
	sta sprite_color,x
	ldx hud_ids+1
	sta sprite_color,x
	ldx hud_ids+2
	sta sprite_color,x
	jsr hud_level_draw
	lda lives
	cmp hud_lives
	beq do_score
	sta hud_lives
	tax
	ldy digit_off,x
	ldx #0
!:
	lda hud_digits,y
	sta HUD_L_DATA,x
	iny
	inx
	inx
	inx
	cpx #21
	bne !-
do_score:
	lda score
	cmp hud_score
	bne draw
	lda score+1
	cmp hud_score+1
	bne draw
	lda hud_force                   // after hud_spawn: draw anyway
	bne draw
	rts
draw:
	lda #0
	sta hud_force
	lda score
	sta hud_score
	lda score+1
	sta hud_score+1
	// digit offsets into hud_digits: d0 d1 d2 d3
	lda score
	lsr
	lsr
	lsr
	lsr
	tax
	lda digit_off,x
	sta hd_o
	lda score
	and #$0f
	tax
	lda digit_off,x
	sta hd_o+1
	lda score+1
	lsr
	lsr
	lsr
	lsr
	tax
	lda digit_off,x
	sta hd_o+2
	lda score+1
	and #$0f
	tax
	lda digit_off,x
	sta hd_o+3
	ldx #0                          // x = row*3
row:
	// glyphs are 5 pixels left-aligned; digit k starts at pixel k*6
	ldy hd_o+1
	lda hud_digits,y
	sta hd_g1
	ldy hd_o+2
	lda hud_digits,y
	sta hd_g2
	ldy hd_o+3
	lda hud_digits,y
	sta hd_g3
	// byte 0 = g0 | g1>>6
	lda hd_g1
	rol
	rol
	rol
	and #$03
	ldy hd_o
	ora hud_digits,y
	sta HUD_R_DATA,x
	// byte 1 = g1<<2 | g2>>4
	lda hd_g2
	lsr
	lsr
	lsr
	lsr
	sta hd_t
	lda hd_g1
	asl
	asl
	ora hd_t
	sta HUD_R_DATA+1,x
	// byte 2 = g2<<4 | g3>>2
	lda hd_g3
	lsr
	lsr
	sta hd_t
	lda hd_g2
	asl
	asl
	asl
	asl
	ora hd_t
	sta HUD_R_DATA+2,x
	inc hd_o
	inc hd_o+1
	inc hd_o+2
	inc hd_o+3
	inx
	inx
	inx
	cpx #21
	bne row
done:
	rts
}
// level number (level_n+1, at most 99) as two centred digits at pixels 6, 12
hud_level_draw: {
	lda level_n
	cmp hud_level
	beq done
	sta hud_level
	clc
	adc #1
	cmp #100
	bcc !+
	lda #99
!:
	ldx #0                          // tens
!:
	cmp #10
	bcc !+
	sbc #10
	inx
	jmp !-
!:
	tay
	lda digit_off,y
	sta hd_o+1
	lda digit_off,x
	sta hd_o
	ldx #0                          // x = row*3
row:
	ldy hd_o
	lda hud_digits,y
	sta hd_g1
	ldy hd_o+1
	lda hud_digits,y
	sta hd_g2
	lda hd_g1                       // byte 0 = g1>>6
	rol
	rol
	rol
	and #$03
	sta HUD_C_DATA,x
	lda hd_g2                       // byte 1 = g1<<2 | g2>>4
	lsr
	lsr
	lsr
	lsr
	sta hd_t
	lda hd_g1
	asl
	asl
	ora hd_t
	sta HUD_C_DATA+1,x
	lda hd_g2                       // byte 2 = g2<<4
	asl
	asl
	asl
	asl
	sta HUD_C_DATA+2,x
	inc hd_o
	inc hd_o+1
	inx
	inx
	inx
	cpx #21
	bne row
done:
	rts
}
hud_level:	.byte $ff

digit_off:	.fill 10, i*7
hd_o:		.fill 4, 0
hd_g1:		.byte 0
hd_g2:		.byte 0
hd_g3:		.byte 0
hd_t:		.byte 0
hud_lives:	.byte $ff
hud_force:	.byte $ff
hud_ids:	.byte 0,0,0
hud_score:	.word 0
