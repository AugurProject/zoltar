"""Compile Zoltar declarations with the pinned SolidCore source interpreter.

Requires Python 3.10+, Bun with repository dependencies, Forge 1.5.1, native solc
0.8.28 for OpenOracle and 0.8.39 (or 0.8.35 for historical sources) for the main
profile, and the pinned SolidCore checkout. Run with --help for options.
Only the checked source lowering can report success. Exit 1 means some targets
remain unsupported. The TSV identifies each target and its first diagnostic.
"""

import argparse
import collections
from concurrent.futures import ThreadPoolExecutor
import csv
import json
import os
from pathlib import Path
import subprocess
import sys
import shutil
from tempfile import TemporaryDirectory
from threading import Lock

ROOT = Path(__file__).resolve().parents[2]
ORACLE = 'contracts/statoblast/openOracle/'
DUMP = """
import {loadContractSources,createMainCompilerSources,createOpenOracleCompilerSources} from './solidity/ts/compile.ts'
const sources=await loadContractSources()
console.log(JSON.stringify([Object.fromEntries(createMainCompilerSources(sources)),Object.fromEntries(createOpenOracleCompilerSources(sources))]))
"""


def read_ast(compiler, sources, parse_only=False):
    settings = {'outputSelection': {'*': {'': ['ast']}}}
    if parse_only:
        settings['stopAfter'] = 'parsing'
    request = {
        'language': 'Solidity',
        'sources': {key: {'content': src} for key, src in sources.items()},
        'settings': settings,
    }
    result = json.loads(
        subprocess.check_output(
            [compiler, '--standard-json'], input=json.dumps(request), text=True
        )
    )
    errors = [
        e['formattedMessage']
        for e in result.get('errors', [])
        if e['severity'] == 'error'
    ]
    if errors:
        raise ValueError('\n'.join(errors))
    return {key: s['ast'] for key, s in result['sources'].items()}


def order_bases(source, compiler):
    nodes = read_ast(compiler, {'Flat.sol': source}, True)['Flat.sol']['nodes']
    by_name = {
        n['name']: i
        for i, n in enumerate(nodes)
        if n['nodeType'] == 'ContractDefinition'
    }
    data = source.encode()
    chunks = []
    end = 0
    for node in nodes:
        start, length, _ = map(int, node['src'].split(':'))
        chunks.append(data[end : start + length])
        end = start + length
    order = []
    seen = set()

    def visit(i):
        if i not in seen:
            seen.add(i)
            for base in nodes[i].get('baseContracts', []):
                visit(by_name[base['baseName']['name']])
            order.append(i)

    for i in range(len(nodes)):
        visit(i)
    return (b'\n'.join(chunks[i] for i in order) + data[end:]).decode()


def root_path(key, oracle):
    if not oracle:
        return (
            key if key.startswith('contracts/') and not key.startswith(ORACLE) else None
        )
    if key == 'src/OpenOracleSlim.sol':
        return ORACLE + 'OpenOracle.sol'
    if key.startswith('src/'):
        return ORACLE + key.removeprefix('src/')
    if key.startswith('@openzeppelin/'):
        return ORACLE + key.removeprefix('@')
    raise ValueError(f'unknown oracle source {key}')


def name_synthetic_declarations(ast):
    """Give assembly-lowering temporaries the fresh node ids PR3's importer indexes.

    The pinned prototype lowering creates variable declarations (`#name` locals and
    intrinsic parameters) without ids or source ranges, and the pinned importer
    keys Yul word bindings by declaration id. The temporaries are referenced by
    name only, so ids above every solc id are unused elsewhere.
    """
    nodes = []

    def walk(value):
        if isinstance(value, dict):
            nodes.append(value)
            for child in value.values():
                walk(child)
        elif isinstance(value, list):
            for child in value:
                walk(child)

    walk(ast)
    fresh = max((n['id'] for n in nodes if isinstance(n.get('id'), int)), default=0)
    for node in nodes:
        if node.get('nodeType') == 'VariableDeclaration' and 'id' not in node:
            # Lowering temporaries are `#`-named copies or carry no source range; any other
            # declaration without an id is unexpected.
            if 'src' in node and not str(node.get('name', '')).startswith('#'):
                raise ValueError(f'solc declaration without id: {node.get("name")}')
            fresh += 1
            node['id'] = fresh
    return ast


