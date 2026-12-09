"""Stage the hash-pinned INV48 explicit source closure; replay is opt-in.

Libraries and lowered models are supplied externally, never vendored. Replay uses
complete pinned prebuilt dependencies and freshly compiles project sources only.
Dry runs validate source identity/imports, not theorem compatibility.

Lean 4.28 recorded native evaluation as `Lean.ofReduceBool` and `Lean.trustCompiler`; Lean 4.36
records each `native_decide`/`bv_decide` use as a generated certificate axiom. The endpoint audit
requires each endpoint's standard axioms to equal its 4.28 set (inv48-endpoints-4.28.json, from the
pinned 4.28 replay of the registered closure) without those two axioms, certificates exactly where
the 4.28 report had native evaluation, and every certificate to be a closed `e = true` axiom
generated for its owner, used by it and defined in a rebuilt module. The complete result must equal
the reviewed inv48-endpoints-4.36.json. --reaudit reruns these audits over a retained replay after
re-authenticating its sources, dependency snapshot and object digests.
"""

import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
from tempfile import TemporaryDirectory

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[1]
MANIFEST = HERE / 'inv48-sources.json'
# The pinned repository Lean sources and the INV-39 manifest are historical evidence. Later
# refactors of the shared generated-model modules (split into smaller modules on main) do
# not change them: they are read from Git objects at this revision and checked by digest.
EVIDENCE_REVISION = 'c6aa5127a88a506f528ccc4ecc80d59326c0e268'


def evidence_bytes(relative):
    return subprocess.run(['git', '-C', str(REPO), 'show', f'{EVIDENCE_REVISION}:{relative}'],
                          check=True, capture_output=True).stdout

def digest(data):
    return hashlib.sha256(data).hexdigest()

def imports(data):
    text = data.decode()
    clean = []
    index = depth = 0
    while index < len(text):
        pair = text[index:index + 2]
        if pair == '/-':
            depth += 1
            index += 2
        elif depth and pair == '-/':
            depth -= 1
            index += 2
            clean.append(' ')
        elif depth:
            index += 1
        elif pair == '--':
            end = text.find('\n', index)
            index = len(text) if end < 0 else end
        else:
            clean.append(text[index])
            index += 1
    result = []
    for line in ''.join(clean).splitlines():
        line = line.strip()
        if not line or line in ('prelude', 'module'):
            continue
        match = re.fullmatch(r'(?:(?:public|meta)\s+)*import\s+([A-Za-z0-9_. ]+)', line)
        if not match:
            break
        result.extend(name for name in match[1].split() if name != 'all')
    return result

