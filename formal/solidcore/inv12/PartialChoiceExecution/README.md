# INV-12 · First recovery with an unchosen commitment

At `4d1c70a49e0753255fa42c04c5fec2d5414572a4`, one owner chooses and a second owner leaves their ordinary position unchosen. The first successful public recovery funds a neutral basket of **5,000,000,000,000,000,000 raw collateral units**. The positive branch count is one, so applying the full-choice ceiling to this whole basket would give zero. The only branch floor has zero remainder.

## Execution

[execution.test.ts](execution.test.ts) uses the repository's isolated Anvil runner and deterministic protocol deployment steps. The first two funded Anvil accounts receive 5,500,000 REP each through the `GenesisReputationToken` constructor. WETH also runs its constructor. The deployment uses the normal Zoltar protocol config (threshold divisor 20 and burn divisor 5), factory-created Statoblast pool, open admission policy and four setup stages. The test funds ERC-20 balances through constructors and transactions. Anvil supplies the initial account ETH, block timing and test isolation.

1. Create categorical Yes/No questions named `INV-12 live recovery right` and `INV-12 fork trigger`. Admit the live question to the pool. The fork trigger ends before the fork. The live question remains open through recovery.
2. Alice and Bob each deposit 1,000 REP. Alice wraps 100 ETH and Bob wraps 10 ETH. Alice calls `requestSecurityPoolPrice` at a proposed price of 1 REP/ETH with both initial report legs at 100 tokens. The test advances time by the reported 480-second settlement interval plus one second, then submits the real OpenOracle settlement. The feed reads `1000000000000000000` and capital reads conservative price `1052631578947368422`. Each owner sets commitment to 200 collateral units at the pool's 20,000 BPS security multiplier.
3. With annual and minimum purchase fees zero, Bob pays 10 WETH for exactly 10 complete sets of the live question. The minimum accepted share amount is 10 and the fee budget is zero.
4. Alice approves genesis REP for Zoltar and calls `forkUniverse(0, forkQuestionId, 2^256 − 1)`. The public threshold read is 550,000 REP. Alice calls `choose(0, 1)` once. The call freezes the source, prepares the Yes child, exports Alice's position and imports it into the child. Bob keeps his source position. The test calls neither branch start nor finalization, so no repair auction is opened.
5. Advance to Zoltar's public choice deadline. Bob calls `recoverUnchosenCash(0, questionId, 10 × 10^18)`. The receipt succeeds, recovered question shares become `10 × 10^18`, and Bob's WETH balance increases by the entire neutral amount. `forks(0).neutralCash` holds the initialized basket across the payout. `recoveredUnits` is the separate consumption counter.

One replay observed report ID 1, report timestamp 45, request bounty `158045730000000101` raw ETH, fork time 533, choice time 534, choice deadline 4838933 and recovery time 4838934. The live question ends at 31536033 and the trigger ends at 32. The question IDs and times are emitted on each run.

## Reads and arithmetic

Collateral and commitments below use raw units. The first public choice was also the first freeze.

| Getter projection | Before choice | Before recovery | After recovery |
| --- | ---: | ---: | ---: |
| `forks(0).cash` (`C`) | 0 | 10000000000000000000 | 10000000000000000000 |
| `forks(0).commitment` (`K`) | 0 | 400000000000000000000 | 400000000000000000000 |
| `forks(0).assignedCash` (`A`) | 0 | 5000000000000000000 | 5000000000000000000 |
| Bob's source `ownerCollateral` commitment (`R`) | 200000000000000000000 | 200000000000000000000 | 200000000000000000000 |
| `forks(0).neutralCash` (`N` once funded) | 0 | 0 | 5000000000000000000 |
| `forks(0).recoveryFunded` | false | false | true |

All three canonical branch commitments are zero before the choice. The following reads are identical immediately before and after the recovery.

| Outcome | Zoltar child key | Chosen commitment | Parent cash |
| --- | --- | ---: | ---: |
| 0 | `88623342331884936115652012281470192627306686999774871302273727543161544629` | 0 | 0 |
| 1 | `422220462229254117934944982286954034367995911245411786163654762557823765321` | 200000000000000000000 | 5000000000000000000 |
| 2 | `91872320326340547909742635675192737157444954080863782994341915906911307643` | 0 | 0 |

The public `choices` and `exported` getters identify Alice as the only exporter. The child capital ledger reads the imported commitment of 200 units. The frozen source index retains historical position data, so export status and the committed choice identify which of those positions counts as residual. Bob's commitment remains positive and his export flag stays false.

[PartialChoiceExecution.lean](PartialChoiceExecution.lean) checks that the three getter keys equal the published native-key function and are distinct, then counts only the positive branch. It checks `K = Σ kᵢ + R`, `A = Σ ⌊C kᵢ / K⌋`, and `N = C − A`. The published arithmetic yields `K × N = C × R + Σ ((C × kᵢ) mod K)`. Here the remainder sum is zero and `K × (b − 1) < C × R`, so `b − 1 < N`.

`committedPartialExceeds` derives the same sufficient condition from [CommittedAllocation.firstRecovery](../CommittedAllocation/CommittedAllocation.lean) for runs satisfying its physical execution premises. The published conditional universal assertion still bounds `N` by `b − 1` when `exported = K` and `b > 0`. The observed theorem supplies an existential witness for the second catalogue clause. A positive residual can contribute to the whole basket, and a particular partial case may still lie within the numerical ceiling.

The concrete proof uses observed public projections and the witnessed transaction sequence. Its execution evidence depends on Anvil, the compiler artifacts, and the repository's transaction and ABI decoding. The controlled prefix contains every source writer for this run. The test checks the recovery's outer commit, the funding-flag transition, the payout, and preservation of the observed allocation. CommittedAllocation's complete physical index, EVM trace and storage-frame hypotheses remain premises of the generic theorem. Replay supplies getter-level evidence and arithmetic for this witness.

## Focused replay

Use Bun and the pinned dependencies for the repository. Prepare Lean 4.28.0, native solc `0.8.35+commit.47b9dedd`, and the patched SolidCore build described in [CommittedAllocation](../CommittedAllocation/README.md#focused-replay). From the repository root:

```sh
test -d node_modules || bun install --frozen-lockfile
python3 -IB formal/solidcore/inv12/PartialChoiceExecution/replay.py \
  --lean "$(command -v lean)" --solc "$(command -v solc)" --solidcore /path/to/solidcore
```

Replay checks the deployment and proof sources against the requested baseline, prepares the compiler artifacts, and runs the single execution test with TypeScript source resolution. It reads the resulting `INV12_OBSERVED` line and generates `Observed.lean` in scratch space. It builds published CommittedAllocation and its dependencies with source checks, then checks the two new theorems with warnings as errors and exact axiom audits. The published auction fixtures and historical execution suites are outside this replay.
