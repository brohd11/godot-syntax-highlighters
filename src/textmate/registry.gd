#! namespace SyntaxHighlighters.TextMate class Registry
extends RefCounted

## Holds TextMate grammars and finds them by file extension or scope name.
##
## Any [code].tmLanguage.json[/code] can be added. Grammars that include others find them here:
## [codeblock]
## var registry = Registry.with_builtin()
## registry.add_file("res://my.tmLanguage.json", ["foo"])
## registry.add_dir() # the user's own
## text_edit.syntax_highlighter = registry.create_highlighter(path)
## [/codeblock]

const Registry = preload("res://addons/_lib/syntax_highlighters/src/textmate/registry.gd")
const Grammar = preload("res://addons/_lib/syntax_highlighters/src/textmate/grammar.gd")
const Highlighter = preload("res://addons/_lib/syntax_highlighters/src/textmate/textmate_syntax_highlighter.gd")
const Palette = preload("res://addons/_lib/syntax_highlighters/src/text/palette.gd")

const GDSCRIPT_GRAMMAR = "res://addons/_lib/syntax_highlighters/src/textmate/grammars/gdscript.tmLanguage.json" #! gdp-dependency

## Where users keep grammars for all of their apps. There is no convention for this to follow.
const DEFAULT_DIR = "~/.textmate/grammars"
const FILE_SUFFIX = ".tmLanguage.json"

## Usual short names -> the name a grammar goes by. For lookups that find nothing otherwise.
const _ALIASES = {
	"bash": "shell", "sh": "shell", "shellscript": "shell", "zsh": "shell",
	"bat": "batchfile", "cmd": "batchfile", "ps1": "powershell", "pwsh": "powershell",
	"c#": "csharp", "cs": "csharp", "f#": "fsharp", "fs": "fsharp",
	"c++": "cpp", "cc": "cpp", "cxx": "cpp", "hh": "cpp", "hpp": "cpp", "h": "c",
	"clj": "clojure", "ex": "elixir", "hs": "haskell", "jl": "julia", "kt": "kotlin", "pl": "perl",
	"py": "python", "rb": "ruby", "rs": "rust",
	"js": "javascript", "jsx": "javascriptreact", "ts": "typescript", "tsx": "typescriptreact",
	"htm": "html", "svg": "xml", "md": "markdown", "yml": "yaml", "cfg": "ini", "patch": "diff",
}

var _by_scope:Dictionary = {}
var _by_extension:Dictionary = {}
var _data:Dictionary = {}


## A registry with the grammars this package ships, which is GDScript.
static func with_builtin() -> Registry:
	var registry := new()
	# The second is what markdown code blocks call it.
	var gdscript := registry.add_file(GDSCRIPT_GRAMMAR, ["gd", "gdscript"])
	if gdscript != null:
		gdscript.native_class = &"GDScriptSyntaxHighlighter"
	return registry


## A new highlighter for one TextEdit, or null for an unknown extension. Takes the same as
## [method for_extension].
##
## In the editor the built-in GDScript comes as Godot's own highlighter. That one always has the
## editor's colors, so [param palette] is only for ours. It defaults to the editor's colors too.
func create_highlighter(extension:String, palette:Palette = null) -> SyntaxHighlighter:
	var grammar := for_extension(extension)
	if grammar == null:
		return null
	# By name, since scripts that mention an editor class don't compile in an export.
	if Engine.is_editor_hint() and not grammar.native_class.is_empty() \
			and ClassDB.can_instantiate(grammar.native_class):
		return ClassDB.instantiate(grammar.native_class)
	var highlighter := Highlighter.new()
	highlighter.palette = palette if palette != null else Palette.from_editor_settings()
	highlighter.grammar = grammar
	return highlighter


## Reads a grammar, or returns null and pushes an error. Without [param extensions] the grammar's own
## [code]fileTypes[/code] are used.
func add_file(path:String, extensions:PackedStringArray = []) -> Grammar:
	var data := _read(path)
	return null if data.is_empty() else add_data(data, extensions)


