#! namespace SyntaxHighlighters.TextMate class RegexTranslate
extends RefCounted

## Rewrites an Oniguruma pattern, which TextMate grammars use, for the PCRE2 in Godot's RegEx.
##
## Read [member pattern] after [method _init], unless [member error] is set. Its [code]\A[/code] and
## [code]\G[/code] are placeholders: whether they may match depends on the line and the position, so
## [method with_anchors] fills them in.

const _ANCHOR_A := "\uE000"
const _ANCHOR_G := "\uE001"
const _NEVER := "(?!)"

## Repetitions a lookbehind goes back at most. PCRE2 wants a limit, and 255 characters in all.
const _LOOKBEHIND_LIMIT := 50

const _HEX := "0-9a-fA-F"
const _ESCAPE_CHARS := "-\\{}*+?|^$.,[]()# \t\r\n"

## Property names PCRE2 lacks, or only knows by another name.
const _PROPERTIES := {
	"alphabetic": "L", "letter": "L", "alpha": "L", "number": "N", "digit": "Nd", "mark": "M",
	"punctuation": "P", "punct": "P", "symbol": "S", "separator": "Z", "upper": "Lu",
	"uppercase": "Lu", "lower": "Ll", "lowercase": "Ll", "alnum": "Xan", "word": "Xwd", "space": "Xps",
	"cntrl": "Cc", "control": "Cc", "surrogate": "Cs",
}

var pattern:String
var error:String
var has_a := false
var has_g := false

var _source:String
var _at := 0
## Set by (?x), where "#" starts a comment. Its scope is not tracked, it lasts to the end.
var _extended := false
## Per open group, whether it is part of a lookbehind.
var _in_lookbehind:Array[bool] = [false]


func _init(source:String) -> void:
	_source = source
	pattern = _translate()


## The pattern for one search. An anchor that may not match there never does.
static func with_anchors(translated:String, allow_a:bool, allow_g:bool) -> String:
	return translated.replace(_ANCHOR_A, "\\A" if allow_a else _NEVER) \
			.replace(_ANCHOR_G, "\\G" if allow_g else _NEVER)


static func has_back_references(translated:String) -> bool:
	return resolve_back_references(translated, []) != translated


## Puts what the begin pattern captured in place of [code]\1[/code] and so on.
static func resolve_back_references(translated:String, groups:Array) -> String:
	var out := ""
	var from := 0
	var at := translated.find("\\")
	while at != -1:
		var end := at + 1
		while end < translated.length() and translated[end] >= "0" and translated[end] <= "9":
			end += 1
		if end == at + 1:
			at = translated.find("\\", at + 2)
			continue
		var index := translated.substr(at + 1, end - at - 1).to_int()
		out += translated.substr(from, at - from)
		if index < groups.size():
			out += escape(groups[index])
		from = end
		at = translated.find("\\", end)
	return out + translated.substr(from)


static func escape(text:String) -> String:
	var out := ""
	for c in text:
		out += "\\" + c if _ESCAPE_CHARS.contains(c) else c
	return out


func _translate() -> String:
	var out := PackedStringArray()
	var length := _source.length()
	# A "+" after a repetition makes it possessive.
	var repeated := false
	while _at < length and error.is_empty():
		var c := _source[_at]
		var was_repeated := repeated
		repeated = false
		if c == "\\":
			out.append(_escape())
		elif c == "[":
			out.append(_char_set())
		elif c == "(":
			out.append(_group())
		elif c == "#" and _extended:
			var newline := _source.find("\n", _at)
			_at = length if newline == -1 else newline
		elif c == "{":
			out.append(_interval())
			repeated = out[-1] != "{"
		elif c == "*" or c == "+":
			var limited := _in_lookbehind[-1] and not was_repeated
			out.append("{%d,%d}" % [int(c == "+"), _LOOKBEHIND_LIMIT] if limited else c)
			_at += 1
			repeated = not was_repeated
		else:
			if c == ")" and _in_lookbehind.size() > 1:
				_in_lookbehind.pop_back()
			repeated = c == "?" and not was_repeated
			out.append(c)
			_at += 1
	return "".join(out)


## A repetition such as "{2,3}", or just the brace when it is none.
func _interval() -> String:
	var close := _source.find("}", _at)
	var limits := _source.substr(_at + 1, close - _at - 1).split(",") if close != -1 else PackedStringArray()
	for limit in limits:
		if not limit.is_empty() and not limit.is_valid_int():
			limits.clear()
			break
	if limits.is_empty() or limits.size() > 2 or "".join(limits).is_empty():
		_at += 1
		return "{"
	_at = close + 1
	if limits.size() == 1:
		return "{" + limits[0] + "}"
	if limits[1].is_empty():
		return "{%s,%s}" % [limits[0], str(_LOOKBEHIND_LIMIT) if _in_lookbehind[-1] else ""]
	if limits[0].to_int() > limits[1].to_int():
		# How Oniguruma spells a possessive one.
		return "{%s,%s}+" % [limits[1], limits[0]]
	return "{%d,%s}" % [limits[0].to_int(), limits[1]]


