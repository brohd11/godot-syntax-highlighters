#! namespace SyntaxHighlighters.TextMate class Tokenizer
extends RefCounted

## Runs a TextMate grammar over single lines. Knows nothing of controls or colors.
##
## [method create] uses [code]TextMateTokenizerNative[/code] when that extension is installed and
## GDScript otherwise; [code]new()[/code] is always GDScript. A native class takes plain data and has
## [code]static get_interface_version()[/code], [code]static create(grammar, externals, slots)[/code],
## [method tokenize_line], [member end_state] and [member warnings].

const Tokenizer = preload("res://addons/_lib/syntax_highlighters/src/textmate/tokenizer.gd")
const Rules = preload("res://addons/_lib/syntax_highlighters/src/textmate/rules.gd")
const Rule = Rules.Rule
const Pattern = Rules.Pattern
const Capture = Rules.Capture

const NATIVE_CLASS = &"TextMateTokenizerNative"
## To be raised when the calls or what they mean change. Exported plugins carry their own copy of
## this script, so the installed extension can be of another version.
const INTERFACE_VERSION = 1

## The state the first line begins in.
const STATE_ROOT := 0


## The rules open at some point, innermost first by [member parent]. Each distinct one exists once, so
## its [member id] serves as the line state.
class Frame:
	var id:int
	var parent:Frame
	var rule:Rule
	var end:Pattern
	var slot:int
	var content_slot:int
	## The begin pattern took in the line's end, so \G holds at the start of the next line.
	var at_line_end:bool
	var in_while:bool
	## Key -> id of the frames directly inside.
	var inner:Dictionary = {}


## State the line after the last tokenized one begins in. Only means something to this instance.
var end_state := STATE_ROOT
## What of the grammar is not supported. Grows as rules are reached.
var warnings:PackedStringArray:
	get:
		return _native.warnings if _native != null else _rules.warnings

var _native
var _rules:Rules
var _frames:Array[Frame] = []
var _stamp := 0
var _spans := PackedInt32Array()
## Column up to which the line's slots are settled.
var _covered := 0


## [param grammar] is the parsed JSON, [param externals] scope name -> grammar for its includes, and
## [param slots] scope prefix -> number above 0, or 0 for scopes that take the look of what is around.
static func create(grammar:Dictionary, externals:Dictionary, slots:Dictionary) -> Tokenizer:
	var native = null
	if ClassDB.class_exists(NATIVE_CLASS) \
			and ClassDB.class_has_method(NATIVE_CLASS, &"get_interface_version") \
			and ClassDB.class_call_static(NATIVE_CLASS, &"get_interface_version") == INTERFACE_VERSION:
		native = ClassDB.class_call_static(NATIVE_CLASS, &"create", grammar, externals, slots)
	return new(grammar, externals, slots, native)


func _init(grammar:Dictionary, externals:Dictionary, slots:Dictionary, native = null) -> void:
	_native = native
	if native != null:
		return
	_rules = Rules.new(grammar, externals, slots)
	_add_frame(null, _rules.root, null, _rules.root.slot, _rules.root.slot, false)


func _notification(what:int) -> void:
	if what == NOTIFICATION_PREDELETE and _rules != null:
		_rules.clear()


func is_native() -> bool:
	return _native != null


## Returns [code][column, slot, column, slot, ...][/code], each slot lasting to the next column, and
## sets [member end_state]. Slot 0 is plain text.
func tokenize_line(text:String, state:int, first_line:bool) -> PackedInt32Array:
	if _native != null:
		var spans:PackedInt32Array = _native.tokenize_line(text, state, first_line)
		end_state = _native.end_state
		return spans

	var frame := _frames[state]
	_spans = PackedInt32Array()
	_covered = 0
	# Grammars expect the newline.
	var line := text + "\n"
	var pos := 0
	var anchor := 0 if frame.at_line_end else -1
	_emit(0, frame.content_slot)

	if frame.in_while:
		_stamp += 1
		var stamp := _stamp
		var chain:Array[Frame] = []
		var outer := frame
		while outer != null:
			if outer.rule.kind == Rules.Kind.BEGIN_WHILE:
				chain.append(outer)
			outer = outer.parent
		chain.reverse()
		for at in chain:
			var found := _search(at.end, line, pos, first_line, anchor == pos, stamp)
			if found == null:
				frame = at.parent
				break
			_emit(pos, at.content_slot)
			_emit_captures(line, found, at.rule.end_captures, at.content_slot, first_line)
			anchor = found.get_end()
			pos = maxi(pos, anchor)
		_emit(pos, frame.content_slot)

	end_state = _scan(line, pos, anchor, first_line, frame).id

	var size := _spans.size()
	if size > 2 and _spans[size - 2] >= text.length():
		_spans.resize(size - 2)
	return _spans


