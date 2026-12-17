/*
	COLOUR THEMES. The game keeps using its own colour numbers (yellow,
	white, red...); every colour written to the VIC goes through tm, the
	16 entry map of the current theme. Entries 0-7 are used by hires
	characters, so they must stay 0-7; entry 6 (BG) is the background and
	border, 12 / 15 are the multicolour $d022 / $d023, sprites may use any.
	Chosen on the title screen with a tap.
*/
.var NUM_THEMES = 4
//                      0  1  2  3  4  5  6  7   8  9 10 11 12 13 14 15
themes:
	.byte  0, 1, 2, 3, 4, 5, 6, 7,  8, 9,10,11,12,13,14,15  // CLASSIC: blue / yellow
	.byte  0, 1, 5, 5, 5, 5, 0, 5,  8, 9,10,11, 5,13,14,13  // PHOSPHOR: black / green
	.byte  0, 1, 4, 4, 4, 3, 0, 3,  8, 9,10,11, 6,13,14,14  // NEON: black / cyan, purple
	.byte  0, 1, 2, 7, 2, 7, 9, 7,  8, 9,10,11, 8,13,15,10  // SUNSET: brown / orange
// $d022, the dark of the multicolour: tiles, the backdrop, the rims of the
// enemy bullets; not black where the background is black
theme_dim:	.byte 0, 11, 6, 0
.encoding "screencode_upper"
theme_names:	// 12 characters each, centred
	.text "  CLASSIC   "
	.text "  PHOSPHOR  "
	.text "    NEON    "
	.text "   SUNSET   "

tm:	.fill 16, i                     // current map
theme_idx:	// test flag :theme=N picks the starting theme
	.byte cmdLineVars.containsKey("theme") ? cmdLineVars.get("theme").asNumber() : 0

// A = theme number: load its map and set background and multicolours
set_theme: {
	sta theme_idx
	asl
	asl
	asl
	asl
	tax
	ldy #0
!:
	lda themes,x
	sta tm,y
	inx
	iny
	cpy #16
	bne !-
	lda tm+BG
	sta $d020
	sta $d021
	ldx theme_idx                   // multicolour: the dark (tiles, the
	lda theme_dim,x                 // backdrop, rims of the enemy bullets)
	sta $d022
	lda tm+3                        // the tiles' colour (in a software sprite)
	sta $d023
	rts
}

next_theme: {
	ldx theme_idx
	inx
	cpx #NUM_THEMES
	bcc !+
	ldx #0
!:
	txa
	jmp set_theme
}

// theme name on the title screen, row 18
draw_theme_name: {
	lda theme_idx
	asl
	asl
	sta dt_t
	asl
	clc
	adc dt_t                        // * 12
	tax
	ldy #0
!:
	lda theme_names,x
	sta SCREEN+18*40+14,y
	lda tm+7
	sta $d800+18*40+14,y
	inx
	iny
	cpy #12
	bne !-
	rts
}
dt_t:	.byte 0
