"""Replay EngineHistory against an isolated export of the committed dependencies."""

from pathlib import Path
import shutil
import subprocess
import tempfile
import sys
try:
    import pr3_reviewed as PR3
except ImportError:
    sys.path.insert(0, str(next((p for p in Path(__file__).resolve().parents
                                 if (p / 'inv-pr3/pr3_reviewed.py').is_file()), Path('formal/solidcore'))
                            / 'inv-pr3'))
    import pr3_reviewed as PR3

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[3]
BASELINE = '4d1c70a49e0753255fa42c04c5fec2d5414572a4'
HISTORY = 'formal/solidcore/inv54/EngineHistory'
ADMISSION = 'formal/solidcore/inv54/AdmissionWrites/replay.py'


def extend(source, anchor, update):
    if source.count(anchor) != 1:
        raise SystemExit(f'Pinned replay anchor drift: {anchor}')
    return source.replace(anchor, update, 1)

def main():
    with tempfile.TemporaryDirectory(prefix='inv54-engine-') as tmp:
        stage = Path(tmp)
        git_dir = subprocess.check_output(
            ['git', 'rev-parse', '--absolute-git-dir'], cwd=ROOT, text=True).strip()
        (stage / ".git").write_text(f"gitdir: {git_dir}\n")
        with subprocess.Popen(['git', 'archive', BASELINE, 'formal', 'solidity/contracts', 'docs'],
                              cwd=ROOT, stdout=subprocess.PIPE) as archive:
            subprocess.run(['tar', '-x', '-C', tmp], stdin=archive.stdout, check=True)
            if archive.wait():
                raise SystemExit('Unable to export committed dependency closure')
        PR3.overlay(stage, ROOT)
        # The current drivers copied below authenticate through the reviewed
        # migration registry, which the historical export predates.
        reviewed = Path(PR3.__file__).resolve().parent
        shutil.copytree(reviewed, stage / 'formal/solidcore/inv-pr3',
                        ignore=shutil.ignore_patterns('__pycache__', 'test_*', '*.md', 'lean_cache.py'))
        shutil.copytree(HERE, stage / HISTORY, ignore=shutil.ignore_patterns('__pycache__'))
        driver = stage / ADMISSION
        # The proof and binders come from the historical archive. The replay
        # drivers select the matching compiler commit in the current checkout.
        for name in ('QuoteRead/replay.py', 'QuoteRead/lower.py', 'QuoteRead/lowering-inputs.sha256',
                     'QuoteWrapper/replay.py', 'AdmissionWrites/replay.py'):
            path = Path('formal/solidcore/inv54') / name
            shutil.copyfile(ROOT / path, stage / path)
        # The current QuoteWrapper driver also compiles INV-48's PR3 calldata decoder lemma.
        pointers = Path('formal/solidcore/inv48/Inv48AbiPointers.lean')
        (stage / pointers).parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(ROOT / pointers, stage / pointers)
        source = driver.read_text()
        anchor = '        bind_admission(opening)'
        source = extend(source, anchor, anchor + f"""
        history = ROOT / {HISTORY!r}
        runpy.run_path(str(history / 'source.py'))['check'](opening)
        for name in ('RefundStep', 'EngineHistory', 'EngineHistoryExamples'):
            (stage / f'{{name}}.lean').write_bytes((history / f'{{name}}.lean').read_bytes())""")
        source = extend(source, "'AdmissionWrites', 'AdmissionExample')\n        script",
                                "'AdmissionWrites', 'AdmissionExample', 'RefundStep', "
                                "'EngineHistory', 'EngineHistoryExamples')\n        script")
        source = extend(source, "'Inv54.AdmissionWrites.Example.first_bid': BASE_AXIOMS,",
                                "'Inv54.AdmissionWrites.Example.first_bid': BASE_AXIOMS,\n"
                                "    # ENGINE_HISTORY_AXIOMS")
        axiom_sets = {'WORD_AXIOMS', 'BASE_AXIOMS', 'NATIVE_AXIOMS', 'set()', "{'propext'}"}
        audits = []
        for line in (HERE / 'axioms.txt').read_text().splitlines():
            theorem, group = line.split()
            if group not in axiom_sets:
                raise SystemExit(f'Unknown axiom set: {group}')
            audits.append(f'    {theorem!r}: {group},')
        source = extend(source, '    # ENGINE_HISTORY_AXIOMS', '\n'.join(audits))
        # Lean 4.36 native certificates: the exact owners of each native root.
        example = 'Inv54.EngineHistory.Examples.'
        owners = {
            'Inv54.EngineHistory.catalogue': 'WRAPPER | MIN',
            f'{example}refund_then_rotate': f"{{'{example}refund_then_rotate'}}",
            f'{example}full_key_and_grid': f"{{'{example}full_key_and_grid'}}",
            f'{example}send_balances': f"{{'{example}refund_then_rotate', '{example}send_balances'}}",
            f'{example}caller_position': f"WRAPPER | MIN | {{'{example}caller_position'}}",
        }
        natives = {line.split()[0] for line in (HERE / 'axioms.txt').read_text().splitlines()
                   if line.split()[1] == 'NATIVE_AXIOMS'}
        if natives != owners.keys():
            raise SystemExit(f'Native roots without certificate owners: {sorted(natives ^ owners.keys())}')
        anchor = "    'Inv54.OpeningWrites.abi_return_from_open': WRAPPER | MIN,"
        source = extend(source, anchor, '\n'.join([anchor, *(f'    {k!r}: {v},' for k, v in owners.items())]))
        driver.write_text(source)
        subprocess.run(['python3', '-IB', str(driver)], cwd=stage, check=True)


if __name__ == '__main__':
    main()
