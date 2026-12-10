class_name ElevatorRules
extends RefCounted
## Act II's accordion doors (designer's mock "Act II Elevator Doors", patch
## 1.33): the office's answer to the casino's drapes. Pure numbers, so the
## idle twitch, the ride and the sticker layout are tested without a window.
##
## Units: the mock was drawn on a 1440 px wide screen, so every length here is
## in those pixels and the presenter scales by `view.x / MOCK_W`. A door is a
## folding steel SHEET (`SHEET_W` x `SHEET_H` when fully unfolded) pulled by a
## POST at its leading edge.

const MOCK_W := 1440.0
const SHEET_W := 704.0
const SHEET_H := 760.0
const POST_W := 16.0
const PLEATS := 18

## Parked: how much of the screen each door covers at rest, post included.
const PARKED_PX := 43.0
const PARKED_MAP_PX := 25.0
## How far the door twitches in when it tries to close on Ace.
const NUDGE_PX := 18.0
const NUDGE_MAP_PX := 11.0
## On the map the floor plan shrinks to sit between the doors: this much of
## the screen width is kept clear on each side.
const MAP_MARGIN := 0.035

## The twitch repeats this often (the mock's default; 3 and 8 were the options).
const IDLE_PERIOD := 10.0
## The twitch itself always takes this long, whatever the gap: `twitch` and
## `flash` are fractions of this base cycle, so a longer period only lengthens
## the quiet before it (designer, patch 1.35: every 10 s, it was 5).
const TWITCH_CYCLE := 5.0
## At rest the doors sit in shadow, like the drapes in Act I.
const IDLE_SHADE := 0.55

## The ride: unfold, stay shut while the screen swaps (clang, floor tick,
## ding), fold away. 2.05 s in all, against the curtain's 1.5 s, so a sticker
## can be read.
const CLOSE_SEC := 0.55
const SHUT_SEC := 0.75
const OPEN_SEC := 0.75
const KNOCK_SEC := 0.24
const KNOCK_PX := 10.0

## The stickers the staff have slapped on the doors. `x` is the distance from
## the door's leading edge (the post) to the sticker's near side, `y` from the
## top, both in sheet pixels; `rot` in degrees. Only drawn during a ride.
const STICKERS: Array[Dictionary] = [
	{"kind": "suit_spade", "side": "left", "x": 430.0, "y": 90.0, "w": 104.0, "h": 104.0, "rot": -9.0},
	{"kind": "hate_my_job", "side": "left", "x": 110.0, "y": 250.0, "w": 230.0, "h": 104.0, "rot": 4.0},
	{"kind": "suit_heart", "side": "left", "x": 330.0, "y": 470.0, "w": 92.0, "h": 92.0, "rot": 13.0},
	{"kind": "okayest", "side": "left", "x": 520.0, "y": 330.0, "w": 150.0, "h": 150.0, "rot": -12.0},
	{"kind": "lean_on_doors", "side": "left", "x": 40.0, "y": 590.0, "w": 196.0, "h": 58.0, "rot": 0.0},
	{"kind": "suit_club", "side": "right", "x": 400.0, "y": 210.0, "w": 104.0, "h": 104.0, "rot": 10.0},
	{"kind": "suit_diamond", "side": "right", "x": 150.0, "y": 520.0, "w": 96.0, "h": 96.0, "rot": -15.0},
	{"kind": "kpis", "side": "right", "x": 70.0, "y": 140.0, "w": 210.0, "h": 76.0, "rot": -5.0},
	{"kind": "dreams_casino", "side": "right", "x": 440.0, "y": 400.0, "w": 250.0, "h": 60.0, "rot": 7.0},
	{"kind": "synergy", "side": "right", "x": 300.0, "y": 636.0, "w": 120.0, "h": 120.0, "rot": -8.0},
]

## The twitch, as (time in the cycle, how far in): parked, creep in, bump into
## Ace and bounce back a little, pull back past parked, settle.
const _TWITCH := [
	Vector2(0.0, 0.0), Vector2(0.70, 0.0), Vector2(0.79, 1.0), Vector2(0.82, 0.667),
	Vector2(0.84, 0.889), Vector2(0.91, -0.222), Vector2(0.95, 0.0), Vector2(1.0, 0.0),
]


## Each door's width at rest, as a fraction of the screen width.
static func parked_fraction(on_map: bool) -> float:
	return (PARKED_MAP_PX if on_map else PARKED_PX) / MOCK_W


static func nudge_fraction(on_map: bool) -> float:
	return (NUDGE_MAP_PX if on_map else NUDGE_PX) / MOCK_W


## How far in the door is at `t` (0..1) through one idle cycle: 0 parked,
## 1 at the bump, a little below 0 as it pulls back.
static func twitch(t: float) -> float:
	t = fposmod(t, 1.0) if t != 1.0 else 1.0
	for i in range(1, _TWITCH.size()):
		var a: Vector2 = _TWITCH[i - 1]
		var b: Vector2 = _TWITCH[i]
		if t <= b.x:
			var f := (t - a.x) / maxf(0.0001, b.x - a.x)
			return lerpf(a.y, b.y, f * f * (3.0 - 2.0 * f))
	return 0.0


## The safety edge goes amber when the door meets Ace: 0 blue, 1 amber.
static func flash(t: float) -> float:
	t = fposmod(t, 1.0)
	if t < 0.77 or t > 0.93:
		return 0.0
	if t < 0.80:
		return (t - 0.77) / 0.03
	if t <= 0.88:
		return 1.0
	return 1.0 - (t - 0.88) / 0.05


## Closure (0 parked, 1 shut) through the unfolding: it picks up speed.
static func closing(t: float) -> float:
	t = clampf(t, 0.0, 1.0)
	return t * t * (2.2 - 1.2 * t)


## Closure through the folding away: fast at first, easing into parked.
static func opening(t: float) -> float:
	t = clampf(t, 0.0, 1.0)
	return pow(1.0 - t, 3.0)


## The clang as they meet: how far the doors bounce back (0..1 of KNOCK_PX).
static func knock(t: float) -> float:
	t = clampf(t, 0.0, 1.0)
	return t / 0.4 if t < 0.4 else (1.0 - t) / 0.6


## Each door's width as a fraction of the screen, from parked to half.
static func door_fraction(parked: float, closure: float) -> float:
	return parked + (0.5 - parked) * closure


## Where the idle clock is in the twitch's base cycle: 0 while the doors rest,
## then the same 5 s cycle at the END of each `IDLE_PERIOD`.
static func cycle_at(clock: float) -> float:
	var local := fposmod(clock, IDLE_PERIOD)
	return maxf(0.0, local - (IDLE_PERIOD - TWITCH_CYCLE)) / TWITCH_CYCLE
