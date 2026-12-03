"""Run the pinned QuoteRead replay and extend its staged Lean closure."""

from pathlib import Path
import subprocess

HERE = Path(__file__).resolve().parent
BASELINE = '31caa6c5459d0ed8c17f929a7eb5b8c473200fca'
DRIVER = HERE.parent / 'QuoteRead' / 'replay.py'
ROOT = HERE.parents[3]
MODULES = (
    'PrefixLoop', 'PrefixOperands', 'PrefixStorage', 'PrefixCode',
    'PrefixReturn', 'PrefixBefore', 'PrefixBridge', 'PrefixIteration', 'PrefixShapes', 'PrefixBinding',
)

WORD_AXIOMS = {'propext', 'Quot.sound'}
BASE_AXIOMS = WORD_AXIOMS | {'Classical.choice'}
BINDING_AXIOMS = BASE_AXIOMS | {'Lean.ofReduceBool', 'Lean.trustCompiler'}
EXACT_AXIOMS = {
    'add_checked': WORD_AXIOMS,
    'load_root': WORD_AXIOMS,
    **{root: BASE_AXIOMS for root in (
        'loop_of_run', 'eval_cursorTest', 'load_left', 'load_right',
        'load_subtree_lots', 'load_bid_lots', 'load_bid_minimum',
        'eval_member', 'eval_prefixReturn', 'eval_beforeCompare', 'eval_bidMinimum',
        'eval_prefixBody', 'observed_of_body', 'observedPrefix_rank_of_iterations',
        'prefixBridge_of_iterations', 'iterationSteps_of_metadata',
    )},
    'checked_binding': BINDING_AXIOMS,
    'prefixBridge_of_represents': BINDING_AXIOMS,
}


def audit_prefix(reports):
    namespace = 'Inv54.PrefixExecution.'
    actual = {
        name.removeprefix(namespace): {axiom.strip() for axiom in axioms.split(',')} if axioms else set()
        for name, axioms in reports
        if name.startswith(namespace)
    }
    if actual != EXACT_AXIOMS:
        raise SystemExit(f'PrefixExecution axiom mismatch: {actual}')
    print(f'PASS: {len(actual)} exact PrefixExecution axiom checks')


# Reuse the lowering, source verification, isolated build and axiom parser
# from the fixed driver. Extend its build before the temporary stage closes.
source = subprocess.check_output(
    ['git', 'show', f'{BASELINE}:{DRIVER.relative_to(ROOT)}'],
    cwd=ROOT, text=True)
point = "        print(f'PASS: pinned lowering"
if source.count(point) != 1:
    raise SystemExit('Pinned QuoteRead replay extension point drifted')
extension = """
        prefix_reports = []
        for module in PREFIX_MODULES:
            result = check(module, (PREFIX_HERE / f"{module}.lean").read_text(),
                           module != "PrefixBinding")
            prefix_reports.extend(previous['AUDIT'].findall(result))
            print(result, end="")
        AUDIT_PREFIX(prefix_reports)
"""
source = source.replace(point, extension + point)
# Only the two concrete checked-model roots may use native reduction.
axiom_gate = """                actual = set(axioms.split(', ')) if axioms else set()
                require(actual <= BASE_AXIOMS,"""
if source.count(axiom_gate) != 1:
    raise SystemExit('Pinned QuoteRead replay axiom gate drifted')
source = source.replace(axiom_gate, """                actual = {axiom.strip() for axiom in axioms.split(',')} if axioms else set()
                allowed = PREFIX_AXIOMS.get(root, BASE_AXIOMS)
                require(actual <= allowed,""")
exec(compile(source, str(DRIVER), 'exec'), {
    '__name__': '__main__', '__file__': str(DRIVER),
    'PREFIX_HERE': HERE, 'PREFIX_MODULES': MODULES, 'AUDIT_PREFIX': audit_prefix,
    'PREFIX_AXIOMS': {f'Inv54.PrefixExecution.{root}': axioms for root, axioms in EXACT_AXIOMS.items()},
})
