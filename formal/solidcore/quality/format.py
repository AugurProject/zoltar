"""Preview or apply leaner formatting after recompilation with the project toolchain."""

import argparse
import difflib
import os
from pathlib import Path
import subprocess
import tempfile

from guard import checked_change

REVISION = '4bbe793f7bcf69f6c74717b7a6290243de44cca4'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--tool-dir', type=Path, required=True, help='built leaner checkout')
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument('--apply', action='store_true')
    mode.add_argument('--check', action='store_true', help='exit 1 for formatting differences')
    parser.add_argument('--module', help='logical module name assigned by the proof replay (one file)')
    parser.add_argument('files', nargs='+', type=Path)
    args = parser.parse_args()
    if args.module and len(args.files) != 1:
        parser.error('--module requires exactly one file')
    tool = args.tool_dir.resolve()
    if subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=tool, text=True).strip() != REVISION:
        parser.error(f'expected leaner revision {REVISION}')
    subprocess.run(['git', 'diff', '--quiet', 'HEAD', '--'], cwd=tool, check=True)
    lean = os.environ.get('LEAN', 'lean')
    if not subprocess.check_output([lean, '--version'], text=True).startswith('Lean (version 4.28.0,'):
        parser.error('expected Lean 4.28.0')
    prefix = subprocess.check_output([lean, '--print-prefix'], text=True).strip()
    env = dict(os.environ, PATH=str(Path(prefix) / 'bin') + os.pathsep + os.environ['PATH'])
    subprocess.run([Path(prefix) / 'bin/lake', 'build', 'leaner'], cwd=tool, env=env, check=True)
    different = False
    for source in args.files:
        with tempfile.TemporaryDirectory(prefix='leaner-format-') as tmp:
            copy = Path(tmp) / source.name
            original = source.read_bytes().decode('utf-8')
            copy.write_bytes(original.encode('utf-8'))
            subprocess.run([tool / '.lake/build/bin/leaner', 'format', '--no-cache', copy],
                           cwd=tmp, env=env, check=True)
            candidate = copy.read_bytes().decode('utf-8')
            if candidate != original:
                checked_change(source, candidate, apply=args.apply, module=args.module, expected=original.encode('utf-8'))
                print(''.join(difflib.unified_diff(original.splitlines(True), candidate.splitlines(True),
                                                   str(source), str(source))), end='')
                different = True
    return int(args.check and different)


if __name__ == '__main__':
    raise SystemExit(main())
