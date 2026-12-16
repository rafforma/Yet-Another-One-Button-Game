/*
	LEVELS

	A level is a list of events (time in frames, model, x). The wave macros
	below add events to a list; emitLevel() sorts it by time and writes the
	timeline the game reads (5 bytes per spawn, $ffff at the end).

	Times are in frames (50 = one second). x positions: use lane(0..13),
	lane 0 is next to the left wall, lane 13 next to the right wall.

	Keep in mind the hardware: at most 8 sprites on the same raster band,
	so don't spawn more than ~4 enemies on the same row.
*/

.function lane(k) {
	.return 120 + k*8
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
	.for (var i=0;i<n;i++) ev(L, t+i*dt, model, lane(rand(14)))
}
// several enemies at the same moment (list of lanes)
.macro w_row(L, t, model, lanes) {
	.for (var i=0;i<lanes.size();i++) ev(L, t, model, lane(lanes.get(i)))
}
.macro w_boss(L, t) {
	ev(L, t, MODEL_BOSS_TL, lane(3))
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
	.for (var i=0;i<n;i++) ev(L, t+i*dt, model, lane(rand(14))+mod(i,2))
}
.macro p_row(L, t, model, lanes, pol) {
	.for (var i=0;i<lanes.size();i++) ev(L, t, model, lane(lanes.get(i))+pol)
}
// a string of n swoopers from the left (side 0) or the right (side 1)
.macro p_swoop(L, t, side, n, dt, pol) {
	.var m = side==0 ? MODEL_SWOOP_L : MODEL_SWOOP_R
	.var x = side==0 ? lane(1) : lane(10)
	.for (var i=0;i<n;i++) ev(L, t+i*dt, m, x+pol)
}


/*
	HORDES, as in the old coin-ops: every enemy follows a wave pattern
	(WAVE_* in models.asm) around the centre lane k (amplitude up to 52
	pixels: lane 6 or 7 for the wide ones).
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

// map section n (tools/make_tiles.py) scrolls into view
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

/*
	The game is endless: level n uses pattern (n-1) mod 6 and the
	difficulty table in models.asm. A boss every 3rd level.

	LEVEL 1 - hordes: snakes, a rippling row, loops; learn to switch
*/
level_1_data: {
	.var L = List()
	.if (cmdLineVars.containsKey("horde")) {   // test flag :horde=N: one wave pattern
		.var hp = cmdLineVars.get("horde").asNumber()
		.var hk = (hp == WAVE_WIDE || hp == WAVE_DIVE) ? 6.5 : 5
		.if (hp == WAVE_RIPPLE) {
			h_row(L, 50, MODEL_BAT, hp, List().add(2,5,8,11), 1, LIGHT)
		} else {
			h_snake(L, 50, MODEL_BAT, hp, 7, 14, hk, LIGHT)
		}
	} else .if (shortlevel) {
		p_section(L, 30, SECTION_TOWER)
	} else {
		p_section(L, 30, SECTION_TOWER)
		h_snake(L,  100, MODEL_BAT, WAVE_SNAKE, 6, 14, 5, LIGHT)
		h_snake(L,  300, MODEL_BAT, WAVE_SNAKE, 6, 14, 8, DARK)
		h_row(L,    500, MODEL_SKULL, WAVE_RIPPLE, List().add(2,5,8,11), 1, LIGHT)
		h_row(L,    580, MODEL_SKULL, WAVE_RIPPLE, List().add(3,6,9,12), 1, DARK)
		h_snake(L,  750, MODEL_BAT, WAVE_LOOP, 5, 20, 5, DARK)
		h_snake(L,  830, MODEL_BAT, WAVE_LOOP, 5, 20, 8, LIGHT)
		p_line(L,  1000, MODEL_EYE, 1, 1, lane(6), LIGHT)
		h_snake(L, 1100, MODEL_BAT, WAVE_WIDE, 8, 12, 6.5, DARK)
		h_snake(L, 1350, MODEL_SKULL, WAVE_DIVE, 6, 10, 6.5, LIGHT)
		p_rain2(L, 1550, MODEL_SKULL, 10, 30)
	}
	emitLevel(L)
}

