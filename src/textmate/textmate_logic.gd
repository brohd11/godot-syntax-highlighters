#! namespace SyntaxHighlighters.TextMate class Logic
extends "res://addons/_lib/syntax_highlighters/src/text/hl_base.gd"

## Colors lines by a TextMate grammar. Has the same calls as the highlighters in
## [code]src/text/types/[/code], so it can stand in for one.
##
## Line states survive edits where they can: those below an edit move along with their lines and count
## again as soon as one of them is confirmed. Otherwise a key press at the top of a long file would
## cost a pass over all of it once the end comes into view.

const Tokenizer = preload("res://addons/_lib/syntax_highlighters/src/textmate/tokenizer.gd")
const ScopeMap = preload("res://addons/_lib/syntax_highlighters/src/textmate/scope_map.gd")
const Grammar = preload("res://addons/_lib/syntax_highlighters/src/textmate/grammar.gd")

var grammar:Grammar:
	set = set_grammar
var scope_map := ScopeMap.new():
	set = set_scope_map
## Longer lines stay plain and don't change the state. Cost grows faster than length.
var max_line_length := 5000

var _tokenizer:Tokenizer
## Per slot, null for one that has no color of its own.
var _colors:Array = []
var _slot_names:PackedStringArray
## Entry states of these lines come from before an edit, but follow from each other. Empty when
## [member _resume_from] is past [member _resume_to].
var _resume_from := 0
var _resume_to := -1


func _init() -> void:
	multiline = true


func setup(p_text_edit:TextEdit, p_palette:Palette) -> void:
	super(p_text_edit, p_palette)
	_update_colors()


func set_grammar(value:Grammar) -> void:
	grammar = value
	_update_tokenizer()


## Set it again after changing its slots.
func set_scope_map(value:ScopeMap) -> void:
	scope_map = value if value != null else ScopeMap.new()
	_update_tokenizer()


## What of the grammar is not supported, as far as it was reached.
func get_warnings() -> PackedStringArray:
	return _tokenizer.warnings if _tokenizer != null else PackedStringArray()


func clear_cache() -> void:
	super()
	_drop_resume()


func get_line_highlighting(line:int) -> Dictionary:
	if text_edit == null or palette == null or _tokenizer == null:
		return {}
	var map := {}
	var exit_state := _tokenize(line, _get_entry_state(line), map)
	if line == _valid_to:
		_advance(exit_state)
	return map


func _tokenize(line:int, entry_state:int, map:Dictionary) -> int:
	var text := text_edit.get_line(line)
	if text.length() > max_line_length:
		return entry_state
	var spans := _tokenizer.tokenize_line(text, entry_state, line == 0)
	for i in range(0, spans.size(), 2):
		# Plain text at the start is left to the TextEdit's own color.
		if i > 0 or spans[1] != 0:
			push(map, spans[i], _colors[spans[i + 1]])
	return _tokenizer.end_state


func _get_entry_state(line:int) -> int:
	if line <= 0:
		if _valid_to < 0:
			_start()
		return STATE_NORMAL
	if _valid_to < 0:
		_start()
	while _valid_to < line:
		var text := text_edit.get_line(_valid_to)
		if text.length() <= max_line_length:
			_tokenizer.tokenize_line(text, _line_states[_valid_to], _valid_to == 0)
			_advance(_tokenizer.end_state)
		else:
			_advance(_line_states[_valid_to])
	return _line_states[line]


func _start() -> void:
	if _line_states.is_empty():
		_line_states.append(STATE_NORMAL)
	_line_states[0] = STATE_NORMAL
	_valid_to = 0


## Stores the entry state of the line after the last trusted one.
func _advance(state:int) -> void:
	var line := _valid_to + 1
	if line >= _line_states.size():
		_line_states.append(state)
		_valid_to = line
	elif line >= _resume_from and line <= _resume_to and _line_states[line] == state:
		_valid_to = _resume_to
	else:
		_line_states[line] = state
		_valid_to = line
		# The states below followed from the one just replaced.
		_resume_from = maxi(_resume_from, line + 1)
	if _valid_to >= _resume_to:
		_drop_resume()


func _drop_resume() -> void:
	_resume_from = 0
	_resume_to = -1


## Godot gives the lines of an insertion as (first, last), and of a removal as (last, first).
func _on_lines_edited_from(from_line:int, to_line:int) -> void:
	var first := mini(from_line, to_line)
	var added := to_line - from_line
	# The states known to follow from each other, before the edit. One range is kept, the longer one.
	var known_from := 0
	var known_to := _valid_to
	if _resume_to - _resume_from > _valid_to - first:
		known_from = _resume_from
		known_to = _resume_to

	if added > 0 and from_line + 1 < _line_states.size():
		var below := _line_states.slice(from_line + 1)
		_line_states.resize(from_line + 1 + added)
		_line_states.append_array(below)
	elif added < 0 and to_line + 1 < _line_states.size():
		var below := _line_states.slice(from_line + 1)
		_line_states.resize(to_line + 1)
		_line_states.append_array(below)

	_resume_from = maxi(known_from + (added if known_from > from_line else 0), to_line + 1)
	_resume_to = known_to + added
	_valid_to = mini(_valid_to, first)
	if _resume_to < _resume_from:
		_drop_resume()


func _update_tokenizer() -> void:
	_tokenizer = null
	if grammar != null:
		_tokenizer = Tokenizer.create(grammar.data, grammar.externals, scope_map.slot_ids())
	_slot_names = scope_map.slot_names()
	_update_colors()
	clear_cache()


func _update_colors() -> void:
	_colors.clear()
	if palette == null:
		return
	for name in _slot_names:
		var color = palette.get(name) if name != ScopeMap.INHERIT else null
		_colors.append(color if color is Color else palette.text)