## Tokenizes [param line] from [param pos] and returns the frame open at its end. Follows VS Code's
## tokenizer, including where it gives up on a line because a rule matched without moving on.
func _scan(line:String, pos:int, anchor:int, first_line:bool, frame:Frame) -> Frame:
	var length := line.length()
	_stamp += 1
	var stamp := _stamp
	# Of the frames entered on this line: where, and the anchor to go back to.
	var entered := PackedInt32Array()
	var anchors := PackedInt32Array()

	while true:
		var rule := frame.rule
		var best:RegExMatch = null
		var best_start := length + 1
		var best_rule:Rule = null
		if frame.end != null and rule.kind != Rules.Kind.BEGIN_WHILE and not rule.end_last:
			best = _search(frame.end, line, pos, first_line, anchor == pos, stamp)
			if best != null:
				best_start = best.get_start()

		if best_start > pos:
			var inner:Array[Rule]
			var narrow := rule.active_stamp != stamp
			if narrow:
				inner = rule.inner if rule.inner != null else _rules.inner_of(rule)
			else:
				inner = rule.active
			var active:Array[Rule] = []
			for candidate in inner:
				var pattern := candidate.pattern
				var start:int
				var found:RegExMatch
				# A match stays the next one until the position is past its start, unless \G is involved.
				if pattern.has_g and anchor == pos:
					found = pattern.regex_for(first_line, true).search(line, pos)
					start = found.get_start() if found != null else length + 1
				elif pattern.stamp == stamp and pattern.start >= pos:
					start = pattern.start
					found = pattern.hit
				else:
					var regex := pattern.plain if pattern.plain != null else pattern.regex_for(first_line, false)
					found = regex.search(line, pos)
					start = found.get_start() if found != null else length + 1
					pattern.stamp = stamp
					pattern.start = start
					pattern.hit = found
				if narrow and (start <= length or pattern.has_g):
					active.append(candidate)
				if start < best_start:
					best_start = start
					best = found
					best_rule = candidate
					if start == pos:
						narrow = false
						break
			# Only when all were tried. What has no match ahead now won't get one on this line.
			if narrow:
				rule.active = active
				rule.active_stamp = stamp
		if rule.end_last and rule.kind != Rules.Kind.BEGIN_WHILE and frame.end != null and best_start > pos:
			var found := _search(frame.end, line, pos, first_line, anchor == pos, stamp)
			if found != null and found.get_start() < best_start:
				best = found
				best_start = found.get_start()
				best_rule = null

		if best == null:
			break
		var end := best.get_end()
		var advanced := end > pos
		_emit(best_start, frame.content_slot)

		if best_rule == null:
			_emit(best_start, frame.slot)
			_emit_captures(line, best, rule.end_captures, frame.slot, first_line)
			var top := entered.size() - 1
			if not advanced and top >= 0 and entered[top] == pos:
				# In and out without moving on. Staying in is what the grammar must have meant.
				_emit(end, frame.slot)
				break
			anchor = -1
			if top >= 0:
				anchor = anchors[top]
				entered.resize(top)
				anchors.resize(top)
			frame = frame.parent
			_emit(end, frame.content_slot)
		elif best_rule.kind == Rules.Kind.MATCH:
			var slot := best_rule.slot
			if not best_rule.name.is_empty():
				slot = _rules.dynamic_slot(best_rule.name, best)
			if slot == Rules.INHERIT:
				slot = frame.content_slot
			_emit(best_start, slot)
			_emit_captures(line, best, best_rule.captures, slot, first_line)
			if not advanced:
				if frame.parent != null:
					frame = frame.parent
				_emit(end, frame.content_slot)
				break
			_emit(end, frame.content_slot)
		else:
			var inside := _enter(frame, best_rule, best, end == length)
			_emit(best_start, inside.slot)
			_emit_captures(line, best, best_rule.captures, inside.slot, first_line)
			if not advanced and _is_entered(frame, best_rule, entered, pos):
				_emit(end, frame.content_slot)
				break
			entered.append(pos)
			anchors.append(anchor)
			anchor = end
			frame = inside
			_emit(end, frame.content_slot)
		pos = maxi(pos, end)
	return frame


