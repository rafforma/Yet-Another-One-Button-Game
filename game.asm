/*
/*
Super Star Path
https://shmups.system11.org/index.php
xeno crisis

int free=0;
char buffer[16];
void init () {
	
	for (int i=0;i<14;i++)
		buffer[i]=i+1;
		
	buffer[15]=-1;
	
	free=0;
	
}

int alloc () {
	int id=free;
	free=bufffer[free];
	
	return id;
}

int release(int k) {
	buffer[k]=free;
	free=k;
}
*/

BasicUpstart2(main)
.var IRQ1LINE        = $0           //IRQ at the top of screen
.var showRasterTime=false
.var showSubTime=false
.var r1=$0314
.var r2=$0315
.var TYPE_BULLET=$1
.var TYPE_ENEMY=$2
.var TYPE_PLAYER=$3
.var TYPE_COIN=$4                   // pickups
.var TYPE_HUD=$5                    // score / lives sprites

// bullets are characters (chars.asm), not models
.var MODEL_PLAYER=0
.var MODEL_SKULL=1
.var MODEL_POWER=2
.var MODEL_HEART=3
.var MODEL_BAT=4
.var MODEL_BEETLE=5
.var MODEL_EYE=6
.var MODEL_BOSS_TL=7                // timeline marker of the character boss
.var MODEL_SWOOP_L=8                // arcade: curved path from the left
.var MODEL_SWOOP_R=9                // and its mirror from the right
.var MODEL_TURRET=10                // turret and core sprites (on the map, later)
.var MODEL_CORE=15
.var MODEL_BOSS=16                // a sprite of a sprite boss (boss.asm)
.var MODEL_SECTION0=24            // timeline markers: 24 + map section
.var MODEL_PDOWN=11
.var MODEL_HUD_L=12
.var MODEL_HUD_R=13
.var MODEL_HUD_C=14

.var ANIM_SPAWN=$00
.var ANIM_DIE=$01
.var ANIM_WALK=$02
.var ANIM_ATTACK=$03
.var ANIM_PAIN=$04


//.var r1=$fffe
//.var r2=$ffff
.var flagpause=false

.var max_sprites=24;
//.var music = LoadSid("../music/Funky_Freak.sid")

//.var cachechar=$e0	
//.var cachechar1=$e8
.var first_sprite_char=50
.var bank =$8000
.var PF_TILES = 6                   // the playfield: super tiles across (4 columns each)
.var PF_W     = PF_TILES*4
.var COL_RIGHT = 27                 // last playfield column: the right edge stays, so
.var COL_LEFT = COL_RIGHT+1-PF_W    // that sprite x stays under 256 (first column)

* = * "Code"	
	
//*=music.location "Music"
//        .fill music.size, music.getData(i)



get_char_in_backdrop:{
	lda cursory
	asl
	tay
///	lda screen_table,y
	lda backdrop_table,y
	sta $02
	///lda screen_table+1,y
	lda backdrop_table+1,y
	sta $03
	
	lda $02
	clc
	adc cursorx
	sta $02
	lda $03
	adc #0
	sta $03
	
	rts
}

clearscreen:{
	ldy #$0
	lda #32
rep:
	sta bank+$400,y
	sta bank,y                      // the second screen (scroll.asm)
	sta bank+$100,y
	sta bank+$200,y
	sta bank+$300,y
	sta bank+$400+$100,y
	sta bank+$400+$200,y
	sta bank+$400+$300,y	
	iny
	bne rep
	rts
}

copyscreen: {
	ldy #$0
	lda bufferid
	bne rep1
rep:
	lda backdrop,y
	sta bank+$400,y
	sta bank+$3000,y
	
	lda backdrop+$100,y
	sta bank+$500,y
	sta bank+$3100,y
	
	lda backdrop+$200,y
	sta bank+$600,y
	sta bank+$3200,y
	
	lda backdrop+$300,y
	sta bank+$700,y
	sta bank+$3300,y
	
	iny
	bne rep
	

	lda #1
	ldy #0
rep1:
	
	sta $D800,y
	sta $D900,y
	sta $DA00,y
	sta $DB00,y
	
	iny
	bne rep1
	rts	

}
lines:
	.byte 0
	
gameover:
	.byte 0
v1:
	.word 0
	
sprupdateflag:
	.byte 0
#import "sfx.asm"
#import "models.asm"
#import "tiles.asm"
#import "levels.asm"
#import "chars.asm"
#import "theme.asm"
#import "scroll.asm"
#import "turrets.asm"
#import "hof.asm"
#import "stars.asm"
#import "boss.asm"

vblank: {

	lda $d011
	bmi vblank
L2: 
	lda $d011
	bpl L2
	rts


}



// Test builds only: java -jar KickAss.jar game.asm :autoplay=1 [:levels=1]
// simulates the button: in every 128 frames a 40 frame hold and a short tap.
.var AUTOPLAY = cmdLineVars.containsKey("autoplay")
.var START_POWER = cmdLineVars.containsKey("startpower") ? cmdLineVars.get("startpower").asNumber() : 0
getjoy: {
.if (AUTOPLAY) {
	inc autoc
	lda autoc
	and #127
	cmp #40
	bcc on
	cmp #64
	bcc off
	cmp #69
	bcc on
off:
	lda #0
	jmp !+
on:
	lda #$10
!:
	sta joy
	lda autoc                       // arcade: sweep left and right
	bne !+
	inc autoc2
!:
	lda autoc2
	and #1
	tax
	lda auto_dir,x
	ora joy
	sta joy
	rts
autoc:
	.byte 0
autoc2:
	.byte 0
auto_dir:
	.byte 4, 8
}
	lda     #$FF
	sta     $DC00
	lda     $DC00
	eor     #$FF
	and     #$1f
	sta     joy
	lda     #$7f                    // keyboard column 7: SPACE (also port 1 fire)
	sta     $DC00
	lda     $DC01
	and     #$10
	bne     !+
	lda     joy
	ora     #$10
	sta     joy
!:
	lda     #$FF
	sta     $DC00
	rts
}

