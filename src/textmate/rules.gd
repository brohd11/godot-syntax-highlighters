#! namespace SyntaxHighlighters.TextMate class Rules
extends RefCounted

## Compiles grammar data into the rules [code]tokenizer.gd[/code] runs. GDScript backend only.
##
## Rules compile when first reached: grammars are large and a file uses little of one. They refer to
## each other in circles, so the owner has to call [method clear] when done.

const RegexTranslate = preload("res://addons/_lib/syntax_highlighters/src/textmate/regex_translate.gd")

enum Kind { MATCH, BEGIN_END, BEGIN_WHILE, GROUP }

## No scope of its own, so what is around it shows.
const INHERIT := 0


## One pattern in the variants its anchors need, and its last match in the running scan.
class Pattern:
	var source:String
	var error:String
	var has_g:bool
	## The only variant, for the usual pattern without anchors.
	var plain:RegEx
	var _has_a:bool
	var _variants:Array[RegEx] = [null, null, null, null]

	var stamp := -1
	var start := 0
	var hit:RegExMatch

	func _init(translated:String, p_has_a:bool, p_has_g:bool) -> void:
		source = translated
		_has_a = p_has_a
		has_g = p_has_g
		var regex := regex_for(true, true)
		if regex == null:
			error = "does not compile"
		elif not _has_a and not has_g:
			plain = regex

	func regex_for(allow_a:bool, allow_g:bool) -> RegEx:
		var index := int(allow_a and _has_a) + 2 * int(allow_g and has_g)
		if _variants[index] == null and error.is_empty():
			var regex := RegEx.new()
			if regex.compile(RegexTranslate.with_anchors(source, allow_a, allow_g), false) == OK:
				_variants[index] = regex
		return _variants[index]


class Capture:
	var index:int
	var slot:int
	## Set when the scope name takes in captured text.
	var name:String
	## Patterns to run on the captured text, or null.
	var rule:Rule
	## Slot -> state id of the frame [member rule] runs in.
	var frames:Dictionary = {}


class Rule:
	var id:int
	var kind:Kind
	var pattern:Pattern
	var end:Pattern
	## Set instead of [member end] when it refers back to what begin captured.
	var end_source:String
	var end_has_a:bool
	var end_has_g:bool
	var end_last:bool
	var slot:int
	var content_slot:int
	## Set when the scope names take in captured text.
	var name:String
	var content_name:String
	var captures:Array[Capture] = []
	var end_captures:Array[Capture] = []
	var env:Env
	var raw_patterns:Array
	## [member raw_patterns] compiled. Null until needed, and only done once: a rule is told by identity.
	var children = null
	## What can match inside, in order, with includes resolved. Null until needed.
	var inner = null
	## Those of [member inner] that can still match in the running scan.
	var active:Array[Rule] = []
	var active_stamp := -1


## What "#name" and "$self" mean at one place of a grammar.
class Env:
	var scope:String
	var repository:Dictionary
	var root:Rule
	var named:Dictionary = {}


var root:Rule
var warnings := PackedStringArray()

var _externals:Dictionary
var _slots:Dictionary
var _slot_cache:Dictionary = {}
var _rules:Array[Rule] = []
var _envs:Dictionary = {}
var _end_patterns:Dictionary = {}


## [param slots] is scope prefix -> slot, see [code]scope_map.gd[/code].
func _init(grammar:Dictionary, externals:Dictionary, slots:Dictionary) -> void:
	_externals = externals
	_slots = slots
	root = _add_grammar(grammar).root


func clear() -> void:
	for rule in _rules:
		rule.inner = null
		rule.active.clear()
		rule.children = null
		rule.env = null
		rule.captures.clear()
		rule.end_captures.clear()
	for env:Env in _envs.values():
		env.root = null
		env.named.clear()
	_rules.clear()
	_envs.clear()
	root = null


## Rules that can match inside of [param rule], in order of precedence.
func inner_of(rule:Rule) -> Array[Rule]:
	if rule.inner == null:
		var out:Array[Rule] = []
		_collect(rule, out, {})
		rule.inner = out
	return rule.inner


## The slot of a scope name. Of several names the innermost one with a slot counts, and of the
## prefixes the longest.
func slot_of(name:String) -> int:
	if _slot_cache.has(name):
		return _slot_cache[name]
	var slot := INHERIT
	var scopes := name.split(" ", false)
	scopes.reverse()
	for scope in scopes:
		while not scope.is_empty() and not _slots.has(scope):
			scope = scope.substr(0, maxi(scope.rfind("."), 0))
		slot = _slots.get(scope, INHERIT)
		if slot != INHERIT:
			break
	_slot_cache[name] = slot
	return slot


