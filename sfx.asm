/*
	SOUND EFFECTS (SID, no music: all three voices are for effects)

	voice 1: player shots
	voice 2: explosions, hits
	voice 3: pickups, enemy shots, jingles

	An effect: waveform + ADSR + start frequency + frequency change per
	frame + length in frames. It can chain to a next effect (jingles).
	A new effect replaces the one playing on its voice only if its
	priority is the same or higher.

	sfx_update runs in the raster IRQ once per frame.
*/
.var SID = $d400

.function note(hz) {
	.return round(hz * 17.0284)       // PAL clock / 2^24
}

.var sfx_list = List()
// voice 0-2, priority, waveform ($11 tri, $21 saw, $41 pulse, $81 noise),
// attack/decay, sustain/release, pulse width hi, start freq, freq change
// per frame (signed), length in frames, next effect (-1 = none)
.macro sfxDef(voice, prio, wave, ad, sr, pw, freq, delta, len, next) {
	.byte voice*7, prio, wave, ad, sr, pw
	.byte <freq, >freq
	.byte <(delta & $ffff), >(delta & $ffff)
	.byte len
	.byte next & $ff
}

.var SFX_SHOOT     = 0
.var SFX_CLINK     = 1
.var SFX_EXPLODE   = 2
.var SFX_HIT       = 3
.var SFX_ESHOT     = 4
.var SFX_POWER     = 5
.var SFX_LIFE      = 6
.var SFX_TAP       = 7
.var SFX_START     = 8
.var SFX_BOSS      = 9
.var SFX_BOSS_DIE  = 10
.var SFX_CLEAR     = 11              // 11-14: jingle
.var SFX_GAMEOVER  = 15              // 15-18: jingle
.var SFX_PDOWN     = 19
.var SFX_LASER     = 20
.var SFX_NONE      = -1

sfx_table:
	// sustain is always 0: the decay shapes the sound. This also keeps the
	// SID "ADSR bug" from leaving a note stuck on (it would stick at silence).
	//      v  pri wave  AD   SR   pw  freq           delta  len next
	sfxDef(0,  1, $41, $04, $00, $08, $2400,         -$0400, 5, SFX_NONE)     // SHOOT: zap
	sfxDef(1,  1, $11, $03, $00, $00, note(1760),        0,  3, SFX_NONE)     // CLINK: armour
	sfxDef(1,  2, $81, $0a, $00, $00, $1800,         -$00c0, 12, SFX_NONE)    // EXPLODE
	sfxDef(1,  5, $81, $0b, $00, $00, $0c00,         -$0020, 30, SFX_NONE)    // HIT: lose a life
	sfxDef(2,  1, $21, $04, $00, $00, $1c00,         -$0180, 4, SFX_NONE)     // ESHOT
	sfxDef(2,  3, $11, $08, $00, $00, note(523),      $0300, 14, SFX_NONE)    // POWER: rising
	sfxDef(2,  3, $41, $09, $00, $06, note(392),      $0180, 24, SFX_NONE)    // LIFE: long rise
	sfxDef(2,  1, $11, $03, $00, $00, note(1046),        0,  3, SFX_NONE)     // TAP: menu blip
	sfxDef(2,  2, $11, $06, $00, $00, note(523),      $0500, 10, SFX_NONE)    // START
	sfxDef(2,  4, $21, $2a, $00, $00, note(110),      $0010, 50, SFX_NONE)    // BOSS: warning
	sfxDef(1,  6, $81, $0c, $00, $00, $2000,         -$0040, 60, SFX_NONE)    // BOSS_DIE
	// stage clear: C E G C
	sfxDef(2,  4, $41, $06, $00, $08, note(523),         0,  7, SFX_CLEAR+1)
	sfxDef(2,  4, $41, $06, $00, $08, note(659),         0,  7, SFX_CLEAR+2)
	sfxDef(2,  4, $41, $06, $00, $08, note(784),         0,  7, SFX_CLEAR+3)
	sfxDef(2,  4, $41, $0a, $00, $08, note(1046),        0, 30, SFX_NONE)
	// game over: G E C, low C
	sfxDef(2,  6, $21, $07, $00, $00, note(392),         0, 12, SFX_GAMEOVER+1)
	sfxDef(2,  6, $21, $07, $00, $00, note(330),         0, 12, SFX_GAMEOVER+2)
	sfxDef(2,  6, $21, $07, $00, $00, note(262),         0, 12, SFX_GAMEOVER+3)
	sfxDef(2,  6, $21, $0b, $00, $00, note(131),     -$0004, 50, SFX_NONE)
	sfxDef(2,  3, $21, $08, $00, $00, note(523),     -$0200, 16, SFX_NONE)    // PDOWN: falling
	sfxDef(2,  5, $81, $0b, $00, $00, $3800,         -$0060, 36, SFX_NONE)    // LASER: hiss