initraster:  {
	sei
			
	/*lda #<brkirq
	ldy #>brkirq
	sta $fffa
	sty $fffb
*/
	lda #<irq1	
	sta r1
	lda #>irq1	
	sta r2
	
	lda #$7f
	sta $dc0d
	sta $dd0d

	lda #$01                    //Raster interrupt on
	sta $d01a	
	sta $d01a
	
	lda d011f                   //fine scroll of this frame, raster bit 8 = 0
	sta $d011
	
	lda #IRQ1LINE               //Line where next IRQ happens
	sta $d012
	
	lda $dc0d                   //Acknowledge IRQ (to be sure)
	lda $dc0d //;ack any pending timer irq
	lda $dd0d //;at cia #2 too
	
	/*lda #$35
	sta $01 //;turn off kern_A_l
	*/
	cli
	rts

}
.macro retirq() {
	
	
	asl $d019
	jsr bg_late                     // IRQ1's exit: the holes of the tiles

	loadregs()
	//rti
	jmp $ea81
 }
 
 savea:
 .byte 0
 savex:
 .byte 0
 savey:
 .byte 0

 .macro saveregs() {
	
	/*php		
	pha        
	txa
	pha        
	tya
	pha        */
	
 }
 
 .macro loadregs () {
	
	
	
	/*pla
	tay        
	pla
	tax        
	pla        
	plp*/

 }
brkirq:
	rti
	
irq1: {

	saveregs()
	lda d011v                       // the fine scroll for this frame
	sta d011f
	jsr bg_tick                     // the backdrop moves (before the playfield)
	inc bg_due                      // and the tiles' holes, at the exit (bg_late)
	jsr sfx_update
		
		
	lda sprupdateflag               //New sprites?
	bne !+
	jmp hw_draw_sprite.redraw       // late main loop: the last frame's again
!:
	
	inc pressed_time
	
	jmp hw_draw_sprite
	
irq1_nonewsprites: 
irq1_d015value: 
	
	
		
	retirq()

	
}
.macro drawsprite(hwid,swid) {
	lda sprite_w_list+swid
	tax
	lda sprite_w_pos_y_lo,x
	sta $d000+2*hwid+1
	lda sprite_w_pos_x_lo,x
	sta $d000+2*hwid
	
	//lda #swid
	lda sprite_w_image_id,x
ptr:	sta $87F8+hwid                  // (scr_flip: the screen shown)
	cmp #BF0                        // the bosses' frames: multicolour
	lda $d01c
	bcc hi
	ora #(1<<hwid)
	bcs mc
hi:	and #($ff^(1<<hwid))
mc:	sta $d01c
	lda sprite_w_color,x
	sta $d027+hwid
}
/*.macro putsprite(_x,_y) {
	jsr sprite_alloc
	tay
	lda #_x
	sta sprite_pos_x_lo,y
	lda #_y
	sta sprite_pos_y_lo,y
	
}*/
main: {
	lda #$36                        // no BASIC: RAM at $a000-$bfff
	sta $01
	lda tm+BG
	sta 53280
	sta 53281
	jsr init_charset
	jsr sfx_init
	
	lda $dd02
	ora #3
	sta $dd02                       // CIA#2 lines set to OUTPUT
	lda $dd00
	and #%11111100
	ora #1                          // VIC bank 2: $8000-$bfff
	sta $dd00 

	lda #$13
	sta $d011
	
	
	lda #0
	sta $D027
	sta $d015
	
	jsr initraster

title:
	jsr title_screen
	jsr game_reset

mainloop:
	lda sprupdateflag
	bne mainloop
	
	lda gameover
	beq not_over
	jsr game_over_screen
	jmp title
not_over:
	lda stage_done                  // waves finished: the next level follows
	beq play                        // straight away, but not while a boss lives
	lda boss_hp                     // nor while the map scrolls (its characters
	bne play                        // change)
	lda sc_on
	bne play
	jsr next_stage
play:
	jsr bb_update                   // the bullets over the backdrop (early:
	                                // the backdrop moved in IRQ1)
	jsr hud_update

	lda hit_flash                   // red border flash after losing a life
	beq noflash
	dec hit_flash
	lda #2
	sta $d020
	jmp flashdone
noflash:
	lda tm+BG
	sta $d020
flashdone:
	
	jsr model_update
	jsr sprite_update	
	jsr sprite_sort
	jsr calc_raster
		
	inc sprupdateflag 					
	jsr getjoy	
	jsr update_player
	
	jsr bullets_update
	jsr ebullets_update
	jsr turrets_update               // the map's turrets
	jsr scroll_update
	jsr draw_power
	jsr scroll_sync                 // playfield: the move in the lower border
	jsr pf_copy_step                // the hidden screen, a few rows a frame
	jsr stars_update                // the starfield
	jsr boss_update                 // the sprite boss (its sprites for the next frame)
	
.if (flagpause) {
	lda pause
	bne *+5
}
	jsr game_put_enemy
	jmp mainloop
}

/*
	TITLE SCREEN: hold = play.
	After a while without input the hall of fame is shown.
*/
.var ATTRACT_FRAMES = 400
.var HOLD_START = 25                // frames held to start the game
title_screen: {
	jsr scroll_reset
redraw:
	lda #0
	sta $d015
	lda tm+BG
	sta $d020
	jsr clearscreen                 // (no backdrop on the title)
	jsr draw_walls
	print(title_txt)
	showHi(0,bank+$0400+22*40+22)
	
	jsr wait_release
	lda #0
	sta idle
	sta idle+1
	sta t_hold
loop:
	jsr vblank
	inc idle                        // blink "HOLD TO PLAY"
	lda idle
	and #16
	beq !+
	lda tm+1
	jmp blink
!:
	lda tm+3
blink:
	.for (var k=0;k<12;k++) sta $d800+15*40+14+k
	lda idle
	bne !+
	inc idle+1
!:
	lda idle+1                      // nobody playing: show the hall of fame
	cmp #>ATTRACT_FRAMES
	bcc !+
	lda idle
	cmp #<ATTRACT_FRAMES
	bcc !+
	jsr attract
	jmp redraw
!:
	jsr getjoy
	lda joy
	and #$10
	beq released
	inc t_hold                      // holding: start after HOLD_START
	lda t_hold
	cmp #HOLD_START
	bne to_loop
	lda #SFX_START
	jsr sfx_play
	jmp wait_release
released:
	lda t_hold
	beq to_loop
	lda #0                          // a tap: nothing, hold to play
	sta t_hold
	jmp loop
to_loop:
	jmp loop
}
t_hold:	.byte 0