## The slot of a name such as "markup.heading.$1", filled in from [param found].
func dynamic_slot(name:String, found:RegExMatch) -> int:
	return slot_of(_fill_name(name, found))


## The end pattern of [param rule] for what its begin pattern captured.
func end_for(rule:Rule, found:RegExMatch) -> Pattern:
	var source := RegexTranslate.resolve_back_references(rule.end_source, found.strings)
	if not _end_patterns.has(source):
		_end_patterns[source] = Pattern.new(source, rule.end_has_a, rule.end_has_g)
	return _end_patterns[source]


static func _fill_name(name:String, found:RegExMatch) -> String:
	var out := ""
	var at := 0
	while at < name.length():
		if name[at] != "$":
			out += name[at]
			at += 1
			continue
		var braced := name.substr(at + 1, 1) == "{"
		var from := at + (2 if braced else 1)
		var end := from
		while end < name.length() and name[end] >= "0" and name[end] <= "9":
			end += 1
		var close := name.find("}", end) if braced else end
		if end == from or close == -1:
			out += name[at]
			at += 1
			continue
		var index := name.substr(from, end - from).to_int()
		var text := found.get_string(index) if index <= found.get_group_count() else ""
		text = text.lstrip(".")
		match name.substr(end, close - end):
			":/downcase":
				text = text.to_lower()
			":/upcase":
				text = text.to_upper()
		out += text
		at = close + 1 if braced else end
	return out


func _add_grammar(data:Dictionary) -> Env:
	var scope:String = data.get("scopeName", "")
	if _envs.has(scope):
		return _envs[scope]
	var env := Env.new()
	env.scope = scope
	env.repository = data.get("repository", {})
	env.root = _new_rule(Kind.GROUP, env)
	env.root.raw_patterns = data.get("patterns", [])
	env.root.slot = slot_of(scope)
	env.root.content_slot = env.root.slot
	_envs[scope] = env
	if data.has("injections") or data.has("injectionSelector"):
		warnings.append("%s: injections are not supported" % scope)
	return env


func _new_rule(kind:Kind, env:Env) -> Rule:
	var rule := Rule.new()
	rule.id = _rules.size()
	rule.kind = kind
	rule.env = env
	_rules.append(rule)
	return rule


func _collect(group:Rule, out:Array[Rule], seen:Dictionary) -> void:
	# A rule can match inside of itself, only groups have to be kept from going in circles.
	if group.kind == Kind.GROUP:
		seen[group] = true
	if group.children == null:
		group.children = []
		for raw in group.raw_patterns:
			var child := _resolve(raw, group.env) if raw is Dictionary else null
			if child != null:
				group.children.append(child)
	for rule:Rule in group.children:
		if seen.has(rule):
			continue
		if rule.kind == Kind.GROUP:
			_collect(rule, out, seen)
		else:
			seen[rule] = true
			out.append(rule)


## The rule a pattern stands for, or null when it can't be used.
func _resolve(raw:Dictionary, env:Env) -> Rule:
	if raw.has("include"):
		return _include(raw.include, env)
	return _compile(raw, env)


func _include(target:String, env:Env) -> Rule:
	if target == "$self":
		return env.root
	if target == "$base":
		return root
	var scope := target.get_slice("#", 0)
	if not scope.is_empty():
		if not _envs.has(scope) and not _externals.has(scope):
			return null
		env = _envs[scope] if _envs.has(scope) else _add_grammar(_externals[scope])
	if not target.contains("#"):
		return env.root
	var name := target.get_slice("#", 1)
	if not env.named.has(name):
		var raw = env.repository.get(name)
		if raw == null:
			_warn(env, target, "not in the repository")
		# Before compiling, which may come back to this name.
		env.named[name] = null
		env.named[name] = _resolve(raw, env) if raw is Dictionary else null
	return env.named[name]


