class_name ThreeLaws
# @lat: [[meta-systems#Runaround]]
extends RefCounted
## The Three Laws of Robotics (Isaac Asimov, 1942) as the pulls of a robot between an order and a
## danger, in numbers and nothing else: how strong each is, and where that puts the robot. The event
## that shows them is Runaround. tests/three_laws_probe.
##
## The order pulls it in, equally hard wherever it is. The danger pushes it out, four times as hard
## at half the way. It ends up going round where the two are equal. Harm to a human is no third
## force: past `need` it does not weigh against the others, it switches them off.

const HOME := 4.4                 ## m from the danger where an order said once and a calm robot balance
const LOUDER := 1.65              ## times the pull for every time the order is repeated
const FEAR := 90.0                ## damage that doubles the push of a calm robot
const CALM := 0.05                ## of the push it gets over in a second
const BOLTS := 6.6                ## m from the danger at which it stops coming back
const WINDOW := 3.0               ## s for which harm to a human counts

var pull := 1.0                   ## of the Second Law
var push := 1.0                   ## of the Third
var need := 0.3                   ## of the health a human had, for the First
var _harm: Dictionary = {}        ## human -> [[when, how much], ...]
var _now := 0.0

func order() -> void:
	pull *= LOUDER

func hurt(damage: float) -> void:
	push += damage / FEAR

## A human has been hurt where the robot could see it.
func harm(who: int, amount: float) -> void:
	if not _harm.has(who):
		_harm[who] = []
	(_harm[who] as Array).append([_now, amount])

func tick(delta: float) -> void:
	_now += delta
	push = maxf(1.0, push - CALM * delta)
	for who: int in _harm.keys():
		_harm[who] = (_harm[who] as Array).filter(func(h: Array) -> bool: return _now - h[0] < WINDOW)

## Where the robot goes round, m from the danger.
func balance() -> float:
	return HOME * sqrt(push / pull)

## 0..1: how near the First Law is to counting for `who`, who has `health` left. It goes by what
## they had: 12 points are more to somebody with 40 than to somebody with 100.
func first(who: int, health: float) -> float:
	var lost := 0.0
	for h: Array in _harm.get(who, []):
		lost += h[1]
	return clampf(lost / maxf(0.01, need * (health + lost)), 0.0, 1.0)
