extends RefCounted

const DrGame := preload("../dr_game.gd")

## The wire format for everything that is not a snapshot or an input.
##
## Encoders and decoders in pairs, and nothing checks that they are inverses for you —
## `headless_net` round-trips every one of them, because this family has already shipped a
## serialisation whose two ends never met: gs-moderation wrote `"voice muted"` and read
## back a warning, and the one thing that addon existed for silently did nothing.
##
## [b]The course is a document, and it travels whole.[/b] `STAGE` carries the normalised
## document a server built (see [DrCourseDoc]), deflated: a client builds the identical course
## from it and needs no course files of its own. After that a trap is one `TRAP` event — which
## trap, and the tick it was pressed on — and nothing more, because every part of a trap is a
## function of those two numbers and the tick (see [DrCourse]). What a snapshot carries is
## players.

enum Kind {
	## Who you are, how fast the server ticks, and how long each part of a round is.
	HELLO,
	## The course, as a document. Build it from this.
	STAGE,
	## A player is in the world: net id, name, side, face.
	JOIN,
	LEAVE,
	## A player changed sides: the draw at the top of a round.
	TEAM,
	## The round clock and the numbers a client cannot count for itself.
	CLOCK,
	## A round began or ended, and who won.
	ROUND,
	## The round moved on: countdown, run, showdown.
	PHASE,
	## Somebody is out, and what did it.
	DEATH,
	## Somebody was handed a weapon.
	ARMED,
	## Text for one player.
	NOTICE,
	## One routed chat line.
	CHAT,
	## What this one player's camera is on now that they are out. To its owner only.
	SPECTATE,
	## A runner reached the end.
	FINISHED,
	## A trap was pressed, on a tick, by somebody.
	TRAP,
	## Your shot landed: where, whether it killed, whether to the head. To the shooter only.
	HIT,
	## The course's toys: its id, then their net ids in toy order (both ends build them in the
	## same order from the course). After STAGE, and to a joiner after theirs.
	TOYS,
	## A gun hit the floor: its id, weapon, ammunition, pose, velocity, life left and whether it already rests.
	WEAPON_DROP,
	## A dropped gun came to rest where it lies.
	WEAPON_SETTLED,
	## A dropped gun is gone: taken, timed out or cleared.
	WEAPON_GONE,
	## A player's gun left their hands (thrown or dropped dead): who and which. Encoded as ARMED is.
	WEAPON_LOST,
}

enum Ask {
	## I have built my world and can receive. Tell me everything in it.
	READY,
	## I typed a line. The server decides what channel it lands on and who hears it.
	SAY,
	## I am out: show me the next person, the previous one, or the other camera.
	SPECTATE,
	## I am out: take me into the free camera, or back onto a player from it.
	ROAM,
	## Switch my flashlight.
	FLASHLIGHT,
	## Throw the gun in my hand.
	DROP_WEAPON,
}

## The bodies are written and read in gs-sim (deathrun_port/net/events.rs), which refuses a
## truncated one; the widths here are the ones it uses.
const NAME_BYTES := 64
const ID_BYTES := 64
const TEXT_BYTES := 256

## The largest stage a reader accepts: [DrCourseDoc.WIRE_LIMIT] and its header.
const STAGE_BYTES := 65536 + 16

## The most an avatar document may take in a JOIN. One slot is about eighty bytes; the rest
## is room for slots this game does not have yet, and a cap that a hostile document cannot
## talk its way past.
const AVATAR_BYTES := 1024

## Where a body may be, in metres, on the wire.
##
## [b]Read from [DrGame], not written here.[/b] A quantised position is decoded against this
## range, so two files holding two numbers do not lose precision — they put the thing
## somewhere else. game-fatal-contact had exactly this, 256 against 128, in two files that each
## looked right on its own.
const WORLD_EXTENT := DrGame.NET_WORLD_EXTENT
const POS_BITS := 24


## A side, which is 1 or 2, in three bits so a third side is not a change to the wire.
const TEAM_BITS := 3

## Phases, three bits: four of them and room for four more.
const PHASE_BITS := 3


static func kind_name(kind: int) -> String:
	var names := Kind.keys()
	return String(names[kind]) if kind >= 0 and kind < names.size() else "?"


static func ask_name(ask: int) -> String:
	var names := Ask.keys()
	return String(names[ask]) if ask >= 0 and ask < names.size() else "?"


# --- Chat ------------------------------------------------------------------

## A chat line's own field widths. Wider than the rules allow, so a rule can be raised
## without the wire silently truncating what it lets through.
const CHAT_BYTES := 200
const CHAT_CHANNEL_BYTES := 24
const CHAT_KEY_BYTES := 48
const CHAT_KIND_BITS := 4


## Whether every [enum GSChatMessage.Kind] fits in [constant CHAT_KIND_BITS]. gs-chat owns
## that enum, so it can grow under this game; headless_net reads this.
static func chat_kinds_fit() -> bool:
	return GSChatMessage.KIND_NAMES.size() <= (1 << CHAT_KIND_BITS)
