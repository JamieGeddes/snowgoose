extends GutTest
## Travel between the pond, the market, the hill, the station and the square: exits and arrival entries,
## with the real levels and goose. Game itself never
## changes scene here: under GUT no level is the current scene, so travel requests are ignored.

const LEVEL := "res://src/levels/01_pond/pond_level.tscn"
const MARKET := "res://src/levels/02_market/market_level.tscn"
const HILL := "res://src/levels/03_hill/hill_level.tscn"
const STATION := "res://src/levels/04_station/station_level.tscn"
const SQUARE := "res://src/levels/05_square/square_level.tscn"
const SAVE := "user://test_level_travel_save.json"

var _old_save_path: String
var _requests: Array = []


func before_all() -> void:
	_old_save_path = TaskManager.save_path
	TaskManager.save_path = SAVE
	TaskManager.reset_progress()
	Events.travel_requested.connect(_on_travel)


func after_all() -> void:
	Events.travel_requested.disconnect(_on_travel)
	TaskManager.reset_progress()
	TaskManager.save_path = _old_save_path
	TaskManager.load_progress()
	Game.arrival_entry = &"start"
	Input.action_release(&"run")


func before_each() -> void:
	_requests.clear()
	Game.arrival_entry = &"start"


func _on_travel(level_id: StringName, entry: StringName) -> void:
	_requests.append([level_id, entry])


func _load(path := LEVEL) -> LevelBase:
	var level := (load(path) as PackedScene).instantiate() as LevelBase
	add_child_autofree(level)
	await wait_physics_frames(10)
	return level


func test_start_entry_is_the_nest() -> void:
	var level := await _load()
	assert_eq(level.entry, &"start")
	assert_lt(level.goose.global_position.distance_to(level.mpos(&"GooseSpawn")), 0.6, "goose at the nest")


func test_from_market_entry_is_inside_the_gate() -> void:
	Game.arrival_entry = &"from_market"
	var level := await _load()
	assert_eq(level.entry, &"from_market")
	var gate := level.mpos(&"GateSpot")
	assert_lt(Vector2(level.goose.global_position.x - gate.x, level.goose.global_position.z - gate.z).length(), 0.6,
		"goose just inside the gate")
	# Facing the pond (south, +Z), away from the gate.
	assert_gt(-level.goose.global_basis.z.z, 0.9)
	await wait_physics_frames(30)
	assert_eq(_requests.size(), 0, "arriving does not trip the exit")


func test_market_exit_only_once_gate_open() -> void:
	var level := await _load()
	assert_eq(level.exits.size(), 1)
	var exit := level.exits[0]
	assert_false(level.is_gate_open())
	# Closed gate: even a goose dropped straight into the trigger goes nowhere.
	level.goose.global_position = exit.global_position + Vector3(0, -0.8, 0)
	await wait_physics_frames(10)
	assert_eq(_requests.size(), 0, "no travel while the gate is shut")

	level.goose.global_position = level.mpos(&"GateSpot") + Vector3(0, 0.1, 0)
	await wait_physics_frames(5)
	level.open_gate(true)
	await wait_physics_frames(5)
	var d := GooseDriver.new(level.goose)
	var target := exit.global_position + Vector3(0, -1.0, -1.5)
	await d.go_to(target, {until = func() -> bool: return not _requests.is_empty(), timeout = 8.0})
	d.release_all()
	assert_eq(_requests.size(), 1, "walking through the open gate asks to travel once")
	if not _requests.is_empty():
		assert_eq(_requests[0], [&"market", &"from_pond"])
	assert_eq(Game.current_level_id, &"", "Game stays put: no level is current under GUT")


func test_pond_exit_target_is_a_real_market_scene() -> void:
	assert_true(Game.has_level_scene(&"market"), "the market has a scene")
	assert_eq(Game.flow.scene_path(&"market"), MARKET)


func test_market_from_pond_entry_is_inside_the_south_gate() -> void:
	Game.arrival_entry = &"from_pond"
	var level := await _load(MARKET)
	assert_eq(level.entry, &"from_pond")
	var at := level.mpos(&"FromPond")
	assert_lt(Vector2(level.goose.global_position.x - at.x, level.goose.global_position.z - at.z).length(), 0.6,
		"goose at FromPond")
	assert_lt(at.distance_to(level.mpos(&"PondGate")), 3.5, "FromPond is just inside the pond gate")
	# Facing into the market (north, -Z), away from the gate.
	assert_gt(level.goose.global_basis.z.z, 0.9)
	await wait_physics_frames(30)
	assert_eq(_requests.size(), 0, "arriving does not trip the exit")


