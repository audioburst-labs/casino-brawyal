class_name OfficeLayout
extends RefCounted
## Where everything sits on the Act II floorplan (`assets/map/act2_floorplan.jpg`,
## 1920 x 1072, build 1.35): the reception on the left, a corridor running right
## to the CEO's corner office, and the rooms of each stop off it. Stops 5 (the
## Floor Manager's conference room) and 6's middle room sit IN the corridor.
## Positions were measured off the painting by eye, like `FloorplanLayout`'s;
## regenerating the painting means measuring them again.
##
## Rooms are indexed the way the floor graph lists a stop's slots
## (`data/encounters/act2_floor.json`: top, then mid, then bottom), so a room here
## and an option's `slot` are the same number.

const STAGE := Vector2(1920, 1072)
const FIRST_STOP := 1
const LAST_STOP := 10
const HALL_Y := 545.0
const HALL_START_X := 190.0
const HALL_END_X := 1650.0

## The corridor x in front of each stop (1 to 10).
const COLUMNS := [190.0, 312.0, 493.0, 680.0, 865.0, 1050.0, 1235.0, 1420.0, 1600.0, 1775.0]

## Per stop, per slot (graph order): the room's floor and where its marker sits.
const ROOMS := [
	[{"rect": Rect2(38, 318, 210, 410), "token": Vector2(150, 530)}],
	[{"rect": Rect2(250, 320, 122, 140), "token": Vector2(312, 400)},
		{"rect": Rect2(250, 655, 124, 115), "token": Vector2(312, 712)}],
	[{"rect": Rect2(430, 100, 126, 202), "token": Vector2(493, 240)},
		{"rect": Rect2(438, 808, 118, 116), "token": Vector2(497, 866)}],
	[{"rect": Rect2(615, 100, 126, 206), "token": Vector2(678, 240)},
		{"rect": Rect2(622, 808, 118, 116), "token": Vector2(681, 866)}],
	[{"rect": Rect2(797, 420, 138, 252), "token": Vector2(866, 560)}],
	[{"rect": Rect2(988, 100, 126, 202), "token": Vector2(1050, 240)},
		{"rect": Rect2(988, 485, 126, 130), "token": Vector2(1050, 552)},
		{"rect": Rect2(988, 805, 126, 120), "token": Vector2(1050, 866)}],
	[{"rect": Rect2(1173, 100, 126, 202), "token": Vector2(1235, 240)},
		{"rect": Rect2(1173, 808, 120, 116), "token": Vector2(1233, 866)}],
	[{"rect": Rect2(1358, 100, 126, 206), "token": Vector2(1420, 240)},
		{"rect": Rect2(1360, 808, 120, 116), "token": Vector2(1420, 866)}],
	[{"rect": Rect2(1545, 318, 115, 145), "token": Vector2(1602, 400)},
		{"rect": Rect2(1545, 652, 115, 118), "token": Vector2(1602, 712)}],
	[{"rect": Rect2(1665, 318, 220, 450), "token": Vector2(1776, 545)}],
]

## Flavour for the hover card, per stop and slot. Nothing depends on them.
## The approved design's names (patch 1.32).
const NAMES := [
	["Lobby"],
	["Small Meeting Room", "Back Office"],
	["Meeting Room 3A", "Meeting Room 3C"],
	["HR Office", "Slot Testing Lab"],
	["Conference Room"],
	["Analyst Desks", "Interview Room", "Project Office"],
	["War Room", "Print Room"],
	["Monetization Office", "Storage Room"],
	["Supply Closet", "Nap Room"],
	["CEO Corner Office"],
]


static func slot_count(stop: int) -> int:
	return (ROOMS[clampi(stop, 1, 10) - 1] as Array).size()


static func column_x(stop: int) -> float:
	return float(COLUMNS[clampi(stop, 1, 10) - 1])


static func room_rect(stop: int, slot: int) -> Rect2:
	var rooms: Array = ROOMS[clampi(stop, 1, 10) - 1]
	return (rooms[clampi(slot, 0, rooms.size() - 1)] as Dictionary).rect


static func token_position(stop: int, slot: int) -> Vector2:
	var rooms: Array = ROOMS[clampi(stop, 1, 10) - 1]
	return (rooms[clampi(slot, 0, rooms.size() - 1)] as Dictionary).token


## Is this room above the corridor (its label goes over the marker)?
static func is_above(stop: int, slot: int) -> bool:
	return token_position(stop, slot).y < HALL_Y - 60.0


## Is it in the corridor itself (no doorway line to draw)?
static func in_hall(stop: int, slot: int) -> bool:
	return absf(token_position(stop, slot).y - HALL_Y) <= 60.0


## The doorway on the corridor side of a room.
static func door_position(stop: int, slot: int) -> Vector2:
	var rect := room_rect(stop, slot)
	if in_hall(stop, slot):
		return token_position(stop, slot)
	if is_above(stop, slot):
		return Vector2(column_x(stop), rect.end.y)
	return Vector2(column_x(stop), rect.position.y)


## Where Ace stands: in the corridor before the stop, stepped back from a room
## that sits in the corridor so he does not cover its marker.
static func ace_position(stop: int) -> Vector2:
	var x := column_x(stop)
	for slot in slot_count(stop):
		if in_hall(stop, slot):
			x -= 95.0
			break
	return Vector2(x, HALL_Y)


## The painted vertical hallway between stop s and stop s + 1 (index s - 1): the
## splitting tree's corridors run along these (patch 1.32, the approved Act II
## Floorplan Map design: "orthogonal paths through the vertical hallway"). The
## last one is the hallway left of stop 9, which the design routes the CEO's
## corridors through too.
const HALLWAYS := [228.0, 405.0, 592.0, 770.0, 960.0, 1140.0, 1320.0, 1520.0, 1520.0]


## A corridor from a room at `stop` to a room at `stop + 1`, as a polyline:
## out of the first room level with its marker, along the hallway, and into the
## next room level with its marker.
static func corridor(stop: int, from_slot: int, to_slot: int) -> PackedVector2Array:
	var start := token_position(stop, from_slot)
	var end := token_position(stop + 1, to_slot)
	var x := float(HALLWAYS[clampi(stop, 1, HALLWAYS.size()) - 1])
	var points := PackedVector2Array([start])
	if not is_equal_approx(start.x, x):
		points.append(Vector2(x, start.y))
	if not is_equal_approx(start.y, end.y):
		points.append(Vector2(x, end.y))
	points.append(end)
	return points


static func room_name(stop: int, slot: int) -> String:
	var names: Array = NAMES[clampi(stop, 1, 10) - 1]
	return str(names[clampi(slot, 0, names.size() - 1)])
