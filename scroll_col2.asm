// the colour shift, rows COL_SPLIT+1..24 (scroll_move.asm: shift_colours),
// and the backdrop phases: in the main code
.var COL_SPLIT = 22                     // rows 0..COL_SPLIT at $c000 (shift_colours)
shift_colours2: {
	.for (var r=COL_SPLIT+1;r<=24;r++) {
		colRow(r, mod(r,2)==1 ? ct0 : ct1, 1, mod(r,2)==1 ? ct1 : ct0, r==24)
	}
	rts
}
ct0:	.fill PF_TILES, 0
ct1:	.fill PF_TILES, 0
#import "patterns.asm"
