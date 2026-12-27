#! namespace SyntaxHighlighters.TextMate class Registry
extends RefCounted

## Holds TextMate grammars and finds them by file extension or scope name.
##
## Any [code].tmLanguage.json[/code] can be added. Grammars that include others find them here:
## [codeblock]
## var registry = Registry.with_builtin()
## highlighter.grammar = registry.add_file("res://my.tmLanguage.json", ["foo"])
## [/codeblock]

const Registry = preload("res://addons/_lib/syntax_highlighters/src/textmate/registry.gd")
const Grammar = preload("res://addons/_lib/syntax_highlighters/src/textmate/grammar.gd")

const GDSCRIPT_GRAMMAR = "res://addons/_lib/syntax_highlighters/src/textmate/grammars/gdscript.tmLanguage.json" #! gdp-dependency

var _by_scope:Dictionary = {}
var _by_extension:Dictionary = {}
var _data:Dictionary = {}


## A registry with the grammars this package ships, which is GDScript.
static func with_builtin() -> Registry:
	var registry := new()
	registry.add_file(GDSCRIPT_GRAMMAR)
	return registry


## Reads a grammar, or returns null and pushes an error. Without [param extensions] the grammar's own
## [code]fileTypes[/code] are used.
func add_file(path:String, extensions:PackedStringArray = []) -> Grammar:
	if not FileAccess.file_exists(path):
		push_error("No grammar at: " + path)
		return null
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK:
		push_error("Not a JSON grammar: %s, line %d: %s" % [path, json.get_error_line(), json.get_error_message()])
		return null
	if not json.data is Dictionary or not json.data.has("scopeName"):
		push_error("Grammar without a scopeName: " + path)
		return null
	return add_data(json.data, extensions)


## Same as [method add_file], for a grammar that is already parsed.
func add_data(data:Dictionary, extensions:PackedStringArray = []) -> Grammar:
	var grammar := Grammar.new()
	grammar.data = data
	grammar.scope_name = data.get("scopeName", "")
	grammar.externals = _data
	if extensions.is_empty():
		extensions = PackedStringArray(data.get("fileTypes", []))
	for extension in extensions:
		grammar.extensions.append(_normalize(extension))
	_data[grammar.scope_name] = data
	_by_scope[grammar.scope_name] = grammar
	for extension in grammar.extensions:
		_by_extension[extension] = grammar
	return grammar


## Takes "gd", ".gd" or a path, and returns null for an unknown one.
func for_extension(extension:String) -> Grammar:
	return _by_extension.get(_normalize(extension))


func for_scope(scope_name:String) -> Grammar:
	return _by_scope.get(scope_name)


func get_extensions() -> PackedStringArray:
	return PackedStringArray(_by_extension.keys())


static func _normalize(extension:String) -> String:
	return (extension.get_extension() if extension.contains(".") else extension).to_lower()
