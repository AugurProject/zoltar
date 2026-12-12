"""Replay the Lean invariant proofs against source models produced by check_contracts.py."""

import argparse
from graphlib import TopologicalSorter
import os
from pathlib import Path
import shutil
import subprocess
from tempfile import TemporaryDirectory

from replay_inv39 import stage as stage_reputation


def prove(models, solidcore, with_pair=False, with_thresholds=False, with_index=False, with_settlement=False, with_streams=False, with_mask=False, with_labels=False, with_reputation=False, with_scalar_core=False, with_stream_search=False, with_stream_integral=False, with_stream_preview=False, with_stream_release=False, with_stream_checkpoint=False, with_stream_initialize=False, with_stream_funding=False, with_stream_history=False, with_stream_funded_history=False, with_universe_id=False, with_fork_guards=False, with_lp_ledger=False):
    harness = 'TwoWayConstantProductMathHarness'
    model = models / 'contracts/trading/test' / (harness + '.sol') / (harness + '.lean')
    here = Path(__file__).parent
    with TemporaryDirectory(prefix='inv32-') as directory:
        work = Path(directory)
        shutil.copyfile(model, work / 'Inv32Generated.lean')
        # Require each public proof even if its entry module is accidentally removed. Main's quote
        # bodies are refined by Inv32MainProved; Inv37MainGenerated instantiates INV-33, INV-34 and
        # INV-37 with it. The modules for the pre-main bodies (inv32/HISTORICAL.md) stay staged but
        # are built only when a required trading module imports them.
        entries = [(32, 'Inv32MainProved.lean'), (33, 'Inv33Main.lean'), (35, 'Inv35Proved.lean'),
                   (36, 'Inv36Proved.lean'), (37, 'Inv37MainGenerated.lean')]
        if with_lp_ledger:
            entries.append((38, 'Trading38Proved.lean'))
        roots = set()
        optional = set()
        if with_thresholds or with_streams or with_universe_id or with_fork_guards:
            zoltar = models / 'contracts/Zoltar.sol/Zoltar.lean'
            shutil.copyfile(zoltar, work / 'Inv40Generated.lean')
        if with_fork_guards:
            entries.append((40, 'Uni02Proved.lean'))
        if with_universe_id:
            entries.append((40, 'Uni04Proved.lean'))
        if with_thresholds or with_streams:
            entries.append((40, 'Inv40MainProved.lean'))
            utils = models / 'contracts/statoblast/SecurityPoolUtils.sol/SecurityPoolUtils.lean'
            shutil.copyfile(utils, work / 'Inv40UtilsGenerated.lean')
        if with_index or with_streams:
            index = models / 'contracts/statoblast/SecurityPoolCommitmentIndex.sol/SecurityPoolCommitmentIndex.lean'
            shutil.copyfile(index, work / 'Inv01Generated.lean')
            # The repository's inspection harness inherits the index and exposes its free price helper.
            harness_model = models / 'contracts/test/statoblast/CommitmentIndexHarness.sol/InspectableCommitmentIndex.lean'
            shutil.copyfile(harness_model, work / 'Inv01HarnessGenerated.lean')
            entries.extend([('01', 'Inv01PriceBoundary.lean'), ('02', 'Inv02Proved.lean')])
        if with_settlement or with_streams:
            settlement = models / 'contracts/test/statoblast/InvariantMathHarness.sol/InvariantMathHarness.lean'
            shutil.copyfile(settlement, work / 'Inv27Generated.lean')
            entries.extend([('03', 'Inv03Proved.lean'), ('04', 'Inv04Proved.lean'), ('05', 'Inv05Proved.lean'), ('06', 'Inv06Proved.lean'), ('07', 'Inv07Proved.lean'), (27, 'Inv27Proved.lean')])
        if with_streams or with_stream_search or with_stream_integral or with_stream_preview or with_stream_release or with_stream_checkpoint or with_stream_initialize or with_stream_funding or with_stream_history or with_stream_funded_history:
            streams = 'SecurityPoolCapitalFeeStreams'
            stream_model = models / 'contracts/statoblast' / (streams + '.sol') / (streams + '.lean')
            shutil.copyfile(stream_model, work / 'Inv08Generated.lean')
        if with_streams:
            entries.append(('08', 'Inv08Proved.lean'))
        if with_stream_search:
            entries.append(('08', 'Inv08MainSearchProved.lean'))
        if with_stream_integral:
            entries.append(('08', 'Inv08MainIntegralProved.lean'))
        if with_stream_preview:
            entries.append(('08', 'Inv08MainPublicPreviewProved.lean'))
        if with_stream_release:
            entries.append(('08', 'Inv08MainPublicReleaseProved.lean'))
        if with_stream_checkpoint:
            entries.append(('08', 'Inv08MainCheckpointProved.lean'))
        if with_stream_initialize:
            entries.append(('08', 'Inv08MainInitializeProved.lean'))
        if with_stream_funding:
            entries.append(('08', 'Inv08MainFundingProved.lean'))
        if with_stream_history:
            entries.append(('08', 'Inv08MainHistoryProved.lean'))
        if with_stream_funded_history:
            entries.append(('08', 'Inv08MainFundedProved.lean'))
        if with_mask:
            oracle = models / 'contracts/DeploymentStatusOracle.sol/DeploymentStatusOracle.lean'
            shutil.copyfile(oracle, work / 'Inv44Generated.lean')
            entries.append((44, 'Inv44Proved.lean'))
        if with_labels or with_scalar_core:
            questions = models / 'contracts/ZoltarQuestionData.sol/ZoltarQuestionData.lean'
            shutil.copyfile(questions, work / 'Inv45Generated.lean')
        if with_labels:
            entries.append((45, 'Inv45Proved.lean'))
        if with_scalar_core:
            entries.append((45, 'Inv45MainCore.lean'))
        for number, name in entries:
            source = here / f'inv{number}' / name
            if not source.is_file():
                raise FileNotFoundError(source)
            roots.add(source.stem)
        # Other groups reuse generic expression/storage lemmas from these directories.
        # Stage their sources as optional dependencies; requesting a mask or label proof
        # must not request the fee-stream, index or threshold generated contracts too.
        selected = {str(number) for number, _ in entries}
        # The current label endpoint requires its complete public refinement; the
        # scalar-core endpoint requires only the helper. Historical bindings stay
        # staged as optional sources, not extra obligations on current entrypoints.
        eager = selected - ({'45'} if with_labels or with_scalar_core else set())
        # A partial stream replay cannot suppress an explicit full-stream request.
        if (with_stream_search or with_stream_integral or with_stream_preview or with_stream_release or with_stream_checkpoint or with_stream_initialize or with_stream_funding or with_stream_history or with_stream_funded_history) and not with_streams:
            eager.discard('08')
        if (with_universe_id or with_fork_guards) and not with_thresholds and not with_streams:
            eager.discard('40')
        directories = selected | {'03', '08', '40'} | ({'39'} if with_lp_ledger else set())
        for number in directories:
            for source in (here / f'inv{number}').glob('*.lean'):
                shutil.copyfile(source, work / source.name)
                # These old getter shapes are historical. The required main entrypoints
                # refine the current free/private/library helper chains instead.
                historical_binding = source.stem in {'Inv02Bindings', 'Inv40Bindings', 'Inv40GeneratedThresholds'}
                if number in eager and number not in {'32', '33', '37'} and not historical_binding:
                    roots.add(source.stem)
                elif source.stem not in roots:
                    optional.add(source.stem)
        # The current pair mathematics is an optional dependency of the history lift.
        shutil.copyfile(here / 'inv08/Current/Inv08Current.lean', work / 'Inv08Current.lean')
        optional.add('Inv08Current')
        if with_pair or with_lp_ledger:
            pair = 'TwoWayConstantProductPair'
            pair_model = models / 'contracts/trading' / (pair + '.sol') / (pair + '.lean')
            shutil.copyfile(pair_model, work / 'Inv37PairGenerated.lean')
        if with_pair:
            if not (here / 'pair/Inv37PairSwap.lean').is_file():
                raise FileNotFoundError(here / 'pair/Inv37PairSwap.lean')
            roots.update(('Inv37PairGenerated', 'Inv37PairSwap'))
            for source in (here / 'pair').glob('*.lean'):
                shutil.copyfile(source, work / source.name)
                optional.add(source.stem)
        staged = {source.stem for source in work.glob('*.lean')}
        roots.update(staged - optional)
        if with_reputation:
            stage_reputation(models, work)
            roots.update(source.stem for source in work.glob('*.lean') if source.stem not in staged)
        modules = {source.stem: source for source in work.glob('*.lean')}
        imports = {
            name: [
                module
                for line in source.read_text().splitlines()
                if line.startswith('import ')
                for module in line.split()[1:]
                if module in modules
            ]
            for name, source in modules.items()
        }
        required, pending = set(), list(roots)
        while pending:
            name = pending.pop()
            if name not in required:
                required.add(name)
                pending.extend(imports[name])
        skipped = sorted(set(modules) - required)
        if skipped:
            print('Not imported by a required module:', ' '.join(skipped), flush=True)
        deps = TopologicalSorter()
        for name in required:
            deps.add(name, *imports[name])
        lean_path = subprocess.check_output(
            ['lake', 'env', 'printenv', 'LEAN_PATH'], text=True, cwd=solidcore
        ).strip()
        env = {**os.environ, 'LEAN_PATH': str(work) + os.pathsep + lean_path}
        for name in deps.static_order():
            print(name, flush=True)
            subprocess.run(
                ['lean', '--root=' + str(work), '-s', '131072', '-o',
                 work / (name + '.olean'), modules[name]],
                env=env, cwd=solidcore, check=True,
            )