func _group() -> String:
	if _source.substr(_at, 3) == "(?~":
		error = "absent operator (?~"
		return ""
	if _source.substr(_at, 3) == "(?#":
		while _at < _source.length() and _source[_at] != ")":
			_at += 2 if _source[_at] == "\\" else 1
		_at += 1
		return ""
	if _source.substr(_at, 2) != "(?":
		_in_lookbehind.append(_in_lookbehind[-1])
		_at += 1
		return "("
	if _source.substr(_at, 4) in ["(?<=", "(?<!"]:
		_in_lookbehind.append(true)
		_at += 4
		return _source.substr(_at - 4, 4)
	var end := _at + 2
	while end < _source.length() and "imxWDSP-".contains(_source[end]):
		end += 1
	if end == _at + 2 or end >= _source.length() or not ":)".contains(_source[end]):
		_in_lookbehind.append(_in_lookbehind[-1])
		_at += 2
		return "(?"
	if _source[end] == ":":
		_in_lookbehind.append(_in_lookbehind[-1])
	var options := _source.substr(_at + 2, end - _at - 2)
	if options.get_slice("-", 0).contains("x"):
		_extended = true
	_at = end + 1
	# Oniguruma's "m" lets "." match newlines, which is "s" here. The rest pick ASCII classes.
	for letter in ["W", "D", "S", "P"]:
		options = options.replace(letter, "")
	return "(?" + options.replace("m", "s") + _source[end]


## One escape, at the backslash. Inside of a set the result has to be a member of it.
func _escape(in_set:=false) -> String:
	if _at + 1 >= _source.length():
		error = "backslash at the end"
		return ""
	var c := _source[_at + 1]
	_at += 2
	match c:
		"h":
			# Hex digits, not PCRE2's horizontal space.
			return _HEX if in_set else "[" + _HEX + "]"
		"p", "P":
			return "\\" + c + _property()
		"u":
			var code := _source.substr(_at, 4)
			if code.length() == 4 and code.is_valid_hex_number():
				_at += 4
				return "\\x{" + code + "}"
	if c == "x" and _source.substr(_at, 1) == "{":
		# Oniguruma takes several characters in one.
		var close := _source.find("}", _at)
		var codes := _source.substr(_at + 1, maxi(close - _at - 1, 0)).split(" ", false)
		_at = close + 1 if close != -1 else _source.length()
		return "\\x{" + "}\\x{".join(codes) + "}"
	if in_set:
		# PCRE2 rejects anchors in a set, Oniguruma reads the letter.
		return c if "AGZzRXKNO".contains(c) else "\\" + c
	match c:
		"H":
			return "[^" + _HEX + "]"
		"A":
			has_a = true
			return _ANCHOR_A
		"G":
			has_g = true
			return _ANCHOR_G
		"z":
			# Every line gets a newline added, and grammars expect not to match past it.
			return "$(?!\\n)(?<!\\n)"
		"O":
			return "(?s:.)"
		"y", "Y":
			error = "text segment boundary \\" + c
	return "\\" + c


func _property() -> String:
	var close := _source.find("}", _at)
	if _at >= _source.length() or _source[_at] != "{" or close == -1:
		error = "\\p without a property"
		return ""
	var name := _source.substr(_at + 1, close - _at - 1)
	_at = close + 1
	var negation := "^" if name.begins_with("^") else ""
	name = name.trim_prefix("^")
	return "{" + negation + str(_PROPERTIES.get(name.to_lower(), name)) + "}"


## A set, at its "[". PCRE2 has no nested sets or "&&", so those turn into lookaheads and
## alternatives that still match exactly one character.
func _char_set() -> String:
	_at += 1
	var negated := _source.substr(_at, 1) == "^"
	if negated:
		_at += 1
	var members := ""
	var nested:Array[String] = []
	var operands:Array[String] = []
	var first := true
	while true:
		if _at >= _source.length():
			error = "set without an end"
			return ""
		var c := _source[_at]
		if c == "]" and not first:
			_at += 1
			break
		first = false
		if c == "[":
			var close := _source.find(":]", _at)
			if _source.substr(_at, 2) == "[:" and close != -1:
				members += _source.substr(_at, close + 2 - _at)
				_at = close + 2
			else:
				nested.append(_char_set())
		elif c == "&" and _source.substr(_at, 2) == "&&":
			operands.append(_union(members, nested))
			members = ""
			nested = []
			_at += 2
		elif c == "\\" and _source.substr(_at, 2) == "\\H":
			nested.append("[^" + _HEX + "]")
			_at += 2
		elif c == "\\":
			members += _escape(true)
		else:
			members += c
			_at += 1
		if not error.is_empty():
			return ""

	if operands.is_empty() and nested.is_empty():
		return ("[^" if negated else "[") + members + "]"
	var out := _union(members, nested)
	if not operands.is_empty():
		var conditions := ""
		for operand in operands:
			conditions += "(?=" + operand + ")"
		out = "(?:" + conditions + out + ")"
	return "(?:(?!" + out + ")[\\s\\S])" if negated else out


static func _union(members:String, nested:Array[String]) -> String:
	var parts := PackedStringArray(nested)
	if not members.is_empty():
		parts.append("[" + ("\\" if members.begins_with("^") else "") + members + "]")
	return parts[0] if parts.size() == 1 else "(?:" + "|".join(parts) + ")"
