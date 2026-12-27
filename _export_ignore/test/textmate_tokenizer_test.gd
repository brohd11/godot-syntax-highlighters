extends SceneTree
## The TextMate tokenizer, one small grammar per feature. The cases run against the GDScript
## tokenizer, and against TextMateTokenizerNative when it is loaded, so the two can't drift apart.
## Headless: godot --headless --path . --script res://addons/_lib/syntax_highlighters/_export_ignore/test/textmate_tokenizer_test.gd

const Tokenizer = preload("res://addons/_lib/syntax_highlighters/src/textmate/tokenizer.gd")
const Registry = preload("res://addons/_lib/syntax_highlighters/src/textmate/registry.gd")
const ScopeMap = preload("res://addons/_lib/syntax_highlighters/src/textmate/scope_map.gd")

const SLOTS = {"a": 1, "b": 2, "c": 3, "d": 4, "a.plain": 0, "a.other": 5}


## Stands in for the native class.
class Backend:
	var end_state := 0
	var warnings := PackedStringArray(["from the backend"])
	func tokenize_line(text:String, state:int, first_line:bool) -> PackedInt32Array:
		end_state = state + 1
		return PackedInt32Array([text.length(), int(first_line)])

static var checks := 0
static var failures := 0
static var output:Array[String] = []


# quit() lives only here so run_tests() is safe to call from the editor console.
func _initialize() -> void:
	_run_headless.call_deferred()