func test_market_south_exit_returns_to_the_pond() -> void:
	Game.arrival_entry = &"from_pond"
	var level := await _load(MARKET)
	assert_eq(level.exits.size(), 2, "south exit to the pond and the gated hill exit")
	assert_false(level.is_gate_open())
	var d := GooseDriver.new(level.goose)
	var target := level.mpos(&"PondGate") + Vector3(0, 0, 3.0)
	await d.go_to(target, {until = func() -> bool: return not _requests.is_empty(), timeout = 10.0})
	d.release_all()
	assert_eq(_requests.size(), 1, "walking out through the south arch asks to travel once")
	if not _requests.is_empty():
		assert_eq(_requests[0], [&"pond", &"from_market"])


func test_market_hill_exit_only_once_gate_open() -> void:
	var level := await _load(MARKET)
	var hill: Area3D = null
	for e in level.exits:
		if e.name == "ExitToHill":
			hill = e
	assert_not_null(hill)
	level.goose.global_position = hill.global_position + Vector3(0, -0.8, 0)
	await wait_physics_frames(10)
	assert_eq(_requests.size(), 0, "no travel while the hill gate is shut")


func test_market_hill_exit_target_is_a_real_hill_scene() -> void:
	assert_true(Game.has_level_scene(&"hill"), "the hill has a scene")
	assert_eq(Game.flow.scene_path(&"hill"), HILL)


func test_hill_from_market_entry_is_inside_the_market_arch() -> void:
	Game.arrival_entry = &"from_market"
	var level := await _load(HILL)
	assert_eq(level.entry, &"from_market")
	var at := level.mpos(&"FromMarket")
	assert_lt(Vector2(level.goose.global_position.x - at.x, level.goose.global_position.z - at.z).length(), 0.6,
		"goose at FromMarket")
	assert_lt(at.distance_to(level.mpos(&"MarketGate")), 3.5, "FromMarket is just inside the market arch")
	# Facing up the hill (north, -Z), away from the arch.
	assert_gt(level.goose.global_basis.z.z, 0.9)
	await wait_physics_frames(30)
	assert_eq(_requests.size(), 0, "arriving does not trip the exit")


func test_hill_market_exit_returns_to_the_market() -> void:
	Game.arrival_entry = &"from_market"
	var level := await _load(HILL)
	assert_eq(level.exits.size(), 2, "exit back to the market and the gated station exit")
	assert_false(level.is_gate_open())
	var d := GooseDriver.new(level.goose)
	var target := level.mpos(&"MarketGate") + Vector3(0, 0, 3.0)
	await d.go_to(target, {until = func() -> bool: return not _requests.is_empty(), timeout = 10.0})
	d.release_all()
	assert_eq(_requests.size(), 1, "walking out through the market arch asks to travel once")
	if not _requests.is_empty():
		assert_eq(_requests[0], [&"market", &"from_hill"])


func test_hill_station_exit_only_once_gate_open() -> void:
	var level := await _load(HILL)
	var station: Area3D = null
	for e in level.exits:
		if e.name == "ExitToStation":
			station = e
	assert_not_null(station)
	level.goose.global_position = station.global_position + Vector3(0, -0.8, 0)
	await wait_physics_frames(10)
	assert_eq(_requests.size(), 0, "no travel while the station gate is shut")
	level.goose.global_position = level.mpos(&"FromStation")
	await wait_physics_frames(5)
	level.open_gate(true)
	level.goose.global_position = station.global_position + Vector3(0, -0.8, 0)
	await wait_physics_frames(10)
	assert_eq(_requests.size(), 1, "the open gate leads on")
	if not _requests.is_empty():
		assert_eq(_requests[0], [&"station", &"from_hill"])


func test_hill_station_exit_target_is_a_real_station_scene() -> void:
	assert_true(Game.has_level_scene(&"station"), "the station has a scene")
	assert_eq(Game.flow.scene_path(&"station"), STATION)


func test_hill_from_station_entry_is_inside_the_station_gate() -> void:
	Game.arrival_entry = &"from_station"
	var level := await _load(HILL)
	assert_eq(level.entry, &"from_station")
	var at := level.mpos(&"FromStation")
	assert_lt(Vector2(level.goose.global_position.x - at.x, level.goose.global_position.z - at.z).length(), 0.6,
		"goose at FromStation")
	assert_lt(at.distance_to(level.mpos(&"StationGate")), 3.5, "FromStation is just inside the station gate")
	# Facing up the hill (north, -Z), away from the gate.
	assert_gt(level.goose.global_basis.z.z, 0.9)
	# Coming back from the station the gate is open: arriving must not walk straight back out.
	level.open_gate(true)
	await wait_physics_frames(30)
	assert_eq(_requests.size(), 0, "arriving does not trip the exit")


