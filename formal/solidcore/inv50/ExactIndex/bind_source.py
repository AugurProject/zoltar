"""Reuse the checkpoint AST projection and bind the mint path at the task baseline."""

from pathlib import Path
import runpy
import sys
try:
    import pr3_reviewed as PR3
except ImportError:
    sys.path.insert(0, str(next((p for p in Path(__file__).resolve().parents
                                 if (p / 'inv-pr3/pr3_reviewed.py').is_file()), Path('formal/solidcore'))
                            / 'inv-pr3'))
    import pr3_reviewed as PR3

checkpoint = runpy.run_path(
    str(Path(__file__).resolve().parent.parent / 'Checkpoints/bind_source.py')
)
baseline = '953db8a03f'
for path in checkpoint['result']['sources']:
    working = (Path(checkpoint['repo']) / path).read_bytes()
    expected = checkpoint['run']('git', 'show', f'{baseline}:{path}')
    checkpoint['require'](PR3.matches(path, expected, working), f'Source drift at {baseline}: {path}')

book = checkpoint['book']
pricing = checkpoint['pricing']
math = checkpoint['math']
for caller, callee in [
    ((book, 'mint'), (book, '_accrueFees')),
    ((book, 'mint'), (pricing, '_quoteMint')),
    ((book, 'mint'), (math, 'principal')),
    ((book, 'mint'), (pricing, '_carryDust')),
    ((book, 'mint'), (book, '_storeQuestion')),
    ((pricing, '_carryDust'), (pricing, '_escrowFees')),
    ((pricing, '_netCash'), (math, 'netCash')),
    ((checkpoint['settlement'], 'mint'), (book, 'mint')),
    ((pricing, 'isCashFunded'), (pricing, 'requiredCash')),
    ((pricing, 'requiredCash'), (math, 'requiredCash')),
    ((book, '_syncFeeMode'), (pricing, 'isCashFunded')),
]:
    checkpoint['direct_call'](caller, callee)