func _run_headless() -> void:
	var res = run_tests()
	print("
".join(res.output))
	quit(0 if res.result == 0 else 1)


## Returns {result: failure count, output: report lines}.
static func run_tests() -> Dictionary:
	checks = 0
	failures = 0
	output = []
	_run()
	return {"result": failures, "output": output}


static func check(condition:bool, label:String) -> void:
	checks += 1
	if not condition:
		failures += 1
		output.append("FAIL: " + label)


static func same(actual:Variant, expected:Variant, label:String) -> void:
	check(actual == expected, "%s
    expected: %s
    actual:   %s" % [label, expected, actual])



static var _create:Callable
static var _leg:String


static func make(patterns:Array, extra:Dictionary = {}, externals:Dictionary = {}) -> Tokenizer:
	var grammar := {"scopeName": "source.test", "patterns": patterns}
	grammar.merge(extra)
	return _create.call(grammar, externals, SLOTS)


## Each line as "slot:text|slot:text".
static func render(tokenizer:Tokenizer, lines:Array) -> Array:
	var out := []
	var state := Tokenizer.STATE_ROOT
	for i in lines.size():
		var spans := tokenizer.tokenize_line(lines[i], state, i == 0)
		state = tokenizer.end_state
		var parts := PackedStringArray()
		for at in range(0, spans.size(), 2):
			var end:int = spans[at + 2] if at + 2 < spans.size() else lines[i].length()
			parts.append("%d:%s" % [spans[at + 1], lines[i].substr(spans[at], end - spans[at])])
		out.append("|".join(parts))
	return out


static func expect(label:String, patterns:Array, lines:Array, expected:Array, extra:Dictionary = {}, externals:Dictionary = {}) -> Tokenizer:
	var tokenizer := make(patterns, extra, externals)
	same(render(tokenizer, lines), expected, "%s: %s" % [_leg, label])
	return tokenizer


static func _run() -> void:
	_leg = "gd"
	_create = func(grammar, externals, slots) -> Tokenizer: return Tokenizer.new(grammar, externals, slots)
	_run_cases()
	if ClassDB.class_exists(Tokenizer.NATIVE_CLASS):
		_leg = "native"
		_create = func(grammar, externals, slots) -> Tokenizer: return Tokenizer.create(grammar, externals, slots)
		_run_cases()
	else:
		check(not Tokenizer.create({}, {}, {}).is_native(), "create() falls back to GDScript")
	_run_forwarding()
	_run_registry()
	_run_folders()
	_run_create_highlighter()
	_run_lifetime()
	output.append("TextMate tokenizer: %d checks, %d failures" % [checks, failures])


static func _run_cases() -> void:
	expect("match", [{"match": "\\d+", "name": "a"}], ["x 12 y3", ""], ["0:x |1:12|0: y|1:3", "0:"])
	expect("earliest match wins, then the first rule",
			[{"match": "bc", "name": "a"}, {"match": "abc", "name": "b"}, {"match": "ab", "name": "c"}],
			["abc bc"], ["2:abc|0: |1:bc"])
	expect("captures nest", [{"match": "(x(y)z)(w)", "name": "a", "captures": {"1": {"name": "b"}, "2": {"name": "c"}, "3": {}}}],
			["xyzw"], ["2:x|3:y|2:z|1:w"])
	expect("captured text with its own patterns",
			[{"match": "<(.*?)>", "name": "a", "captures": {"1": {"name": "b", "patterns": [{"match": "\\d", "name": "c"}]}}}],
			["<x1y>2"], ["1:<|2:x|3:1|2:y|1:>|0:2"])
	expect("captures ahead of the match stay",
			[{"match": "a(?=(b))", "name": "a", "captures": {"1": {"name": "b"}}}, {"match": "bc", "name": "c"}],
			["abc"], ["1:a|2:b|3:c"])

	var block := {"begin": "\\(", "end": "\\)", "name": "a", "contentName": "b", "patterns": [{"match": "\\d", "name": "c"}]}
	expect("begin and end over lines", [block], ["x(1", "2 y", "z)w"], ["0:x|1:(|3:1", "3:2|2: y", "2:z|1:)|0:w"])
	expect("begin and end captures",
			[{"begin": "(<)b", "end": "e(>)", "beginCaptures": {"1": {"name": "c"}}, "endCaptures": {"1": {"name": "d"}}, "name": "a"}],
			["<b-e>"], ["3:<|1:b-e|4:>"])
	expect("captures serve both ends", [{"begin": "<", "end": ">", "captures": {"0": {"name": "c"}}, "name": "a"}],
			["<b>"], ["3:<|1:b|3:>"])
	expect("nesting by $self", [{"begin": "\\(", "end": "\\)", "name": "a", "patterns": [{"include": "$self"}]}],
			["((", ")x)y"], ["1:((", "1:)x)|0:y"])
	expect("the end goes before inner rules", [{"begin": "<", "end": ">", "name": "a", "patterns": [{"match": ">+", "name": "b"}]}],
			["<>>"], ["1:<>|0:>"])
	expect("applyEndPatternLast", [{"begin": "<", "end": ">", "name": "a", "applyEndPatternLast": 1, "patterns": [{"match": ">>", "name": "b"}]}],
			["<>>>"], ["1:<|2:>>|1:>"])
	expect("back references in the end", [{"begin": "<<(\\S+)", "end": "^\\1$", "name": "a"}],
			["<<E.D", "EXD", "E.D", "x"], ["1:<<E.D", "1:EXD", "1:E.D", "0:x"])
	expect("end missing", [{"begin": "#", "name": "a"}], ["x#y", "z"], ["0:x|1:#y", "1:z"])

	expect("while", [{"begin": "^>", "while": "^(>)", "name": "a", "contentName": "b", "whileCaptures": {"1": {"name": "c"}}, "patterns": [{"match": "\\d", "name": "d"}]}],
			[">x1", ">2y", "z>"], ["1:>|2:x|4:1", "3:>|4:2|2:y", "0:z>"])
	expect("a while that fails closes what is inside",
			[{"begin": "^>", "while": "^>", "name": "a", "patterns": [{"begin": "\\(", "end": "\\)", "name": "b"}]}],
			[">(x", ">y", "z)"], ["1:>|2:(x", "1:>|2:y", "0:z)"])

	expect("\\G holds right after begin", [{"begin": "<", "end": ">", "patterns": [{"match": "\\Gx", "name": "a"}, {"match": "x", "name": "b"}]}],
			["<xx>"], ["0:<|1:x|2:x|0:>"])
	expect("an end that is not at \\G", [{"begin": "(?=<)", "end": "(?!\\G)", "patterns": [{"match": "<\\w*>", "name": "a"}]}],
			["<b>c<d>"], ["1:<b>|0:c|1:<d>"])
	expect("\\G after a begin that took the line's end", [{"begin": "<\\n", "end": ">", "patterns": [{"match": "\\Gx", "name": "a"}]}],
			["<", "xx>"], ["0:<", "1:x|0:x>"])
	expect("\\A only on the first line", [{"match": "\\Ax", "name": "a"}], ["xx", "x"], ["1:x|0:x", "0:x"])

	expect("the innermost scope with a slot counts", [{"match": "x", "name": "a zz"}, {"match": "y", "name": "a b.foo.bar"}, {"match": "z", "name": "a.other.x"}],
			["xyz"], ["1:x|2:y|5:z"])
	expect("a scope without a look shows what is around", [{"begin": "\"", "end": "\"", "name": "b", "beginCaptures": {"0": {"name": "a.plain.x"}}}],
			["\"x\""], ["2:\"x\""])
	expect("captured text in names", [{"match": "(\\w+)!", "name": "$1"}, {"match": "(\\w+)\\?", "name": "${1:/downcase}.x"}],
			["a! B?"], ["1:a!|0: |2:B?"])

	expect("repository", [{"include": "#x"}], ["12"], ["1:12"],
			{"repository": {"x": {"patterns": [{"include": "#y"}]}, "y": {"match": "\\d+", "name": "a"}}})
	expect("a rule that includes itself", [{"include": "#x"}], ["<<>>-"], ["1:<<>>|0:-"],
			{"repository": {"x": {"begin": "<", "end": ">", "name": "a", "patterns": [{"include": "#x"}]}}})
	expect("groups that include each other", [{"include": "#x"}], ["1"], ["1:1"],
			{"repository": {"x": {"patterns": [{"include": "#y"}]}, "y": {"patterns": [{"include": "#x"}, {"match": "1", "name": "a"}]}}})

	var other := {"source.other": {"scopeName": "source.other", "patterns": [{"match": "o", "name": "a"}, {"begin": "\\[", "end": "\\]", "patterns": [{"include": "$base"}]}],
			"repository": {"p": {"match": "p", "name": "b"}}}}
	expect("another grammar, and $base from there", [{"include": "source.other"}, {"include": "source.other#p"}, {"match": "t", "name": "c"}],
			["opt[pt]"], ["1:o|2:p|3:t|0:[|2:p|3:t|0:]"], {}, other)
	expect("a missing grammar is skipped, with the rule that needs it",
			[{"include": "source.none"}, {"begin": "<", "end": ">", "name": "a", "patterns": [{"include": "source.none"}]}, {"match": "<", "name": "b"}],
			["<x"], ["2:<|0:x"])

	expect("a rule that goes nowhere", [{"match": "(?=x)", "name": "a"}, {"match": "x", "name": "b"}], ["xx", "y"], ["0:xx", "0:y"])
	expect("a begin that goes nowhere", [{"begin": "(?=x)", "end": "z", "patterns": [{"include": "$self"}]}], ["xx", "y"], ["0:xx", "0:y"])

	var tokenizer := expect("what can't compile is left out", [{"begin": "<", "end": "(?~x)", "name": "a"}, {"match": "(?~x)"}, {"match": "<", "name": "b"}],
			["<x"], ["2:<|0:x"])
	check(tokenizer.warnings.size() == 2, "%s: and reported" % _leg)
	check(make([], {"injections": {}}).warnings.size() == 1, "%s: injections are reported" % _leg)

	tokenizer = make([block])
	tokenizer.tokenize_line("(", 0, true)
	var inside := tokenizer.end_state
	tokenizer.tokenize_line("x", inside, false)
	check(inside != 0 and tokenizer.end_state == inside, "%s: equal states are the same number" % _leg)
	tokenizer.tokenize_line(")", inside, false)
	check(tokenizer.end_state == 0, "%s: back to the first state" % _leg)


static func _run_forwarding() -> void:
	var tokenizer := Tokenizer.new({}, {}, {}, Backend.new())
	check(tokenizer.is_native(), "a given backend is used")
	same(tokenizer.tokenize_line("abc", 4, true), PackedInt32Array([3, 1]), "its spans are passed on")
	same(tokenizer.end_state, 5, "its state is passed on")
	same(tokenizer.warnings, PackedStringArray(["from the backend"]), "its warnings are passed on")


static func _run_registry() -> void:
	var registry := Registry.new()
	var grammar := registry.add_data({"scopeName": "source.x", "fileTypes": ["X", ".y"], "patterns": []})
	check(registry.for_extension("x") == grammar and registry.for_extension("res://a.Y") == grammar, "found by the grammar's own extensions")
	check(registry.for_scope("source.x") == grammar, "found by scope")
	check(registry.for_extension("z") == null, "unknown extension")
	var second := registry.add_data({"scopeName": "source.z", "fileTypes": ["x"]}, ["z"])
	check(registry.for_extension("z") == second and registry.for_extension("x") == grammar, "given extensions replace the grammar's own")
	check(grammar.externals.has("source.z"), "grammars see those added later")

	var ids := ScopeMap.new().slot_ids()
	var names := ScopeMap.new().slot_names()
	check(ids["punctuation.definition"] == 0 and names[ids["comment"]] == "comment", "scope map numbers its slots")


static func _run_folders() -> void:
	var home := OS.get_environment("HOME")
	var temp := OS.get_cache_dir().path_join("textmate_folder_test_%d" % OS.get_process_id())
	var shared := temp.path_join(".textmate/grammars")
	_write_grammars(temp.path_join("host"), {
		"csharp": {"scopeName": "source.cs"}, "Shell-Unix": {"scopeName": "source.shell"},
		"html": {"scopeName": "text.html.basic"}, "odd-1.2": {"scopeName": "source.odd.1.2"},
		"typed": {"scopeName": "source.t", "fileTypes": ["tt"]}, "wrong": {"scopeName": "source.w", "fileTypes": "w"},
		"python": {"scopeName": "source.python"}, "broken": "{", "list": [1], "no_scope": {}})
	FileAccess.open(temp.path_join("host/other.json"), FileAccess.WRITE).store_string("{")
	_write_grammars(shared, {"python": {"scopeName": "source.python", "name": "newer"},
			"typed": {"scopeName": "source.mine"}, "GDScript": {"scopeName": "source.gdscript"}})

	Engine.print_error_messages = false # broken files and a missing folder are reported
	var registry := Registry.with_builtin()
	check(registry.add_dir(temp.path_join("host")) == 7, "a folder's grammars, without the broken ones")
	check(registry.add_dir(temp.path_join("missing")) == 0, "a missing folder")
	Engine.print_error_messages = true
	var names := {"csharp": "source.cs", "cs": "source.cs", "a.cs": "source.cs", "C#": "source.cs", "bash": "source.shell",
			"shell-unix": "source.shell", "html": "text.html.basic", "tt": "source.t", "typed": "source.t", "t": "source.t",
			"py": "source.python", "w": "source.w"}
	for name:String in names:
		var found := registry.for_extension(name)
		check(found != null and found.scope_name == names[name], "found by a name from its folder: " + name)
	check(registry.for_extension("basic") == null and registry.for_extension("2") == null, "no name from a longer scope or a version")
	check(registry.for_scope("source.odd.1.2") != null, "one without a usable name is there for includes")

	OS.set_environment("HOME", temp)
	check(registry.add_dir() == 3, "the default folder is in the user's home")
	check(registry.for_extension("py").data.has("name"), "a later folder goes first")
	check(registry.for_extension("typed").scope_name == "source.mine" and registry.for_extension("tt").scope_name == "source.t", "only shared names change hands")
	check(registry.for_extension("gd") == registry.for_scope("source.gdscript") and registry.for_extension("gd").native_class.is_empty(), "the same scope takes over all names")
	registry.add_data({"scopeName": "source.short"}, ["py"])
	check(registry.for_extension("py").scope_name == "source.short", "a registered name goes before the usual ones")
	OS.set_environment("HOME", temp.path_join("nobody"))
	check(registry.add_dir() == 0, "no default folder")
	OS.set_environment("HOME", home)

	for dir:String in [temp.path_join("host"), shared]:
		for file in DirAccess.get_files_at(dir):
			DirAccess.remove_absolute(dir.path_join(file))
	for dir:String in [temp.path_join("host"), shared, shared.get_base_dir(), temp]:
		DirAccess.remove_absolute(dir)
	check(not DirAccess.dir_exists_absolute(temp), "cleaned up")


## Name -> data, or the text of a broken file.
static func _write_grammars(dir:String, files:Dictionary) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	for name:String in files:
		var text:String = files[name] if files[name] is String else JSON.stringify(files[name])
		FileAccess.open(dir.path_join(name + ".tmLanguage.json"), FileAccess.WRITE).store_string(text)


static func _run_create_highlighter() -> void:
	var registry := Registry.with_builtin()
	for name in ["gd", "gdscript", "res://a.gd"]:
		var made := registry.create_highlighter(name)
		if Engine.is_editor_hint():
			check(made.get_class() == "GDScriptSyntaxHighlighter", "Godot's own highlighter in the editor: " + name)
		else:
			check(made is Registry.Highlighter and made.grammar.scope_name == "source.gdscript", "our grammar outside of the editor: " + name)
	check(registry.create_highlighter("foo") == null, "no highlighter for an unknown extension")

	var palette := Registry.Palette.new()
	var own := registry.add_data({"scopeName": "source.own", "patterns": []}, ["gd"])
	var highlighter := registry.create_highlighter("gd", palette)
	check(highlighter is Registry.Highlighter and highlighter.grammar == own, "a host's own grammar goes before the built-in one")
	check(highlighter.palette == palette, "a given palette is used")
	check(registry.create_highlighter("gd") != highlighter, "every call makes a new one")


## Rules refer to each other in circles, which has to end with the tokenizer.
static func _run_lifetime() -> void:
	var tokenizer := Tokenizer.new({"scopeName": "s", "patterns": [{"begin": "<", "end": ">", "patterns": [{"include": "$self"}]}]}, {}, SLOTS)
	tokenizer.tokenize_line("<<", 0, true)
	var root:WeakRef = weakref(tokenizer._rules.root)
	tokenizer = null
	check(root.get_ref() == null, "rules are freed with their tokenizer")