def stage(models, solidcore, toolchain, work):
    manifest = json.loads(MANIFEST.read_text())
    registry_data = evidence_bytes('formal/solidcore/inv39-sources.json')
    if digest(registry_data) != manifest['inv39_registry_sha256']:
        raise ValueError('INV39 registry hash mismatch')
    registry = {row['module']: row for row in json.loads(registry_data)['modules']}
    roots = dict(repo=REPO, models=models, solidcore=solidcore, toolchain=toolchain)
    rows = manifest['modules']
    data = {}
    order = []
    active = set()

    def visit(name):
        if name in active:
            raise ValueError(f'Import cycle: {name}')
        if name in data:
            return
        if name not in rows:
            raise ValueError(f'Missing registered source: {name}')
        active.add(name)
        row = rows[name]
        if 'inv39' in row:
            old = registry[row['inv39']]
            row = dict(root='models' if old['model_relative_path'] else 'repo',
                       relative_path=old['model_relative_path'] or old['path'], sha256=old['sha256'])
        relative = Path(row['relative_path'])
        if relative.is_absolute() or '..' in relative.parts:
            raise ValueError(f'Nonportable source path: {relative}')
        source = roots[row['root']] / relative
        content = evidence_bytes(relative.as_posix()) if row['root'] == 'repo' else source.read_bytes()
        if digest(content) != row['sha256']:
            raise ValueError(f'{name}: source hash mismatch: {source}')
        deps = imports(content)
        if 'imports' in row and deps != row['imports']:
            raise ValueError(f'{name}: import mismatch')
        data[name] = content
        for dep in sorted(set(deps)):
            visit(dep)
        active.remove(name)
        order.append(name)

    for entry in sorted(manifest['entries']):
        visit(entry)
    if set(data) != set(rows) or order != manifest['topological_order']:
        raise ValueError('Manifest differs from exact dependency-first closure')
    checksums = ''.join(f'{digest(data[name])}  {name.replace(".", "/")}.lean\n' for name in sorted(data))
    if digest(checksums.encode()) != manifest['closure_sha256']:
        raise ValueError('Closure hash mismatch')
    if work.exists():
        raise ValueError('Use a new staging directory')
    work.mkdir(parents=True)
    for name in order:
        target = work / (name.replace('.', '/') + '.lean')
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(data[name])
    (work / 'SHA256SUMS').write_text(checksums)
    portable = dict(entries=manifest['entries'], topological_order=order,
                    closure_sha256=digest(checksums.encode()),
                    modules={name: dict(sha256=digest(content), imports=imports(content))
                             for name, content in sorted(data.items())},
                    implicit_toolchain_closure_certified=False, proof_replay_certified=False)
    (work / 'manifest.json').write_text(json.dumps(portable, indent=2) + '\n')
    verify(work)
    print(f'Validated {len(data)} explicit source inputs; closure SHA256 {digest(checksums.encode())}', flush=True)
    return manifest, order

def verify(work):
    """Verify a relocated source bundle without consulting original locations."""
    manifest = json.loads((work / 'manifest.json').read_text())
    seen = set()
    rows = manifest['modules']
    for name in manifest['topological_order']:
        relative = Path(name.replace('.', '/') + '.lean')
        if relative.is_absolute() or '..' in relative.parts:
            raise ValueError('Nonportable module name')
        content = (work / relative).read_bytes()
        row = rows[name]
        if digest(content) != row['sha256'] or imports(content) != row['imports']:
            raise ValueError(f'{name}: staged source mismatch')
        if not set(row['imports']) <= seen or name in seen:
            raise ValueError('Invalid staged dependency order')
        seen.add(name)
    if seen != set(rows) or not set(manifest['entries']) <= seen:
        raise ValueError('Incomplete staged closure')
    checksums = ''.join(f'{row["sha256"]}  {name.replace(".", "/")}.lean\n'
                        for name, row in sorted(rows.items()))
    if (work / 'SHA256SUMS').read_text() != checksums or digest(checksums.encode()) != manifest['closure_sha256']:
        raise ValueError('Staged checksum mismatch')


STANDARD_AXIOMS = {'propext', 'Classical.choice', 'Quot.sound'}
# Lean 4.28 recorded native evaluation as these two axioms; Lean 4.36 records each
# native_decide or bv_decide use as its own generated axiom (a native certificate).
NATIVE_428 = {'Lean.ofReduceBool', 'Lean.trustCompiler'}
# A generated certificate name, as #print axioms shows it (private owners end in ✝).
CERTIFICATE = re.compile(r'[\w.]+\._native\.(?:native_decide|bv_decide)\.ax_[\d_]+✝?')
REVIEWED_436 = HERE / 'inv48-endpoints-4.36.json'
EVIDENCE_428 = HERE / 'inv48-endpoints-4.28.json'
NATIVE_LINE = re.compile(r'NATIVE theorem=(\S+) axiom=(\S+) owner=(\S+) module=(\S+) kind=(\S+) '
                         r'closed=(true|false) ownerUses=(true|false) type=(\S+)')
