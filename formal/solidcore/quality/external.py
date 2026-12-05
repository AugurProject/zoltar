"""Lint proofs with the pinned lint-llm-proofs plugin, then validate proposed edits."""

import argparse
import difflib
import json
import os
from pathlib import Path
import re
import subprocess
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
from guard import checked_change

REVISION = 'd1d57fbca40375c670790ff472ea34caad60586e'
RULES = ('nestedHave', 'nestedLet', 'haveRw', 'simpRfl', 'sequentialIntros', 'constructorExact')


def build_plugin(checkout, lean):
    checkout = Path(checkout).resolve(strict=True)
    revision = subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=checkout, text=True).strip()
    if revision != REVISION or subprocess.check_output(
        ['git', 'status', '--porcelain', '--untracked-files=all'], cwd=checkout
    ):
        raise ValueError(f'Expected a clean lint-llm-proofs checkout at {REVISION}')
    if not subprocess.check_output([lean, '--version'], text=True).startswith('Lean (version 4.28.0,'):
        raise ValueError('Expected Lean 4.28.0')
    prefix = subprocess.check_output([lean, '--print-prefix'], text=True).strip()
    binaries = Path(prefix) / 'bin'
    env = dict(os.environ, PATH=str(binaries) + os.pathsep + os.environ['PATH'])
    subprocess.run([binaries / 'lake', 'build', 'LintLlmProofs:shared'], cwd=checkout, env=env, check=True)
    lib = checkout / '.lake/build/lib'
    matches = [p for p in lib.iterdir() if 'LintLlmProofs' in p.name and p.suffix in ('.so', '.dylib', '.dll')]
    if len(matches) != 1:
        raise ValueError(f'Expected one native LintLlmProofs library in {lib}')
    return matches[0]


def diagnostics(source, lean, library):
    flags = [f'-Dlinter.{rule}=true' for rule in RULES]
    result = subprocess.run([lean, '--json', f'--plugin={library}', *flags, str(source)],
                            text=True, stdout=subprocess.PIPE)
    messages = [json.loads(line) for line in result.stdout.splitlines() if line.strip()]
    if result.returncode or any(m['severity'] == 'error' for m in messages):
        for message in messages:
            if message['severity'] == 'error':
                print(f"{source}:{message['pos']['line']}: {message['data']}", file=sys.stderr)
        raise ValueError(f'Could not elaborate {source}. Set LEAN_PATH to its built dependencies.')
    return [m for m in messages if m['kind'].removeprefix('linter.') in RULES]


def suggested_text(original, findings):
    """Apply the unambiguous single-line forms of two upstream diagnostics."""
    lines = original.splitlines(keepends=True)
    for finding in sorted(findings, key=lambda msg: msg['pos']['line'], reverse=True):
        index = finding['pos']['line'] - 1
        if finding['kind'] == 'linter.sequentialIntros':
            index -= 1  # This linter anchors its hint on the second intro.
        if index < 0 or index + 1 >= len(lines):
            continue
        first, second = lines[index:index + 2]
        newline = second[len(second.rstrip('\r\n')):]
        if finding['kind'] == 'linter.haveRw':
            have = re.fullmatch(r'( *)have (\w+) := ([\w.\' ]+)', first.rstrip('\r\n'))
            if have and second.rstrip('\r\n') == f'{have[1]}rw [{have[2]}]':
                lines[index:index + 2] = [f'{have[1]}rw [{have[3]}]{newline}']
        elif finding['kind'] == 'linter.sequentialIntros':
            intro = r"( *)intro ([\w']+(?: [\w']+)*)"
            a = re.fullmatch(intro, first.rstrip('\r\n'))
            b = re.fullmatch(intro, second.rstrip('\r\n'))
            if a and b and a[1] == b[1]:
                lines[index:index + 2] = [f'{a[1]}intro {a[2]} {b[2]}{newline}']
    return ''.join(lines)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('command', choices=['llm-lint', 'llm-fix'])
    parser.add_argument('files', nargs='+', type=Path)
    parser.add_argument('--apply', action='store_true', help='write proof edits after the declaration audit')
    parser.add_argument('--module', help='module name for the audit, if different from the filename')
    parser.add_argument('--tool-dir', default=os.environ.get('LLM_LINT_DIR'), type=Path,
                        help=f'lint-llm-proofs checkout at {REVISION} (or LLM_LINT_DIR)')
    args = parser.parse_args()
    if not args.tool_dir:
        parser.error('specify --tool-dir or LLM_LINT_DIR')
    if args.apply and args.command != 'llm-fix':
        parser.error('--apply requires llm-fix')
    if args.module and len(args.files) != 1:
        parser.error('--module requires exactly one input file')
    lean = os.environ.get('LEAN', 'lean')
    plugin = build_plugin(args.tool_dir, lean)
    count = 0
    for source in args.files:
        original = source.read_bytes().decode('utf-8')
        findings = diagnostics(source, lean, plugin)
        for finding in findings:
            location = finding['pos']
            summary = finding['data'].split('\n', 1)[0]
            print(f"{source}:{location['line']}:{location['column'] + 1}: {finding['kind']}: {summary}")
        count += len(findings)
        if args.command == 'llm-fix':
            candidate = suggested_text(original, findings)
            if original != candidate:
                if source.read_bytes() != original.encode('utf-8'):
                    raise ValueError(f'{source} changed during linting')
                checked_change(source, candidate, apply=args.apply, module=args.module, expected=original.encode('utf-8'))
                sys.stdout.writelines(difflib.unified_diff(original.splitlines(True), candidate.splitlines(True),
                                                            str(source), str(source) + ' (checked)'))
    return int(args.command == 'llm-lint' and count > 0)


if __name__ == '__main__':
    try:
        sys.exit(main())
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        sys.exit(str(error))