func _compile(raw:Dictionary, env:Env) -> Rule:
	var is_match := raw.has("match")
	if not is_match and not raw.has("begin"):
		if raw.has("repository"):
			var inner_env := Env.new()
			inner_env.scope = env.scope
			inner_env.root = env.root
			inner_env.repository = env.repository.merged(raw.repository, true)
			env = inner_env
		var group := _new_rule(Kind.GROUP, env)
		group.raw_patterns = raw.get("patterns", [])
		return group

	# Without the grammar it embeds, a rule would hide what follows. Same as in VS Code.
	var raw_patterns:Array = raw.get("patterns", [])
	if not is_match and not raw_patterns.is_empty() and raw_patterns.all(_is_missing.bind(env)):
		return null

	var source:String = raw.match if is_match else raw.begin
	var translated := RegexTranslate.new(source)
	var pattern:Pattern = null
	if translated.error.is_empty():
		pattern = Pattern.new(translated.pattern, translated.has_a, translated.has_g)
	if pattern == null or not pattern.error.is_empty():
		_warn(env, source, translated.error if pattern == null else pattern.error)
		return null

	var kind := Kind.MATCH if is_match else Kind.BEGIN_WHILE if raw.has("while") else Kind.BEGIN_END
	var rule := _new_rule(kind, env)
	rule.pattern = pattern
	if not is_match and not _compile_end(rule, raw):
		return null
	_set_names(rule, raw)
	var shared:Variant = raw.get("captures", {})
	if is_match:
		rule.captures = _compile_captures(shared, env)
	else:
		rule.raw_patterns = raw_patterns
		rule.end_last = bool(raw.get("applyEndPatternLast", false))
		rule.captures = _compile_captures(raw.get("beginCaptures", shared), env)
		var key := "whileCaptures" if kind == Kind.BEGIN_WHILE else "endCaptures"
		rule.end_captures = _compile_captures(raw.get(key, shared), env)
	return rule


## False when the end can't be compiled: the rule would then never close.
func _compile_end(rule:Rule, raw:Dictionary) -> bool:
	var source:String = raw["while"] if rule.kind == Kind.BEGIN_WHILE else raw.get("end", "")
	if source.is_empty():
		return true
	var translated := RegexTranslate.new(source)
	var error := translated.error
	if error.is_empty():
		var refers_back := RegexTranslate.has_back_references(translated.pattern)
		var sample := translated.pattern
		if refers_back:
			var groups := []
			groups.resize(100)
			groups.fill("x")
			sample = RegexTranslate.resolve_back_references(sample, groups)
		var pattern := Pattern.new(sample, translated.has_a, translated.has_g)
		error = pattern.error
		if refers_back:
			rule.end_source = translated.pattern
			rule.end_has_a = translated.has_a
			rule.end_has_g = translated.has_g
		else:
			rule.end = pattern
	if not error.is_empty():
		_warn(rule.env, source, error)
	return error.is_empty()


func _set_names(rule:Rule, raw:Dictionary) -> void:
	var name:String = raw.get("name", "")
	var content_name:String = raw.get("contentName", "")
	if name.contains("$"):
		rule.name = name
	else:
		rule.slot = slot_of(name)
	if content_name.contains("$"):
		rule.content_name = content_name
	else:
		rule.content_slot = slot_of(content_name)


func _compile_captures(raw:Variant, env:Env) -> Array[Capture]:
	var out:Array[Capture] = []
	if not raw is Dictionary:
		return out
	for key in raw:
		if not str(key).is_valid_int() or not raw[key] is Dictionary:
			continue
		var capture := Capture.new()
		capture.index = str(key).to_int()
		var name:String = raw[key].get("name", "")
		if name.contains("$"):
			capture.name = name
		else:
			capture.slot = slot_of(name)
		if raw[key].has("patterns"):
			capture.rule = _new_rule(Kind.GROUP, env)
			capture.rule.raw_patterns = raw[key].patterns
		# One that shows nothing costs time for nothing.
		if capture.slot != INHERIT or capture.rule != null or not capture.name.is_empty():
			out.append(capture)
	out.sort_custom(func(a:Capture, b:Capture) -> bool: return a.index < b.index)
	return out


## Goes by the data alone: compiling the target here could come back to the rule that asks.
func _is_missing(raw:Variant, env:Env) -> bool:
	if not raw is Dictionary or not raw.has("include"):
		return false
	var target:String = raw.include
	if target in ["$self", "$base"]:
		return false
	var scope := target.get_slice("#", 0)
	var repository := env.repository
	if not scope.is_empty():
		if _envs.has(scope):
			repository = _envs[scope].repository
		elif _externals.has(scope):
			repository = _externals[scope].get("repository", {})
		else:
			return true
	return target.contains("#") and not repository.has(target.get_slice("#", 1))


func _warn(env:Env, what:String, why:String) -> void:
	warnings.append("%s: skipped %s: %s" % [env.scope, what.left(80).c_escape(), why])