ENDPOINT_LINE = re.compile(r'ENDPOINT (\S+) axioms=\[(.*?)\]', re.S)
ENDPOINT_ROOTS = {
    'Inv48RawPriceMonotoneAudit': [
        'Inv48.RawPriceMonotone.' + name for name in
        ('observationFromRaw', 'recover', 'exportComparison', 'outputDecoded', 'decodedComparison')],
    'Inv48FinalObservedTransferAudit': [
        'Inv48.FinalObservedTransfer.' + name for name in
        ('suffixExact', 'atSharedInvocation', 'fundingOfRecovered', 'actualChildTransfer',
         'simpleRaw', 'operationsRaw')],
}


def command(args, cwd, env):
    return subprocess.check_output(args, cwd=cwd, env=env, text=True).strip()


def environment(solidcore, toolchain, manifest):
    env = {**os.environ, 'PATH': str(toolchain / 'bin') + os.pathsep + os.environ['PATH'],
           'LEAN_NUM_THREADS': '1', 'MALLOC_ARENA_MAX': '2'}
    # Never accept a caller's project search path in the dependency environment.
    env.pop('LEAN_PATH', None)
    lean = toolchain / 'bin/lean'
    if digest(lean.read_bytes()) != manifest['lean_binary_sha256']:
        raise ValueError('Pinned Lean binary hash mismatch')
    if command(['git', 'rev-parse', 'HEAD'], solidcore, env) != manifest['solidcore_revision']:
        raise ValueError('SolidCore revision mismatch')
    if command(['git', 'status', '--porcelain', '--untracked-files=no'], solidcore, env):
        raise ValueError('Unexpected SolidCore tracked edits')
    if command(['lake', 'env', 'which', 'lean'], solidcore, env) != str(lean):
        raise ValueError('Lake selected a different Lean compiler')
    version = command([str(lean), '--version'], solidcore, env)
    if not version.startswith('Lean (version ' + manifest['lean_version'] + ','):
        raise ValueError('Lean version mismatch')
    if (solidcore / 'lean-toolchain').read_text().strip() != 'leanprover/lean4:v' + manifest['lean_version']:
        raise ValueError('Lake toolchain pin mismatch')
    packages = json.loads((solidcore / 'lake-manifest.json').read_text())['packages']
    roots = [toolchain, solidcore / '.lake/build']
    for package in packages:
        root = solidcore / '.lake/packages' / package['name'].strip('«»')
        if command(['git', 'rev-parse', 'HEAD'], root, env) != package['rev']:
            raise ValueError('Lake package revision mismatch: ' + str(root))
        if command(['git', 'status', '--porcelain', '--untracked-files=no'], root, env):
            raise ValueError('Dirty Lake package: ' + str(root))
        roots.append(root)
    paths = command(['lake', 'env', 'printenv', 'LEAN_PATH'], solidcore, env).split(os.pathsep)
    env['LEAN_PATH'] = os.pathsep.join(str((solidcore / path).resolve()) for path in paths)
    # Snapshot complete dependencies, including native resources and data files.
    hashes = {}
    for root in roots:
        if not root.is_dir():
            raise ValueError('Missing complete dependency tree: ' + str(root))
        for path in sorted(root.rglob('*')):
            if path.is_file() and '.git' not in path.parts:
                hashes[str(path.resolve())] = digest(path.read_bytes())
    for path in (solidcore / 'lake-manifest.json', solidcore / 'lean-toolchain', lean):
        hashes[str(path)] = digest(path.read_bytes())
    return env, hashes, version


def check_axioms(output, roots):
    found = {}
    for name, values in re.findall(r"'([^']+)' depends on axioms: \[([^\]]*)\]", output):
        found[name] = set(values.replace('\n', ' ').replace(',', ' ').split())
    for name in re.findall(r"'([^']+)' does not depend on any axioms", output):
        found[name] = set()
    if set(found) != set(roots):
        raise ValueError('Missing or unexpected endpoint axiom traversal')
    for name, axioms in found.items():
        forbidden = {a for a in axioms - STANDARD_AXIOMS if not CERTIFICATE.fullmatch(a)}
        if forbidden:
            raise ValueError(f'{name}: forbidden axioms: {sorted(forbidden)}')
    return {name: sorted(values) for name, values in found.items()}