/*
	NEW GAME
*/
game_reset: {
	jsr scroll_reset_play              // 24 rows while playing
	lda #0
	sta $d015
	lda #START_POWER
	sta power
	lda tm+BG
	sta $d020
	jsr clearscreen
	jsr bullets_reset
	jsr bg_init
	
	lda #0
	sta sprite_count
	sta bucketIdx
	sta score
	sta score+1
	sta gameover
	sta sprite_first_free
	sta hit_flash
	sta stage_done
	sta boss_hp
	sta boss_on
	sta nspawn
	sta nspawn+1
	lda #3
	sta lives
	lda #0
	sta boss_count
	.if (cmdLineVars.containsKey("startlevel")) {   // test flag: start at level N (the editor)
		lda #cmdLineVars.get("startlevel").asNumber()-1
	}
	sta level_idx
	sta level_n
	lda #7
	sta coin_ctr
	lda #3
	sta pdown_ctr
	lda #30
	sta heart_ctr
	lda #0                          // arcade: polarity, absorb, chain
	sta invuln
	sta pol
	sta absorbed
	sta chain_n
	sta chain_lv
	lda #$ff
	sta chain_pol
	jsr set_difficulty
	ldx level_idx                   // the level's characters
	jsr level_load
	jsr start_timeline
	jsr fast_forward                // (test flag :starttime=T)
	
	ldy #0	
	ldx #1
!:	
	txa
	sta sprite_free_list,y
	lda #0
	sta sprite_state,y
	inx
	iny 
	cpy #max_sprites
	bne !-
	
	lda #MODEL_PLAYER
	jsr model_alloc
	sta playerid
	tay
	lda #PLAY_MIN_X+PF_W*4-24       // the middle of the playfield
	sta sprite_pos_x_lo,y
	lda #PLAYER_Y
	sta sprite_pos_y_lo,y
	jsr hud_spawn
	
	jsr draw_walls                  // (the playfield: cleared, bg_init)
	jsr draw_power
	jmp wait_release
}

/*
	NEXT LEVEL: no banner, no pause. The game just goes on, a little harder.
*/
next_stage: {
	inc level_n                     // harder every level
	jsr set_difficulty
	inc level_idx                   // wave patterns repeat after the last one
	lda level_idx
	cmp #NUM_LEVELS
	bcc !+
	lda #0
	sta level_idx
!:
	tax                             // the level's characters
	jsr level_load
	jmp start_timeline
}

/*
	UTILITIES
*/
wait_frames: {
!:
	jsr vblank
	dex
	bne !-
	rts
}

wait_release: {
!:
	jsr vblank
	jsr getjoy
	lda joy
	and #$10
	bne !-
	rts
}

wait_press: {
!:
	jsr vblank
	jsr getjoy
	lda joy
	and #$10
	beq !-
	rts
}

// print a table of scrText() entries pointed by $02/$03
print_strings: {
next:
	ldy #0
	lda ($02),y
	sta $0a
	sta $0c
	iny
	lda ($02),y
	cmp #$ff
	beq done
	pha
	clc
	adc #>(bank+$0400)
	sta $0b
	pla
	clc
	adc #$d8
	sta $0d
	iny
	lda ($02),y
	tax                             // colour through the theme map
	lda tm,x
	sta pcol
	
	lda $02
	clc
	adc #3
	sta $02
	lda $03
	adc #0
	sta $03
	
	ldy #0
chr:
	lda ($02),y
	cmp #$ff
	beq endstr
	sta ($0a),y
	lda pcol
	sta ($0c),y
	iny
	bne chr
endstr:
	iny
	tya
	clc
	adc $02
	sta $02
	lda $03
	adc #0
	sta $03
	jmp next
done:
	rts
}
sc_y:	.byte 0
pcol:
	.byte 0

.macro print(tbl) {
	lda #<tbl
	sta $02
	lda #>tbl
	sta $03
	jsr print_strings
}

// version shown on the title: :version=X.Y.Z from "make release",
// "DEV X.Y.Z" from the normal builds (:devversion=X.Y.Z)
.var VERSION_TXT = "DEV"
.if (cmdLineVars.containsKey("devversion")) .eval VERSION_TXT = "DEV " + cmdLineVars.get("devversion")
.if (cmdLineVars.containsKey("version")) .eval VERSION_TXT = "V" + cmdLineVars.get("version")
.macro scrText(row,col,color,txt) {
	// colour RAM 8-15 means multicolour (side panels): texts must stay hires
	.errorif color > 7, "scrText: hires text needs colour 0-7"
	.word row*40+col
	.byte color
	.text txt
	.byte $ff
}

.macro printbcd2(addr,val) {
	lda val
	lsr
	lsr
	lsr
	lsr
	ora #$30
	sta addr
	lda val
	and #$0f
	ora #$30
	sta addr+1
}

.macro showHi(mode,addr) {
	lda hof_hi+mode*HOF_N           // best of the hall of fame
	sta hi_show
	lda hof_lo+mode*HOF_N
	sta hi_show+1
	printhex(addr,hi_show)
}

.macro check_hw_sp(id) {
	lda sprite_w_count
	cmp #id
	bcs  *+5
	
}

.macro check_hw_rf(id,data,addr) {
	
	lda #<addr
	sta r1
	lda #>addr
	sta r2	
		
	ldy id+1
	lda #id-1
	cmp data
	beq  *+7
	bcc  *+5

}
lastYcoord_1:
	.byte 0
	
lastYcoord_2:
	.byte 0

	
rast_flag_1:
	.byte 0

f_raster_1:
	.byte 0

rast_flag_2:
	.byte 0

f_raster_2:
	.byte 0

gmt:
	.byte 0
