class_name NotebookDef
extends Resource
## All tech notebook pages. Pages unlock as jobs teach them.

@export var notes: Array[NoteDef] = []


func get_note(id: String) -> NoteDef:
	for n in notes:
		if n.id == id:
			return n
	return null
