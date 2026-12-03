"""Recheck the public REP proof dependencies against the factory replay model."""

from concurrent.futures import FIRST_COMPLETED, ThreadPoolExecutor, wait
from pathlib import Path
import re
import subprocess
import sys

lean, scratch, factory = sys.argv[1:]
scratch, factory = Path(scratch), Path(factory)
repo = Path(__file__).resolve().parents[1]
# The factory only needs slices of these modules. Public accounting uses the
# full sources, including the authority failure and burn proofs.
# Use only the reusable internal approval helpers. The current public wrapper
# uses msg.sender directly, so the historical _msgSender proof is out of scope.
projections = {
    'Inv39Sender': ([(1, 1), (3, 14)], 'end Inv39.Transfer'),
    'Inv39SigLeaves': ([(1, 6), (8, None)], ''),
    'Inv39ReadStorage': ([(1, None)], ''),
    'Inv39PermitTerms': ([(1, None)], ''),
    'Inv39ReadPaths': ([(3, None)], ''),
    'Inv39PublicReads': ([(1, None)], ''),
    'Inv39TransferBinding': ([(1, 7)], 'end Inv39.Transfer'),
    'Inv39SpendShape': ([(1, 28)], 'end Inv39.Allowance'),
    'Inv39SpendBody': ([(1, None)], ''),
    'Inv39SpendPrep': ([(1, None)], ''),
    'Inv39DeniedPrep': ([(1, None)], ''),
    'Inv39DirectApproveCall': ([(1, None)], ''),
    'Inv39ApprovalShape': ([(1, 6)], ''),
    'Inv39SupplyEvents': ([(1, 21)], ''),
    'Inv39LogEmissions': ([(1, 4), (46, None)], ''),
    'Inv39SupplyEventSuccess': ([(1, None)], ''),
    'Inv39BurnEffect': ([(1, None)], ''),
    'Inv39ChildBody': ([(1, None)], ''),
    'Inv39PublicMint': ([(1, 22), (33, None)], ''),
}
# Both current wrappers read msg.sender directly. Reuse the checked
# movement and rejection suffixes with the current one-statement prefix.
direct_wrappers = {'Inv39TransferBody', 'Inv39TransferRejected', 'Inv39DelegateBody', 'Inv39DelegateDenied'}
for module in direct_wrappers:
    projections[module] = ([(1, None)], '')
full_source = {'Inv39Public', 'Inv39Authority', 'Inv39AuthSeq', *projections}
guard_labels = {
    '#view1586': '#view1434',
    '#operand1587': '#operand1435',
    '#operand1588': '#operand1436',
    '#operand1589': '#operand1437',
}
guard_modules = {'Inv39CapNecessity', 'Inv39ChildBody', 'Inv39Guard', 'Inv39GuardNumbers',
                 'Inv39GuardOverflow', 'Inv39GuardReject'}
full_source.update(guard_modules)
sources = {}
edges = {}


