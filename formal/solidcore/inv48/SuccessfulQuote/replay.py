"""Replay the source-bound SuccessfulQuote endpoints and compare exact axiom sets."""

import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
from tempfile import TemporaryDirectory
import sys
try:
    import pr3_reviewed as PR3
except ImportError:
    sys.path.insert(0, str(next((p for p in Path(__file__).resolve().parents
                                 if (p / 'inv-pr3/pr3_reviewed.py').is_file()), Path('formal/solidcore'))
                            / 'inv-pr3'))
    import pr3_reviewed as PR3

HERE = Path(__file__).resolve().parent
REPO_ROOT = HERE.parents[3]
BASE = '6bfeb5523c27a6834274111d0ce1239052b445a6'
MODEL_HASH = '0a1477df4ed513ea75dd46168e43b988174cedfb2ed8a09649e2a483cef0734f'


def git(*args):
    return subprocess.check_output(['git', *args], cwd=HERE)


def published(path):
    return git('show', f'{BASE}:{path}')


def bind(work, solc):
    binder = 'formal/solidcore/inv48/CurrentFunding'
    (work / 'bind_source.py').write_bytes(
        PR3.build_bytes(f'{binder}/bind_source.py', published(f'{binder}/bind_source.py'), REPO_ROOT))
    manifest = json.loads(published(f'{binder}/sources.json'))
    manifest['contracts/GenesisReputationToken.sol'] = ''
    for path in manifest:
        data = published(f'solidity/{path}')
        destination = work / 'solidity' / path
        destination.parent.mkdir(parents=True, exist_ok=True)
        destination.write_bytes(data)
        # Bind the exact source bytes from the pinned revision.
        manifest[path] = hashlib.sha256(data).hexdigest()
    (work / 'sources.json').write_text(json.dumps(manifest))
    subprocess.run(['python3', 'bind_source.py', 'solidity', solc, 'SourceConstants.lean'],
                   cwd=work, check=True)


STANDARD = {'propext', 'Classical.choice', 'Quot.sound'}
# Lean 4.28 recorded native evaluation as these two axioms. Lean 4.36 records each
# native_decide or bv_decide use as its own generated axiom instead.
NATIVE_428 = {'Lean.ofReduceBool', 'Lean.trustCompiler'}
REVIEWED_436 = HERE / 'axioms-4.36.json'
# Native certificates may come only from these rebuilt, pinned proof modules.
NATIVE_MODULES = {'Inv32ExecutionBridge'}
NATIVE_LINE = re.compile(r'NATIVE theorem=(\S+) axiom=(\S+) owner=(\S+) module=(\S+) kind=(\S+) '
                         r'closed=(true|false) ownerUses=(true|false) type=(\S+)')


def theorem_reports(output):
    prefix = 'Inv48.SuccessfulQuote.'
    actual = {}
    pattern = r"^'" + re.escape(prefix) + r"(\w+)' (?:depends on axioms: \[(.*?)\]|does not depend on any axioms)$"
    for match in re.finditer(pattern, output, re.MULTILINE | re.DOTALL):
        theorem, axioms = match.groups()
        if theorem in actual:
            raise SystemExit(f'Duplicate axiom report for {theorem}')
        actual[theorem] = sorted(re.split(r',\s*', axioms)) if axioms else []
    return actual


def native_report(output):
    """Per theorem, the generated native certificates with owner, module, goal and closure checks."""
    report = {}
    for theorem, axiom, owner, module, kind, closed, uses, digest in NATIVE_LINE.findall(output):
        report.setdefault(theorem.removeprefix('Inv48.SuccessfulQuote.'), []).append(
            dict(axiom=axiom, owner=owner, module=module, kind=kind, closed=closed == 'true',
                 ownerUses=uses == 'true', type=digest))
    return {name: sorted(rows, key=lambda row: row['axiom']) for name, rows in report.items()}


def check_axioms(output, natives, record=None):
    """Exact per-theorem audit of the 4.36 report against the reviewed 4.28 and 4.36 reports.

    Standard axioms must equal the 4.28 set without its native-evaluation axioms.
    A theorem has native certificates exactly when its 4.28 report had native
    evaluation. Every certificate must be a closed `e = true` axiom generated
    for an owner declaration in a rebuilt pinned module, used by that owner, and
    must match the reviewed 4.36 report exactly. There is no name-pattern allowlist.
    """
    actual = theorem_reports(output)
    old = json.loads((HERE / 'axioms.json').read_text())
    if set(actual) != set(old):
        raise SystemExit(f'Audited theorem set changed: {sorted(set(actual) ^ set(old))}')
    observed = {}
    for theorem, axioms in actual.items():
        standard = sorted(a for a in axioms if a in STANDARD)
        native = sorted(a for a in axioms if a not in STANDARD)
        rows = natives.get(theorem, [])
        if 'sorryAx' in axioms:
            raise SystemExit(f'{theorem}: sorryAx')
        if standard != sorted(set(old[theorem]) - NATIVE_428):
            raise SystemExit(f'{theorem}: standard axioms differ from the 4.28 report: {standard}')
        if bool(native) != bool(NATIVE_428 & set(old[theorem])) or (NATIVE_428 & set(old[theorem])
                                                                    and NATIVE_428 - set(old[theorem])):
            raise SystemExit(f'{theorem}: native evaluation differs from the 4.28 report: {native}')
        if native != [row['axiom'] for row in rows]:
            raise SystemExit(f'{theorem}: unaudited axioms: {sorted(set(native) - {row["axiom"] for row in rows})}')
        for row in rows:
            generated = row['axiom'] == f"{row['owner']}._native.{row['kind']}.{row['axiom'].rsplit('.', 1)[-1]}"
            if not (generated and row['kind'] in ('bv_decide', 'native_decide') and row['closed']
                    and row['ownerUses'] and row['module'] in NATIVE_MODULES):
                raise SystemExit(f'{theorem}: native certificate fails the audit: {row}')
        observed[theorem] = dict(standard=standard, native=rows)
    if record:
        Path(record).write_text(json.dumps(observed, indent=1, sort_keys=True) + '\n')
        raise SystemExit(f'Recorded the observed 4.36 report in {record} for review; not a pass.')
    if not REVIEWED_436.is_file():
        raise SystemExit(f'Missing reviewed 4.36 report {REVIEWED_436.name}; record one with --record-axioms')
    if observed != json.loads(REVIEWED_436.read_text()):
        raise SystemExit('4.36 axiom report differs from the reviewed axioms-4.36.json')


