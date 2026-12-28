class_name RuleBook
# @lat: [[level-system#Transfer Learning]]
extends RefCounted
## The rules that can be lent out: five levels' own systems, which start and stop in the middle
## of any other (Transfer makes them, for a replay from the campaign map and for ArchonMemory).
##
## Names, colours and words only. The map reads this, and must not load every robot to do it.

const KINDS := {
	"eye": {"level": "THE HOLLOW", "color": Color(0.62, 0.38, 1.0),
		"text": "The eye opens. In its light, stand still."},
	"cold": {"level": "FROSTBREAK", "color": Color(0.55, 0.85, 1.0),
		"text": "The wind freezes what it finds in the open. ARCHON is in the open.",
		"lent": "The wind freezes what it finds in the open. Have something solid between you and it."},
	"beat": {"level": "NEON ARCADE", "color": Color(1.0, 0.25, 0.75),
		"text": "They fire on the beat. Shoot on it and you hit harder."},
	"dark": {"level": "LIGHTS OUT", "color": Color(1.0, 0.24, 0.12),
		"text": "You see what makes a sound. So do they."},
	"light": {"level": "GROK", "color": Color(0.98, 0.86, 0.45),
		"text": "A quarter of the gravity. Jump."},
}

## What each level takes. An eye and a wind need the sky, and the wind a lee in reach of every
## corner; the dark no lava to step into; a quarter of the gravity a roof, or a player is over
## the wall and gone. Levels that already
## freeze, dance, burn or time what these would (the forge, the basin, the school, the museum, the desk, the loss landscape, floor 42,
## the two times, the dark hall, ARCHON) are not here. tests/transfer_probe plays every one.
const TAKES := {
	"01": ["eye", "cold", "beat"],
	"gpt": ["beat", "light"],
	"gemini": ["eye", "cold", "beat", "dark"],
	"mistral": ["beat", "light"],
	"suburb": ["eye", "cold", "beat"],
	"suburb_boss": ["beat"],
	"claude": ["beat", "dark", "light"],
	"grok": ["eye", "beat"],
	"uplink": ["eye", "cold", "beat", "dark"],
	"overseer": ["cold", "beat", "dark"],
	"alien": ["beat"],
	"assembly": ["beat", "light"],
	"sublevel": ["beat", "dark", "light"],
	"frostbreak": ["eye", "beat"],
	"desert": ["eye", "beat"],
	"neon": ["light"],
	"hivemind": ["beat", "dark", "light"],
	"crucible": ["beat", "light"],
	"titan": ["beat"],
}

static func takes(level: String) -> Array:
	return TAKES.get(level, [])

static func lent_text(kind: String) -> String:
	return KINDS[kind].get("lent", KINDS[kind]["text"])
