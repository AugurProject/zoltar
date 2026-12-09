"""Replay the source-bound INV-11 gross update and audit its theorem dependencies."""

import argparse
from hashlib import sha256
import os
from pathlib import Path
import re
import runpy
import subprocess
import sys
from tempfile import TemporaryDirectory
from unittest.mock import patch
try:
    import pr3_reviewed as PR3
except ImportError:
    sys.path.insert(0, str(next((p for p in Path(__file__).resolve().parents
                                 if (p / 'inv-pr3/pr3_reviewed.py').is_file()), Path('formal/solidcore'))
                            / 'inv-pr3'))
    import pr3_reviewed as PR3

sys.dont_write_bytecode = True
from lower import generate

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[3]
REV = '9b1cb1725a7c53c85b4e02e3065b2d246efb02d1'
CORE_REV = 'e35dfa436c3855f16a9ed15d251ec5c640dd4399'
REPORT = re.compile(r"'([^']+)' (?:depends on axioms: \[([^\]]*)\]|does not depend on any axioms)")


def run(command, **kwargs):
    return subprocess.check_output(command, text=True, **kwargs)


def require(ok, message):
    if not ok:
        raise SystemExit(message)


def verify_core(core):
    require(run(['git', 'rev-parse', 'HEAD'], cwd=core).strip() == CORE_REV,
            'SolidCore revision drift')
    for line in (HERE / 'solidcore.sha256').read_text().splitlines():
        digest, name = line.split('  ', 1)
        require(sha256((core / name).read_bytes()).hexdigest() == digest,
                f'SolidCore input drift: {name}')


def audit(module, output):
    reported = {}
    require(not REPORT.sub('', output).strip(), f'Unexpected Lean output:\n{output}')
    for name, axioms in REPORT.findall(output):
        require(name not in reported, f'Duplicate axiom report: {name}')
        reported[name] = ', '.join(sorted(item.strip() for item in axioms.split(','))) if axioms else ''
    actual = ''.join(f'{name}: {axioms}\n' for name, axioms in sorted(reported.items()))
    print(actual, end='', flush=True)
    require(actual == (HERE / f'{module}.axioms').read_text(), f'{module} exact axiom report drift')


def inv32_library_slice(source):
    # The published combined module also links unrelated trading quote and
    # comparison bodies. Some of those shapes predate the pinned coordinator
    # revision. Keep the floor dependency closure, including all helper links.
    for body in ('Comparison', 'Forward', 'Inverse', 'Ratio'):
        source, imports = re.subn(rf'^import Inv32Exact{body}\n', '', source, flags=re.M)
        source, links = re.subn(rf'^open Inv32Bodies\.{body} in\ntheorem link{body} [^\n]+\n'
                                r'  link _ _ _ _ \(by native_decide\) checkedBody\n',
                                '', source, flags=re.M)
        # The decoupled module (Inv32TradingLinks) already omits the trading links.
        require(imports == links and imports in (0, 1), f'Unexpected INV-32 library slice for {body}')
    require(not re.search(r'^import Inv32Exact(Forward|Inverse|Ratio)$', source, flags=re.M),
            'INV-32 library slice still imports trading bodies')
    return source


def replay(lean, solc, solidcore, work):
    stage, build = work / 'stage', work / 'build'
    stage.mkdir()
    build.mkdir()
    with (work / 'source.tar').open('wb') as archive:
        subprocess.run(['git', 'archive', REV, 'formal/solidcore', 'solidity/contracts',
                        'docs/reference/invariants.html'], cwd=REPO, stdout=archive, check=True)
    subprocess.run(['tar', '-xf', work / 'source.tar', '-C', stage], check=True)
    PR3.overlay(stage, REPO)

    generate(stage, build, solidcore, solc)
    core = stage / 'formal/solidcore'
    choice = runpy.run_path(str(core / 'inv11/ChoiceWrites/replay.py'))
    # Older pinned drivers use git cat-file to authenticate their own baselines.
    git_dir = run(['git', 'rev-parse', '--absolute-git-dir'], cwd=REPO).strip()
    with patch.dict(os.environ, {'GIT_DIR': git_dir}):
        choice['replay'](lean, solc, solidcore, build)

    roots = [build, build / 'delivery', solidcore / '.lake/build/lib/lean',
             *sorted((solidcore / '.lake/packages').glob('*/.lake/build/lib/lean'))]
    env = dict(os.environ, LEAN_PATH=os.pathsep.join(map(str, roots)))
    env.pop('LEAN_SRC_PATH', None)
    sources = {p.stem: p for p in (core / 'inv32').glob('*.lean')}
    sources.update({p.stem: p for p in HERE.glob('*.lean')})

    def compile_module(name):
        if (build / f'{name}.olean').is_file():
            return
        path = build / f'{name}.lean'
        if name in sources:
            if name == 'Inv32Library':
                path.write_text(inv32_library_slice(sources[name].read_text()))
            else:
                path.write_bytes(sources[name].read_bytes())
        for line in path.read_text().splitlines():
            if line.startswith('import '):
                for dep in line.split()[1:]:
                    if dep in sources or (build / f'{dep}.lean').is_file():
                        compile_module(dep)
        # Pinned INV-32 sources exhibit Lean 4.28 linter warnings.
        options = [] if name.startswith('Inv32') else ['-DwarningAsError=true']
        print(f'Checking {name}', flush=True)
        output = choice['tool']([lean, '-s', '131072', *options, '-o', f'{name}.olean',
                                 path.name], cwd=build, env=env)
        if name in {'GrossBinding', 'GrossExecution', 'GrossExamples'}:
            audit(name, output)

    compile_module('GrossExamples')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ('lean', 'solc', 'solidcore'):
        parser.add_argument(f'--{name}', type=Path, required=True)
    args = parser.parse_args()
    lean, solc, solidcore = args.lean.resolve(), args.solc.resolve(), args.solidcore.resolve()
    require('version 4.36.0,' in run([lean, '--version']), 'Expected Lean 4.36.0')
    require('Version: 0.8.35+commit.47b9dedd.' in run([solc, '--version']), 'Expected solc 0.8.35')
    verify_core(solidcore)
    with TemporaryDirectory(prefix='inv11-gross-execution-') as tmp:
        replay(lean, solc, solidcore, Path(tmp))
    print('INV-11 gross execution replay passed')


if __name__ == '__main__':
    main()