def native_audit_source(entry, roots):
    """Lean audit of every endpoint's recursive axioms and each generated native certificate."""
    names = ', '.join('``' + root for root in roots)
    return f'''import {entry}
import Lean
open Lean Elab Command

private def nativeOwner (name : Name) : Name :=
  (name.components.takeWhile (· != `_native)).foldl (fun acc part => acc ++ part) Name.anonymous

run_cmd do
  let env ← getEnv
  for thm in #[{names}] do
    let axs ← Lean.collectAxioms thm
    logInfo m!"ENDPOINT {{thm}} axioms={{axs.toList}}"
    for dep in axs do
      if dep.components.contains `_native then
        let some (.axiomInfo info) := env.find? dep | throwError "native certificate is not an axiom: {{dep}}"
        let owner := nativeOwner dep
        let kind := if dep.components.contains `bv_decide then "bv_decide"
          else if dep.components.contains `native_decide then "native_decide" else "unknown"
        let moduleName := toString ((← findModuleOf? owner).getD `none)
        let ty := info.type
        let closed := info.levelParams.isEmpty && ty.isAppOfArity ``Eq 3 &&
          ty.getArg! 0 == .const ``Bool [] && ty.getArg! 2 == .const ``Bool.true [] &&
          !ty.hasFVar && !ty.hasMVar && !ty.hasLooseBVars
        let ownerUses := (← Lean.collectAxioms owner).contains dep
        logInfo m!"NATIVE theorem={{thm}} axiom={{dep}} owner={{owner}} module={{moduleName}} kind={{kind}} closed={{closed}} ownerUses={{ownerUses}} type={{ty.hash}}"
'''


def check_endpoints(output, rebuilt, reviewed, evidence):
    """Exact audit of the endpoints' recursive axioms and native certificates.

    Standard axioms must equal each endpoint's Lean 4.28 set without its native
    evaluation axioms, and an endpoint has native certificates exactly when its
    4.28 report had native evaluation. Every certificate must be a closed
    `e = true` axiom generated for its owner, used by that owner, defined in a
    module this replay rebuilt, and the whole report must equal the reviewed one.
    """
    observed = {}
    for name, axioms in ENDPOINT_LINE.findall(output):
        observed[name] = sorted(a.strip() for a in axioms.replace('\n', ' ').split(',') if a.strip())
    rows = {}
    for name, axiom, owner, module, kind, closed, uses, digest_ in NATIVE_LINE.findall(output):
        rows.setdefault(name, []).append(dict(axiom=axiom, owner=owner, module=module, kind=kind,
                                              closed=closed == 'true', ownerUses=uses == 'true', type=digest_))
    if set(observed) != set(evidence):
        raise ValueError(f'Endpoint set differs from the 4.28 evidence: {sorted(set(observed) ^ set(evidence))}')
    report = {}
    for name, axioms in observed.items():
        old = set(evidence[name])
        standard = sorted(a for a in axioms if a in STANDARD_AXIOMS)
        native = sorted(a for a in axioms if a not in STANDARD_AXIOMS)
        certificates = sorted(rows.get(name, []), key=lambda row: row['axiom'])
        if 'sorryAx' in axioms or 'sorryAx' in old:
            raise ValueError(f'{name}: sorryAx')
        if standard != sorted(old - NATIVE_428):
            raise ValueError(f'{name}: standard axioms differ from the 4.28 report: {standard}')
        if bool(native) != bool(old & NATIVE_428) or (old & NATIVE_428 and NATIVE_428 - old):
            raise ValueError(f'{name}: native evaluation differs from the 4.28 report')
        if native != [row['axiom'] for row in certificates]:
            raise ValueError(f'{name}: unaudited axioms: {sorted(set(native) - {row["axiom"] for row in certificates})}')
        for row in certificates:
            if not (row['axiom'].startswith(f"{row['owner']}._native.{row['kind']}.ax_")
                    and row['kind'] in ('native_decide', 'bv_decide') and row['closed']
                    and row['ownerUses'] and row['module'] in rebuilt):
                raise ValueError(f'{name}: native certificate fails the audit: {row}')
        report[name] = dict(standard=standard, native=certificates)
    if report != reviewed:
        raise ValueError('Endpoint axiom report differs from the reviewed inv48-endpoints-4.36.json')
    return report


