#!/usr/bin/env python3
"""Replay the catalogue at the current source pin, optionally using base modules."""

import argparse
import importlib.util
import os
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory

HERE = Path(__file__).resolve().parent
sys.dont_write_bytecode = True


def load(directory):
    spec = importlib.util.spec_from_file_location(directory, HERE.parent / directory / 'check.py')
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def audit_entrypoints(projection, walk):
    contracts = [node for source in projection.sources.values() for node in source['ast']['nodes']
                 if node['nodeType'] == 'ContractDefinition']
    expected = {
        ('SecurityPoolCapitalLedger', '_setCommitment'): {
            ('SecurityPoolCapitalLedger', 'setCommitment'),
            ('SecurityPoolCapitalLedger', 'setCommitmentWithReport'),
        },
        ('SecurityPoolCommitmentIndex', 'requestRetirement'): {
            ('SecurityPoolCapitalLedger', '_setCommitment'),
        },
        ('SecurityPoolCapitalLedger', '_serveRetirement'): {
            ('SecurityPoolCapitalLedger', '_setCommitment'),
            ('SecurityPoolCapitalLedger', 'serveRetirement'),
            ('SecurityPoolCapitalLedger', 'withdrawPrincipal'),
        },
    }
    functions = [(contract['name'], function) for contract in contracts
                 for function in contract['nodes'] if function['nodeType'] == 'FunctionDefinition']
    ids = {function['id']: (contract, function['name']) for contract, function in functions
           if (contract, function['name']) in expected}
    actual = {target: set() for target in expected}
    for contract, function in functions:
        for node in walk(function.get('body')):
            if node['nodeType'] == 'FunctionCall':
                target = ids.get(node['expression'].get('referencedDeclaration'))
                if target is not None:
                    actual[target].add((contract, function['name']))
    for target, callers in expected.items():
        if actual[target] != callers:
            raise SystemExit(f'Unexpected callers of {target}: {sorted(actual[target])}')
    print('Checked public request and service call paths', flush=True)


def audit_rep_slot(projection, base):
    name = 'SecurityPoolCommitmentIndex'
    layout = projection.contracts[f'{base}{name}.sol'][name]['storageLayout']
    types = layout['types']
    nodes, = (field for field in layout['storage'] if field['label'] == 'nodes')
    rep, = (field for field in types[types[nodes['type']]['value']]['members']
            if field['label'] == 'rep')
    if (rep['slot'], rep['offset'], types[rep['type']]['label']) != ('3', 0, 'uint256'):
        raise SystemExit('Catalogue Snapshot.repOf no longer matches the Node layout')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--solc', type=Path, required=True)
    parser.add_argument('--lean', type=Path, required=True)
    parser.add_argument('--imports', type=Path,
                        help='Checked current base modules, including generated CurrentSource.lean')
    args = parser.parse_args()
    solc, lean = args.solc.resolve(), args.lean.resolve()
    frame = load('ServiceFrame')
    inv09 = frame.inv09
    if b'Version: 0.8.39+' not in inv09.run(solc, '--version'):
        raise SystemExit('Expected native solc 0.8.39')
    if b'version 4.36.0,' not in inv09.run(lean, '--version'):
        raise SystemExit('Expected Lean 4.36.0')

    inv09.BASELINE = frame.BASELINE
    base_source, service_source = frame.bind(solc)
    service = load('Service')
    writer = load('WriterHistory')
    projection = inv09.Projection(*inv09.production(solc))
    audit_entrypoints(projection, service.walk)
    audit_rep_slot(projection, inv09.BASE)
    writer.audit_writes(projection, service.walk)
    inv09.pinned('solidity/contracts/test/statoblast/CommitmentIndexHarness.sol')
    for name in ('securityPoolCommitmentIndex', 'securityPoolCapitalLedger'):
        inv09.pinned(f'solidity/ts/tests/statoblast/{name}.test.ts')
    for name in ('SecurityPool', 'SecurityPoolBoundClones', 'CreationCodeStorage', 'SharedPoolPriceFeed'):
        inv09.pinned(f'solidity/{inv09.BASE}{name}.sol')

    with TemporaryDirectory(prefix='inv09-catalogue-') as scratch:
        build = Path(scratch)
        paths = [build]
        if args.imports is not None:
            imports = args.imports.resolve()
            cached_source = imports / 'CurrentSource.lean'
            if not cached_source.is_file() or cached_source.read_text() != base_source:
                raise SystemExit('Cached CurrentSource.lean differs from the current projection')
            paths.append(imports)
        env = dict(os.environ, LEAN_PATH=os.pathsep.join(map(str, paths)))

        def check(module, output=True):
            flags = ['-o', str(build / module.with_suffix('.olean').name)] if output else []
            subprocess.run([lean, '-DwarningAsError=true', '--root=' + str(module.parent),
                            *flags, module], env=env, check=True)

        def generate(name, content):
            path = build / name
            path.write_text(content)
            return path

        if args.imports is None:
            check(HERE.parent / 'Word.lean')
            check(generate('CurrentSource.lean', base_source))
            for name in ('Path', 'Eligibility', 'Cursor', 'Completion'):
                check(HERE.parent / f'{name}.lean')

        check(generate('ServiceSource.lean', service_source))
        for name in ('Service/ServiceCompletion', 'Mutation/Frame', 'WriterHistory/WriterHistory',
                     'ServiceFrame/ServiceFrame'):
            check(HERE.parent / f'{name}.lean')
        check(HERE / 'Catalogue.lean')
        check(HERE / 'Audit.lean', output=False)


if __name__ == '__main__':
    main()