.var SFX_SIZE = 12

sfx_init: {
	ldx #$18
	lda #0
!:
	sta SID,x
	dex
	bpl !-
	sta sv_timer
	sta sv_timer+1
	sta sv_timer+2
	lda #$0f                        // full volume, no filter
	sta SID+$18
	rts
}

// A = effect. Keeps X and Y. Safe to call from the main loop.
sfx_play: {
	php
	sei
	stx sp_x
	sty sp_y
	jsr sfx_start
	ldx sp_x
	ldy sp_y
	plp
	rts
}
sp_x:	.byte 0
sp_y:	.byte 0

// A = effect; called with interrupts off (or from the IRQ)
sfx_start: {
	tax
	lda sfx_lo,x
	sta sfx_ptr
	lda sfx_hi,x
	sta sfx_ptr+1
	ldy #0
	jsr rd                          // voice offset 0/7/14
	sta sv_reg
	ldx #0                          // voice index 0/1/2 from 0/7/14
	cmp #7
	bcc gotv
	inx
	cmp #14
	bcc gotv
	inx
gotv:
	jsr rd                          // priority
	sta sv_newprio
	lda sv_timer,x
	beq free
	lda sv_newprio
	cmp sv_prio,x
	bcs free
	rts                             // a more important effect is playing
free:
	lda sv_newprio
	sta sv_prio,x
	jsr rd
	sta sv_wave,x
	ldy sv_reg
	lda #$08                        // test bit: reset oscillator, gate off
	sta SID+4,y
	ldy #3
	jsr rd                          // AD
	ldy sv_reg
	sta SID+5,y
	ldy #4
	jsr rd                          // SR
	ldy sv_reg
	sta SID+6,y
	ldy #5
	jsr rd                          // pulse width hi
	ldy sv_reg
	sta SID+3,y
	ldy #6
	jsr rd
	sta sv_flo,x
	jsr rd
	sta sv_fhi,x
	jsr rd
	sta sv_dlo,x
	jsr rd
	sta sv_dhi,x
	jsr rd
	sta sv_timer,x
	jsr rd
	sta sv_next,x
	ldy sv_reg
	lda sv_flo,x
	sta SID+0,y
	lda sv_fhi,x
	sta SID+1,y
	lda sv_wave,x
	ora #1                          // gate on
	sta SID+4,y
	rts
// read byte Y of the current effect, Y++
rd:
	lda sfx_ptr:$ffff,y
	iny
	rts
}
sv_reg:	.byte 0
sv_newprio:	.byte 0

// once per frame, from the raster IRQ
sfx_update: {
	ldx #2
next:
	lda sv_timer,x
	beq skip
	lda voice_reg,x
	tay
	dec sv_timer,x
	bne slide
	lda sv_wave,x                   // end: release
	sta SID+4,y
	lda sv_next,x
	cmp #$ff
	beq skip
	stx su_x
	jsr sfx_start                   // chained effect (jingles)
	ldx su_x
	jmp skip
slide:
	lda sv_flo,x
	clc
	adc sv_dlo,x
	sta sv_flo,x
	sta SID+0,y
	lda sv_fhi,x
	adc sv_dhi,x
	sta sv_fhi,x
	sta SID+1,y
skip:
	dex
	bpl next
	rts
}
su_x:	.byte 0
voice_reg:	.byte 0,7,14

.var SFX_COUNT = 21
sfx_lo:	.fill SFX_COUNT, <(sfx_table + i*SFX_SIZE)
sfx_hi:	.fill SFX_COUNT, >(sfx_table + i*SFX_SIZE)

sv_timer:	.byte 0,0,0
sv_prio:	.byte 0,0,0
sv_wave:	.byte 0,0,0
sv_flo:	.byte 0,0,0
sv_fhi:	.byte 0,0,0
sv_dlo:	.byte 0,0,0
sv_dhi:	.byte 0,0,0
sv_next:	.byte 0,0,0
