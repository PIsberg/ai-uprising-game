class_name Flattery
# @lat: [[enemies#Sycophant]]
## Who is telling a player what they would like to hear (EnemySycophant). While somebody
## is, that player's display shows full health, a full magazine and an empty radar. What
## is no display stays honest: the red at the edge of the screen, the gun's own counter,
## what you hear and what you see. Names no robot class, so a display can ask it freely.

## The robot that flatters `player` right now, or null.
static func by(player: Variant) -> Node:
	if not is_instance_valid(player):
		return null
	for s in (player as Node).get_tree().get_nodes_in_group("sycophant"):
		if s.praises(player):
			return s
	return null