game_over_screen: {
	lda #SFX_GAMEOVER
	jsr sfx_play
	lda #8                          // slow red border flash (photosensitivity-safe)
	sta gmt
!:	
	lda #2
	sta 53280	
	ldx #4
	jsr wait_frames
	lda tm+BG
	sta 53280	
	ldx #4
	jsr wait_frames
	dec gmt
	bne !-

	lda #0
	sta $d015                       // hide sprites behind the game over text
	lda tm+BG
	sta $d020

	jsr screen_front0               // the texts are drawn on the first screen
	jsr bullets_reset
	lda #<	gameover_r
	sta $02
	lda #>	gameover_r
	sta $03
	jsr draw_room
	jsr draw_walls
	
	printhex(bank+$0400+11*40+18,score);
	
	// best score, and our place in the hall of fame
	jsr hof_base
	lda hof_hi,x
	sta hi_show
	lda hof_lo,x
	sta hi_show+1
	printhex(bank+$0400+16*40+18,hi_show);
	
	jsr find_rank
	sta hr
	beq record
	cmp #HOF_N
	bcs !+
	print(top5_txt)
	jmp !+
record:
	print(newrec_txt)
!:
	jsr wait_release
	jsr wait_press
	jsr wait_release
	
	lda hr                          // in the top 5: enter your name
	cmp #HOF_N
	bcs done
	jsr name_entry
	jsr hof_insert
	lda hr
	sta hh
	lda #0
	sta hto
	jsr show_hof
done:
	rts
}
hr:	.byte 0
idle:	.word 0

calc_raster: {

	lda #$60
	sta f_raster_2
	sta f_raster_1
	
	lda sprite_count
	cmp #9
	bcc leave

	lda sprite_list+7
	tax
	lda sprite_pos_y_lo,x
	clc 
	adc #21
	sta lastYcoord_1

calc_raster_band_1:
	ldy #8	
next:
	lda sprite_list,y
	tax
	lda sprite_pos_y_lo,x	
	cmp lastYcoord_1
	//beq nnk
	bcs ok
nnk:
	iny
	cpy  #16
	beq  ok

	cpy  sprite_count
	bcc  next
	
ok:	
	sty f_raster_1

	lda sprite_count
	cmp #17
	bcc leave	
	
	
	lda sprite_list+15
	tax
	lda sprite_pos_y_lo,x
	clc 
	adc #21
	sta lastYcoord_2

calc_raster_band_2:	
	ldy #16
next1:
	lda sprite_list,y
	tax
	lda sprite_pos_y_lo,x
	cmp lastYcoord_2
	beq nnk1
	bcs ok1
nnk1:
	iny
	cpy  #24
	bcs  ok1
	cpy  sprite_count
	bcc  next1
	
ok1:	
	sty f_raster_2
	
leave:
	rts
}

hw_draw_sprite:{
	
.if (showRasterTime){
//	lda #7
//	sta $d020
}
	lda #$ff                        //Any sprites?
	sta $d015


	lda f_raster_1
	sta rast_flag_1
	
	lda f_raster_2
	sta rast_flag_2

	lda sprite_count
	sta sprite_w_count

.for (var i=0;i<max_sprites;i++){	
	lda sprite_list +i
	sta sprite_w_list +i
	lda sprite_pos_x_lo+i
	sta sprite_w_pos_x_lo+i
	lda sprite_pos_y_lo+i
	sta sprite_w_pos_y_lo+i			
	lda sprite_image_id+i
	sta sprite_w_image_id+i
	lda sprite_out_color+i
	sta sprite_w_color+i
}
redraw:                                 // (irq1: no new frame yet, the last one again)
	lda #0
	sta $d001
	sta $d003
	sta $d005
	sta $d007
	sta $d009
	sta $d00b
	sta $d00d
	sta $d00f
	lda #0                          // hires sprites
	sta $d01c
	
	lda #MC_DARK                    // multicolour sprites (the bosses): the
	sta $D025                       // tiles' dark and light
	lda #MC_LIGHT
	sta $D026
	
	lda #$00
    sta sprupdateflag	


.if (showRasterTime){
   //lda #0
	//sta $d020
}
 	
		
	check_hw_sp(1)
	jmp leave
ds0:	drawsprite(0,0)
	
	
	check_hw_sp(2)	
	jmp leave
	

	
ds1:	drawsprite(1,1)

	
	check_hw_sp(3)
	jmp leave
	
	
ds2:	drawsprite(2,2)	
	
	check_hw_sp(4)	
	jmp leave
	
	
ds3:	drawsprite(3,3)
	
	check_hw_sp(5)	
	jmp leave
	
	
ds4:	drawsprite(4,4)
	
	check_hw_sp(6)	
	jmp leave
	
	
ds5:	drawsprite(5,5)
	
	check_hw_sp(7)	
	jmp leave
		
ds6:	drawsprite(6,6)
	
	check_hw_sp(8)	
	jmp leave
		
ds7:	drawsprite(7,7)	
	
	check_hw_sp(9)	
	jmp leave
	
	
	lda rast_flag_1
	cmp #8
	beq normal
	
	//printhex(bank+$0400,rast_flag_1)
	
	
	lda d011f                   //fine scroll of this frame, raster bit 8 = 0
	sta $d011
	
	lda sprite_w_list+8
	tax
	lda sprite_w_pos_y_lo,x
	sec	
	sbc #4
	cmp $d012
	beq *+4
	bcs setok1 
	jmp imposta_sprite_8_16_no	
	
setok1:
	sta $d012
	
    jmp setupirq	
	
normal:
.if (showRasterTime){
	//lda #9
	//sta $d020
	
}
		
	lda d011f                   //fine scroll of this frame, raster bit 8 = 0
	sta $d011
	
	ldy rast_flag_1		
	
	lda #$60
	sta rast_flag_1
	

	lda sprite_w_list+7
	tax
	lda sprite_w_pos_y_lo,x
	clc
	adc #21
	//cmp $d012
	//bcc imposta_sprite_8_16_no
		
	sta $d012
	jmp setupirq
	
normal2round:
.if (showRasterTime){
	//lda #9
	//sta $d020
	
}
		
	lda d011f                   //fine scroll of this frame, raster bit 8 = 0
	sta $d011
	
	ldy rast_flag_1		
	
	lda #$60
	sta rast_flag_1
	
	lda sprite_w_list,y
	
	tax
	lda sprite_w_pos_y_lo,x
	/*sec
	sbc #8
	cmp $d012
	beq *+4
	bcs setok
	*/
		
	lda sprite_w_pos_y_lo,x
	clc
	adc #4	

setok:
	sta $d012	
	retirq()
	
setupirq:
	lda #<imposta_sprite_8_16
	sta r1
	lda #>imposta_sprite_8_16
	sta r2	
	
	
.if (showRasterTime){
   //lda #0
   //sta $d020
}

	retirq()  
	
imposta_sprite_8_16:
	saveregs()
imposta_sprite_8_16_no:	


.if (showRasterTime){
	//lda #1
	//sta $d020
	//sta $d021
}
	
sp8:
ds8:	drawsprite(0,8)
		
	check_hw_rf(8,rast_flag_1,sp8)	
	jmp normal2round

sp9:
	check_hw_sp(10)	
	jmp leave	
	check_hw_rf(9,rast_flag_1,sp9)	
	jmp normal2round
ds9:	drawsprite(1,9)	
	
sp10:	
	check_hw_sp(11)	
	jmp leave
	check_hw_rf(10,rast_flag_1,sp10)
	jmp normal2round	
ds10:	drawsprite(2,10)	
	
sp11:	
	check_hw_sp(12)	
	jmp leave
	check_hw_rf(11,rast_flag_1,sp11)
	jmp normal2round
ds11:	drawsprite(3,11)

sp12:	
	check_hw_sp(13)	
	jmp leave
	check_hw_rf(12,rast_flag_1,sp12)
	jmp normal2round
ds12:	drawsprite(4,12)
	
sp13:		
	check_hw_sp(14)	
	jmp leave
	check_hw_rf(13,rast_flag_1,sp13)
	jmp normal2round
ds13:	drawsprite(5,13)
	
sp14:		
	check_hw_sp(15)	
	jmp leave
	check_hw_rf(14,rast_flag_1,sp14)
	jmp normal2round	
ds14:	drawsprite(6,14)
	
sp15:		
	check_hw_sp(16)	
	jmp leave
	//check_hw_rf(15,rast_flag_1)
	//jmp normal2round	
ds15:	drawsprite(7,15)	
	
.if (showRasterTime){
	//lda #0
	//sta $d020
}	
		

leave:	

.if (showRasterTime){
	//lda #0
	//sta $d020
}	
	lda d011f                   //fine scroll of this frame, raster bit 8 = 0
	sta $d011
	lda #IRQ1LINE
	sta $d012
	
	lda #<irq1
	sta r1
	lda #>irq1
	sta r2	
		
	retirq()  
}
pause:
	.byte 0
	