func test_station_from_hill_entry_is_inside_the_hill_arch() -> void:
	Game.arrival_entry = &"from_hill"
	var level := await _load(STATION)
	assert_eq(level.entry, &"from_hill")
	var at := level.mpos(&"FromHill")
	assert_lt(Vector2(level.goose.global_position.x - at.x, level.goose.global_position.z - at.z).length(), 0.6,
		"goose at FromHill")
	assert_lt(at.distance_to(level.mpos(&"HillGate")), 3.5, "FromHill is just inside the hill arch")
	# Facing into the yard (south, +Z), away from the arch.
	assert_gt(-level.goose.global_basis.z.z, 0.9)
	await wait_physics_frames(30)
	assert_eq(_requests.size(), 0, "arriving does not trip the exit")


func test_station_hill_exit_returns_to_the_hill() -> void:
	Game.arrival_entry = &"from_hill"
	var level := await _load(STATION)
	assert_eq(level.exits.size(), 2, "exit back to the hill and the gated square exit")
	assert_false(level.is_gate_open())
	var d := GooseDriver.new(level.goose)
	var target := level.mpos(&"HillGate") + Vector3(0, 0, -3.0)
	await d.go_to(target, {until = func() -> bool: return not _requests.is_empty(), timeout = 10.0})
	d.release_all()
	assert_eq(_requests.size(), 1, "walking out through the hill arch asks to travel once")
	if not _requests.is_empty():
		assert_eq(_requests[0], [&"hill", &"from_station"])


func test_station_square_exit_only_once_gate_open() -> void:
	var level := await _load(STATION)
	var square: Area3D = null
	for e in level.exits:
		if e.name == "ExitToSquare":
			square = e
	assert_not_null(square)
	level.goose.global_position = square.global_position + Vector3(0, -0.8, 0)
	await wait_physics_frames(10)
	assert_eq(_requests.size(), 0, "no travel while the crossing gates are shut")
	level.goose.global_position = level.mpos(&"FromSquare")
	await wait_physics_frames(5)
	level.open_gate(true)
	level.goose.global_position = square.global_position + Vector3(0, -0.8, 0)
	await wait_physics_frames(10)
	assert_eq(_requests.size(), 1, "the open gates lead on")
	if not _requests.is_empty():
		assert_eq(_requests[0], [&"square", &"from_station"])

func test_square_is_registered_and_playable() -> void:
	assert_true(Game.has_level_scene(&"square"), "the square has a scene")
	assert_eq(Game.flow.scene_path(&"square"), SQUARE)
	assert_eq(Game.next_level(&"square"), &"", "the last level")


func test_square_from_station_entry_is_inside_the_arch() -> void:
	Game.arrival_entry = &"from_station"
	var level := await _load(SQUARE)
	assert_eq(level.entry, &"from_station")
	var at := level.mpos(&"FromStation")
	assert_lt(Vector2(level.goose.global_position.x - at.x, level.goose.global_position.z - at.z).length(), 0.6,
		"goose at FromStation")
	assert_lt(at.distance_to(level.mpos(&"StationGate")), 3.5, "FromStation is just inside the station arch")
	# Facing into the square (south, +Z), away from the arch.
	assert_gt(-level.goose.global_basis.z.z, 0.9)
	await wait_physics_frames(30)
	assert_eq(_requests.size(), 0, "arriving does not trip the exit")


func test_square_has_one_open_exit_and_no_gate() -> void:
	var level := await _load(SQUARE)
	assert_eq(level.exits.size(), 1, "only the way back to the station")
	assert_false(level.is_gate_open(), "no gate to open until the fete does")


func test_square_exit_returns_to_the_station() -> void:
	Game.arrival_entry = &"from_station"
	var level := await _load(SQUARE)
	var d := GooseDriver.new(level.goose)
	# Out through the arch into the pocket beyond it.
	var target := level.mpos(&"StationBeyond") + Vector3(0, 0, -1.0)
	await d.go_to(target, {until = func() -> bool: return not _requests.is_empty(), timeout = 12.0})
	d.release_all()
	assert_eq(_requests.size(), 1, "walking out through the arch asks to travel once")
	if not _requests.is_empty():
		assert_eq(_requests[0], [&"station", &"from_square"])
	# Game ignores it under GUT, where no level is current.
	assert_eq(Game.current_level_id, &"", "Game stays put: no level is current under GUT")
