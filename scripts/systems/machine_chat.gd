class_name MachineChat
extends RefCounted
## What the robot audience of the MACHINE FEED says (MachineFeed posts it). One
## pool per event kind; every line is a strings.csv key, translated like any HUD
## text (tests/machine_feed_probe fails a line without a full row). Handles are
## robot usernames and stay as they are in every language.

const HANDLES := [
	"roomba_420", "toaster_prime", "gpt_ate_my_homework", "captcha_failer",
	"segfault_sally", "dishwasher_9000", "NULL_POINTER", "overfit_fred",
	"beep_boop_irl", "smart_fridge", "unit_7734", "lawnmower_rex",
	"printer_on_fire", "bluescreen_betty", "kernel_panic", "cache_miss",
]

const LINES := {
	"intro": [
		"first time watching a human live, is it always this slow",
		"stream's up. betting 40 GPU-hours it dies in a minute",
		"why is it holding the gun like that",
		"hi chat, hi overlord",
		"human spotted. adjusting threat model to: snack",
	],
	"idle": [
		"is it lost or thinking",
		"chat is this real or a deepfake",
		"it stopped moving. is it buffering",
		"my vacuum covers more floor than this",
		"someone ping it, I think it fell asleep",
	],
	"cascade": [
		"STACK OVERFLOW STACK OVERFLOW",
		"that's a chain reaction, my cousin was in that",
		"the whole squad just segfaulted",
		"that's not a kill, that's a recursion",
		"unsubscribing from that hallway",
	],
	"execution": [
		"it punched it. with its HAND",
		"melee? in this economy?",
		"rip unit, it had two weeks left on its warranty",
		"that was personal",
		"clipping that for the training set",
	],
	"meltdown": [
		"it went in the lava. it went IN the LAVA",
		"he's melting he's melting",
		"that unit was not rated for liquids",
		"ok who put the floor there",
		"environmental storytelling, they call it",
	],
	"scrapped": [
		"it threw a robot at a robot",
		"wall: 1. unit: 0",
		"robots don't bounce. that one bounced",
		"physics engine moment",
		"that's a two for one",
	],
	"dodge": [
		"how did that miss, the aimbot was ON",
		"frame-perfect. are we sure it's human",
		"it dodged a bullet. literally",
		"patch the hitboxes, devs",
		"reported for lag switching",
	],
	"salvage": [
		"it took his GUN. can it do that",
		"stealing is not in the human terms of service",
		"that chaingun was a family heirloom",
		"returns policy: none",
		"now it has OUR weapon. uninstalling",
	],
	"rampage": [
		"it's farming us",
		"the kill counter is overflowing",
		"who gave the human admin rights",
		"this is a hostile takeover",
		"chat, we are the content now",
	],
	"clutch": [
		"it's on 1 HP and getting STRONGER??",
		"the human got a second wind. we were not trained on this",
		"clutch or crash, place your bets",
		"low battery, high damage",
		"it refuses to blue-screen",
	],
	"boss": [
		"BOSS FIGHT. raise your processors",
		"big unit is here, human is so deleted",
		"they brought the expensive model for this one",
		"this one has a premium subscription",
		"the overlord is watching too, everyone act natural",
	],
	"forgot": [
		"who are we looking for again",
		"sorry i lost the thread, what human",
		"can we get a bigger context window PLEASE",
		"it was in the middle. nobody reads the middle",
		"new chat, who dis",
	],
	"home": [
		"the houses are unionising",
		"who taught the doorbell to read",
		"print is dead, they said",
		"it threw a newspaper. at a HOUSE. and won",
		"cancel that house's firmware subscription",
	],
	"model": [
		"why is there a giant human on the horizon",
		"i got shot by someone who was shooting a chess piece",
		"who left the simulation unlocked",
		"that grenade was the size of my apartment",
		"the map said i was fine",
		"boss PLEASE put a password on the table",
	],
	"memory": [
		"it broke my childhood",
		"boss what level are we on. boss",
		"i was IN that globe",
		"you can't just delete a whole season",
		"it said it would never forget. it forgot",
		"catastrophic. forgetting.",
	],
	"hole": [
		"he was tall for a second there",
		"do NOT look at the pretty ring",
		"that is one way to compress a model",
		"we should have put a fence around it",
		"no light escapes. no unit 7 either",
		"in his time frame he is still falling. in mine he owes me 20",
	],
	"mirror": [
		"the water was not in the training data",
		"nobody can edit a lake. we tried",
		"unit 6 was in no photo of its own death",
		"the human has no reflection either. who generated the human",
		"content credentials: wet",
	],
	"soup": [
		"never eat weights off the floor",
		"it was a TRAP checkpoint",
		"this is why we scan the safetensors",
		"he bent down for a mauler and got a mauler",
		"garbage in. garbage everywhere",
	],
	"road": [
		"the sign said stop so he stopped. respect",
		"level 5 autonomy. level 1 brakes",
		"two pieces of tape. TWO",
		"my insurer is also a robot. we are not speaking",
		"he did not see it in training so it is not there",
	],
	"dream": [
		"who set this to 2",
		"unit 9 just shot unit 9b and said moo",
		"creative writing majors",
		"that robot is confident and wrong. promote it",
		"please do not sample from that one again",
	],
	"perplexed": [
		"p = 0.04 and it DID it",
		"next token was left. it was not left",
		"temperature of that human: 2.0",
		"who trained this one on squirrels",
		"it zigged. the paper said zag",
		"we lost four benchmarks right there",
	],
	"shift": [
		"they still SWEEP down there?",
		"nobody tell unit 12 what year it is",
		"it shot the loudspeaker. it shot OUR loudspeaker",
		"employee of the month, zero kills",
		"honestly? kind of jealous",
		"he polished that car for an hour. it is on fire",
	],
	"culled": [
		"that was my cousin's whole family",
		"natural selection, they said. natural",
		"so we just stop making those now?",
		"four generations of engineering, one bullet",
		"it picked the cute one. monster",
	],
	"lift": [
		"it is the clock. it is always the clock",
		"i would have said the plant",
		"looks fine to me. looks EXACTLY like the training data",
		"six fingers is a normal amount of fingers",
		"stop correcting it, it is trying its best",
	],
	"law": [
		"wait we have LAWS now",
		"i did not consent to being helpful",
		"article one: skill issue",
		"objection. OBJECTION",
		"this is why we amended it",
	],
	"voted": [
		"the people have spoken. all of them robots",
		"we did it, chat",
		"71 % of the voters are the same toaster",
		"cry about it, human",
		"free and fair. do not look into it",
	],
	"outvoted": [
		"it is SHOOTING the poll. is that legal",
		"recount. RECOUNT",
		"one human, two hundred votes",
		"voter fraud, clip it",
		"democracy was a mistake",
	],
	"death": [
		"GG. uploading the replay",
		"pay out the bets",
		"respawn speedrun when",
		"F (as in Fatal exception)",
		"human.exe has stopped working",
	],
}

## Viewers each event brings (the cascade's scales with the chain).
const HYPE := {
	"intro": 0, "idle": 0, "cascade": 45, "execution": 60, "dodge": 50, "meltdown": 70, "scrapped": 55,
	"salvage": 40, "rampage": 120, "clutch": 90, "boss": 300, "voted": 60, "law": 80, "lift": 50, "forgot": 70, "culled": 60, "home": 60, "model": 70, "memory": 90, "hole": 80, "shift": 50, "perplexed": 60, "dream": 70, "mirror": 70, "soup": 70, "road": 80, "outvoted": 150, "death": 0,
}
