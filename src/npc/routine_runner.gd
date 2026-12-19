class_name RoutineRunner
extends RefCounted
## Steps through a routine. Pure bookkeeping; the Villager performs the steps.

var steps: Array[RoutineStep] = []
var loop := true
var index := 0
var step_time := 0.0
## Movement has reached the step's target (set by the node).
var arrived := false


func _init(p_steps: Array[RoutineStep] = [], p_loop := true) -> void:
	steps = p_steps
	loop = p_loop


func current() -> RoutineStep:
	if steps.is_empty() or index >= steps.size():
		return null
	return steps[index]


func is_finished() -> bool:
	return current() == null


func needs_travel() -> bool:
	var s := current()
	return s != null and s.action != RoutineStep.Action.WAIT and not s.target.is_empty() and not arrived


## Advances time. Returns true if the step changed.
func tick(delta: float) -> bool:
	var s := current()
	if s == null:
		return false
	if needs_travel():
		return false
	step_time += delta
	match s.action:
		RoutineStep.Action.GO_TO, RoutineStep.Action.USE:
			return advance()
		_:
			if step_time >= s.duration:
				return advance()
	return false


func advance() -> bool:
	if steps.is_empty():
		return false
	index += 1
	if index >= steps.size() and loop:
		index = 0
	step_time = 0.0
	arrived = false
	return true


## Restart the current step (after an interruption) so the villager walks back to it.
func resume() -> void:
	step_time = 0.0
	arrived = false


## Carry on with the current step after a short pause (a glance at the goose): walk back to
## it if needed, but keep the time already spent on it.
func continue_step() -> void:
	arrived = false
