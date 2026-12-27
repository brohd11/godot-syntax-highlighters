extends SceneTree
## Oniguruma patterns rewritten for Godot's RegEx.
## Headless: godot --headless --path . --script res://addons/_lib/syntax_highlighters/_export_ignore/test/textmate_regex_test.gd

const RegexTranslate = preload("res://addons/_lib/syntax_highlighters/src/textmate/regex_translate.gd")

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



## What [param source] finds in [param text], or null.
static func find(source:String, text:String, from:=0, allow_a:=true, allow_g:=true) -> Variant:
	var translated := RegexTranslate.new(source)
	if not translated.error.is_empty():
		return "error: " + translated.error
	var regex := RegEx.new()
	if regex.compile(RegexTranslate.with_anchors(translated.pattern, allow_a, allow_g), false) != OK:
		return "does not compile: " + translated.pattern
	var found := regex.search(text, from)
	return found.get_string() if found != null else null


static func _run() -> void:
	same(RegexTranslate.new("a(b|c)*+(?<n>d)\\g<n>").pattern, "a(b|c)*+(?<n>d)\\g<n>", "shared syntax is left alone")

	same(find("\\h+", " \tdead9x"), "dead9", "\\h is a hex digit")
	same(find("\\H+", "af-x "), "-x ", "\\H is anything else")
	same(find("[\\hx]+", "g0xFF"), "0xFF", "\\h in a set")
	same(find("[\\Hf]+", "abf-"), "f-", "\\H in a set")
	same(find("\\\\h", "a\\h"), "\\h", "escaped backslash before an h")
	same(find("\\u0041", "xA"), "A", "\\uHHHH")
	same(find("[\\p{Alphabetic}\\p{Number}]+", "-é1"), "é1", "property names")
	same(find("\\p{^Letter}", "a1"), "1", "negated property")
	same(find("^ {,3}x", "  x"), "  x", "open range")
	same(find("a{,}", "a{,}"), "a{,}", "not a range")
	same(find("xa{2,0}a", "xaa"), null, "a reversed range gives nothing back")
	same(find("xa{2,0}a", "xaaa"), "xaaa", "a reversed range takes up to its larger number")
	same(find("a(?# it's a \\) comment [ )b", "ab"), "ab", "comment group")
	same(find("[\\x{61 62}]+", "cab"), "ab", "several characters in one escape")
	same(find("(?<=^ *-+)x", "  --x"), "x", "lookbehind of any length")
	same(find("(?<=a{2,}+(?:b|c)*?)x", "aabcx"), "x", "lookbehind with groups")
	same(find("(?<!a)b*x", "a" + "b".repeat(60) + "x"), "b".repeat(59) + "x", "repetitions after a lookbehind have no limit")
	same(find("(?m:a.b)", "a\nb"), "a\nb", "m lets the dot match newlines")
	same(find("(?x) a [ ] b # it's [ ( \\G\n c", "a bc"), "a bc", "extended comments are not read as pattern")

	same(find("[[a-c][x-z]]+", "mbyn"), "by", "nested sets")
	same(find("[^[a-c]x]+", "axmn"), "mn", "negated outer set")
	same(find("[a-z&&[^aeiou]]+", "aebcd"), "bcd", "set intersection")
	same(find("[^a-z&&[^aeiou]]+", "bae1c"), "ae1", "negated intersection")
	same(find("[]a]+", "]a["), "]a", "bracket first in a set")
	same(find("[[:alpha:]_]+", "1a_b"), "a_b", "posix class")
	same(find("[[a]^]+", "b^a"), "^a", "caret after a nested set")

	same(find("\\Gb", "ab", 1), "b", "\\G at the search start")
	same(find("\\Gb", "aab", 1), null, "\\G nowhere else")
	same(find("\\Gb|c", "abc", 1, true, false), "c", "\\G where it may not match")
	same(find("(?!\\G)b", "ab", 1, true, false), "b", "negated \\G where it may not match")
	same(find("\\Aa", "a", 0, false), null, "\\A off the first line")
	same(find("\\\\G", "\\G", 0, false, false), "\\G", "escaped backslash before a G")
	same(find("[\\G]", "G", 0, false, false), "G", "\\G in a set is a letter")
	same(find("a\\z", "a\n"), null, "\\z sees the added newline")
	same(find("a\\Z", "a\n"), "a", "\\Z ignores it")

	check(not RegexTranslate.new("(?~x)").error.is_empty(), "absent operator is reported")
	check(not RegexTranslate.new("[a").error.is_empty(), "open set is reported")
	check(not RegexTranslate.new("a\\").error.is_empty(), "lone backslash is reported")

	check(RegexTranslate.has_back_references("(a)\\1"), "back reference")
	check(not RegexTranslate.has_back_references("\\\\1\\d"), "no back reference")
	same(RegexTranslate.resolve_back_references("^\\2x\\1\\\\1", ["", "a.b", "*"]), "^\\*xa\\.b\\\\1", "captures are filled in escaped")
	same(RegexTranslate.resolve_back_references("a\\3b", [""]), "ab", "missing capture")
	output.append("TextMate patterns: %d checks, %d failures" % [checks, failures])