model_set_anim: {
	
	sty savey
	sta sprite_anim_id,x
	
	tay
	
	lda game_sprite_state_table_lo,y
	sta $06
	lda game_sprite_state_table_hi,y
	sta $07
	
	
	lda sprite_model_id,x
	asl
	asl
	asl
	tay
	
	lda ($06),y
	sta sprite_type,x
	iny
	
	lda ($06),y
	sta sprite_first_frame,x
	sta sprite_cur_frame,x
	iny
	
	lda ($06),y
	sta sprite_last_frame,x	
	iny

	lda ($06),y
	sta sprite_frame_max_delay,x
	iny
	
	lda ($06),y	
	sta sprite_frame_callback_lo,x
	iny
	
	lda ($06),y
	sta sprite_frame_callback_hi,x
	iny
	
	lda ($06),y
	sty sc_y                        // colour through the theme map
	tay
	lda tm,y
	ldy sc_y
	sta sprite_color,x
	
	/*lda ($06),y	
	sta sprite_frame_callback_lo,x
	iny
	
	lda ($06),y
	sta sprite_frame_callback_hi,x
	*/
	
	lda #0
	sta sprite_frame_delay,x
	//jmp callback:$0000	
	ldy savey
	rts
}

modelid:
.byte 0
savey2:
.byte 0
model_alloc: {


	sta modelid
	
	ldx sprite_first_free
	cpx #max_sprites
	bcs err
	lda sprite_free_list,x
	sta sprite_first_free
	
  
   /*
		 /// init sprite
		.byte model_type
		.byte first_frame
		.byte last_frame
		.byte dir_x
		.byte dir_y
		.byte max_delay
		.byte 0
		.byte 0	
		
	*/
	
	lda modelid	
	sta sprite_model_id,x
	sty savey2
	tay
	lda model_hp,y
	sta sprite_hp,x
	lda #0
	sta sprite_dir_x,x
	sta sprite_dir_y,x
	sta sprite_var,x
	sta sprite_var2,x
	sta sprite_flash,x
	lda #40
	sta sprite_timeout,x
	ldy savey2
	lda #ANIM_SPAWN
	jsr model_set_anim

////////////////////	
		
	lda #1
	sta sprite_state,x
	txa
	
	rts
err:
	lda #$ff
	rts	
}
/*sprite_alloc: {
	//ldy #0
next:
	
	ldx sprite_first_free
	cpx #max_sprites
	bcs err
	lda sprite_free_list,x
	sta sprite_first_free
		
found:
	
	
	lda #1
	sta sprite_state,x
	txa
	rts
err:
	lda #$ff
	rts
}*/

.macro visitbucket (offs) {
	ldx bucket+offs	
	bmi isempty
	lda #$ff
	sta bucket+offs
cont:
	lda bucketSpid,x
	sta sprite_list,y
	iny
	lda bucketNext,x
	tax		
	bpl cont
	
isempty:	
	
}
sprite_sort: {
/*for (i=0;i<255;i++) {
		if (bucket[i]!=EMPTY) {
			int id = bucket[i];
			for (;id!=EMPTY;id=bucketNext[id]) {
				printf ("#%d %d\n",bucketSpid[id],bucketVal[id]);				
			}
			bucket[i]=EMPTY;
		}
	}
	*/
	
	ldy #0
	
	.for (var i=21;i<255;i++) {
		visitbucket(i);
	}

	sty sprite_count

	
	rts
}

modx:
	.byte 0
mody:
	.byte 0
	
model_update:{
	ldx #0
next:
	cpx #max_sprites
	bcs leave
	lda sprite_state,x
	bne found
cc:
	inx
	jmp next

found:	
	lda sprite_frame_callback_lo,x
	sta callback
	lda sprite_frame_callback_hi,x
	sta callback+1
	jsr callback:$0000
	
	inx
	jmp next
leave:
	rts
}

