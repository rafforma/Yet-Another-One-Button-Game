/*
	COLOURS: one palette. The game keeps using its own colour numbers
	(yellow, white, red...); every colour written to the VIC goes through
	tm, the 16 entry map. Entries 0-7 are used by hires characters, so
	they must stay 0-7; entry 6 (BG) is the background and border.
	Multicolour: $d022 the dark of the tiles (blue), $d023 their light
	(light blue), colour RAM their own colour.
*/
//                      0  1  2  3  4  5  6  7   8  9 10 11 12 13 14 15
tm:	.byte  0, 1, 2, 3, 4, 5, 0, 7,  8, 9,10,11,12,13,14,15
.var MC_DARK  = 6                   // $d022 (tools/leveldata.py: the same)
.var MC_LIGHT = 14                  // $d023

colours_init: {
	lda tm+BG
	sta $d020
	sta $d021
	lda #MC_DARK
	sta $d022
	lda #MC_LIGHT
	sta $d023
	rts
}
