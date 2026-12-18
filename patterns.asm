/*
	THE BACKDROP'S PATTERNS (chars.asm: the backdrop; tools/leveldata.py:
	pat_p0, pat_b0, pat_h, pat_spd, pat_uni, section_pat). Here, in the
	room after the scroll copy (scroll_move.asm): bg_phase; its tables and
	the patterns' routines are in chars.asm.
*/
// the patterns for the fine scroll of this frame (d011f). The empty
// cells' (8 x 8; bg_p2: CH_BG, bg_bbh for the bullets over the backdrop)
// at bg_y: shifted down k = bg_y - yfine (mod 8), byte j = row (j - k) & 7
// = bg_p2 + j + 8 - k. The holes' (16 x 16; bg_q0 / bg_q1, left and right
// characters: CH_BGH + quarter) at bg_y2: k = 8 * bg_par + bg_y2 - yfine
// (mod 16), row j of quarter (h, c) = bg_qc + 8 * h + j + 16 - k.
// bg_k, bg_k2: the phases and the versions (bg_bseq, bg_hseq); bg_ver
// counts the changes (stars.asm)
bg_phase: {
	lda d011f
	and #7
	sta bg_t
	lda bg_y
	sec
	sbc bg_t
	and #7
	ora bg_bseq
	cmp bg_k
	bne !+
	jmp holes
!:
	sta bg_k
	and #7
	eor #7                          // 8 - k = (7 - k) + 1
	tax
	.for (var j=0;j<8;j++) {
		lda bg_p2+j+1,x
		sta CHARSET+CH_BG*8+j
		sta CHARSET+CH_BG*8+8+j
		sta CHARSET+CH_BG*8+16+j
		sta CHARSET+CH_BG*8+24+j
		lda bg_bh2+j+1,x              // as the holes would show it
		sta bg_bbh+j
	}
	inc bg_ver
holes:
	lda bg_par
	asl
	asl
	asl
	clc
	adc bg_y2
	sec
	sbc bg_t
	and #15
	ora bg_hseq
	cmp bg_k2
	bne !+
	rts
!:
	sta bg_k2
	and #15
	eor #15                         // 16 - k = (15 - k) + 1
	tax
	.for (var h=0;h<2;h++) {
		.for (var j=0;j<8;j++) {
			lda bg_q0+8*h+j+1,x
			sta CHARSET+(CH_BGH+2*h)*8+j
			lda bg_q1+8*h+j+1,x
			sta CHARSET+(CH_BGH+2*h+1)*8+j
		}
	}
	inc bg_ver
	rts
}