if __name__ == '__main__':
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument('models', type=Path, help='checked modules directory')
    cli.add_argument('solidcore', type=Path, help='patched SolidCore checkout')
    cli.add_argument('--with-pair', action='store_true', help='also check the generated pair reserve guard')
    cli.add_argument('--with-thresholds', action='store_true', help='also check the generated Zoltar threshold getters')
    cli.add_argument('--with-index', action='store_true', help='also check the commitment-index price proofs')
    cli.add_argument('--with-settlement', action='store_true', help='also check the settlement and oracle math harness')
    cli.add_argument('--with-streams', action='store_true', help='also check the capital fee stream history proofs')
    cli.add_argument('--with-mask', action='store_true', help='also check the deployment status oracle mask')
    cli.add_argument('--with-labels', action='store_true', help='also prove the scalar answer labels from the public getter')
    cli.add_argument('--with-reputation', action='store_true', help='also prove INV-39 child mint supply, public mint correspondence and constructor coverage with a recursive axiom audit')
    cli.add_argument('--with-scalar-core', action='store_true', help='check the complete current scalar helper; not the public INV-45 label claim')
    cli.add_argument('--with-stream-search', action='store_true', help='check the current storage-reference expiry search; not the full INV-08 checkpoint-frequency claim')
    cli.add_argument('--with-stream-integral', action='store_true', help='check the current storage-reference integral helper; not the full INV-08 checkpoint-frequency claim')
    cli.add_argument('--with-stream-preview', action='store_true', help='check the complete current public fee-stream preview; not the full INV-08 checkpoint-frequency claim')
    cli.add_argument('--with-stream-release', action='store_true', help='check the complete current public fee-stream release and clone caller guard; not the full INV-08 checkpoint-frequency claim')
    cli.add_argument('--with-stream-checkpoint', action='store_true', help='check the complete current public fee-stream checkpoint; not the full INV-08 checkpoint-frequency claim')
    cli.add_argument('--with-stream-initialize', action='store_true', help='check the complete current public fee-stream initializer and packed effects; not the full INV-08 checkpoint-frequency claim')
    cli.add_argument('--with-stream-funding', action='store_true', help='check the complete current public fee-stream funding and saved record; not the full INV-08 checkpoint-frequency claim')
    cli.add_argument('--with-stream-history', action='store_true', help='check generated checkpoint histories from represented reachable states; initialization and funding correspondence remain explicit')
    cli.add_argument('--with-stream-funded-history', action='store_true', help='check the complete current initialized funding/checkpoint history refinement and INV-08 frequency, balances, vesting and remainder')
    cli.add_argument('--with-universe-id', action='store_true', help='prove UNI-04 from the complete current public and internal child-universe ID getters')
    cli.add_argument('--with-fork-guards', action='store_true', help='check current fork registration guards and counterexamples; not the full UNI-02 catalogue wording')
    cli.add_argument('--with-lp-ledger', action='store_true', help='check the current inherited LP ledger and represented lock history; not the complete trading INV-38 public API lift')
    args = cli.parse_args()
    prove(args.models.resolve(), args.solidcore.resolve(), args.with_pair, args.with_thresholds, args.with_index, args.with_settlement, args.with_streams, args.with_mask, args.with_labels, args.with_reputation, args.with_scalar_core, args.with_stream_search, args.with_stream_integral, args.with_stream_preview, args.with_stream_release, args.with_stream_checkpoint, args.with_stream_initialize, args.with_stream_funding, args.with_stream_history, args.with_stream_funded_history, args.with_universe_id, args.with_fork_guards, args.with_lp_ledger)
