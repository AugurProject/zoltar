#!/usr/bin/env python3
"""Bind and replay the Ready service frame using checked INV-09 imports."""

import argparse
from hashlib import sha256
import importlib.util
import os
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory

HERE = Path(__file__).resolve().parent
BASELINE = '4e35331bccf864d51559617cd82986ab517b20bc'
sys.dont_write_bytecode = True
sys.path.insert(0, str(HERE.parent))
import check as inv09


def load_checker(name, directory):
    spec = importlib.util.spec_from_file_location(name, HERE.parent / directory / 'check.py')
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def bind(solc):
    inv09.BASELINE = BASELINE
    projection = inv09.Projection(*inv09.production(solc))
    base_source = projection.generate()
    service_source = load_checker('service_check', 'Service').audit(projection)
    mutation = load_checker('mutation_check', 'Mutation')
    rows = []
    for contract, names in mutation.FUNCTIONS.items():
        for name in names:
            body = projection.source(projection.body(contract, name))
            rows.append(f'{sha256(body.encode()).hexdigest()}  {contract}.{name}')
    if rows != (mutation.HERE / 'source-bodies.sha256').read_text().splitlines():
        raise SystemExit('Current mutation bodies differ from the Frame binding')

    def check(name, expected):
        projection.check(projection.body('CommitmentIndex', name), expected)

    check('_currentRoot', '{ return currentBatch == 0 ? 0 : roots[currentBatch]; }')
    check('_promote', """
        { if (_currentRoot() != 0) return;
          currentBatch = 0;
          if (roots[nextBatch] == 0) return;
          currentBatch = nextBatch;
          require(nextBatch != type(uint96).max, 'Retirement batch IDs exhausted');
          ++nextBatch; }
    """)
    check('replace', """
        { _touch(id);
          Position storage position = positions[id];
          Node storage leaf = nodes[position.node];
          require(!leaf.retired && leaf.commitment != 0, 'Position is not live');
          if (position.batch == currentBatch && currentBatch != 0)
              require(commitment <= leaf.commitment, 'Closed retirement commitment cannot increase');
          _detach(position.batch, position.node);
          leaf.rep = rep;
          leaf.commitment = commitment;
          leaf.price = maxHealthyPrice;
          if (commitment == 0) require(rep == 0, 'Uncommitted REP must leave index');
          _reinsert(position); }
    """)
    print('Checked promotion, replacement and mutation body bindings', flush=True)
    return base_source, service_source


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--solc', type=Path, required=True)
    parser.add_argument('--lean', type=Path, required=True)
    parser.add_argument('--imports', type=Path, required=True,
                        help='Checked base INV-09 build, including generated CurrentSource.lean')
    args = parser.parse_args()
    solc, lean, imports = args.solc.resolve(), args.lean.resolve(), args.imports.resolve()
    if b'Version: 0.8.39+' not in inv09.run(solc, '--version'):
        raise SystemExit('Expected native solc 0.8.39')
    if b'version 4.36.0,' not in inv09.run(lean, '--version'):
        raise SystemExit('Expected Lean 4.36.0')
    base_source, service_source = bind(solc)
    if not (imports / 'Completion.olean').is_file():
        raise SystemExit(f'Missing checked Completion.olean in {imports}')
    cached_source = imports / 'CurrentSource.lean'
    if not cached_source.is_file() or cached_source.read_text() != base_source:
        raise SystemExit(f'Cached CurrentSource.lean does not match the current projection in {imports}')

    with TemporaryDirectory(prefix='inv09-service-frame-') as scratch:
        build = Path(scratch)
        env = dict(os.environ, LEAN_PATH=os.pathsep.join(map(str, (build, imports))))

        def check(module, output=True):
            flags = ['-o', str(build / module.with_suffix('.olean').name)] if output else []
            subprocess.run([lean, '-DwarningAsError=true', '--root=' + str(module.parent),
                            *flags, module], env=env, check=True)

        generated = build / 'ServiceSource.lean'
        generated.write_text(service_source)
        for module in (generated, HERE.parent / 'Service/ServiceCompletion.lean',
                       HERE.parent / 'Mutation/Frame.lean', HERE / 'ServiceFrame.lean'):
            check(module)
        check(HERE / 'Audit.lean', output=False)


if __name__ == '__main__':
    main()