def audit_endpoints(work, manifest, compile_source):
    """Endpoint axiom traversals and the exact native-certificate audit over built objects."""
    audit = {}
    for entry, roots in ENDPOINT_ROOTS.items():
        source = work / 'EndpointAxioms.lean'
        source.write_text('import ' + entry + '\n' + ''.join(
            '#print axioms ' + root + '\n' for root in roots))
        audit[entry] = check_axioms(compile_source(source), roots)
    (work / 'endpoint-axioms.json').write_text(json.dumps(audit, indent=2) + '\n')
    rebuilt = {name for name, row in manifest['modules'].items() if row.get('root') not in ('toolchain', 'solidcore')}
    reviewed = json.loads(REVIEWED_436.read_text())
    evidence = {name: axioms for entry in json.loads(EVIDENCE_428.read_text())['endpoints'].values()
                for name, axioms in entry.items()}
    native = ''
    for entry, roots in ENDPOINT_ROOTS.items():
        source = work / 'EndpointNativeAudit.lean'
        source.write_text(native_audit_source(entry, roots))
        native += compile_source(source) + '\n'
    report = check_endpoints(native, rebuilt, reviewed, evidence)
    (work / 'endpoint-certificates.json').write_text(json.dumps(report, indent=1, sort_keys=True) + '\n')


def reaudit(work, solidcore, toolchain, objects_sha256=None):
    """Re-run the endpoint audits over a retained replay output without recompiling it.

    The retained sources must verify and form the currently registered closure, the
    dependency snapshot must be identical, every rebuilt module must have its object
    (matching OBJECTS_SHA256 when given), and the audits use the replay's exact flags.
    """
    verify(work)
    manifest = json.loads((work / 'manifest.json').read_text())
    registry = json.loads(MANIFEST.read_text())
    if manifest['closure_sha256'] != registry['closure_sha256']:
        raise ValueError('Retained closure is not the registered closure')
    env, hashes, version = environment(solidcore, toolchain, registry)
    recorded = json.loads((work / 'dependencies.json').read_text())
    if hashes != recorded['hashes'] or version != recorded['version']:
        raise ValueError('Dependency snapshot differs from the retained replay')
    # The staged manifest records hashes and imports; library roots come from the registry.
    if set(manifest['modules']) != set(registry['modules']):
        raise ValueError('Retained module set is not the registered closure')
    objects = work / 'objects'
    for name, row in registry['modules'].items():
        if row.get('root') not in ('toolchain', 'solidcore') and \
                not (objects / (name.replace('.', '/') + '.olean')).is_file():
            raise ValueError(f'Missing retained object: {name}')
    if objects_sha256:
        for line in Path(objects_sha256).read_text().splitlines():
            expected, relative = line.split('  ', 1)
            if digest((objects / relative).read_bytes()) != expected:
                raise ValueError(f'Retained object changed: {relative}')
    env['LEAN_PATH'] = str(objects) + os.pathsep + recorded['lean_path']

    def compile_source(source):
        result = command([str(toolchain / 'bin/lean'), '-j1', '--root=' + str(work), '-s', '131072',
                          '-M', '10000', '-DElab.async=false', str(source)], work, env)
        print(result, flush=True)
        return result

    audit_endpoints(work, registry, compile_source)
    for path, expected in hashes.items():
        if digest(Path(path).read_bytes()) != expected:
            raise ValueError('Dependency changed during re-audit: ' + path)
    print('Final endpoint axiom checks passed on the retained replay objects', flush=True)


