/*
	HALL OF FAME
	top 5 per mode, 3 letter names, arcade style.

	Name entry with one button:
	  HOLD = letters scroll A..Z   TAP = confirm the letter
*/
.var HOF_N      = 5
.var HOF_ROW0   = 9                  // first row of the table
.var NAME_ROW   = 12
.var NAME_COL   = 18
.var HOLD_SCROLL = 15                // frames before the letters start scrolling
.var SCROLL_RATE = 7                 // frames per letter while holding

.encoding "screencode_upper"
// index = mode*5 + rank
hof_names:
	.text "C64SIDVICCIAPLA"          // endless
	.text "C64SIDVICCIAPLA"          // levels
.var LOWHOF = cmdLineVars.containsKey("lowhof")     // test builds: easy to enter
hof_hi:
	.if (LOWHOF) .fill 10, 0
	else .byte $03,$02,$01,$01,$00, $03,$02,$01,$01,$00
hof_lo:
	.if (LOWHOF) .byte $05,$04,$03,$02,$01, $05,$04,$03,$02,$01
	else .byte $00,$00,$50,$00,$50, $00,$00,$50,$00,$50
hof_name_off:
	.fill HOF_N*2, i*3

hof_title_txt:
	scrText(3,14,7,"HALL OF FAME")
	.word $ffff
hof_endless_txt:
	scrText(5,16,1,"ENDLESS")
	.word $ffff
hof_levels_txt:
	scrText(5,17,1,"LEVELS")
	.word $ffff
hof_press_txt:
	scrText(21,14,15,"PRESS BUTTON")
	.word $ffff
entry_txt:
	scrText(3,14,7,"HALL OF FAME")
	scrText(6,15,1,"YOUR NAME")
	scrText(17,14,15,"HOLD: CHOOSE")
	scrText(18,14,15,"TAP:  OK")
	.word $ffff

// A = mode -> X = mode*5
hof_base: {
	sta hb_t
	asl
	asl
	clc
	adc hb_t
	tax
	rts
}
hb_t:	.byte 0

// rank of the current score in game_mode's table: A = 0..4, or 5 if not in
find_rank: {
	lda game_mode
	jsr hof_base
	ldy #0
next:
	lda score
	cmp hof_hi,x
	bcc lower
	bne found
	lda score+1
	cmp hof_lo,x
	beq lower
	bcs found
lower:
	inx
	iny
	cpy #HOF_N
	bne next
found:
	tya
	rts
}

// put the score and name_buf at rank hr of game_mode's table
hof_insert: {
	lda game_mode
	jsr hof_base
	stx hi_base
	txa                             // X = last entry of this mode
	clc
	adc #HOF_N-1
	tax
	lda hr
	clc
	adc hi_base
	sta hi_dest
shift:
	cpx hi_dest
	beq put
	lda hof_hi-1,x                  // entry[x] = entry[x-1]
	sta hof_hi,x
	lda hof_lo-1,x
	sta hof_lo,x
	ldy hof_name_off,x
	lda hof_names-3,y
	sta hof_names,y
	lda hof_names-2,y
	sta hof_names+1,y
	lda hof_names-1,y
	sta hof_names+2,y
	dex
	jmp shift
put:
	lda score
	sta hof_hi,x
	lda score+1
	sta hof_lo,x
	ldy hof_name_off,x
	lda name_buf
	sta hof_names,y
	lda name_buf+1
	sta hof_names+1,y
	lda name_buf+2
	sta hof_names+2,y
	rts
}
hi_base:	.byte 0
hi_dest:	.byte 0

// clear the playfield between the walls (keeps walls and HUD)
clear_field: {
	ldx #24
!:
	lda scr_lo,x
	sta zp_scr
	lda scr_hi,x
	sta zp_scr+1
	ldy #COL_RIGHT
	lda #32
!loop:
	sta (zp_scr),y
	dey
	cpy #COL_LEFT
	bcs !loop-
	dex
	bpl !-
	rts
}

// 4 BCD digits (A = high byte, X = low byte) at (zp_scr),Y, colour pc
put_bcd4: {
	sta pb_h
	stx pb_l
	lda pb_h
	jsr hi_nib
	lda pb_h
	jsr lo_nib
	lda pb_l
	jsr hi_nib
	lda pb_l
	jmp lo_nib
hi_nib:
	lsr
	lsr
	lsr
	lsr
lo_nib:
	and #$0f
	ora #$30
	sta (zp_scr),y
	lda pc
	sta (zp_col),y
	iny
	rts
}
pb_h:	.byte 0
pb_l:	.byte 0
pc:	.byte 1

/*
	Show the table of mode hm. hh = rank to flash ($ff none).
	hto = frames before giving up (0 = wait for the button).
	Returns carry set if the button was pressed.
*/
show_hof: {
	jsr clear_field
	print(hof_title_txt)
	lda hm
	bne lv
	print(hof_endless_txt)
	jmp rows
lv:
	print(hof_levels_txt)
rows:
	lda hto
	bne !+
	print(hof_press_txt)
!:
	jsr draw_rows
	jsr wait_release
loop:
	jsr vblank
	jsr stars_update
	inc sh_frame
	jsr draw_rows
	jsr getjoy
	lda joy
	and #$10
	bne pressed
	lda hto
	beq loop
	dec hto
	bne loop
	clc
	rts
pressed:
	jsr wait_release
	sec
	rts
}
hm:	.byte 0
hh:	.byte $ff
hto:	.byte 0
sh_frame:	.byte 0

