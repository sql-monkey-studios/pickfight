extends Marker2D

## A custom stage's flag point (#1410): a `Marker2D` carrying which team's flag
## sits there, for StageBuilder to set from the definition. Preload by path.

## 0 Red, 1 Blue.
@export var team: int = 0
