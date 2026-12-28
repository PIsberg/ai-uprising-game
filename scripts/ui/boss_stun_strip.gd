# @lat: [[enemies#Enemy Base State Machine]]
class_name BossStunStrip
extends Control
## The strip under a boss's health bar. Cyan and emptying while the boss is
## switched off by a stun, amber and emptying while it is hardened against the
## next one (EnemyBase.EMP_HARDEN), nothing otherwise: when the amber has run
## out, a stun works again. Reads the boss's own clock, so it cannot disagree
## with it. Covered by tests/boss_emp_probe.

const OFF := Color(0.45, 0.9, 1.0)
const HARD := Color(1.0, 0.68, 0.2)
const H := 4.0
const FONT_SIZE := 13

var _boss: EnemyBase = null
var _shown := -1.0

func _init() -> void:
	name = "BossStunStrip"
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func watch(boss: Node) -> void:
	_boss = boss as EnemyBase

## 1 when the outage or the hardening begins, 0 at its end and at rest.
func share() -> float:
	return _boss.stun_share() if is_instance_valid(_boss) and _boss.state != EnemyBase.State.DEAD else 0.0

func word() -> String:
	if share() <= 0.0:
		return ""
	return "HARDENED" if _boss.is_hardened() else "OFFLINE"

func _process(_delta: float) -> void:
	var s := share()
	if s != _shown:
		_shown = s
		queue_redraw()

func _draw() -> void:
	if _shown <= 0.0:
		return
	var col := HARD if _boss.is_hardened() else OFF
	draw_rect(Rect2(0, 0, size.x, H), Color(0, 0, 0, 0.45))
	draw_rect(Rect2(0, 0, size.x * _shown, H), col)
	var f := get_theme_default_font()
	var at := Vector2(0, H + FONT_SIZE + 1)
	draw_string_outline(f, at, tr(word()), HORIZONTAL_ALIGNMENT_CENTER, size.x, FONT_SIZE, 4, Color(0, 0, 0, 0.8))
	draw_string(f, at, tr(word()), HORIZONTAL_ALIGNMENT_CENTER, size.x, FONT_SIZE, col)