sprite_update: {

	ldx #0
	lda #0
	sta sprite_count
	sta bucketIdx
	sta bullet_num


	
	
next:
	cpx #max_sprites
	bcs leave
	lda sprite_state,x
	bne found
	inx
	jmp next
leave:
	jmp select_sprites
found:	
.if (flagpause) {
	lda pause
	bne no_hor_move	
}
	lda sprite_state,x
	cmp #4
	beq dealloc
	
	lda sprite_dir_x,x
	beq no_hor_move	
	
	lda sprite_pos_x_lo,x	
	
	clc
	adc sprite_dir_x,x
	sta sprite_pos_x_lo,x
	
no_hor_move:
.if (flagpause) {
	lda pause
	bne no_vert_move	
}
	lda sprite_dir_y,x
	beq no_vert_move	
	
	lda sprite_pos_y_lo,x	
	
	clc
	adc sprite_dir_y,x
	sta sprite_pos_y_lo,x

no_vert_move:	
	lda sprite_pos_y_lo,x
	cmp #10
	bcc dealloc
	cmp #200+50
	bcc cont		
dealloc:
	lda #0
	sta sprite_state,x
	lda sprite_first_free
	sta sprite_free_list,x
	stx sprite_first_free
	//jsr decn
	
	inx
	jmp next
cont:
	
	// inizio gestione bullet if a sprite is a bullet put in collision buffer
	
	lda sprite_type,x
	cmp #TYPE_BULLET
	bne add_sprite_to_bucket
 
    /* aggiunge il bullet in una lista */
	ldy bullet_num
	txa
	sta bullet_list,y
	inc bullet_num
	
	/*lda sprite_pos_y_lo,x
	sec
	sbc #50
	tay
	lda div8,y 
	sta cursory
	lda mod8,y
	sta mody
	
	lda sprite_pos_x_lo,x
	sec
	sbc #21
	tay
	lda div8,y 
	sta cursorx
	lda mod8,y
	sta modx

	
	jsr get_char_in_backdrop
	
	ldy #0
	txa
	sta ($02),y
	
	lda modx
	beq nrow
	iny
	txa	
	sta ($02),y

nrow:
	lda mody
	beq add_sprite_to_bucket
	ldy #40
	txa	
	sta ($02),y

	lda modx
	beq add_sprite_to_bucket
	iny 
	txa	
	sta ($02),y
	*/
/// nie gestione bullet
	
add_sprite_to_bucket:	
	// add sprite id to bucket
	
	lda sprite_pos_y_lo,x  // prev = bucket[coordy];
	tay
	lda bucket,y	
	
	
	
	ldy bucketIdx          // bucketNext[idx]=prev;	
	sta bucketNext,y
	
	txa                    // bucketSpid[idx]=spid;
	sta bucketSpid,y
	
	lda bucketIdx
	ldy sprite_pos_y_lo,x    /// bucket[val]=idx++;
	sta bucket,y
	
	inc bucketIdx
	
	
	lda sprite_flash,x              // colour, white while flashing
	beq !+
	dec sprite_flash,x
	lda tm+1
	jmp setcol
!:
	lda sprite_color,x
setcol:
	sta sprite_out_color,x

	//// update anim
	

	
	lda sprite_cur_frame,x
	sta sprite_image_id,x
	
	lda sprite_frame_delay,x
	cmp sprite_frame_max_delay,x
	bcc frame_no_change
	
	lda #0
	sta sprite_frame_delay,x
	
	/*lda sprite_frame_callback_lo,x
	sta callback
	lda sprite_frame_callback_hi,x
	sta callback+1
	jsr callback:$0000
*/
	inc sprite_cur_frame,x
frame_no_change:	
	inc sprite_frame_delay,x
	
	lda sprite_cur_frame,x	
	cmp sprite_last_frame,x
	bcc nn
	lda sprite_first_frame,x
	sta sprite_cur_frame,x
	
	lda sprite_anim_id,x
	cmp #ANIM_SPAWN
	bne check_die
	
	lda #ANIM_WALK
	jsr model_set_anim
	
	jmp nn
check_die:

	cmp #ANIM_DIE
	bne nn
	lda #4
	sta sprite_state,x
	
nn:
	
	inx
	
	jmp next	
	
select_sprites:
	
	
	rts
	
}
////////
sprite_erase_collision_map: {
	ldx #0
next:
	cpx #max_sprites
	bcs leave
	lda sprite_state,x
	bne found
cc:
	inx
	jmp next

found:	
	
	lda sprite_type,x
	cmp #TYPE_BULLET
	bne select_next
	
	
cont:
	lda sprite_pos_y_lo,x
	sec
	sbc #50
	tay
	lda div8,y 
	sta cursory
	lda mod8,y
	sta mody
	
	lda sprite_pos_x_lo,x
	sec
	sbc #21
	tay
	lda div8,y 
	sta cursorx
	lda mod8,y
	sta modx
	
	jsr get_char_in_backdrop
	
	ldy #0
	lda #32
	sta ($02),y
	
	lda modx
	beq nrow
	iny
	lda #32
	sta ($02),y

nrow:
	lda mody
	beq select_next
	ldy #40
	lda #32
	sta ($02),y

	lda modx
	beq select_next
	iny 
	lda #32
	sta ($02),y
	
select_next:	
	inx	
	jmp next	
	
leave:
		
	rts
}

bullid:
	.byte 0
x0:
	.byte 0
x1:
	.byte 0
y0:
	.byte 0
y1:
	.byte 0
	
	