## Adds every [code].tmLanguage.json[/code] in a folder, not in those below it, and returns how many.
## [code]~[/code] is the user's home. A missing folder is an error, but for [constant DEFAULT_DIR].
##
## Most grammars don't name their file types, so they are also found by their file name and scope:
## csharp.tmLanguage.json with source.cs is "csharp" and "cs".
func add_dir(path:String = DEFAULT_DIR) -> int:
	var dir := _expand_home(path)
	if dir.is_empty() or not DirAccess.dir_exists_absolute(dir):
		if path.trim_suffix("/") != DEFAULT_DIR:
			push_error("No grammar folder at: " + path)
		return 0
	var files := DirAccess.get_files_at(dir)
	files.sort()
	var count := 0
	for file in files:
		if not file.to_lower().ends_with(FILE_SUFFIX.to_lower()):
			continue
		var data := _read(dir.path_join(file))
		if data.is_empty():
			continue
		add_data(data, _guess_names(data, file.left(-FILE_SUFFIX.length())))
		count += 1
	return count


## Same as [method add_file], for a grammar that is already parsed. The latest one goes first, and
## takes all names of an earlier one with the same scope.
func add_data(data:Dictionary, extensions:PackedStringArray = []) -> Grammar:
	var grammar := Grammar.new()
	grammar.data = data
	grammar.scope_name = data.get("scopeName", "")
	grammar.externals = _data
	if extensions.is_empty() and data.get("fileTypes") is Array:
		extensions = PackedStringArray(data.fileTypes)
	for extension in extensions:
		grammar.extensions.append(_normalize(extension))
	var replaced := for_scope(grammar.scope_name)
	if replaced != null:
		for extension in replaced.extensions:
			if _by_extension.get(extension) == replaced and not extension in grammar.extensions:
				grammar.extensions.append(extension)
	_data[grammar.scope_name] = data
	_by_scope[grammar.scope_name] = grammar
	for extension in grammar.extensions:
		_by_extension[extension] = grammar
	return grammar


## Takes "gd", ".gd" or a path, and returns null for an unknown one. Usual other names work too, such
## as "py" for a grammar called "python".
func for_extension(extension:String) -> Grammar:
	var name := _normalize(extension)
	return _by_extension.get(name, _by_extension.get(_ALIASES.get(name, "")))


func for_scope(scope_name:String) -> Grammar:
	return _by_scope.get(scope_name)


func get_extensions() -> PackedStringArray:
	return PackedStringArray(_by_extension.keys())


static func _normalize(extension:String) -> String:
	return (extension.get_extension() if extension.contains(".") else extension).to_lower()


## The grammar in a file, or an empty dictionary and an error.
static func _read(path:String) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_error("No grammar at: " + path)
		return {}
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK:
		push_error("Not a JSON grammar: %s, line %d: %s" % [path, json.get_error_line(), json.get_error_message()])
		return {}
	if not json.data is Dictionary or not json.data.get("scopeName") is String:
		push_error("Grammar without a scopeName: " + path)
		return {}
	return json.data


## Names with a dot are left out: lookups take those for a path.
static func _guess_names(data:Dictionary, file_name:String) -> PackedStringArray:
	var names := PackedStringArray()
	var file_types = data.get("fileTypes")
	if file_types is Array:
		names.append_array(PackedStringArray(file_types))
	if not file_name.contains("."):
		names.append(file_name)
	# Longer ones end in a dialect or version: text.html.basic, source.yaml.1.2
	var scope:PackedStringArray = data.scopeName.split(".")
	if scope.size() == 2:
		names.append(scope[1])
	return names


## Returns "" without a home folder.
static func _expand_home(path:String) -> String:
	if path != "~" and not path.begins_with("~/"):
		return path
	var home := OS.get_environment("HOME")
	if home.is_empty():
		home = OS.get_environment("USERPROFILE")
	return "" if home.is_empty() else home.path_join(path.substr(2))
