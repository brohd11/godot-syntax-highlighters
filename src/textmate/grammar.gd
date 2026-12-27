#! namespace SyntaxHighlighters.TextMate class Grammar
extends RefCounted

## A grammar as read from its file, made by [code]registry.gd[/code].

var data:Dictionary
var scope_name:String
## Lower case, without the dot.
var extensions:PackedStringArray
## Scope name -> data of every grammar in the registry, for includes. Shared with the registry.
var externals:Dictionary
## An editor class that highlights the same language, preferred by the registry where it exists.
var native_class:StringName