check_enemy_bullet_collision:{
	/// a contains bullet id
	/// x contains enemy id
	
	sta bullid
/*	lda sprite_state,x
	cmp #4
	bne ok
	
	lda #0
	
	rts*/
ok:
	lda sprite_pos_x_lo,x
	sta x0
	clc
	adc #24
	sta x1
	
	lda sprite_pos_y_lo,x
	sta y0
	clc
	adc #21
	sta y1
	
	sty savey
	ldy bullid
	
	lda sprite_pos_y_lo,y
	cmp y0
	bcc nohit
	cmp y1
	bcs nohit

	lda sprite_pos_x_lo,y
	cmp x0
	bcc nohit
	cmp x1
	bcs nohit

	
	lda #1
	rts
	
nohit:
	ldy savey
	lda #0	
	rts
}
sprite_collision:{
	ldx #0	
next:
	cpx #max_sprites
	bcs leave
	lda sprite_state,x
	bne found
	inx
	jmp next
leave:
	jmp fine
found:	
	
	lda sprite_type,x
	cmp #TYPE_ENEMY
	bne select_next
		
	lda sprite_state,x
	cmp #4
	beq select_next
	lda sprite_anim_id,x
	cmp #ANIM_WALK                  // not while spawning or exploding
	bne select_next
			
	ldy #0
!:
	cpy bullet_num
	beq !+

	lda bullet_list,y
	jsr check_enemy_bullet_collision	
	bne hitit
	iny	
	jmp !-
!:
	
	/*
	lda sprite_pos_y_lo,x
	sec
	sbc #50
	tay
	lda div8,y 
	sta cursory
	cmp #21 
	bcs select_next
	lda mod8,y
	sta mody
	
	lda sprite_pos_x_lo,x
	sec
	sbc #21
	tay
	lda div8,y 
	sta cursorx
	lda mod8,y
	sta modx
	
	jsr get_char_in_backdrop

b0:	
	ldy #0
	lda ($02),y
	cmp #32
	beq b1
	jsr check_enemy_bullet_collision
	bne hitit

b1:
	ldy #1
	lda ($02),y
	cmp #32
	beq b2
	jsr check_enemy_bullet_collision
	bne hitit

b2:
	ldy #2
	lda ($02),y
	cmp #32
	beq b3
	jsr check_enemy_bullet_collision
	bne hitit


b3:
	ldy #40
	lda ($02),y
	cmp #32
	beq b4
	jsr check_enemy_bullet_collision
	bne hitit
	
b4:
	ldy #41
	lda ($02),y
	cmp #32
	beq b5
	jsr check_enemy_bullet_collision
	bne hitit
	
b5:
	ldy #42
	lda ($02),y
	cmp #32
	beq select_next
	jsr check_enemy_bullet_collision
	beq select_next
*/
select_next:	
	inx	
	jmp next	
	
hitit:
	lda #4                          // remove the bullet
	sta sprite_state,y
	jsr enemy_damage
	inx
	jmp next
fine:
	
	rts
	
}
counter:
	.byte 0
	
addn:{
	sed
	clc
	ldy #$0

	lda counter
	adc #1
	sta counter
	cld
	
	rts
}

decn:{
	sed
	sec
	

	lda counter
	sbc #1
	sta counter
	cld
	
	rts
}
hex:
	.byte '0','1','2','3','4','5','6','7','8','9',1,2,3,4,5,6
.macro printhex(addr,val) {
	// val = high BCD byte, val+1 = low BCD byte -> 4 digits at addr..addr+3
	lda val
	lsr
	lsr
	lsr
	lsr
	ora #$30
	sta addr
	lda val
	and #$0f
	ora #$30
	sta addr+1
	lda val+1
	lsr
	lsr
	lsr
	lsr
	ora #$30
	sta addr+2
	lda val+1
	and #$0f
	ora #$30
	sta addr+3
}
print:{
		
		lda counter
		and #$0f
		ora #$30
		sta bank+$0401
					
		lda counter
		and #$f0
		lsr
		lsr
		lsr
		lsr
		ora #$30
		sta bank+$0400

		rts
}
draw_room: {
/*	ldy cur_room
	lda room_addr_lo,y
	sta $02
	lda room_addr_hi,y
	sta $03
	*/
	lda #11
	sta $0c
	
	lda #$d8
	sta $0d

	lda #11
	sta $0a
	lda #$84
	sta $0b
	
	lda #23
	sta lines
next_row:
	ldy #0
	
next_char:
	lda ($02),y
	sta ($0a),y
	
//	lda ($02),y
//	tax
//	lda color_char,x	

	lda #1
	sta ($0c),y
	
	iny
	cpy #18
	bne next_char
	
	lda $0a
	clc
	adc #40
	sta $0a
	lda $0b
	adc #0
	sta $0b
	
	lda $0c
	clc
	adc #40
	sta $0c
	lda $0d
	adc #0
	sta $0d

	lda $02
	clc
	adc #18
	sta $02
	lda $03
	adc #0
	sta $03
	
	dec lines
	bne next_row
	
	rts
}

.encoding "screencode_upper"
title_txt:
	scrText(3,14,7,"YET ANOTHER")
	scrText(5,15,1,"ONE BUTTON")
	scrText(6,18,1,"GAME")
	scrText(15,14,1,"HOLD TO PLAY")
	scrText(10,13,3,"PROGRAMMED BY")
	scrText(11,14,7,"ANNINAGAMES")
	scrText(22,13,3,"HI SCORE 0000")
	scrText(24,20-floor(VERSION_TXT.size()/2),3,VERSION_TXT)
	.word $ffff
newrec_txt:
	scrText(18,14,7,"NEW RECORD!")
	.word $ffff
top5_txt:
	scrText(18,13,7,"HALL OF FAME!")
	.word $ffff



gameover_r:
	.text "X                X"
	.text "X                X"
	.text "X                X"
	.text "X                X"
	.text "X                X"
	.text "X                X"
	.text "X   GAME OVER    X"
	.text "X                X"
	.text "X                X"
	.text "X   YOUR SCORE   X"
	.text "X                X"
	.text "X                X"
	.text "X                X"
	.text "X                X"
	.text "X   HIGH SCORE   X"
	.text "X                X"
	.text "X                X"
	.text "X                X"
	.text "X                X"
	.text "X                X"
	.text "X                X"
	.text "X  PRESS BUTTON  X"
	.text "X                X"
	.text "X                X"
	
* = * "table"
screen_table:
	.word 0*40+bank+1024
	.word 1*40+bank+1024
	.word 2*40+bank+1024
	.word 3*40+bank+1024
	.word 4*40+bank+1024
	.word 5*40+bank+1024
	.word 6*40+bank+1024
	.word 7*40+bank+1024
	.word 8*40+bank+1024
	.word 9*40+bank+1024
	.word 10*40+bank+1024
	.word 11*40+bank+1024
	.word 12*40+bank+1024
	.word 13*40+bank+1024
	.word 14*40+bank+1024
	.word 15*40+bank+1024
	.word 16*40+bank+1024
	.word 17*40+bank+1024
	.word 18*40+bank+1024
	.word 19*40+bank+1024
	.word 20*40+bank+1024
	.word 21*40+bank+1024
	.word 22*40+bank+1024
	.word 23*40+bank+1024
	.word 24*40+bank+1024
	.word 25*40+bank+1024
		
