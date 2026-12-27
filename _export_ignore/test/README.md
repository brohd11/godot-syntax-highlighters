# SyntaxHighlighters tests

Run from the workspace root with Godot 4.6 or newer:

```sh
python3 addons/_lib/syntax_highlighters/_export_ignore/test/run_headless.py --godot godot --export
```

The runner creates two isolated projects containing the SyntaxHighlighters text and TextMate modules
and all suites, and works on them in parallel. One has no GDSh files; the other includes only GDSh's standalone
`src/ui/script_highlighter_logic.gd` provider. No generated namespace, editor addon, or other GDSh
script is needed.

- `dispatcher_test.gd`: extension normalization and discovery, fresh provider instances,
  SyntaxHighlighters palette compatibility, and plain-text fallback when the provider is absent.
- `multiline_cache_test.gd`: multiline entry states follow TextEdit edits (inserted and removed
  lines, whole-text replacement, rebinding to another TextEdit).
- `textmate_regex_test.gd`: Oniguruma patterns rewritten for Godot's RegEx.
- `textmate_tokenizer_test.gd`: one small grammar per TextMate feature, the registry, and the choice of
  backend. The same cases also run on `TextMateTokenizerNative` when that class is loaded.
- `textmate_cache_test.gd`: colors after edits, including random ones, equal those of a fresh highlighter,
  and an edit does not cost a pass over the whole text.
- `textmate_gdscript_test.gd`: what our GDScript grammar makes of code.

`bench_textmate.gd` is not a suite. It times grammars on 2,000 lines, see its header.

`--export` repeats both cases from binary-script PCKs; `--keep` retains the temporary projects.
Inside the editor, run `test res://addons/_lib/syntax_highlighters/_export_ignore/test`.
