/*
	LEVELS

	A level is a list of events (time in frames, model, x). The wave macros
	below add events to a list; emitLevel() sorts it by time and writes the
	timeline the game reads (5 bytes per spawn, $ffff at the end).

	Times are in frames (50 = one second). x positions: use lane(0..PF_W-3),
	lane 0 is next to the left wall, lane 17 next to the right wall.

	Keep in mind the hardware: at most 8 sprites on the same raster band,
	so don't spawn more than ~4 enemies on the same row.
*/

.function lane(k) {
	.return PLAY_MIN_X + k*8
}

// small deterministic random generator: same levels at every build
.var rng = List().add(4242)
.function rand(n) {
	.eval rng.set(0, mod(rng.get(0)*75 + 74, 65537))
	.return mod(rng.get(0), n)
}

.macro ev(L, t, model, x) {
	evy(L, t, model, x, 50)
}
// y: the spawn byte (50, or $80+ for a horde: see h_snake)
.macro evy(L, t, model, x, y) {
	.eval L.add(t*16777216 + model*65536 + x*256 + y)
}
// n enemies in the same place, one every dt frames
.macro w_line(L, t, model, n, dt, x) {
	.for (var i=0;i<n;i++) ev(L, t+i*dt, model, x)
}
// n enemies moving across the lanes: start lane k0, step dk lanes
.macro w_sweep(L, t, model, n, dt, k0, dk) {
	.for (var i=0;i<n;i++) ev(L, t+i*dt, model, lane(k0+i*dk))
}
// n enemies in random lanes
.macro w_rain(L, t, model, n, dt) {
	.for (var i=0;i<n;i++) ev(L, t+i*dt, model, lane(rand(PF_W-2)))
}
// several enemies at the same moment (list of lanes)
.macro w_row(L, t, model, lanes) {
	.for (var i=0;i<lanes.size();i++) ev(L, t, model, lane(lanes.get(i)))
}
.macro w_boss(L, t, kind) {             // kind: the sprite boss (boss.asm; 0 the sentinel)
	ev(L, t, MODEL_BOSS_TL, kind)
}

/*
	ARCADE PROTOTYPE: every enemy has a polarity, LIGHT or DARK, stored in
	bit 0 of its x (lanes are even). The p_ macros take it as last argument.
*/
.const LIGHT = 0
.const DARK  = 1
.macro p_line(L, t, model, n, dt, x, pol) {
	.for (var i=0;i<n;i++) ev(L, t+i*dt, model, x+pol)
}
.macro p_sweep(L, t, model, n, dt, k0, dk, pol) {
	.for (var i=0;i<n;i++) ev(L, t+i*dt, model, lane(k0+i*dk)+pol)
}
// random lanes, polarity alternating
.macro p_rain2(L, t, model, n, dt) {
	.for (var i=0;i<n;i++) ev(L, t+i*dt, model, lane(rand(PF_W-2))+mod(i,2))
}
.macro p_row(L, t, model, lanes, pol) {
	.for (var i=0;i<lanes.size();i++) ev(L, t, model, lane(lanes.get(i))+pol)
}
// a string of n swoopers from the left (side 0) or the right (side 1)
.macro p_swoop(L, t, side, n, dt, pol) {
	.var m = side==0 ? MODEL_SWOOP_L : MODEL_SWOOP_R
	.var x = side==0 ? lane(PF_W/2-7) : lane(PF_W/2+2)
	.for (var i=0;i<n;i++) ev(L, t+i*dt, m, x+pol)
}


/*
	HORDES, as in the old coin-ops: every enemy follows a wave pattern
	(WAVE_* in models.asm) around the centre lane k (amplitude up to 52
	pixels: lane 8 or 9 for the wide ones).
	h_snake: n enemies on the same path, one every dt frames.
	h_row:   one enemy per lane at the same moment, the phase 45 degrees
	         further every dph steps (a row that ripples).
*/
.function hordeY(pat, ph) {
	.return $80 + mod(ph,8)*16 + pat
}
.macro h_snake(L, t, model, pat, n, dt, k, pol) {
	.for (var i=0;i<n;i++) evy(L, t+i*dt, model, lane(k)+pol, hordeY(pat, 0))
}
.macro h_row(L, t, model, pat, lanes, dph, pol) {
	.for (var i=0;i<lanes.size();i++) evy(L, t, model, lane(lanes.get(i))+pol, hordeY(pat, i*dph))
}

// map section n (the editor: levels/project.json) scrolls into view
.macro p_section(L, t, n) {
	ev(L, t, MODEL_SECTION0+n, 0)
}

.macro spawnAt(tm,spwid,posx,posy) {
	.byte <(tm)
	.byte >(tm)
	.byte spwid
	.byte posx
	.byte posy
}
.macro emitLevel(L) {
	.eval L.sort()
	.for (var i=0;i<L.size();i++) {
		.var v = L.get(i)
		spawnAt(floor(v/16777216), mod(floor(v/65536),256), mod(floor(v/256),256), mod(v,256))
	}
	.word $ffff
}

.var shortlevel = cmdLineVars.containsKey("shortlevel")   // test builds only
.var hordetest = cmdLineVars.containsKey("horde")         // test builds only

// test flag :horde=N: level 1 is only wave pattern N
.macro horde_test(L) {
	.var hp = cmdLineVars.get("horde").asNumber()
	.var hk = (hp == WAVE_WIDE || hp == WAVE_DIVE) ? 6.5 : 5
	.if (hp == WAVE_RIPPLE) {
		h_row(L, 50, MODEL_BAT, hp, List().add(2,5,8,11), 1, LIGHT)
	} else {
		h_snake(L, 50, MODEL_BAT, hp, 7, 14, hk, LIGHT)
	}
}

/*
	The levels themselves are made with the editor (tools/editor.py) and
	written by tools/leveldata.py from levels/project.json: level_N_data,
	NUM_LEVELS, level_table_lo / hi. The game is endless: level n uses
	pattern (n-1) mod NUM_LEVELS and the difficulty table in models.asm.
*/
#import "level_data.asm"
