# @lat: [[weapons#Weapon Resources]]
extends Node3D
## A gun's viewmodel that says when it is turned (Weapon puts this on it).
##
## A reload turns the gun with tweens, and those step after every _process: an elbow
## steadied there was a frame behind the gun it holds, 41 degrees of it at 12 frames a
## second, which put the sleeve's cut end into a wide view.

signal turned

func _init() -> void:
	set_notify_local_transform(true)

func _notification(what: int) -> void:
	if what == NOTIFICATION_LOCAL_TRANSFORM_CHANGED:
		turned.emit()
