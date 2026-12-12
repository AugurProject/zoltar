"""Optional proof groups must require only the generated contracts they use."""

from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

from prove_inv32 import prove


class OptionalModels(unittest.TestCase):
    def compile_group(self, model_paths, **flags):
        with TemporaryDirectory(prefix='proof-models-test-') as tmp:
            models = Path(tmp)
            for relative in (
                'contracts/trading/test/TwoWayConstantProductMathHarness.sol/TwoWayConstantProductMathHarness.lean',
                *model_paths,
            ):
                source = models / relative
                source.parent.mkdir(parents=True, exist_ok=True)
                source.write_text('-- generated model stand-in\n')
            compiled = set()
            known = {source.stem for source in Path(__file__).parent.glob('inv*/*.lean')}

            def compile_module(args, **kwargs):
                source = Path(args[-1])
                compiled.add(source.stem)
                for line in source.read_text().splitlines():
                    if line.startswith('import '):
                        for module in line.split()[1:]:
                            if module in known or module.startswith('Inv'):
                                self.assertTrue((source.parent / f'{module}.lean').is_file(),
                                                f'Missing shared proof dependency {module}')
                self.assertTrue(kwargs['check'])

            with patch('prove_inv32.subprocess.check_output', return_value=''), \
                    patch('prove_inv32.subprocess.run', side_effect=compile_module), patch('builtins.print'):
                prove(models, models, **flags)
            return compiled

    def check_isolated_group(self, model_path, flag, endpoint):
        compiled = self.compile_group([model_path], **{flag: True})
        self.assertIn(endpoint, compiled)
        for unrelated in ('Inv08Proved', 'Inv08Generated', 'Inv08Model', 'Inv27Generated',
                          'Inv02Proved', 'Inv40MainProved'):
            self.assertNotIn(unrelated, compiled)

    def test_universe_identity_requires_complete_getter_without_unrelated_models(self):
        compiled = self.compile_group(['contracts/Zoltar.sol/Zoltar.lean'], with_universe_id=True)
        self.assertLessEqual({'Uni04Proved', 'Uni04Internal', 'Uni04Selector', 'Uni04GetterExecution',
                              'Uni04LibraryExecution', 'Uni04Fixtures', 'Inv40Generated'}, compiled)
        for unrelated in ('Inv40MainProved', 'Inv40UtilsGenerated', 'Inv08Generated',
                          'Inv08Proved', 'Inv01Generated', 'Inv27Generated'):
            self.assertNotIn(unrelated, compiled)

    def test_universe_identity_preserves_explicit_threshold_request(self):
        compiled = self.compile_group([
            'contracts/Zoltar.sol/Zoltar.lean',
            'contracts/statoblast/SecurityPoolUtils.sol/SecurityPoolUtils.lean',
        ], with_universe_id=True, with_thresholds=True)
        self.assertLessEqual({'Uni04Proved', 'Inv40MainProved', 'Inv40UtilsGenerated'}, compiled)

    def test_fork_guards_require_current_model_and_counterexamples(self):
        compiled = self.compile_group(['contracts/Zoltar.sol/Zoltar.lean'], with_fork_guards=True)
        self.assertLessEqual({'Uni02Proved', 'Uni02GuardExecution', 'Uni02Shape',
                              'Uni02Counterexample', 'Inv40Generated'}, compiled)
        for unrelated in ('Uni04Proved', 'Inv40MainProved', 'Inv40UtilsGenerated',
                          'Inv08Generated', 'Inv01Generated', 'Inv27Generated'):
            self.assertNotIn(unrelated, compiled)

    def test_fork_guards_preserve_complete_universe_identity_request(self):
        compiled = self.compile_group(['contracts/Zoltar.sol/Zoltar.lean'],
                                      with_fork_guards=True, with_universe_id=True)
        self.assertLessEqual({'Uni02Proved', 'Uni04Proved', 'Uni04Internal', 'Uni04Fixtures'}, compiled)

    def test_lp_ledger_requires_pair_and_shared_balance_helpers_only(self):
        compiled = self.compile_group([
            'contracts/trading/TwoWayConstantProductPair.sol/TwoWayConstantProductPair.lean',
        ], with_lp_ledger=True)
        self.assertLessEqual({'Trading38Proved', 'Trading38ActualUpdates', 'Trading38StorageHistory',
                              'Trading38Fixtures', 'Trading38Bindings', 'Inv39Balances',
                              'Inv39BalanceSlots', 'Inv37PairGenerated'}, compiled)
        for unrelated in ('Inv37PairSwap', 'Inv39Generated', 'Inv39Model', 'Inv08Generated',
                          'Inv40MainProved', 'Inv01Generated', 'Inv27Generated'):
            self.assertNotIn(unrelated, compiled)

    def test_lp_ledger_preserves_explicit_pair_refinement(self):
        compiled = self.compile_group([
            'contracts/trading/TwoWayConstantProductPair.sol/TwoWayConstantProductPair.lean',
        ], with_lp_ledger=True, with_pair=True)
        self.assertLessEqual({'Trading38Proved', 'Inv37PairSwap', 'Inv37PairCheck'}, compiled)

    def test_mask_requires_no_fee_stream_settlement_threshold_or_index_model(self):
        self.check_isolated_group('contracts/DeploymentStatusOracle.sol/DeploymentStatusOracle.lean',
                                  'with_mask', 'Inv44Proved')

    def test_labels_require_no_fee_stream_settlement_threshold_or_index_model(self):
        self.check_isolated_group('contracts/ZoltarQuestionData.sol/ZoltarQuestionData.lean',
                                  'with_labels', 'Inv45Proved')
        compiled = self.compile_group([
            'contracts/ZoltarQuestionData.sol/ZoltarQuestionData.lean',
        ], with_labels=True)
        self.assertLessEqual({'Inv45MainScalarSelector', 'Inv45MainGetterRun',
                              'Inv45MainClassifierCall', 'Inv45MainScalarProved', 'Inv45MainFormatterProved'}, compiled)
        for historical in ('Inv45ScalarShape', 'Inv45FormatterShape', 'Inv45PublicShape', 'Inv45Split'):
            self.assertNotIn(historical, compiled)

    def test_scalar_core_requires_its_generated_numeric_prefix_and_loop_without_claiming_full_labels(self):
        compiled = self.compile_group([
            'contracts/ZoltarQuestionData.sol/ZoltarQuestionData.lean',
        ], with_scalar_core=True)
        self.assertLessEqual({'Inv45MainCore', 'Inv45MainPrefix', 'Inv45MainNumericBindings',
                              'Inv45MainTrimBindings', 'Inv45MainTrim', 'Inv45Model',
                              'Inv45MainFormatterProved', 'Inv45MainTrimFrames', 'Inv45LocalWords',
                              'Inv45MainScalarProved', 'Inv45MainScalarCall', 'Inv45MainScalarShape'}, compiled)
        for historical in ('Inv45Proved', 'Inv45MainGetterRun', 'Inv45ScalarShape', 'Inv45FormatterShape', 'Inv45MulShape'):
            self.assertNotIn(historical, compiled)

    def test_stream_search_requires_current_reference_helper_without_claiming_frequency(self):
        compiled = self.compile_group([
            'contracts/statoblast/SecurityPoolCapitalFeeStreams.sol/SecurityPoolCapitalFeeStreams.lean',
        ], with_stream_search=True)
        self.assertLessEqual({'Inv08MainSearchProved', 'Inv08MainSearchCall', 'Inv08MainSearchShape',
                              'Inv08MainStorage', 'Inv08MidpointPatterns', 'Inv08SearchBoundaryMath'}, compiled)
        for unrelated in ('Inv08Proved', 'Inv08Scenario', 'Inv08SearchBinding', 'Inv08SearchBody',
                          'Inv01Generated', 'Inv02Proved', 'Inv27Generated', 'Inv40MainProved'):
            self.assertNotIn(unrelated, compiled)

    def test_stream_integral_requires_current_reference_helper_without_claiming_frequency(self):
        compiled = self.compile_group([
            'contracts/statoblast/SecurityPoolCapitalFeeStreams.sol/SecurityPoolCapitalFeeStreams.lean',
        ], with_stream_integral=True)
        self.assertLessEqual({'Inv08MainIntegralProved', 'Inv08MainIntegralCall', 'Inv08MainIntegralExecution',
                              'Inv08MainIntegralReads', 'Inv08MainIntegralStorage', 'Inv08StorageRefReads'}, compiled)
        for unrelated in ('Inv08Proved', 'Inv08Scenario', 'Inv08SearchBinding', 'Inv08SearchBody',
                          'Inv08MainSearchProved', 'Inv01Generated', 'Inv02Proved', 'Inv27Generated', 'Inv40MainProved'):
            self.assertNotIn(unrelated, compiled)

    def test_stream_preview_requires_full_current_query_chain_without_claiming_frequency(self):
        compiled = self.compile_group([
            'contracts/statoblast/SecurityPoolCapitalFeeStreams.sol/SecurityPoolCapitalFeeStreams.lean',
        ], with_stream_preview=True)
        self.assertLessEqual({'Inv08MainPublicPreviewProved', 'Inv08MainPublicPreviewSelector',
                              'Inv08MainPublicPreviewExecution', 'Inv08MainPublicPreviewBindings',
                              'Inv08MainPreviewProved', 'Inv08MainPreviewCall', 'Inv08MainPreviewExecution',
                              'Inv08MainPreviewShape', 'Inv08MainPreviewStorage', 'Inv08MainPreviewOutput',
                              'Inv08MainSearchProved', 'Inv08MainIntegralProved'}, compiled)
        for unrelated in ('Inv08MainCloneAuthorityProved', 'Inv08MainReleaseProved', 'Inv08Proved', 'Inv08Scenario', 'Inv08SearchBinding', 'Inv08SearchBody',
                          'Inv01Generated', 'Inv02Proved', 'Inv27Generated', 'Inv40MainProved'):
            self.assertNotIn(unrelated, compiled)

    def test_stream_release_requires_accounting_and_query_chain_without_claiming_frequency(self):
        compiled = self.compile_group([
            'contracts/statoblast/SecurityPoolCapitalFeeStreams.sol/SecurityPoolCapitalFeeStreams.lean',
        ], with_stream_release=True)
        self.assertLessEqual({'Inv08MainPublicReleaseProved', 'Inv08MainPublicReleaseSelector',
                              'Inv08MainPublicReleaseExecution', 'Inv08MainPublicReleaseFootprint',
                              'Inv08MainPublicReleaseTransport', 'Inv08MainPublicReleaseStorageCongr',
                              'Inv08MainCloneAuthorityProved', 'Inv08MainCloneAuthority',
                              'Inv08MainCloneLedgerCall', 'Inv08MainCloneAddressCall', 'Inv08MainCloneCall',
                              'Inv08MainReleaseProved', 'Inv08MainReleaseCorrect', 'Inv08MainReleaseCall',
                              'Inv08MainReleaseExecution', 'Inv08MainReleaseEffects', 'Inv08MainReleaseWrites',
                              'Inv08MainPreviewProved', 'Inv08MainSearchProved', 'Inv08MainIntegralProved',
                              'Inv08PackedDigitMath', 'Inv08PackedWriteMath', 'Inv08StorageRefCompound'}, compiled)
        for unrelated in ('Inv08Proved', 'Inv08Scenario', 'Inv08SearchBinding', 'Inv08SearchBody',
                          'Inv08PackedDigits', 'Inv08PackedWrite', 'Inv08RecordReadback',
                          'Inv01Generated', 'Inv02Proved', 'Inv27Generated', 'Inv40MainProved'):
            self.assertNotIn(unrelated, compiled)

    def test_stream_checkpoint_requires_public_branches_without_claiming_frequency(self):
        compiled = self.compile_group([
            'contracts/statoblast/SecurityPoolCapitalFeeStreams.sol/SecurityPoolCapitalFeeStreams.lean',
        ], with_stream_checkpoint=True)
        self.assertLessEqual({'Inv08MainCheckpointProved', 'Inv08MainCheckpointSelector',
                              'Inv08MainCheckpointExecution', 'Inv08MainCheckpointCall',
                              'Inv08MainCheckpointNoop', 'Inv08MainCheckpointAdvance', 'Inv08MainCheckpointCast',
                              'Inv08MainPublicReleaseProved', 'Inv08MainPublicPreviewProved',
                              'Inv08MainCloneAuthorityProved'}, compiled)
        for unrelated in ('Inv08Proved', 'Inv08Scenario', 'Inv08SearchBinding', 'Inv08SearchBody',
                          'Inv08CheckpointShape', 'Inv08Authority', 'Inv08FundingHistory',
                          'Inv01Generated', 'Inv02Proved', 'Inv27Generated', 'Inv40MainProved'):
            self.assertNotIn(unrelated, compiled)

    def test_stream_initialize_requires_public_body_and_packed_effects(self):
        compiled = self.compile_group([
            'contracts/statoblast/SecurityPoolCapitalFeeStreams.sol/SecurityPoolCapitalFeeStreams.lean',
        ], with_stream_initialize=True)
        self.assertLessEqual({'Inv08MainInitializeProved', 'Inv08MainInitializeSelector',
                              'Inv08MainInitializeExecution', 'Inv08MainInitializeCall',
                              'Inv08MainInitializeEffects', 'Inv08MainInitializeGuards',
                              'Inv08MainInitializeWrites', 'Inv08MainInitializeCast',
                              'Inv08MainCheckpointProved', 'Inv08MainCloneAuthorityProved'}, compiled)
        for unrelated in ('Inv08Proved', 'Inv08Scenario', 'Inv08InitializeExec', 'Inv08InitializeShape',
                          'Inv08Authority', 'Inv08FundingHistory', 'Inv01Generated', 'Inv02Proved',
                          'Inv27Generated', 'Inv40MainProved'):
            self.assertNotIn(unrelated, compiled)

    def test_stream_funding_requires_public_snapshot_and_writes(self):
        compiled = self.compile_group([
            'contracts/statoblast/SecurityPoolCapitalFeeStreams.sol/SecurityPoolCapitalFeeStreams.lean',
        ], with_stream_funding=True)
        self.assertLessEqual({'Inv08MainFundingProved', 'Inv08MainFundingSelector',
                              'Inv08MainFundingExecution', 'Inv08MainFundingCall',
                              'Inv08MainFundingSnapshot', 'Inv08MainFundingIncrement',
                              'Inv08MainFundingRecord', 'Inv08MainFundingTuple',
                              'Inv08MainFundingStorageCongr', 'Inv08MainInitializeProved'}, compiled)
        for unrelated in ('Inv08Proved', 'Inv08Scenario', 'Inv08AddStreamBody', 'Inv08FundingHistory',
                          'Inv08SearchBinding', 'Inv08Authority', 'Inv01Generated', 'Inv02Proved',
                          'Inv27Generated', 'Inv40MainProved'):
            self.assertNotIn(unrelated, compiled)

    def test_stream_history_requires_current_math_and_actual_selector_lift(self):
        compiled = self.compile_group([
            'contracts/statoblast/SecurityPoolCapitalFeeStreams.sol/SecurityPoolCapitalFeeStreams.lean',
        ], with_stream_history=True)
        self.assertLessEqual({'Inv08MainHistoryProved', 'Inv08Current',
                              'Inv08MainCheckpointHistory', 'Inv08MainCheckpointRepresentation',
                              'Inv08MainReleasePair', 'Inv08MainReleaseRepresentation',
                              'Inv08MainSeparation', 'Inv08MainPairRepresentation',
                              'Inv08MainRepresentation', 'Inv08MainFundingProved'}, compiled)
        for unrelated in ('Inv08Proved', 'Inv08Scenario', 'Inv08FundingHistory',
                          'Inv08SearchBinding', 'Inv01Generated', 'Inv02Proved',
                          'Inv27Generated', 'Inv40MainProved'):
            self.assertNotIn(unrelated, compiled)

    def test_stream_funded_history_requires_initialized_source_execution(self):
        compiled = self.compile_group([
            'contracts/statoblast/SecurityPoolCapitalFeeStreams.sol/SecurityPoolCapitalFeeStreams.lean',
        ], with_stream_funded_history=True)
        self.assertLessEqual({'Inv08MainFundedProved', 'Inv08MainFundedFrequency',
                              'Inv08MainFundedHistory', 'Inv08MainFundedCalls',
                              'Inv08MainInitializeRepresentation', 'Inv08MainFundingRepresentation',
                              'Inv08MainFundingPairSelector', 'Inv08MainFundingBounds',
                              'Inv08MainFundingRecords', 'Inv08MainFundingOther',
                              'Inv08MainHistoryBalances', 'Inv08MainHistoryProved'}, compiled)
        for unrelated in ('Inv08Proved', 'Inv08Scenario', 'Inv08FundingHistory',
                          'Inv08SearchBinding', 'Inv01Generated', 'Inv02Proved',
                          'Inv27Generated', 'Inv40MainProved'):
            self.assertNotIn(unrelated, compiled)

    def test_partial_scalar_flag_does_not_replace_an_explicit_full_label_request(self):
        compiled = self.compile_group([
            'contracts/ZoltarQuestionData.sol/ZoltarQuestionData.lean',
        ], with_scalar_core=True, with_labels=True)
        self.assertLessEqual({'Inv45MainTrimBindings', 'Inv45Proved', 'Inv45MainGetterRun'}, compiled)

    def test_current_index_uses_harness_chain_without_obsolete_production_getter(self):
        compiled = self.compile_group([
            'contracts/statoblast/SecurityPoolCommitmentIndex.sol/SecurityPoolCommitmentIndex.lean',
            'contracts/test/statoblast/CommitmentIndexHarness.sol/InspectableCommitmentIndex.lean',
        ], with_index=True)
        self.assertLessEqual({'Inv01PriceBoundary', 'Inv02Proved', 'Inv02MainBindings'}, compiled)
        self.assertNotIn('Inv02Bindings', compiled)

    def test_thresholds_use_current_private_and_library_helpers(self):
        compiled = self.compile_group([
            'contracts/Zoltar.sol/Zoltar.lean',
            'contracts/statoblast/SecurityPoolUtils.sol/SecurityPoolUtils.lean',
        ], with_thresholds=True)
        self.assertLessEqual({'Inv40MainProved', 'Inv40UtilsGenerated'}, compiled)
        self.assertNotIn('Inv40Bindings', compiled)
        self.assertNotIn('Inv40GeneratedThresholds', compiled)

    def test_explicit_streams_retains_all_requested_endpoints(self):
        models = [
            'contracts/trading/TwoWayConstantProductPair.sol/TwoWayConstantProductPair.lean',
            'contracts/Zoltar.sol/Zoltar.lean',
            'contracts/statoblast/SecurityPoolUtils.sol/SecurityPoolUtils.lean',
            'contracts/statoblast/SecurityPoolCommitmentIndex.sol/SecurityPoolCommitmentIndex.lean',
            'contracts/test/statoblast/CommitmentIndexHarness.sol/InspectableCommitmentIndex.lean',
            'contracts/test/statoblast/InvariantMathHarness.sol/InvariantMathHarness.lean',
            'contracts/statoblast/SecurityPoolCapitalFeeStreams.sol/SecurityPoolCapitalFeeStreams.lean',
        ]
        expected = {'Inv01PriceBoundary', 'Inv02Proved', 'Inv08Proved', 'Inv08Scenario', 'Inv27Proved',
                    'Inv40MainProved'} | {f'Inv{number:02d}Proved' for number in range(3, 8)}
        endpoints = {'with_stream_search': 'Inv08MainSearchProved',
                     'with_stream_integral': 'Inv08MainIntegralProved',
                     'with_stream_preview': 'Inv08MainPublicPreviewProved',
                     'with_stream_release': 'Inv08MainPublicReleaseProved',
                     'with_stream_checkpoint': 'Inv08MainCheckpointProved',
                     'with_stream_initialize': 'Inv08MainInitializeProved',
                     'with_stream_funding': 'Inv08MainFundingProved',
                     'with_stream_history': 'Inv08MainHistoryProved',
                     'with_stream_funded_history': 'Inv08MainFundedProved',
                     'with_universe_id': 'Uni04Proved',
                     'with_fork_guards': 'Uni02Proved',
                     'with_lp_ledger': 'Trading38Proved'}
        for helpers in ((), ('with_stream_search',), ('with_stream_integral',), ('with_stream_preview',),
                        ('with_stream_release',), ('with_stream_checkpoint',), ('with_stream_initialize',), ('with_stream_funding',), ('with_stream_history',), ('with_stream_funded_history',), tuple(endpoints)):
            with self.subTest(helpers=helpers):
                flags = {'with_streams': True, **dict.fromkeys(helpers, True)}
                compiled = self.compile_group(models, **flags)
                self.assertLessEqual(expected, compiled)
                self.assertLessEqual({'Inv08SearchBinding', 'Inv08PackedDigits', 'Inv08PackedWrite',
                                      'Inv08RecordReadback'}, compiled)
                self.assertLessEqual({endpoints[helper] for helper in helpers}, compiled)


if __name__ == '__main__':
    unittest.main()
