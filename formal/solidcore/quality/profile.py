"""Profile one proof in its normal replay environment, without writing build products."""

import argparse
import os
from pathlib import Path
import subprocess
import sys


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('source', type=Path)
    parser.add_argument('--threshold-ms', type=int, default=25,
                        help='minimum time to display for an individual declaration (default: 25)')
    args = parser.parse_args()
    if args.threshold_ms < 0:
        parser.error('threshold must be nonnegative')
    source = args.source.resolve(strict=True)
    lean = os.environ.get('LEAN', 'lean')
    version = subprocess.check_output([lean, '--version'], text=True)
    if not version.startswith('Lean (version 4.28.0,'):
        parser.error(f'expected Lean 4.28.0, found {version.strip()}')
    return subprocess.run([lean, '--profile', f'-Dprofiler.threshold={args.threshold_ms}',
                           str(source)], check=False).returncode


if __name__ == '__main__':
    sys.exit(main())