draw_rows: {
	lda #0
	sta dr_r
next:
	lda dr_r                        // row = HOF_ROW0 + 2*rank
	asl
	clc
	adc #HOF_ROW0
	setRow()
	lda dr_r                        // colour: new entry flashes,
	cmp hh                          // #1 in yellow, the rest white
	bne normal
	jsr flash_col
	jmp setc
normal:
	lda #1
	ldx dr_r
	bne setc
	lda #7
setc:
	sta pc
	ldy #14                         // "1."
	lda dr_r
	clc
	adc #$31
	sta (zp_scr),y
	lda pc
	sta (zp_col),y
	iny
	lda #$2e
	sta (zp_scr),y
	lda pc
	sta (zp_col),y
	lda hm                          // name
	jsr hof_base
	txa
	clc
	adc dr_r
	sta dr_i
	tax
	lda hof_name_off,x
	tax
	ldy #17
	.for (var k=0;k<3;k++) {
		lda hof_names+k,x
		sta (zp_scr),y
		lda pc
		sta (zp_col),y
		iny
	}
	ldx dr_i                        // score
	lda hof_hi,x
	pha
	lda hof_lo,x
	tax
	pla
	ldy #22
	jsr put_bcd4
	inc dr_r
	lda dr_r
	cmp #HOF_N
	beq done
	jmp next
done:
	rts
}
dr_r:	.byte 0
dr_i:	.byte 0

/*
	Name entry for rank hr. Result in name_buf.
*/
name_entry: {
	jsr clear_field
	print(entry_txt)
	lda #<(SCREEN+9*40+18)          // the score
	sta zp_scr
	sta zp_col
	lda #>(SCREEN+9*40+18)
	sta zp_scr+1
	clc
	adc #COL_DELTA
	sta zp_col+1
	lda #7
	sta pc
	ldy #0
	lda score
	ldx score+1
	jsr put_bcd4

	lda #1                          // "A.."
	sta name_buf
	lda #$2e
	sta name_buf+1
	sta name_buf+2
	lda #0
	sta ne_pos
	sta ne_hold
	jsr wait_release
loop:
	jsr vblank
	jsr stars_update
	inc sh_frame
	jsr draw_name
	jsr getjoy
	lda joy
	and #$10
	beq released
	inc ne_hold                     // holding: scroll the letter
	lda ne_hold
	cmp #HOLD_SCROLL
	bcc loop
	sec
	sbc #HOLD_SCROLL
!:
	cmp #SCROLL_RATE                // (hold-15) mod 7 == 0 ?
	bcc !+
	sbc #SCROLL_RATE
	jmp !-
!:
	cmp #0
	bne loop
	lda ne_hold
	cmp #250
	bcc !+
	lda #HOLD_SCROLL                // keep counting while held for long
	sta ne_hold
!:
	ldx ne_pos
	inc name_buf,x
	lda name_buf,x
	cmp #27
	bcc !+
	lda #1
	sta name_buf,x
!:
	lda #SFX_TAP
	jsr sfx_play
	jmp loop
released:
	lda ne_hold
	beq loop
	cmp #HOLD_SCROLL
	lda #0
	sta ne_hold
	bcs loop                        // it was a hold: just stop scrolling
	lda #SFX_START                  // a tap: confirm the letter
	jsr sfx_play
	inc ne_pos
	ldx ne_pos
	cpx #3
	beq done
	lda #1
	sta name_buf,x
	jmp loop
done:
	jsr draw_name
	ldx #25
	jmp wait_frames
}
ne_pos:	.byte 0
ne_hold:	.byte 0
name_buf:	.byte 1,1,1

draw_name: {
	ldx #0
next:
	lda name_buf,x
	sta SCREEN+NAME_ROW*40+NAME_COL,x
	lda #32                         // cursor under the current letter
	cpx ne_pos
	bne !+
	lda #$1e                        // up arrow
!:
	sta SCREEN+(NAME_ROW+1)*40+NAME_COL,x
	lda #1
	cpx ne_pos
	bne !+
	jsr flash_col
!:
	sta $d800+NAME_ROW*40+NAME_COL,x
	lda #7
	sta $d800+(NAME_ROW+1)*40+NAME_COL,x
	inx
	cpx #3
	bne next
	rts
}

// A = yellow or white, alternating every 8 frames
flash_col: {
	lda sh_frame
	and #8
	beq !+
	lda #7
	rts
!:
	lda #1
	rts
}

// title screen attract: both tables, carry set if interrupted
attract: {
	lda #0
	sta hm
	lda #$ff
	sta hh
	lda #250
	sta hto
	jsr show_hof
	bcs out
	lda #1
	sta hm
	lda #250
	sta hto
	jsr show_hof
out:
	rts
}