def collect(name):
    if name in sources:
        return True
    if (factory / f'{name}.olean').is_file() and name not in full_source:
        return False
    source = repo / f'{name}.lean'
    if not source.is_file():
        if name.startswith('Inv39') and not (scratch / f'{name}.olean').is_file():
            raise SystemExit(f'Missing current REP dependency: {name}')
        return False
    if name in projections or name in guard_modules:
        ranges, ending = projections.get(name, ([(1, None)], ''))
        lines = source.read_text().splitlines(keepends=True)
        data = ''.join(''.join(lines[first - 1:last]) for first, last in ranges)
        if name == 'Inv39TransferBinding':
            data += """open Inv03.Bodies Inv32Shapes
def directCaller : Pattern Expr := ⟨.caller, fun | .caller => true | _ => false, by
  intro expr valid
  cases expr <;> first | rfl | contradiction⟩
def shape := block [Stmt_skip,param "value",Stmt_skip,block [address "owner" (Option_some directCaller),go,ret (num 1)]]
"""
            historical = source.read_text()
            go = historical[historical.index('def go :='):historical.index('def shape :=')]
            prefix, shape = data.split('def shape :=', 1)
            data = prefix + go + 'def shape :=' + shape
            metadata = historical[historical.index('private def isPublic'):historical.index('private def isHelper')]
            certificate = historical[historical.index('private theorem certify'):historical.index('theorem helper')]
            public = historical[historical.index('theorem publicLink'):historical.index('end Inv39.Transfer')]
            data += metadata + certificate + """private theorem verified :
    (model.core.findFunctionByName? "transfer").map (fun f => isPublic f && shape.test f.body) = some true := by native_decide
""" + public.replace('  have h := verified\n  simp only [checked,beq_iff_eq,Bool.and_eq_true] at h\n', '').replace('h.1', 'verified')
        if name == 'Inv39SpendShape':
            historical = source.read_text()
            public = historical[historical.index('def publicShape'):historical.index('end Inv39.Allowance')]
            data += public.replace('Transfer.address Transfer.tmp Option_none,Transfer.fetch,\n  Transfer.address "spender" (Option_some (varP Transfer.tmp))', 'Transfer.address "spender" (Option_some Transfer.directCaller)')
        if name in direct_wrappers:
            data = re.sub(r'^  let (src|fetched) := Child.stateTmp .*\n', '', data, flags=re.MULTILINE)
            data = re.sub(r':= (src|fetched)\.declareLocal', ':= outer.pushScope.declareLocal', data)
            data = re.sub(r'^  have (z|get) := .*\n', '', data, flags=re.MULTILINE)
            data = re.sub(r'( t c |model.core.table c )(src|fetched) ("owner"|"spender") .address \(\.var (Transfer\.)?tmp\)', r'\1outer.pushScope \3 .address .caller', data)
            data = re.sub(r'\(Inv32Guards.readWord _ _ _ _ _ rfl\)(?= rfl\n)', '(by rfl)', data)
            data = re.sub(r'\(\(seqStep _ _ _ _ _ _ _ z\).trans\s*\(\(seqStep _ _ _ _ _ _ _ get\).trans\s*', '', data)
            data = data.replace('[] _ ret)))))', '[] _ ret)))').replace('fail))))', 'fail))')
            data = data.replace('[] _ ret)))) ))', '[] _ ret))))').replace('.trans fail)))', '.trans fail)')
        if name == 'Inv39SupplyEvents':
            data += ('theorem layout : ∃ t, model.core.context.eventDecl? (name .burn) = some (decl .burn t) :=\n'
                     '  decode _ _ (by native_decide)\nend Inv39.SupplyEvents\n')
        if name == 'Inv39LogEmissions':
            data = data.replace('layout .burn', 'layout')
        if name == 'Inv39SupplyEventSuccess':
            data = data.replace(' (k : Kind)', '').replace('layout k', 'layout').replace('logSuccess k', 'logSuccess')
            for template in ('name k', 'values k', 'decl k', 'args k'):
                data = data.replace(template, template[:-1] + '.burn')
            data = data.replace('decl,fields,A,D1,D2,values', 'decl,fields,A,D2,values')
            data = re.sub(r'  have data1 .*?(?=  have data2 )', '', data, flags=re.DOTALL)
            data = data.replace('  obtain ⟨bs1,D1⟩ := data1 val\n', '')
            data = data.replace('  cases k <;> simp', '  simp')
            data = data[:data.index('  cases k with')] + data[data.index('  | burn => '):].replace('  | burn => ', '  ')
        if name == 'Inv39BurnEffect':
            data = data.replace('SupplyEvents.run .burn', 'SupplyEvents.run')
        if name == 'Inv39CapNecessity':
            data = data.replace('[(go .mint).value,(logged .mint).value]', '[(go .mint).value]')
        if name == 'Inv39ChildBody':
            data = data.replace('mintGuard,go .mint,logged .mint', 'mintGuard,go .mint')
        if name == 'Inv39PublicMint':
            header, public = data.split('theorem publicMint', 1)
            data = header + ('  refine ⟨deb.popScope, ?_, debBook, sameTh⟩\n'
                             '  apply Inv32Hoist.block\n'
                             '  exact (seqStep _ _ _ _ _ _ _ check).trans ((seqStep _ _ _ _ _ _ [] run).trans\n'
                             '    (show Stmt.evalList (n+15) t c deb [] = pure (.normal deb) by rw [Stmt.evalList]))\n'
                             'theorem publicMint' + public)
        if name == 'Inv39ReadStorage':
            data = 'import Inv39GuardReturn\n' + data
        if name == 'Inv39PermitTerms':
            data = data.replace('import Inv39DirectApprove\n', 'import Inv39DirectApproveCall\nimport Inv39DeniedPrep\n')
        if name == 'Inv39PublicReads':
            data = 'import CheckedWordCall\nimport Inv39MarkerExecution\n' + data
        if name == 'Inv39SpendPrep':
            data = 'import Inv39DirectApproveCall\nimport Inv39PublicMint\n' + data
        if name == 'Inv39ApprovalShape':
            data += ('theorem approveChecked : good approve3Key approve3Shape spendMeta := by native_decide\n'
                     'end Inv39.Allowance\n')
        if name == 'Inv39DirectApproveCall':
            data = data.replace('  have h := approveChecked; simp only [Bool.and_eq_true] at h\n', '').replace('spendMeta h.1','spendMeta approveChecked')
        if name in guard_modules:
            for previous, current in guard_labels.items():
                data = data.replace(previous, current)
        source = scratch / source.name
        source.write_text(data + ending + '\n')
    sources[name] = source
    imports = re.findall(r'^import (\w+)$', source.read_text(), re.MULTILINE)
    edges[name] = {dependency for dependency in imports if collect(dependency)}
    return True


def compile_module(name):
    print(f'Build checked REP public dependency: {name}', flush=True)
    subprocess.run([lean, f'--root={sources[name].parent}', '-s', '131072', '-DmaxRecDepth=32768',
                    '-o', scratch / f'{name}.olean', sources[name]], check=True)


for module in ('Inv39PublicMint', 'Inv39BurnRejected', 'Inv39Denial', 'Inv39DeniedPrep', 'Inv39DenyEntry',
               'Inv39DelegateSuccess', 'Inv39SignedEntry', 'Inv39PublicReads', 'Inv39Getters'):
    collect(module)

with ThreadPoolExecutor(max_workers=4) as pool:
    remaining = set(sources)
    active = {}
    finished = set()
    while remaining or active:
        ready = sorted(name for name in remaining if edges[name] <= finished)
        for name in ready[:4 - len(active)]:
            active[pool.submit(compile_module, name)] = name
            remaining.remove(name)
        if not active:
            raise SystemExit(f'Cyclic REP dependencies: {sorted(remaining)}')
        completed, _ = wait(active, return_when=FIRST_COMPLETED)
        for job in completed:
            job.result()
            finished.add(active.pop(job))