def check(args, work):
    sys.path[:0] = [
        str(args.solidcore / 'prototypes/source'),
        str(args.solidcore / 'scripts'),
    ]
    from assembly import Unsupported, lower_assembly
    from call_types import preserve_numeric_call_types
    from project import project
    import solc_ast_to_lean_source as importer

    render_lock = Lock()  # The upstream renderer has per-call module globals.
    lean_env = {
        **os.environ,
        'LEAN_PATH': subprocess.check_output(
            ['lake', 'env', 'printenv', 'LEAN_PATH'], cwd=args.solidcore, text=True
        ).strip(),
    }
    jobs = []
    profiles = json.loads(
        subprocess.check_output(['bun', '-e', DUMP], cwd=ROOT, text=True)
    )
    # Historical replays analyze 0.8.35 sources; current sources use 0.8.39.
    main_versions = ('0.8.35+commit.47b9dedd', '0.8.39+commit.ce47f2c8')
    banner = subprocess.check_output([args.solc, '--version'], text=True)
    analyzed_039 = main_versions[1] in banner
    if not any(v in banner for v in main_versions):
        raise ValueError(f'expected one of {main_versions}')
    for oracle, sources in enumerate(profiles):
        compiler = args.oracle_solc if oracle else args.solc
        if oracle and '0.8.28+commit.7893614a' not in subprocess.check_output(
            [compiler, '--version'], text=True
        ):
            raise ValueError('expected 0.8.28+commit.7893614a')
        asts = read_ast(compiler, sources)
        directory = work / ('oracle' if oracle else 'main')
        for key, src in sources.items():
            dest = directory / key
            dest.parent.mkdir(parents=True, exist_ok=True)
            dest.write_text(src)
        for key, ast in asts.items():
            path = root_path(key, oracle)
            if path:
                names = [
                    n['name']
                    for n in ast['nodes']
                    if n['nodeType'] == 'ContractDefinition'
                ]
                jobs.append((key, path, names, compiler, directory))
    if {j[1] for j in jobs} != {
        str(p.relative_to(ROOT / 'solidity'))
        for p in (ROOT / 'solidity/contracts').rglob('*.sol')
    }:
        raise ValueError('profile coverage differs from repository sources')

    def lower_file(item):
        index, (key, path, names, compiler, directory) = item
        if not names:
            return [(path, '', 'no named declaration', '')]
        env = {**os.environ, 'FOUNDRY_SOLC': compiler, 'FOUNDRY_OFFLINE': 'true'}
        flat = work / f'Flat{index}.sol'
        subprocess.run(
            [
                args.forge,
                'flatten',
                '--root',
                directory,
                '-j',
                '1',
                directory / key,
                '-o',
                flat,
            ],
            cwd=directory,
            env=env,
            check=True,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.PIPE,
            text=True,
        )
        text = flat.read_text()
        try:
            ast = read_ast(compiler, {'Flat.sol': text})['Flat.sol']
        except ValueError as exc:
            if 'Definition of base has to precede' not in str(exc):
                raise
            ast = read_ast(compiler, {'Flat.sol': order_bases(text, compiler)})[
                'Flat.sol'
            ]
        result = []
        for i, name in enumerate(names):
            ns = f'SolidCore.Solidity.Target{index}_{i}'
            # Proofs import these models independently of inventory order.
            if (path, name) == (
                'contracts/trading/test/TwoWayConstantProductMathHarness.sol',
                'TwoWayConstantProductMathHarness',
            ):
                ns = 'SolidCore.Solidity.Inv32Generated'
            elif (path, name) == (
                'contracts/test/statoblast/InvariantMathHarness.sol', 'InvariantMathHarness',
            ):
                ns = 'SolidCore.Solidity.Inv27Generated'
            elif (path, name) == (
                'contracts/trading/TwoWayConstantProductPair.sol', 'TwoWayConstantProductPair',
            ):
                ns = 'SolidCore.Solidity.Inv37PairGenerated'
            elif (path, name) == ('contracts/Zoltar.sol', 'Zoltar'):
                ns = 'SolidCore.Solidity.Inv40Generated'
            elif (path, name) == (
                'contracts/statoblast/SecurityPoolCommitmentIndex.sol', 'SecurityPoolCommitmentIndex',
            ):
                ns = 'SolidCore.Solidity.Inv01Generated'
            elif (path, name) == ('contracts/ReputationToken.sol', 'ReputationToken'):
                ns = 'SolidCore.Solidity.Inv39Generated'
            elif (path, name) == ('contracts/ZoltarQuestionData.sol', 'ZoltarQuestionData'):
                ns = 'SolidCore.Solidity.Inv45Generated'
            elif (path, name) == (
                'contracts/statoblast/SecurityPoolCapitalFeeStreams.sol', 'SecurityPoolCapitalFeeStreams',
            ):
                ns = 'SolidCore.Solidity.Inv08Generated'
            elif (path, name) == (
                'contracts/test/statoblast/CommitmentIndexHarness.sol', 'InspectableCommitmentIndex',
            ):
                ns = 'SolidCore.Solidity.Inv01HarnessGenerated'
            elif (path, name) == ('contracts/DeploymentStatusOracle.sol', 'DeploymentStatusOracle'):
                ns = 'SolidCore.Solidity.Inv44Generated'
            try:
                selected = project(ast, name)
                root = next(
                    node
                    for node in selected['nodes']
                    if node.get('nodeType') == 'ContractDefinition'
                    and node['name'] == name
                )
                check_constructor = (
                    root['contractKind'] == 'contract' and not root['abstract']
                )
                selected, _ = preserve_numeric_call_types(selected)
                target = name_synthetic_declarations(lower_assembly(selected))
                with render_lock:
                    code = importer.render_module(
                        target,
                        key,
                        name,
                        ns,
                        True,
                        analyzed_solc_028=compiler == args.oracle_solc,
                        analyzed_solc_039=analyzed_039 and compiler == args.solc,
                    )
            except (Unsupported, importer.ImportError) as exc:
                result.append((path, name, 'frontend rejected', str(exc)))
                continue
            script = work / (ns + '.lean')
            success = (
                'if (contract.program.constructorFunctionFor? contract.decl).isSome then "PASS" else "FAIL constructor translation"'
                if check_constructor
                else '"PASS"'
            )
            script.write_text(
                'import SolidCore.Solidity.Checked\n'
                + code
                + f"""
#eval match SolidCore.Solidity.TypeCheck.CheckedInput.contract {ns}.importedSourceUnit {json.dumps(name)} with
      | .ok {'contract' if check_constructor else '_'} => {success}
      | .error e => "FAIL " ++ reprStr e
"""
            )
            p = subprocess.run(
                [
                    'lean',
                    '-s',
                    '131072',
                    '-DmaxRecDepth=32768',
                    '-DmaxHeartbeats=20000000',
                    script,
                ],
                cwd=args.solidcore,
                env=lean_env,
                text=True,
                stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT,
            )
            msg = p.stdout.strip()
            if p.returncode:
                result.append((path, name, 'Lean error', msg))
            else:
                try:
                    value = json.loads(msg.splitlines()[-1] if msg else '')
                except json.JSONDecodeError:
                    result.append((path, name, 'Lean output error', msg))
                    continue
                if value == 'PASS':
                    if args.models is not None:
                        output = args.models / path / (name + '.lean')
                        output.parent.mkdir(parents=True, exist_ok=True)
                        shutil.copyfile(script, output)
                    result.append((path, name, 'lowered', ''))
                elif value.startswith('FAIL '):
                    result.append((path, name, 'checked lowering rejected', value[5:]))
                else:
                    raise RuntimeError(value)
        return result

    def unit(item):
        _, (_, path, names, _, _) = item
        try:
            return lower_file(item)
        except (ValueError, subprocess.CalledProcessError) as exc:
            detail = str(exc)
            if isinstance(exc, subprocess.CalledProcessError) and exc.stderr:
                detail += ' ' + exc.stderr
            return [(path, name, 'source preparation failed', detail) for name in names]

    with ThreadPoolExecutor(max_workers=args.jobs) as pool:
        rows = sorted(r for batch in pool.map(unit, enumerate(jobs)) for r in batch)
    with args.report.open('w') as f:
        w = csv.writer(f, delimiter='\t', lineterminator='\n')
        w.writerow(['source', 'declaration', 'result', 'diagnostic'])
        for path, name, status, detail in rows:
            w.writerow([path, name, status, ' '.join(detail.split())])
    counts = collections.Counter(r[2] for r in rows if r[1])
    print(dict(counts), flush=True)
    return counts['lowered'] == sum(counts.values())


if __name__ == '__main__':
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument('--solidcore', required=True, type=Path)
    cli.add_argument('--solc', required=True)
    cli.add_argument('--oracle-solc', required=True)
    cli.add_argument('--forge', default='forge')
    cli.add_argument('--jobs', type=int, default=3)
    cli.add_argument('--report', type=Path, required=True)
    cli.add_argument(
        '--models',
        type=Path,
        help='write passing Lean source modules to a new directory',
    )
    args = cli.parse_args()
    if args.models is not None:
        args.models.mkdir(parents=True, exist_ok=False)
    args.solidcore = args.solidcore.resolve()
    with TemporaryDirectory() as work:
        sys.exit(0 if check(args, Path(work)) else 1)