screen1_table:
	.word 0*40+bank+$3000
	.word 1*40+bank+$3000
	.word 2*40+bank+$3000
	.word 3*40+bank+$3000
	.word 4*40+bank+$3000
	.word 5*40+bank+$3000
	.word 6*40+bank+$3000
	.word 7*40+bank+$3000
	.word 8*40+bank+$3000
	.word 9*40+bank+$3000
	.word 10*40+bank+$3000
	.word 11*40+bank+$3000
	.word 12*40+bank+$3000
	.word 13*40+bank+$3000
	.word 14*40+bank+$3000
	.word 15*40+bank+$3000
	.word 16*40+bank+$3000
	.word 17*40+bank+$3000
	.word 18*40+bank+$3000
	.word 19*40+bank+$3000
	.word 20*40+bank+$3000
	.word 21*40+bank+$3000
	.word 22*40+bank+$3000
	.word 23*40+bank+$3000
	.word 24*40+bank+$3000
	.word 25*40+bank+$3000

backdrop_table:
	.word 0*40+backdrop
	.word 1*40+backdrop
	.word 2*40+backdrop
	.word 3*40+backdrop
	.word 4*40+backdrop
	.word 5*40+backdrop
	.word 6*40+backdrop
	.word 7*40+backdrop
	.word 8*40+backdrop
	.word 9*40+backdrop
	.word 10*40+backdrop
	.word 11*40+backdrop
	.word 12*40+backdrop
	.word 13*40+backdrop
	.word 14*40+backdrop
	.word 15*40+backdrop
	.word 16*40+backdrop
	.word 17*40+backdrop
	.word 18*40+backdrop
	.word 19*40+backdrop
	.word 20*40+backdrop
	.word 21*40+backdrop
	.word 22*40+backdrop
	.word 23*40+backdrop
	.word 24*40+backdrop
	.word 25*40+backdrop		
				
*=* "MISC"	
div8:
	.fill 256,i/8
mod8:
	.fill 256,mod(i,8)
	
joy:
	.byte 0
cursorx:
	.byte 0
cursory:
	.byte 0


bufferid:
	.byte 0
	

pressed_time:
	.byte 0
/*
BUCKET DATA
*/	
bucketVal:
	.fill 90,0
bucketNext:
	.fill 90,0
bucketSpid:
	.fill 90,0
bucketIdx:
	.byte 0
bucket:
	.fill 256,$ff
	
/*
	SPRITE DATA
*/			
sprite_count:
	.byte 0
sprite_w_count:
	.byte 0

sprite_list:
	.fill max_sprites+1,0
sprite_w_list:
	.fill max_sprites+1,0
	
sprite_free_list:
	.fill max_sprites+1,i+1
sprite_first_free:
	.byte 0
	
sprite_type:
	.fill max_sprites+1,0
	
sprite_first_frame:
	.fill max_sprites+1,0
sprite_last_frame:
	.fill max_sprites+1,0
sprite_cur_frame:
	.fill max_sprites+1,0
sprite_dir_x:
	.fill max_sprites+1,0
sprite_dir_y:
	.fill max_sprites+1,0
	
sprite_image_id:
	.fill max_sprites+1, 0
sprite_w_image_id:	
	.fill max_sprites+1, 0
	
sprite_pos_x_lo:
	.fill max_sprites+1, 32+8*i
sprite_w_pos_x_lo:
	.fill max_sprites+1, 32+8*i

sprite_pos_x_hi:
	.fill max_sprites+1,0
sprite_pos_y_lo:
	.fill max_sprites+1,8*(i+1)
sprite_w_pos_y_lo:
	.fill max_sprites+1,8*(i+1)

sprite_pos_y_hi:
	.fill max_sprites+1,0

sprite_pos_old_x_lo:
	.fill max_sprites+1, 8*4
sprite_pos_old_x_hi:
	.fill max_sprites+1, 0
sprite_pos_old_y_lo:
	.fill max_sprites+1,8*4
sprite_pos_old_y_hi:
	.fill max_sprites+1,0
sprite_state:
	.fill max_sprites+1,0	
sprite_frame_delay:
	.fill max_sprites+1,0	
sprite_frame_max_delay:
	.fill max_sprites+1,0	
sprite_anim_id:
	.fill max_sprites+1,0	
sprite_model_id:
	.fill max_sprites+1,0	
sprite_frame_callback_lo:
	.fill max_sprites+1,0	
sprite_frame_callback_hi:
	.fill max_sprites+1,0	
sprite_timeout:
	.fill max_sprites+1,0
sprite_color:
	.fill max_sprites+1,0
sprite_out_color:
	.fill max_sprites+1,0
sprite_w_color:
	.fill max_sprites+1,0
sprite_hp:
	.fill max_sprites+1,0
sprite_flash:
	.fill max_sprites+1,0
sprite_var:
	.fill max_sprites+1,0
sprite_var2:
	.fill max_sprites+1,0
	
playerid:
	.byte 0

scrolly:
	.byte 4
subtile:
	.byte 0
score:
	.word 0
lives:
	.byte 3
hit_flash:
	.byte 0
stage_done:
	.byte 0
hi_show:
	.word 0
newrec:
	.byte 0

nspawn:
	.word 0
charset:
	//.import binary "tileset.bin"
#import "scroll_col2.asm"                // (the colour shift's second half)
*=* "DATA" virtual

bullet_num:
	.byte 0
bullet_list:
	.fill 20,0	
	
.assert "the main code under the second screen", * <= SCREEN2, true
cachebuff:	

*=cachebuff+64  virtual
backdrop:

*=backdrop+1025 virtual

.pc = bank+$800 "Sprites"
	.import binary "sprites_hires.bin"	// built by tools/make_sprites.py
.pc = BOSS_SPR "Boss sprites"
	.import binary "boss_sprites.bin"	// built by tools/make_boss.py
.assert "boss sprites under TILE_MC", * <= TILE_MC, true

.pc = $9000 "Level data"               // what level_load copies (CPU only: the
#import "level_far.asm"                 // VIC sees the character ROM here)
.assert "level data under $a000", * <= $a000, true
#import "scroll_move.asm"
