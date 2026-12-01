extends ZeeHeldFigure

## What somebody ELSE looks like: the family's default other player ([GSPlayerFigure]) at its stock side tint, with
## the weapon they hold drawn in the right hand ([ZeeHeldFigure]).
## Client side only; top level, placed by the client every frame.
## Somebody else's shot sounds from the counter (`DrAudio.on_weapon`); the hand draws the flash and the tracer.


func _init() -> void:
	channel = "dr.figure"
