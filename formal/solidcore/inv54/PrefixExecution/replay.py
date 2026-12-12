"""Run the pinned QuoteRead replay and extend its staged Lean closure."""

import re
from pathlib import Path

HERE = Path(__file__).resolve().parent
DRIVER = HERE.parent / 'QuoteRead' / 'replay.py'
MODULES = (
    'PrefixLoop', 'PrefixOperands', 'PrefixStorage', 'PrefixCode',
    'PrefixReturn', 'PrefixBefore', 'PrefixBridge', 'PrefixIteration', 'PrefixShapes', 'PrefixBinding',
)

WORD_AXIOMS = {'propext', 'Quot.sound'}
BASE_AXIOMS = WORD_AXIOMS | {'Classical.choice'}
# Lean 4.36 replaces Lean.ofReduceBool/Lean.trustCompiler with per-proof certificate axioms named
# `<owner>._native.native_decide.ax_<n>_<m>`. Only the two concrete checked-model roots may use them, and
# each must use exactly its expected certificate owners.
CERTIFICATE = re.compile(r'Inv54\.PrefixExecution\.(checked_binding|checked_present)\._native\.native_decide\.ax_\d+_\d+')
NATIVE_OWNERS = {
    'checked_binding': {'checked_binding', 'checked_present'},
    'prefixBridge_of_represents': {'checked_binding', 'checked_present'},
}
BINDING_AXIOMS = BASE_AXIOMS
EXACT_AXIOMS = {
    'add_checked': WORD_AXIOMS,
    'load_root': BASE_AXIOMS,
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
    owners = {}
    for name, axioms in actual.items():
        certificates = {axiom for axiom in axioms if name in NATIVE_OWNERS and CERTIFICATE.fullmatch(axiom)}
        owners[name] = {CERTIFICATE.fullmatch(axiom).group(1) for axiom in certificates}
        axioms -= certificates
    if actual != EXACT_AXIOMS or any(owners[name] != NATIVE_OWNERS.get(name, set()) for name in owners):
        raise SystemExit(f'PrefixExecution axiom mismatch: {actual} {owners}')
    print(f'PASS: {len(actual)} exact PrefixExecution axiom checks')


# Reuse the lowering, source verification, isolated build and axiom parser
# from the fixed driver. Extend its build before the temporary stage closes.
source = DRIVER.read_text()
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
                actual -= PREFIX_CERTIFICATES(root, actual)
                require(actual <= allowed,""")
exec(compile(source, str(DRIVER), 'exec'), {
    '__name__': '__main__', '__file__': str(DRIVER),
    'PREFIX_HERE': HERE, 'PREFIX_MODULES': MODULES, 'AUDIT_PREFIX': audit_prefix,
    'PREFIX_AXIOMS': {f'Inv54.PrefixExecution.{root}': axioms for root, axioms in EXACT_AXIOMS.items()},
    'PREFIX_CERTIFICATES': lambda root, axioms: {
        axiom for axiom in axioms
        if root.removeprefix('Inv54.PrefixExecution.') in NATIVE_OWNERS and CERTIFICATE.fullmatch(axiom)
    },
})
