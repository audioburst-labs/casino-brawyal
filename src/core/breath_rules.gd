class_name BreathRules
extends RefCounted
## Idle breathing (build 1.32, second try): the whole figure stretches a touch taller
## and a touch narrower from its soles, then settles, once every PERIOD seconds. It
## is a plain node scale (the usual way to breathe a single painted sprite), so the
## picture is never remapped or resampled by a shader.

## One full breath, in seconds (designer: "3.5 second cycle").
const PERIOD := 3.5
## Designer's strength: 1.1 of the mock's amount.
const STRENGTH := 1.1
## Taller at a full breath, at strength 1 (the mock's option A).
const STRETCH := 0.028
## Narrower at a full breath, at strength 1, so the figure keeps its volume.
const SQUEEZE := 0.012
## The inhale takes this share of the cycle, a little quicker than the exhale.
const INHALE := 0.42

static var _soles: Dictionary = {}


## 0 at rest, 1 at a full breath, smooth at both ends. `phase` is 0..1 through the
## cycle.
static func curve(phase: float) -> float:
	var p := fposmod(phase, 1.0)
	if p < INHALE:
		return 0.5 - 0.5 * cos(PI * p / INHALE)
	return 0.5 + 0.5 * cos(PI * (p - INHALE) / (1.0 - INHALE))


## The node scale at this point in the cycle.
static func scale_at(phase: float) -> Vector2:
	var e := curve(phase)
	return Vector2(1.0 - SQUEEZE * STRENGTH * e, 1.0 + STRETCH * STRENGTH * e)


## Where the soles of the feet are in a texture, as a fraction of its height from
## the top. The scale is pinned there so the feet stay planted.
static func soles_of(texture: Texture2D) -> float:
	if texture == null:
		return 1.0
	var key := texture.resource_path
	if key != "" and _soles.has(key):
		return _soles[key]
	var found := 1.0
	var image := texture.get_image()
	if image != null and image.get_height() > 0:
		var rect := image.get_used_rect()
		if rect.size.y > 0:
			found = float(rect.end.y) / image.get_height()
	if key != "":
		_soles[key] = found
	return found