def native_audit_source():
    """Lean audit of every generated native certificate in the audited theorems' axiom closure."""
    names = ', '.join(f'``Inv48.SuccessfulQuote.{name}' for name in json.loads((HERE / 'axioms.json').read_text()))
    return f'''import Funding
open Lean Elab Command

private def nativeOwner (name : Name) : Name :=
  (name.components.takeWhile (· != `_native)).foldl (fun acc part => acc ++ part) Name.anonymous

run_cmd do
  let env ← getEnv
  for thm in #[{names}] do
    for dep in ← Lean.collectAxioms thm do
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


def replay(work, lean, solc, model, record=None):
    if not subprocess.check_output([lean, '--version'], text=True).startswith('Lean (version 4.36.0,'):
        raise SystemExit('Expected Lean 4.36.0')
    bind(work, solc)
    content = model.read_bytes()
    if hashlib.sha256(content).hexdigest() != MODEL_HASH:
        raise SystemExit('Unexpected Inv32Generated source digest')
    # The generated model ends in a diagnostic check. Its declarations alone
    # are needed here. Import the model directly to avoid INV-32's fixtures.
    declarations, diagnostic = content.rsplit(b'\n#eval ', 1)
    if not diagnostic.startswith(b'match SolidCore.Solidity.TypeCheck.CheckedInput.contract '):
        raise SystemExit('Unexpected generated model diagnostic')
    (work / 'Inv32Generated.lean').write_bytes(declarations + b'\n')
    dependencies = {
        'Inv32Generated': None,
        'Inv32ExecutionBridge': 'inv32/Inv32ExecutionBridge.lean',
        'Inv32Division': 'inv32/Inv32Division.lean',
        'Inv32Rounding': 'inv32/Inv32Rounding.lean',
        'Inv03Budget': 'inv03/Inv03Budget.lean',
        'Inv39History': 'inv39/Inv39History.lean',
        'Inv39Balances': 'inv39/Inv39Balances.lean',
        'Inv48Minimum': 'inv48/Inv48Minimum.lean',
    }
    for name, path in dependencies.items():
        if path:
            source = PR3.build_bytes(f'formal/solidcore/{path}', published(f'formal/solidcore/{path}'), REPO_ROOT)
            if name == 'Inv32ExecutionBridge':
                if not source.startswith(b'import Inv32Source\n'):
                    raise SystemExit('Unexpected INV-32 bridge import')
                source = source.replace(b'import Inv32Source\n', b'import Inv32Generated\n', 1)
            (work / f'{name}.lean').write_bytes(source)
    for name in ('Quote', 'Ledger', 'Funding', 'Audit'):
        (work / f'{name}.lean').write_bytes((HERE / f'{name}.lean').read_bytes())

    env = os.environ.copy()
    env['LEAN_PATH'] = os.pathsep.join(filter(None, (str(work), env.get('LEAN_PATH'))))
    for name in (*dependencies, 'SourceConstants', 'Quote', 'Ledger', 'Funding', 'Audit'):
        warnings = [] if name in dependencies else ['-DwarningAsError=true']
        print(f'Checking {name}', flush=True)
        output = subprocess.run(
            [lean, '-j1', '-s', '131072', '-DElab.async=false', *warnings,
             '-o', f'{name}.olean', f'{name}.lean'],
            cwd=work, env=env, check=False, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        print(output.stdout, end='', flush=True)
        output.check_returncode()
        if name == 'Audit':
            audit_output = output.stdout
    (work / 'NativeAudit.lean').write_text(native_audit_source())
    print('Checking NativeAudit', flush=True)
    native = subprocess.run([lean, '-j1', '-s', '131072', '-DElab.async=false', 'NativeAudit.lean'],
                            cwd=work, env=env, check=False, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    print(native.stdout, end='', flush=True)
    native.check_returncode()
    check_axioms(audit_output, native_report(native.stdout), record)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--lean', default=os.environ.get('LEAN', 'lean'))
    parser.add_argument('--solc', default=os.environ.get('SOLC_035', 'solc'))
    parser.add_argument('--inv32-model', type=Path, required=True,
                        help='Checked TwoWayConstantProductMathHarness Lean model (Inv32Generated)')
    parser.add_argument('--record-axioms', type=Path,
                        help='write the observed 4.36 axiom report for review and exit with failure')
    args = parser.parse_args()
    with TemporaryDirectory(prefix='inv48-successful-quote-') as directory:
        replay(Path(directory), args.lean, args.solc, args.inv32_model.resolve(), args.record_axioms)
