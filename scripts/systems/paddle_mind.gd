class_name PaddleMind
# @lat: [[level-system#The Hall of Solved Games#Breakout, 2013]]
extends RefCounted
## What moves the paddle of Breakout: a table of what each of three moves is worth (left,
## stay, right), learned the way the real one did in 2013, from the reward alone and by
## replaying what it has seen. It sees where the ball is, which way it drifts and how soon it
## is there, in coarse steps. It keeps the last few balls that came at it and, between two of
## them, plays each again hundreds of times from places it was not standing in (`dream`).
## So it gets good at the balls you play, and it has nothing at all for one it never saw:
## `lost`. No nodes: tests/paddle_mind_probe measures how fast it learns.

const DX := 11        ## steps of 1.5 m from the paddle to the ball
const VX := 5         ## how it drifts
const TZ := 6         ## how soon it is there
const MEMORY := 7     ## balls it keeps
const TICK := 0.1     ## s from one decision to the next
const RATE := 0.25
const LATER := 0.97

var q := PackedFloat32Array()     ## [state * 3 + move]
var seen := PackedInt32Array()    ## how often it has been in each state, dreaming or awake
var balls: Array[PackedVector3Array] = []  ## (x, drift, s until it is there), every TICK
var episode := 0
var dull := 0.16                  ## how much of its chance goes with each episode
var lost := false                 ## it is in a state it has never been in
var speed := 9.0
var half := 3.5                   ## of the paddle, with what the ball adds
var edge := 16.5                  ## how far to the side it can go
var rng := RandomNumberGenerator.new()

func _init() -> void:
	q.resize(DX * VX * TZ * 3)
	seen.resize(DX * VX * TZ)

## The share of its moves that are chance.
func epsilon() -> float:
	return clampf(1.0 - dull * episode, 0.04, 1.0)

static func state(dx: float, vx: float, tz: float) -> int:
	var a := clampi(roundi(dx / 1.5) + 5, 0, DX - 1)
	var b := 0 if vx < -7.0 else (1 if vx < -1.5 else (2 if vx <= 1.5 else (3 if vx <= 7.0 else 4)))
	var c := 0 if tz < 0.2 else (1 if tz < 0.45 else (2 if tz < 0.8 else (3 if tz < 1.3 else (4 if tz < 2.0 else 5))))
	return (a * VX + b) * TZ + c

## The best move it knows there, -1, 0 or 1.
func best(s: int) -> int:
	var i := s * 3
	if q[i] > q[i + 1] and q[i] >= q[i + 2]:
		return -1
	return 1 if q[i + 2] > q[i + 1] else 0

func act(dx: float, vx: float, tz: float) -> int:
	var s := state(dx, vx, tz)
	lost = episode > 0 and seen[s] == 0
	if lost or rng.randf() < epsilon():
		return rng.randi_range(-1, 1)
	return best(s)

## One more ball, as it came.
func watch(ball: PackedVector3Array) -> void:
	episode += 1
	if ball.size() < 2:
		return
	balls.append(ball)
	while balls.size() > MEMORY:
		balls.pop_front()

## Plays `n` of them again, each from somewhere else.
func dream(n: int) -> void:
	if balls.is_empty():
		return
	for k in n:
		var ball := balls[rng.randi() % balls.size()]
		var x := rng.randf_range(-edge, edge)
		var path := PackedInt32Array()
		for i in ball.size():
			var b := ball[i]
			var s := state(b.x - x, b.y, b.z)
			var a := best(s) if rng.randf() > 0.35 and seen[s] > 0 else rng.randi_range(-1, 1)
			path.append(s * 3 + a + 1)
			x = clampf(x + a * speed * TICK, -edge, edge)
		var off := absf(ball[-1].x - x) - half
		var worth := 1.0 if off <= 0.0 else -clampf(0.3 + off / 8.0, 0.0, 1.0)
		for i in range(path.size() - 1, -1, -1):
			var at := path[i]
			seen[at / 3] += 1
			q[at] += RATE * (worth - (0.004 if at % 3 != 1 else 0.0) - q[at])
			var s3 := at - at % 3
			worth = maxf(q[s3], maxf(q[s3 + 1], q[s3 + 2])) * LATER

## The share of `trial` it would catch now, from everywhere: for its display and the probe.
func grade(trial: Array[PackedVector3Array], tries: int = 60) -> float:
	var got := 0
	for k in tries:
		var ball := trial[k % trial.size()]
		var x := lerpf(-edge, edge, (k + 0.5) / tries)
		for b in ball:
			var s := state(b.x - x, b.y, b.z)
			var a := best(s) if seen[s] > 0 else rng.randi_range(-1, 1)
			x = clampf(x + a * speed * TICK, -edge, edge)
		got += int(absf(ball[-1].x - x) <= half)
	return got / float(tries)
