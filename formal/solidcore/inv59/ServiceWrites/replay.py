#!/usr/bin/env python3
"""Replay and audit the INV-59 service writes projection."""

import argparse
import os
from pathlib import Path
import re
import runpy
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory
try:
    import pr3_reviewed as PR3
except ImportError:
    sys.path.insert(0, str(next((p for p in Path(__file__).resolve().parents
                                 if (p / 'inv-pr3/pr3_reviewed.py').is_file()), Path('formal/solidcore'))
                            / 'inv-pr3'))
    import pr3_reviewed as PR3

HERE = Path(__file__).resolve().parent
PARENT = HERE.parent
sys.dont_write_bytecode = True
sys.path.insert(0, str(PARENT))
from replay import REPO, Source, compile_sources, project, require, run


BASELINE = '45b5bbdd598a3b718a3a98978bb347123f5efb71'
AXIOMS = {'propext', 'Classical.choice', 'Quot.sound'}
REPORT = re.compile(r"^'([\w.]+)' (?:depends on axioms: \[(.*?)\]|does not depend on any axioms)$")


def check_catalogue():
    catalogue = (REPO / 'docs/reference/invariants.html').read_text()
    entry = catalogue.split('id="inv-59">', 1)[1].split('</details>', 1)[0]
    wording, = re.findall(r'<div class="invariant-property">([^<]+)</div>', entry)
    require(f'> {wording}\n' in (HERE / 'README.md').read_text(),
            'ServiceWrites README must quote the exact INV-59 catalogue entry')


def compile_module(work, lean, name):
    source = (work / f'{name}.lean').read_text()
    roots = re.findall(r'^#print axioms ([\w.]+)$', source, re.MULTILINE)
    if name in {'ServiceWrites', 'Examples'}:
        declarations = re.findall(r'^theorem (\w+)', source, re.MULTILINE)
        require(set(declarations) <= set(roots), f'Unaudited declarations in {name}')
    result = subprocess.run(
        [lean, '-DwarningAsError=true', '-o', f'{name}.olean', f'{name}.lean'],
        cwd=work, env=dict(os.environ, LEAN_PATH=str(work)), capture_output=True,
        text=True, timeout=120,
    )
    require(result.returncode == 0 and not result.stderr, result.stdout + result.stderr)
    # Lean 4.36 wraps long axiom lists across lines; rejoin each report onto one line.
    stdout = re.sub(r',\n\s+', ', ', result.stdout)
    reports = [REPORT.fullmatch(line) for line in stdout.splitlines()]
    require(len(reports) == len(roots) and all(reports), f'Unexpected diagnostics in {name}: {stdout}')
    for root, report in zip(roots, reports):
        reported, axioms = report.groups()
        require(reported == root or reported.endswith(f'.{root}'), f'Missing audit report for {root}')
        require({axiom.strip() for axiom in (axioms or '').split(',') if axiom.strip()} <= AXIOMS,
                f'Unexpected axioms for {root}: {axioms}')
    print(stdout, end='')
    return len(reports)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--solc', default='solc-0.8.35')
    parser.add_argument('--lean', default='lean')
    args = parser.parse_args()
    require((REPO / 'node_modules').is_dir(), 'Install repository dependencies from the lockfile')
    solc, lean = shutil.which(args.solc), shutil.which(args.lean)
    require(solc and lean, 'Supply solc 0.8.35 and Lean 4.36.0')
    require(b'version 4.36.0' in subprocess.check_output([lean, '--version']), 'Expected Lean 4.36.0')

    dependencies = [PARENT / name for name in ('Model.lean', 'Source.lean.in', 'Proof.lean', 'replay.py')]
    dependencies += [PARENT / 'Payout' / name for name in ('Model.lean', 'Source.lean.in', 'Proof.lean', 'replay.py')]
    require(not PR3.drift(REPO, BASELINE, [str(path.relative_to(REPO)) for path in dependencies]),
            f'Existing INV-59 dependencies differ from {BASELINE}')
    check_catalogue()
    source = Source(*compile_sources(solc))
    burn = project(source)
    runpy.run_path(str(PARENT / 'Payout' / 'replay.py'))['check_owner'](source)

    with TemporaryDirectory(prefix='inv59-service-writes-') as directory:
        work = Path(directory)
        for folder, prefix in ((PARENT, 'Base'), (PARENT / 'Payout', '')):
            for module in ('Model', 'Source', 'Proof'):
                suffix = '.lean.in' if module == 'Source' else '.lean'
                content = (folder / f'{module}{suffix}').read_text()
                content = content.replace('@BURN_ADDRESS@', str(burn))
                content = re.sub(r'^import (Model|Source)$', rf'import {prefix}\1', content, flags=re.MULTILINE)
                (work / f'{prefix}{module}.lean').write_text(content)
        for module in ('ServiceWrites', 'Examples'):
            shutil.copyfile(HERE / f'{module}.lean', work / f'{module}.lean')
        audited = sum(compile_module(work, lean, module) for module in
                      ('BaseModel', 'BaseSource', 'BaseProof', 'Model', 'Source', 'Proof', 'ServiceWrites', 'Examples'))
    print(f'PASS: exact INV-59 catalogue, typed source checks, and {audited} axiom reports')


if __name__ == '__main__':
    main()
