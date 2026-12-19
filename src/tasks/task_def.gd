class_name TaskDef
extends Resource
## One to-do list entry. Completes when `Events.fact` fires with `fact` and every `match`
## key equal, `count` times.
##
## Multi-part tasks: if `requires_all` is non-empty, `match`/`count` are ignored and the
## task completes once every entry in `requires_all` (each a match Dictionary) has been
## satisfied by a `fact` event. Entries are ticked independently and in any order.
## If `unset_fact` is set, a fact of that name matching an entry un-ticks it again
## (e.g. `item_left_zone` so that taking the cap back off the snowman undoes that part).

@export var id: StringName
@export var level_id: StringName
@export_multiline var text: String
@export var fact: StringName
@export var match: Dictionary = {}
@export var count: int = 1
## Not shown on the to-do list until revealed (final tasks start hidden).
@export var hidden: bool = false
@export var is_final: bool = false
@export var requires_all: Array[Dictionary] = []
@export var unset_fact: StringName


## True if `data` has every key in `pattern` with an equal value. Strings and
## StringNames compare by text.
static func data_matches(pattern: Dictionary, data: Dictionary) -> bool:
	for key: Variant in pattern:
		var k := str(key)
		var found := data.has(key) or data.has(k) or data.has(StringName(k))
		if not found:
			return false
		var value: Variant = data.get(key, data.get(k, data.get(StringName(k))))
		if not _equal(pattern[key], value):
			return false
	return true


static func _equal(a: Variant, b: Variant) -> bool:
	var a_text := typeof(a) == TYPE_STRING or typeof(a) == TYPE_STRING_NAME
	var b_text := typeof(b) == TYPE_STRING or typeof(b) == TYPE_STRING_NAME
	if a_text and b_text:
		return str(a) == str(b)
	if typeof(a) in [TYPE_INT, TYPE_FLOAT] and typeof(b) in [TYPE_INT, TYPE_FLOAT]:
		return is_equal_approx(float(a), float(b))
	return typeof(a) == typeof(b) and a == b


func is_multi_part() -> bool:
	return not requires_all.is_empty()


## Number of steps needed to complete (for progress display).
func target_count() -> int:
	return requires_all.size() if is_multi_part() else maxi(count, 1)
