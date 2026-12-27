#! namespace SyntaxHighlighters.TextMate class Highlighter
extends SyntaxHighlighter

## Highlights a TextEdit by a TextMate grammar ([code].tmLanguage.json[/code]).
## [codeblock]
## var registry = Registry.with_builtin()
## var highlighter = Highlighter.new()
## highlighter.palette = Highlighter.Palette.from_editor_settings()
## highlighter.grammar = registry.for_extension("gd")
## text_edit.syntax_highlighter = highlighter
## [/codeblock]

const Logic = preload("res://addons/_lib/syntax_highlighters/src/textmate/textmate_logic.gd")
const Registry = preload("res://addons/_lib/syntax_highlighters/src/textmate/registry.gd")
const Palette = preload("res://addons/_lib/syntax_highlighters/src/text/palette.gd")

## Null for plain text.
var grammar:Logic.Grammar:
	set(value):
		grammar = value
		_logic.grammar = value
		clear_highlighting_cache()
var palette := Palette.new():
	set(value):
		palette = value if value != null else Palette.new()
		_bind()
		clear_highlighting_cache()
## Which color each scope gets. Set it again after changing its slots.
var scope_map := Logic.ScopeMap.new():
	set(value):
		scope_map = value if value != null else Logic.ScopeMap.new()
		_logic.scope_map = scope_map
		clear_highlighting_cache()

var _logic := Logic.new()


## What of the grammar is not supported, as far as the text reached it.
func get_warnings() -> PackedStringArray:
	return _logic.get_warnings()


func _bind() -> void:
	_logic.setup(get_text_edit(), palette)


func _get_line_syntax_highlighting(line:int) -> Dictionary:
	return _logic.get_line_highlighting(line)


func _clear_highlighting_cache() -> void:
	_logic.clear_cache()


## Called when attached to a TextEdit, which is when there first is one, and on theme changes.
func _update_cache() -> void:
	_bind()
