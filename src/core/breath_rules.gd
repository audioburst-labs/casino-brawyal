class_name BreathRules
extends RefCounted
## Idle breathing (build 1.32, from the designer's mock option B): the chest and
## head lift and the ribcage widens while the hips and feet stay planted, one full
## breath every PERIOD seconds. The motion itself is the flash shader's `breath`
## uniform (it remaps the sprite's rows); this is the pure part: the breath curve
## and where a sprite's body starts and ends.

## One full breath, in seconds (designer: "3.5 second cycle").
const PERIOD := 3.5
## Designer's strength: 1.1 of the mock's amount.
const STRENGTH := 1.1
## Chest and head rise, as a fraction of the body's height at strength 1.
const RISE := 0.020
## How much the ribcage widens at full breath, at strength 1.
const WIDEN := 0.022
## How far the drawn quad is extended above the picture, as a fraction of its
## height. The painted heads sit just under the top edge, so without this the
## lifting head would be clipped.
const PAD := 0.04
## The inhale takes this share of the cycle, so it is a little quicker than the
## exhale.
const INHALE := 0.42

static var _extents: Dictionary = {}


## 0 at rest, 1 at a full breath, smooth at both ends. `phase` is 0..1 through the
## cycle.
static func curve(phase: float) -> float:
	var p := fposmod(phase, 1.0)
	if p < INHALE:
		return 0.5 - 0.5 * cos(PI * p / INHALE)
	return 0.5 + 0.5 * cos(PI * (p - INHALE) / (1.0 - INHALE))


## Where the opaque figure starts and ends in a texture, as fractions of its
## height: x is the top of the head, y the soles of the feet. The shader weights
## its movement by height between them, so the feet stay still.
static func extent_of(texture: Texture2D) -> Vector2:
	if texture == null:
		return Vector2(0.0, 1.0)
	var key := texture.resource_path
	if key != "" and _extents.has(key):
		return _extents[key]
	var found := Vector2(0.0, 1.0)
	var image := texture.get_image()
	if image != null and image.get_height() > 0:
		var rect := image.get_used_rect()
		if rect.size.y > 0:
			found = Vector2(float(rect.position.y) / image.get_height(),
				float(rect.end.y) / image.get_height())
	if key != "":
		_extents[key] = found
	return found


## The shader's `rise_uv` for a figure of this extent: how far the head lifts, in
## texture-height units. It must fit in the room above the head plus `PAD`.
static func rise_for(extent: Vector2) -> float:
	return RISE * STRENGTH * maxf(extent.y - extent.x, 0.0)
