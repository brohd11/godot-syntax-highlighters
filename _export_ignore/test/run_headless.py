#!/usr/bin/env python3
"""Test SyntaxHighlighters in isolated projects with and without GDSh's provider."""
import argparse
import re
import shutil
import subprocess
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

MODULES = [Path('addons/_lib/syntax_highlighters/src/text'), Path('addons/_lib/syntax_highlighters/src/textmate')]
PROVIDER = Path('addons/_lib/gdsh/src/ui/script_highlighter_logic.gd')
TEST_DIR = Path('addons/_lib/syntax_highlighters/_export_ignore/test')
TESTS = [TEST_DIR / name for name in [
    'dispatcher_test.gd', 'multiline_cache_test.gd', 'textmate_regex_test.gd', 'textmate_tokenizer_test.gd',
    'textmate_cache_test.gd', 'textmate_gdscript_test.gd']]


def run(command):
    result = subprocess.run(command, text=True, stdout=subprocess.PIPE,
                            stderr=subprocess.STDOUT, timeout=90)
    output = re.sub(r'\x1b\[[0-9;]*m', '', result.stdout)
    if result.returncode or 'ERROR:' in output or 'Parse Error:' in output:
        print(output, flush=True)
        raise RuntimeError('Godot validation failed')
    if '--editor' in command:
        print('PASS: project import', flush=True)
    elif '--export-pack' in command:
        print('PASS: project export', flush=True)
    else:
        print(output, flush=True)


def run_tests(command):
    with ThreadPoolExecutor(3) as pool:
        list(pool.map(lambda test: run(command + ['--script', 'res://' + str(test)]), TESTS))


def run_case(godot, repo, project, present, export):
    paths = [p.relative_to(repo) for module in MODULES for p in (repo / module).rglob('*')
             if p.suffix in ['.gd', '.uid', '.json']]
    paths.extend(TESTS)
    if present:
        # Copy only the standalone provider, not GDSh's namespace or other scripts.
        paths.append(PROVIDER)
    for path in paths:
        dest = project / path
        dest.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(repo / path, dest)
        uid = Path(str(path) + '.uid')
        if path.suffix == '.gd' and (repo / uid).exists():
            shutil.copy2(repo / uid, project / uid)
    (project / 'project.godot').write_text(f'''config_version=5
[application]
config/name="SyntaxHighlighters tests"
[test]
provider_present={str(present).lower()}
[rendering]
renderer/rendering_method="gl_compatibility"
''')
    run([godot, '--headless', '--path', str(project), '--editor', '--import'])
    run_tests([godot, '--headless', '--path', str(project)])
    if export:
        (project / 'export_presets.cfg').write_text('''[preset.0]
name="Runtime"
platform="Linux"
runnable=true
export_filter="all_resources"
include_filter=""
exclude_filter=""
script_export_mode=2
[preset.0.options]
binary_format/architecture="x86_64"
''')
        pack = project / 'runtime.pck'
        packed_run = project / 'packed_run'
        packed_run.mkdir()
        run([godot, '--headless', '--path', str(project), '--export-pack', 'Runtime', str(pack)])
        run_tests([godot, '--headless', '--path', str(packed_run), '--main-pack', str(pack)])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--godot', default='godot')
    parser.add_argument('--export', action='store_true')
    parser.add_argument('--keep', action='store_true')
    args = parser.parse_args()
    repo = Path(__file__).resolve().parents[5]
    workspace = Path(tempfile.mkdtemp(prefix='syntax-hl-text-'))
    print(f'Isolated projects: {workspace}', flush=True)
    try:
        with ThreadPoolExecutor(2) as pool:
            cases = [pool.submit(run_case, args.godot, repo, workspace / ('present' if present else 'absent'),
                                 present, args.export) for present in [False, True]]
            for case in cases:
                case.result()
        print('PASS: optional GDSh provider, standalone dispatch, line states and TextMate grammars', flush=True)
        return 0
    finally:
        if not args.keep:
            shutil.rmtree(workspace)


if __name__ == '__main__':
    raise SystemExit(main())