/*
	LEVEL 2 - eyes fill the screen with bullets of their colour; a wide
	snake, loops and a rippling row
*/
level_2_data: {
	.var L = List()
	.if (shortlevel) {
		p_line(L, 50, MODEL_EYE, 2, 60, lane(6), DARK)
	} else {
		p_row(L,     50, MODEL_EYE, List().add(2,10), DARK)
		h_snake(L,  250, MODEL_BAT, WAVE_WIDE, 8, 12, 6.5, LIGHT)
		p_row(L,    450, MODEL_EYE, List().add(4,8), LIGHT)
		h_snake(L,  650, MODEL_BAT, WAVE_LOOP, 6, 18, 5, DARK)
		h_row(L,    850, MODEL_SKULL, WAVE_RIPPLE, List().add(2,5,8,11), 2, LIGHT)
		p_row(L,   1100, MODEL_EYE, List().add(1,6,11), DARK)
		p_rain2(L, 1300, MODEL_SKULL, 14, 25)
	}
	emitLevel(L)
}

/*
	LEVEL 3 - armour of both colours, then the boss (left eye light,
	right eye dark)
*/
level_3_data: {
	.var L = List()
	.if (shortlevel) {
		w_boss(L, 100)
	} else {
		p_row(L,     50, MODEL_BEETLE, List().add(3,10), LIGHT)
		h_snake(L,  200, MODEL_BAT, WAVE_SNAKE, 6, 14, 5, DARK)
		h_snake(L,  300, MODEL_BAT, WAVE_SNAKE, 6, 14, 8, LIGHT)
		p_row(L,    500, MODEL_BEETLE, List().add(3,10), DARK)
		p_row(L,    650, MODEL_EYE, List().add(2,6,10), LIGHT)
		p_rain2(L,  900, MODEL_BAT, 8, 40)
		w_boss(L, 1400)
	}
	emitLevel(L)
}

/*
	LEVEL 4 - crossing swoopers of opposite colours
*/
level_4_data: {
	.var L = List()
	p_swoop(L,   50, 0, 6, 16, LIGHT)
	p_swoop(L,   58, 1, 6, 16, DARK)
	p_row(L,    300, MODEL_EYE, List().add(2,10), LIGHT)
	p_row(L,    320, MODEL_EYE, List().add(6), DARK)
	h_snake(L,  550, MODEL_BAT, WAVE_LOOP, 6, 18, 5, DARK)
	h_snake(L,  559, MODEL_BAT, WAVE_LOOP, 6, 18, 8, LIGHT)
	p_rain2(L,  800, MODEL_SKULL, 16, 22)
	p_line(L,  1000, MODEL_BEETLE, 2, 120, lane(6), DARK)
	emitLevel(L)
}

/*
	LEVEL 5 - everything, both colours
*/
level_5_data: {
	.var L = List()
	p_rain2(L,   50, MODEL_SKULL, 20, 25)
	p_row(L,    150, MODEL_EYE, List().add(1,11), DARK)
	h_snake(L,  400, MODEL_SKULL, WAVE_DIVE, 8, 10, 6.5, LIGHT)
	p_row(L,    600, MODEL_EYE, List().add(4,8), LIGHT)
	p_swoop(L,  700, 1, 8, 14, DARK)
	h_row(L,    950, MODEL_BAT, WAVE_RIPPLE, List().add(2,5,8,11), 1, DARK)
	h_row(L,   1030, MODEL_BAT, WAVE_RIPPLE, List().add(3,6,9,12), 1, LIGHT)
	p_rain2(L, 1200, MODEL_BEETLE, 4, 80)
	emitLevel(L)
}

/*
	LEVEL 6 - final waves and a tougher boss
*/
level_6_data: {
	.var L = List()
	p_swoop(L,   50, 0, 8, 14, DARK)
	p_swoop(L,   57, 1, 8, 14, LIGHT)
	p_row(L,    300, MODEL_EYE, List().add(1,5,9), LIGHT)
	p_row(L,    330, MODEL_EYE, List().add(3,7,11), DARK)
	h_snake(L,  600, MODEL_BAT, WAVE_WIDE, 8, 12, 6.5, DARK)
	h_snake(L,  800, MODEL_SKULL, WAVE_DIVE, 8, 10, 6.5, LIGHT)
	w_boss(L, 1100)
	emitLevel(L)
}

.var NUM_LEVELS = 6
level_table_lo:
	.byte <level_1_data, <level_2_data, <level_3_data, <level_4_data, <level_5_data, <level_6_data
level_table_hi:
	.byte >level_1_data, >level_2_data, >level_3_data, >level_4_data, >level_5_data, >level_6_data

