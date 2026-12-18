/*
	SPRITE BOSSES. A boss is made of up to BS_MAX multicolour sprites
	(tools/make_boss.py -> boss_sprites.bin, at BOSS_SPR) grouped in
	parts. Every sprite is a normal entry of the sprite table (MODEL_BOSS),
	so the bullets hit it as any enemy (bullets_update -> enemy_damage ->
	boss_damage); boss_update places them every frame around the boss's
	origin (bo_x, bo_y: the top left corner).

	A part has its energy and its kind: BP_LIGHT / BP_DARK (polarity: the
	other one does double damage, its bullets are of that colour),
	BP_NEUTRAL (yellow armour) or BP_SHIELD (takes no damage). A part
	whose energy is gone explodes; the boss dies with its last part
	(bp_vital).

	The timeline's boss event (MODEL_BOSS_TL, its x byte: the kind) calls
	boss_start; while the boss lives (boss_on) the timeline waits.
*/
.var BS_MAX     = 8
.var BP_MAX     = 4
.var BP_LIGHT   = 0
.var BP_DARK    = 1
.var BP_NEUTRAL = 2
.var BP_SHIELD  = 3

.label BOSS_SPR   = $b4c0                 // the frames (VIC bank 2)
.label BF0        = (BOSS_SPR-bank)/64    // first frame: from here on multicolour
.label BF_HUB_TL  = BF0+0
.label BF_HUB_TR  = BF0+1
.label BF_HUB_BL  = BF0+2                 // core closed
.label BF_HUB_BR  = BF0+3
.label BF_HUB_OL  = BF0+4                 // core open
.label BF_HUB_OR  = BF0+5
.label BF_PODL_T  = BF0+6
.label BF_PODL_B  = BF0+7
.label BF_PODR_T  = BF0+8
.label BF_PODR_B  = BF0+9

.var BOSS_Y     = 88                    // where it stops: under the HUD
.var BOSS_X     = PLAY_MIN_X+(PF_W*8-96)/2   // the middle (96 pixels wide)

// state
bs_spr:	.fill BS_MAX, $ff               // its sprite ($ff: none / destroyed)
bs_dx:	.fill BS_MAX, 0
bs_dy:	.fill BS_MAX, 0
bs_frm:	.fill BS_MAX, 0
bs_part: .fill BS_MAX, 0
bp_hp:	.fill BP_MAX, 0
bp_kind: .fill BP_MAX, 0
bp_pts:	.fill BP_MAX, 0                 // points (BCD) when destroyed
bo_x:	.byte 0
bo_y:	.byte 0
bo_state: .byte 0                       // the kind's own phases
bo_t:	.byte 0                         // frame counter
bo_ph:	.byte 0                         // swing phase
bo_fire: .byte 0                        // frames to the next shot
bo_turn: .byte 0
bo_die:	.byte 0                         // dying: frames to the next blast
bs_n:	.byte 0
bv_save: .byte 0

/*
	THE SENTINEL (kind 0): a hub on a balance arm, a white pod on the left
	and a red one on the right. The pods fire fans of their colour in
	turn while it swings; with both gone the hub opens: its core changes
	colour every few seconds and shoots aimed bursts and fans.
*/
//                hub TL      TR       BL (core)  BR         pod L top   bottom    pod R top   bottom
st_dx:	.byte      24,        48,       24,        48,         0,          0,        72,         72
st_dy:	.byte       0,         0,       21,        21,         8,         29,         8,         29
st_frm:	.byte BF_HUB_TL, BF_HUB_TR, BF_HUB_BL, BF_HUB_BR, BF_PODL_T, BF_PODL_B, BF_PODR_T, BF_PODR_B
st_part: .byte      3,         3,        2,         2,          0,          0,         1,          1
//                pod L      pod R      core        hub
st_kind: .byte BP_LIGHT,  BP_DARK,  BP_SHIELD, BP_SHIELD
st_hp:	.byte      28,        28,        70,        0
st_pts:	.byte    $50,       $50,       $99,        0

.var ST_ENTER = 0
.var ST_PODS  = 1
.var ST_CORE  = 2
.var ST_DYING = 3
.var CORE_PART = 2

