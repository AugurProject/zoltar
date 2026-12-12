"""Fast, read-only source hygiene across the tracked Lean proof corpus."""

from pathlib import Path
import subprocess
import sys


def problems(data):
    if data and not data.endswith(b'\n'):
        yield 'missing final newline'
    for number, line in enumerate(data.split(b'\n'), 1):
        if line.endswith((b' ', b'\t', b'\r')):
            yield f'{number}: trailing whitespace or CRLF'


def main():
    root = Path(__file__).resolve().parents[3]
    files = subprocess.check_output(['git', 'ls-files', '-z', '--', '*.lean'], cwd=root)
    failed = False
    checked = 0
    for name in filter(None, files.split(b'\0')):
        path = root / name.decode()
        if not path.exists():  # An unstaged deletion has no source to check.
            continue
        checked += 1
        for issue in problems(path.read_bytes()):
            print(f'{path.relative_to(root)}: {issue}', file=sys.stderr)
            failed = True
    print(f'Checked {checked} tracked Lean files.')
    return int(failed or not checked)


if __name__ == '__main__':
    sys.exit(main())
