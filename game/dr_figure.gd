extends ZeeHeldFigure

## What somebody ELSE looks like: [GSPlayerFigure] at its stock side tint, their weapon drawn in hand.
## Client side only; top level, placed by the client every frame.
## Somebody else's shot sounds from the counter (`DrAudio.on_weapon`); the hand draws the flash and the tracer.


func _init() -> void:
	channel = "dr.figure"