/*
	boss_start: A = kind. C = 1: not now (too few free sprites; the
	timeline tries again next frame).
*/
boss_start: {
	lda boss_on
	beq !+
	clc                             // (one at a time)
	rts
!:
	jsr count_active
	cmp #max_sprites-BS_MAX+1
	bcc !+
	sec                             // wait for the screen to empty a bit
	rts
!:
	ldx #BP_MAX-1
!:
	lda st_kind,x
	sta bp_kind,x
	lda st_hp,x
	sta bp_hp,x
	lda st_pts,x
	sta bp_pts,x
	dex
	bpl !-
	ldy #BS_MAX-1
alloc:
	lda st_dx,y
	sta bs_dx,y
	lda st_dy,y
	sta bs_dy,y
	lda st_frm,y
	sta bs_frm,y
	lda st_part,y
	sta bs_part,y
	sty bv_save
	lda #MODEL_BOSS
	jsr model_alloc
	ldy bv_save
	sta bs_spr,y
	cmp #$ff
	beq next
	tax
	lda bs_part,y
	sta sprite_var,x                // its part (boss_damage)
	lda #ANIM_WALK                  // no spawn sparkle: it can be hit
	jsr model_set_anim
	ldy bv_save
next:
	dey
	bpl alloc
	lda #1
	sta boss_on
	sta boss_hp
	lda #ST_ENTER
	sta bo_state
	lda #BOSS_X
	sta bo_x
	lda #12                         // above the top: in the border
	sta bo_y
	lda #0
	sta bo_t
	sta bo_ph
	sta bo_turn
	lda #60
	sta bo_fire
	lda #SFX_BOSS
	jsr sfx_play
	jsr boss_frames
	jsr boss_place
done:
	clc
	rts
}

/*
	Every frame (main loop): the kind's behaviour, then the sprites.
*/
boss_update: {
	lda boss_on
	bne !+
	rts
!:
	inc bo_t
	lda bo_state
	cmp #ST_ENTER
	bne !+
	inc bo_y                        // comes down to its place
	lda bo_y
	cmp #BOSS_Y
	bcc place
	lda #ST_PODS
	sta bo_state
	jmp place
!:
	cmp #ST_DYING
	bne !+
	jmp boss_dying
!:
	inc bo_ph                       // swing: x = middle + 3/4 sine
	lda bo_state
	cmp #ST_CORE                    // (faster without the pods)
	bne !+
	inc bo_ph
!:
	ldy bo_ph
	lda sine,y
	cmp #$80
	ror
	sta bv_save
	cmp #$80
	ror
	clc
	adc bv_save
	clc
	adc #BOSS_X
	sta bo_x

	lda bo_state
	cmp #ST_PODS
	bne core
	jsr st_pods
	jmp place
core:
	jsr st_core
place:
	jmp boss_place
}

// the pods fire fans of their colour, in turn
st_pods: {
	lda bp_hp                       // both pods gone: the core opens
	ora bp_hp+1
	bne fire
	lda #ST_CORE
	sta bo_state
	lda #BF_HUB_OL
	sta bs_frm+2
	lda #BF_HUB_OR
	sta bs_frm+3
	jsr boss_frames
	lda #BP_LIGHT
	sta bp_kind+CORE_PART
	lda #0
	sta bo_t
	lda #40
	sta bo_fire
	lda #SFX_BOSS
	jmp sfx_play
fire:
	dec bo_fire
	bne done
	lda boss_rate
	sta bo_fire
	lda bo_turn
	eor #1
	sta bo_turn
	tay
	lda bp_hp,y                     // that pod is gone: the other one
	bne !+
	tya
	eor #1
	tay
!:
	sty es_pol                      // pod 0 light, pod 1 dark
	lda pod_x,y
	clc
	adc bo_x
	sta ea_x
	lda bo_y
	clc
	adc #46
	sta ea_y
	jsr fan3_xy
done:
	rts
}
pod_x:	.byte 10, 82

// the core: changes colour every 160 frames (blinks yellow before), aimed
// bursts, a fan every 4th shot; faster under half energy
st_core: {
	lda bo_t
	cmp #160
	bcc !+
	lda #0
	sta bo_t
	lda bp_kind+CORE_PART
	eor #1
	sta bp_kind+CORE_PART
!:
	dec bo_fire
	bne done
	lda bp_hp+CORE_PART
	cmp #35
	lda boss_rate
	bcs !+
	lsr
!:
	lsr
	sta bo_fire
	lda bp_kind+CORE_PART
	sta es_pol
	lda bo_x
	clc
	adc #45
	sta ea_x
	lda bo_y
	clc
	adc #40
	sta ea_y
	inc bo_turn
	lda bo_turn
	and #3
	bne aim
	jmp fan5_xy
aim:
	jmp aim_xy
done:
	rts
}

