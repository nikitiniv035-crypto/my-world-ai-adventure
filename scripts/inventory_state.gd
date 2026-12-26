extends RefCounted
class_name InventoryState

# Pure data model: UI and world interactions are deliberately kept outside.
# Slot count is supplied by the caller; no unapproved gameplay capacity is fixed here.
var slots: Array[Dictionary] = []
var stack_limits: Dictionary = {}


func _init(slot_count: int = 0, item_stack_limits: Dictionary = {}) -> void:
	if slot_count < 0:
		push_error("INVENTORY_INVALID_SLOT_COUNT")
		return
	stack_limits = item_stack_limits.duplicate(true)
	for index in range(slot_count):
		slots.append({})


func configure_item(item_id: String, max_stack: int) -> bool:
	if item_id.is_empty() or max_stack < 1:
		return false
	stack_limits[item_id] = max_stack
	return true


func add_item(item_id: String, amount: int) -> int:
	if not stack_limits.has(item_id) or amount <= 0:
		return amount
	var remaining := amount
	var limit := int(stack_limits[item_id])

	for index in range(slots.size()):
		var slot: Dictionary = slots[index]
		if String(slot.get("item_id", "")) != item_id:
			continue
		var current := int(slot.get("amount", 0))
		var moved := mini(remaining, limit - current)
		if moved > 0:
			slots[index] = {"item_id": item_id, "amount": current + moved}
			remaining -= moved
		if remaining == 0:
			return 0

	for index in range(slots.size()):
		if not slots[index].is_empty():
			continue
		var moved := mini(remaining, limit)
		slots[index] = {"item_id": item_id, "amount": moved}
		remaining -= moved
		if remaining == 0:
			return 0
	return remaining


func remove_item(item_id: String, amount: int) -> bool:
	if item_id.is_empty() or amount <= 0 or count_item(item_id) < amount:
		return false
	var remaining := amount
	for index in range(slots.size()):
		var slot: Dictionary = slots[index]
		if String(slot.get("item_id", "")) != item_id:
			continue
		var current := int(slot.get("amount", 0))
		var removed := mini(remaining, current)
		current -= removed
		remaining -= removed
		slots[index] = {} if current == 0 else {"item_id": item_id, "amount": current}
		if remaining == 0:
			return true
	return false


func count_item(item_id: String) -> int:
	var total := 0
	for slot in slots:
		if String(slot.get("item_id", "")) == item_id:
			total += int(slot.get("amount", 0))
	return total


func to_dict() -> Dictionary:
	return {
		"schema_version": 1,
		"slots": slots.duplicate(true)
	}


func load_dict(data: Dictionary) -> bool:
	if int(data.get("schema_version", 0)) != 1:
		return false
	var incoming: Variant = data.get("slots", null)
	if not incoming is Array or incoming.size() != slots.size():
		return false

	var validated: Array[Dictionary] = []
	for value in incoming:
		if not value is Dictionary:
			return false
		if value.is_empty():
			validated.append({})
			continue
		var item_id := String(value.get("item_id", ""))
		var amount := int(value.get("amount", 0))
		if not stack_limits.has(item_id) or amount < 1 or amount > int(stack_limits[item_id]):
			return false
		validated.append({"item_id": item_id, "amount": amount})

	slots = validated
	return true