func _search(pattern:Pattern, line:String, pos:int, first_line:bool, at_anchor:bool, stamp:int) -> RegExMatch:
	if pattern == null:
		return null
	if pattern.has_g and at_anchor:
		return pattern.regex_for(first_line, true).search(line, pos)
	if pattern.stamp != stamp or pattern.start < pos:
		var regex := pattern.plain if pattern.plain != null else pattern.regex_for(first_line, false)
		# Null when it only stopped compiling with the captured text in it.
		pattern.hit = regex.search(line, pos) if regex != null else null
		pattern.start = pattern.hit.get_start() if pattern.hit != null else line.length() + 1
		pattern.stamp = stamp
	return pattern.hit


## Whether [param rule] was already entered at [param pos], from where it would go on forever.
static func _is_entered(frame:Frame, rule:Rule, entered:PackedInt32Array, pos:int) -> bool:
	var at := entered.size() - 1
	while at >= 0 and entered[at] == pos:
		if frame.rule == rule:
			return true
		frame = frame.parent
		at -= 1
	return false


## From [param column] on the line has [param slot], until the next call says otherwise.
func _emit(column:int, slot:int) -> void:
	# Captures can reach past their match, by looking ahead. What they set stays.
	column = maxi(column, _covered)
	_covered = column
	var size := _spans.size()
	if size > 0:
		if _spans[size - 2] == column:
			_spans[size - 1] = slot
			return
		if _spans[size - 1] == slot:
			return
	_spans.append(column)
	_spans.append(slot)


## Captures come in the order they open, so those that lie inside of another follow it.
func _emit_captures(line:String, found:RegExMatch, captures:Array[Capture], base:int, first_line:bool) -> void:
	if captures.is_empty():
		return
	var limit := found.get_end()
	var groups := found.get_group_count()
	var ends := PackedInt32Array()
	var slots := PackedInt32Array([base])
	for capture in captures:
		if capture.index > groups:
			break
		var start := found.get_start(capture.index)
		var end := found.get_end(capture.index)
		if start < 0 or end <= start:
			continue
		if start > limit:
			break
		while not ends.is_empty() and ends[-1] <= start:
			slots.resize(slots.size() - 1)
			_emit(ends[-1], slots[-1])
			ends.resize(ends.size() - 1)
		var slot := capture.slot
		if not capture.name.is_empty():
			slot = _rules.dynamic_slot(capture.name, found)
		if capture.rule != null:
			if slot == Rules.INHERIT:
				slot = base
			if not capture.frames.has(slot):
				capture.frames[slot] = _add_frame(null, capture.rule, null, slot, slot, false).id
			_emit(start, slot)
			_scan(line.substr(0, end), start, -1, first_line and start == 0, _frames[capture.frames[slot]])
			_emit(end, slots[-1])
		elif slot != Rules.INHERIT:
			_emit(start, slot)
			ends.append(end)
			slots.append(slot)
	while not ends.is_empty():
		slots.resize(slots.size() - 1)
		_emit(ends[-1], slots[-1])
		ends.resize(ends.size() - 1)


func _enter(frame:Frame, rule:Rule, found:RegExMatch, at_line_end:bool) -> Frame:
	var slot := rule.slot
	var content_slot := rule.content_slot
	if not rule.name.is_empty():
		slot = _rules.dynamic_slot(rule.name, found)
	if not rule.content_name.is_empty():
		content_slot = _rules.dynamic_slot(rule.content_name, found)
	if slot == Rules.INHERIT:
		slot = frame.content_slot
	if content_slot == Rules.INHERIT:
		content_slot = slot

	var end := rule.end
	var key:Variant = rule.id * 2 + int(at_line_end)
	if not rule.end_source.is_empty():
		end = _rules.end_for(rule, found)
		key = "%d %d %d %s" % [key, slot, content_slot, end.source]
	elif not rule.name.is_empty() or not rule.content_name.is_empty():
		key = "%d %d %d" % [key, slot, content_slot]
	if not frame.inner.has(key):
		frame.inner[key] = _add_frame(frame, rule, end, slot, content_slot, at_line_end).id
	return _frames[frame.inner[key]]


func _add_frame(parent:Frame, rule:Rule, end:Pattern, slot:int, content_slot:int, at_line_end:bool) -> Frame:
	var frame := Frame.new()
	frame.id = _frames.size()
	frame.parent = parent
	frame.rule = rule
	frame.end = end
	frame.slot = slot
	frame.content_slot = content_slot
	frame.at_line_end = at_line_end
	frame.in_while = rule.kind == Rules.Kind.BEGIN_WHILE or (parent != null and parent.in_while)
	_frames.append(frame)
	return frame