/*
	The sprites: positions and colours (a colour for each part: its
	polarity, yellow for the armour; the core blinks before it changes).
*/
boss_place: {
	ldx #BP_MAX-1
!:
	lda bp_kind,x
	cmp #BP_NEUTRAL
	bcs yellow
	cpx #CORE_PART
	bne pol
	ldy bo_t
	cpy #136
	bcc pol
	tay
	lda bo_t
	and #4
	bne yellow
	tya
pol:
	jsr pol_colour
	jmp col
yellow:
	lda tm+7
col:
	sta bp_col,x
	dex
	bpl !-

	ldy #BS_MAX-1
next:
	ldx bs_spr,y
	bmi skip
	lda bo_x
	clc
	adc bs_dx,y
	sta sprite_pos_x_lo,x
	lda bo_y
	clc
	adc bs_dy,y
	sta sprite_pos_y_lo,x
	lda bs_part,y
	tax
	lda bp_col,x
	ldx bs_spr,y
	sta sprite_color,x
skip:
	dey
	bpl next
	rts
}
bp_col:	.fill BP_MAX, 0

// the frames (bs_frm) into the sprites: when they change
boss_frames: {
	ldy #BS_MAX-1
!:
	ldx bs_spr,y
	bmi skip
	lda bs_frm,y
	sta sprite_cur_frame,x
	sta sprite_first_frame,x
	sta sprite_last_frame,x
	sta sprite_image_id,x
skip:
	dey
	bpl !-
	rts
}

/*
	bullets_update: does the bullet (bu_py: its y, bu_l / bu_r: its x
	extent) hit the boss? C = 1: yes, X = the sprite. The box of the whole
	boss first (BO_W x BO_H), then its sprites.
*/
.var BO_W = 96
.var BO_H = 50
boss_hit: {
	lda bu_py                       // y - bo_y < BO_H
	sec
	sbc bo_y
	cmp #BO_H
	bcs no
	lda bo_x                        // bo_x < r and bo_x + BO_W > l
	cmp bu_r
	bcs no
	adc #BO_W
	cmp bu_l
	bcc no
	beq no
	ldy #BS_MAX-1
next:
	ldx bs_spr,y
	bmi skip
	lda bu_py
	sec
	sbc sprite_pos_y_lo,x
	cmp #21
	bcs skip
	lda sprite_pos_x_lo,x
	cmp bu_r
	bcs skip
	adc #24
	cmp bu_l
	bcc skip
	beq skip
	sec
	rts
skip:
	dey
	bpl next
no:
	clc
	rts
}

/*
	A bullet hit boss sprite X (enemy_damage). Keeps X.
*/
boss_damage: {
	stx bv_save
	ldy sprite_var,x                // its part
	lda bp_kind,y
	cmp #BP_SHIELD
	bne !+
	lda #SFX_CLINK                  // armour: nothing
	jmp sfx_play
!:
	lda dmg
	sta ed_dmg
	lda bp_kind,y
	cmp #BP_NEUTRAL
	bcs !+
	cmp pol
	beq !+
	asl ed_dmg                      // the other polarity: double
!:
	lda bp_hp,y
	sec
	sbc ed_dmg
	beq kill
	bcc kill
	sta bp_hp,y
	sty bd_part                     // the whole part flashes
	ldy #BS_MAX-1
!:
	lda bs_part,y
	cmp bd_part
	bne nf
	ldx bs_spr,y
	bmi nf
	lda #2
	sta sprite_flash,x
nf:
	dey
	bpl !-
	ldx bv_save
	lda #SFX_CLINK
	jmp sfx_play
kill:
	lda #0
	sta bp_hp,y
	jsr part_explode
	ldx bv_save
	rts
}
bd_part: .byte 0

// Y = part: its sprites explode, its points
part_explode: {
	sty bd_part
	lda bp_pts,y
	jsr add_score
	lda #SFX_EXPLODE
	jsr sfx_play
	ldy #BS_MAX-1
next:
	lda bs_part,y
	cmp bd_part
	bne skip
	ldx bs_spr,y
	bmi skip
	lda #$ff
	sta bs_spr,y
	sty pe_y
	lda #ANIM_DIE
	jsr model_set_anim
	ldy pe_y
skip:
	dey
	bpl next
	lda bd_part                     // the core: the boss is done
	cmp #CORE_PART
	bne !+
	lda #ST_DYING
	sta bo_state
	lda #1
	sta bo_die
!:
	rts
}
pe_y:	.byte 0

// the rest blows up a piece at a time, then the timeline goes on
boss_dying: {
	dec bo_die
	bne wait
	lda #10
	sta bo_die
	ldy #BS_MAX-1                   // the next sprite left
!:
	ldx bs_spr,y
	bpl blast
	dey
	bpl !-
	lda #0                          // all gone
	sta boss_on
	sta boss_hp
	lda #SFX_BOSS_DIE
	jsr sfx_play
	lda #$99
	jmp add_score
blast:
	lda #$ff
	sta bs_spr,y
	lda #SFX_EXPLODE
	jsr sfx_play
	lda #ANIM_DIE
	jmp model_set_anim
wait:
	jmp boss_place
}