def replay(models, solidcore, toolchain, work, dry_run, smoke_only=False):
    manifest, order = stage(models, solidcore, toolchain, work)
    if dry_run:
        return
    if set(manifest['entries']) != set(ENDPOINT_ROOTS):
        raise ValueError('Unexpected final endpoints')
    if smoke_only and 'Inv08Generated' not in order:
        raise ValueError('Smoke requires registered Inv08Generated')
    env, hashes, version = environment(solidcore, toolchain, manifest)
    (work / 'dependencies.json').write_text(json.dumps(dict(
        version=version, hashes=hashes, lean_path=env['LEAN_PATH'],
        trust='Prebuilt pinned complete Lake packages, SolidCore and installed toolchain; '
              'snapshot identity is not historical build provenance.'), indent=2) + '\n')
    objects = work / 'objects'
    objects.mkdir()
    env['LEAN_PATH'] = str(objects) + os.pathsep + env['LEAN_PATH']

    def compile_source(source, output=None):
        args = [str(toolchain / 'bin/lean'), '-j1', '--root=' + str(work),
                '-s', '131072', '-M', '10000', '-DElab.async=false']
        if output:
            output.parent.mkdir(parents=True, exist_ok=True)
            args += ['-o', str(output)]
        result = command([*args, str(source)], work, env)
        print(result, flush=True)
        return result

    smoke = work / 'ReplaySmoke.lean'
    smoke.write_text('import Mathlib.Data.Nat.Basic\nimport SolidCore.Solidity.Checked\n#check Nat.add_comm\n')
    compile_source(smoke)
    for name in order:
        row = manifest['modules'][name]
        # Library sources are validated by stage, but only project/generated sources
        # produce new objects. Complete Lake resources remain in their normal trees.
        if row.get('root') in ('toolchain', 'solidcore'):
            continue
        if smoke_only and name != 'Inv08Generated':
            continue
        compile_source(work / (name.replace('.', '/') + '.lean'),
                       objects / (name.replace('.', '/') + '.olean'))
    if not smoke_only:
        audit_endpoints(work, manifest, compile_source)
    verify(work)
    for path, expected in hashes.items():
        if digest(Path(path).read_bytes()) != expected:
            raise ValueError('Dependency changed during replay: ' + path)
    print('Bounded dependency smoke passed' if smoke_only else 'Final endpoint axiom checks passed', flush=True)

if __name__ == '__main__':
    cli = argparse.ArgumentParser(description=__doc__)
    for name in ('models', 'solidcore', 'toolchain'):
        cli.add_argument('--' + name, type=Path)
    cli.add_argument('--out', type=Path)
    cli.add_argument('--verify', type=Path, help='verify a relocated source bundle only')
    cli.add_argument('--reaudit', type=Path, help='re-run the endpoint audits over a retained replay output')
    cli.add_argument('--objects-sha256', type=Path, help='expected object digests for --reaudit')
    cli.add_argument('--dry-run', action='store_true')
    cli.add_argument('--smoke-only', action='store_true', help='only dependency smoke and Inv08Generated; no endpoint certification')
    args = cli.parse_args()
    if args.verify:
        verify(args.verify.resolve())
        raise SystemExit(0)
    if args.reaudit:
        if not (args.solidcore and args.toolchain):
            cli.error('--reaudit requires --solidcore and --toolchain')
        reaudit(args.reaudit.resolve(), args.solidcore.resolve(), args.toolchain.resolve(),
                args.objects_sha256.resolve() if args.objects_sha256 else None)
        raise SystemExit(0)
    if not all((args.models, args.solidcore, args.toolchain)):
        cli.error('--models, --solidcore and --toolchain are required for staging/replay')
    if args.out:
        replay(args.models.resolve(), args.solidcore.resolve(), args.toolchain.resolve(), args.out.resolve(), args.dry_run, args.smoke_only)
    else:
        with TemporaryDirectory(prefix='inv48-') as directory:
            replay(args.models.resolve(), args.solidcore.resolve(), args.toolchain.resolve(), Path(directory) / 'sources', args.dry_run, args.smoke_only)
