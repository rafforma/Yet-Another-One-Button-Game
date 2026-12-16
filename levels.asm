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
	.eval L.add(t*65536 + model*256 + x)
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
		spawnAt(floor(v/65536), mod(floor(v/256),256), mod(v,256), 50)
	}
	.word $ffff
}

.var shortlevel = cmdLineVars.containsKey("shortlevel")   // test builds only

/*
	LEVEL 1 - skulls only, learn to shoot and turn
*/
level_1_data: {
	.var L = List()
	.if (shortlevel) {
		w_line(L, 50, MODEL_SKULL, 3, 60, lane(6))
	} else {
		w_line(L,   50, MODEL_SKULL, 3, 80, lane(6))
		w_sweep(L,  350, MODEL_SKULL, 6, 45, 0, 2)
		w_sweep(L,  650, MODEL_SKULL, 6, 45, 13, -2)
		w_rain(L,  950, MODEL_SKULL, 12, 50)
		w_row(L, 1600, MODEL_SKULL, List().add(1,12))
		w_row(L, 1700, MODEL_SKULL, List().add(4,9))
		w_row(L, 1800, MODEL_SKULL, List().add(1,6,12))
	}
	emitLevel(L)
}

/*
	LEVEL 2 - bats zig-zag
*/
level_2_data: {
	.var L = List()
	.if (shortlevel) {
		w_line(L, 50, MODEL_BAT, 2, 80, lane(6))
	} else {
		w_line(L,   50, MODEL_BAT,   2, 150, lane(6))
		w_rain(L,  350, MODEL_SKULL, 10, 45)
		w_rain(L,  400, MODEL_BAT,   4, 110)
		w_sweep(L,  900, MODEL_BAT,   5, 60, 1, 3)
		w_rain(L, 1250, MODEL_SKULL, 12, 35)
		w_rain(L, 1300, MODEL_BAT,   4, 100)
	}
	emitLevel(L)
}

/*
	LEVEL 3 - armoured beetles, then the first boss
*/
level_3_data: {
	.var L = List()
	.if (shortlevel) {
		w_line(L, 50, MODEL_BEETLE, 1, 1, lane(6))
		w_boss(L, 200)
	} else {
		w_line(L,   50, MODEL_BEETLE, 1, 1, lane(6))
		w_row(L,  250, MODEL_BEETLE, List().add(2,10))
		w_rain(L,  500, MODEL_SKULL,  10, 40)
		w_line(L,  550, MODEL_BEETLE, 3, 150, lane(7))
		w_sweep(L, 1050, MODEL_BAT,    6, 45, 12, -2)
		w_rain(L, 1350, MODEL_SKULL,  8, 40)
		w_boss(L, 1800)
	}
	emitLevel(L)
}

/*
	LEVEL 4 - eyes shoot back
*/
level_4_data: {
	.var L = List()
	w_line(L,   50, MODEL_EYE,    1, 1, lane(6))
	w_rain(L,  200, MODEL_SKULL,  6, 50)
	w_row(L,  550, MODEL_EYE,    List().add(1,11))
	w_rain(L,  750, MODEL_SKULL,  12, 35)
	w_line(L,  800, MODEL_EYE,    2, 250, lane(5))
	w_rain(L, 1250, MODEL_BAT,    6, 70)
	w_line(L, 1300, MODEL_BEETLE, 2, 150, lane(8))
	emitLevel(L)
}

/*
	LEVEL 5 - everything at once
*/
level_5_data: {
	.var L = List()
	w_rain(L,   50, MODEL_SKULL,  20, 30)
	w_rain(L,  100, MODEL_BAT,    6, 90)
	w_rain(L,  300, MODEL_BEETLE, 3, 200)
	w_line(L,  400, MODEL_EYE,    2, 450, lane(3))
	w_sweep(L, 1000, MODEL_SKULL,  8, 25, 0, 1)
	w_sweep(L, 1250, MODEL_SKULL,  8, 25, 13, -1)
	w_rain(L, 1500, MODEL_BAT,    5, 50)
	emitLevel(L)
}

/*
	LEVEL 6 - final wave and a tougher boss
*/
level_6_data: {
	.var L = List()
	w_rain(L,   50, MODEL_SKULL,  16, 30)
	w_rain(L,   80, MODEL_BAT,    6, 80)
	w_row(L,  300, MODEL_EYE,    List().add(2,10))
	w_rain(L,  500, MODEL_BEETLE, 3, 150)
	w_rain(L, 1100, MODEL_SKULL,  10, 25)
	w_boss(L, 1600)
	emitLevel(L)
}

.var NUM_LEVELS = 6
level_table_lo:
	.byte <level_1_data, <level_2_data, <level_3_data, <level_4_data, <level_5_data, <level_6_data
level_table_hi:
	.byte >level_1_data, >level_2_data, >level_3_data, >level_4_data, >level_5_data, >level_6_data

/*
	ENDLESS - new enemy types join in, spawns get closer, boss at the end.
	When it ends it starts again, faster.
*/
endless_timeline: {
	.var L = List()
	.var t = 100
	.var n = shortlevel ? 10 : 250
	.for (var i=0;i<n;i++) {
		.var r = rand(100)
		.var m = MODEL_SKULL
		.if (i >= 30 && r < 25) .eval m = MODEL_BAT
		.if (i >= 70 && r >= 25 && r < 37) .eval m = MODEL_BEETLE
		.if (i >= 120 && r >= 37 && r < 45) .eval m = MODEL_EYE
		ev(L, t, m, lane(rand(14)))
		.eval t = t + max(22, 60 - floor(i/4))
	}
	w_boss(L, t + 150)
	emitLevel(L)
}
