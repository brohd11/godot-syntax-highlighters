#! namespace SyntaxHighlighters.TextMate class ScopeMap
extends RefCounted

## Which [code]Palette[/code] color a TextMate scope gets.
##
## Scopes match by dotted prefix and the longest one wins, so "string.regexp" can differ from
## "string". Set an entry in [member slots] to override it:
## [codeblock]
## highlighter.scope_map.slots["entity.name.tag.foo"] = "heading"
## highlighter.scope_map = highlighter.scope_map # applies it
## [/codeblock]

## Takes the color of what is around it.
const INHERIT = ""

const DEFAULT = {
	"comment": "comment",
	"comment.line.documentation": "doc_comment",
	"comment.block.documentation": "doc_comment",
	"comment.marker.critical": "error",
	"comment.marker.warning": "warning",

	"string": "string",
	"string.other.link": "link",
	"constant.numeric": "number",
	"constant.language": "keyword",
	"constant.character": "symbol",
	"constant.other.color": "number",
	"constant.other.symbol": "string_name",
	"constant.other.placeholder": "symbol",
	"constant.other.reference.link": "link",

	"keyword": "keyword",
	"keyword.control": "control_flow",
	"keyword.operator": "symbol",
	"keyword.operator.word": "keyword",
	"storage": "keyword",
	"storage.type.annotation": "annotation",

	"entity.name.function": "function_def",
	"entity.name.function.call": "function",
	"entity.name.function.member": "function",
	"entity.name.function.decorator": "annotation",
	"entity.name.type": "user_type",
	"entity.name.class": "user_type",
	"entity.name.namespace": "user_type",
	"entity.other.inherited-class": "user_type",
	"entity.name.tag": "tag",
	"entity.name.tag.yaml": "key",
	"entity.name.section": "section",
	"entity.other.attribute-name": "attribute",
	"support.function": "function",
	"support.function.builtin": "global_function",
	"support.class": "engine_type",
	"support.type": "engine_type",
	"support.type.builtin": "tag",
	"support.type.property-name": "key",
	"keyword.other.definition.ini": "key",
	"keyword.other.definition.toml": "key",
	"variable.language": "keyword",
	"variable.other.member": "variable",
	"variable.other.property": "variable",
	"variable.other.object.property": "variable",
	"variable.other.normal": "variable",
	"variable.other.special": "variable",
	"variable.other.node": "node_reference",
	"variable.other.node-path": "node_path",

	"markup.heading": "heading",
	"markup.bold": "string_name",
	"markup.italic": "string_name",
	"markup.inline.raw": "code",
	"markup.raw": "code",
	"markup.fenced_code.block": "code",
	"markup.underline.link": "link",
	"markup.inserted": "string",
	"markup.deleted": "error",
	"markup.changed": "warning",

	# Quotes, comment markers and the like belong to what they delimit.
	"punctuation": "symbol",
	"punctuation.definition": INHERIT,
	"punctuation.definition.annotation": "annotation",
	"punctuation.definition.list": "symbol",
	"punctuation.definition.dictionary": "bracket",
	"punctuation.definition.array": "bracket",
	"punctuation.support": INHERIT,
	"punctuation.whitespace": INHERIT,
	"punctuation.section": "bracket",
	"punctuation.brackets": "bracket",
	"punctuation.parenthesis": "bracket",
	"punctuation.squarebracket": "bracket",
	"punctuation.curlybrace": "bracket",

	# Code inside of a string is not text.
	"meta.embedded": "text",
	"meta.interpolation": "text",
	"meta.template.expression": "text",

	"invalid": "error",
	"invalid.deprecated": "warning",
}

## Scope prefix -> name of a Palette property, or [constant INHERIT].
var slots:Dictionary = DEFAULT.duplicate()


## Names of the used Palette properties. The index is the number a tokenizer knows it by.
func slot_names() -> PackedStringArray:
	var names := PackedStringArray([INHERIT])
	for name:String in slots.values():
		if not name in names:
			names.append(name)
	return names


## Scope prefix -> index into [method slot_names].
func slot_ids() -> Dictionary:
	var names := slot_names()
	var ids := {}
	for scope in slots:
		ids[scope] = names.find(slots[scope])
	return ids
