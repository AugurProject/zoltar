# INV-13 from successful recovery calls

This package checks the literal [INV-13 catalogue property](../../../../docs/reference/invariants.html#inv-13) at revision `fcaeb34162`. For one coordinator and one fixed source basket, committed recoveries starting from zero have the following totals.

```text
xᵢ              = sum of the accepted calldata shares for question i
recovered units = Σᵢ floor(uᵢ × xᵢ / sᵢ)
cash paid       = floor(N × recovered units / U)
```

[Execution.lean](Execution.lean) gives the following reusable results.

- `execute_observed` derives the finite question coordinate from the raw question ID and binds the accepted size to calldata. It constructs the published `ObservedClaim` from the sealed question read, checked arithmetic, storage update and measured send. `checkedSend_amount` identifies the observed recipient credit with the cash computed by the same call. For a zero send the credited amount is zero with no transfer observation needed.
- `replay_observed` builds the published `ObservedRun` from ordered receipts. Each receipt carries the claim, caller and observed credit from one committed source frame. The theorem aligns the question ID, shares and caller with the filtered frames and proves that each positive credit equals the recipient balance increase in its frame. The sum of the ordered caller credits equals the increase in the ledger's paid total. Reverted attempts and other-source calls contribute no receipts. An inconsistent committed same-source observation fails replay.
- `catalogue_of_history` derives the per-question totals and applies the published telescoping proof. Each successful prefix is itself a history. `split_or_reorder` compares histories with equal accepted amounts per question, and `same_recovered_vector` compares histories by their final recovered-share vectors. Both prove equality of total units and cash. They allow different callers, rounding recipients and call counts.

## Source execution premises

The replay is a checked projection of the Solidity source. Use these premises when supplying observations from an execution.

1. **Canonical frames and chronological coverage.** Supply the actual decoded `recoverUnchosenCash(source, questionId, shares)` frames for the chosen coordinator, in execution order, with the actual `msg.sender`. Include every committed call for the source over the interval. Use commit status after enclosing transaction rollback. Calls that revert, including calls whose subcalls temporarily succeeded, contribute neither storage updates nor cash. ABI/address values and opaque word observations come from Solidity's declared types. Local execution uses Solidity 0.8.35 checked blocks.
2. **Freeze and basket.** The canonical Zoltar deadline read is for the calldata source. `_freeze` succeeds and either retains the frozen basket or seals it at the source's fork clock. Read that source's `fork.cash`, `fork.assignedCash`, `fork.units`, `fork.recoveryFunded` and `fork.neutralCash` at entry to `_recoveryQuestion`. If funding is needed and the checked difference is positive, the withdrawal must succeed. The read operands must describe one fixed `N` and `U > 0` across the included calls and both compared histories. Canonical choice and recovery use the same deadline with strict-before and at-or-after guards respectively. Once initialized, the stored neutral amount is used. The settlement-to-coordinator withdrawal is outside claimant credit.
3. **Question and rights.** Use the actual canonical settlement book ID for that source, and the scaled row read at that book and the calldata question ID. For the live predicate use the same sealed row and its sealed cutoff, frozen book ID, minimum finality time and finality time. The catalogue has distinct raw IDs, includes each committed selected question and supplies the same fixed scaled unit weight and positive supply for each ID. The canonical security pool lookup resolves that question in the same source, and the resolved ShareToken is the canonical token with the corresponding source ledger. The consume-success observation is from that token executing with the coordinator as caller and the external caller as holder. Its source authority, positive-amount guard and every outcome's rights spend must succeed. The token's returned holder-specific cumulative amount is discarded by the coordinator. The accepted amount is the input size.
4. **Storage and helpers.** Start with zero `recoveredQuestionShares[source][questionId]` at the catalogue coordinates and zero `forks[source].recoveredUnits`. The latter and the source/question counters are framed between recorded recoveries, including across other-source interleavings. The checked addition, supply cap, inner quotient difference and outer quotient difference use the operands shown in `_recordRecovery`. On successful three-argument `Math.mulDiv`, use the floor of the full-precision product divided by the positive denominator, with a quotient that fits a word. The proof uses this imported library specification. It allows full-precision products exceeding a word and requires the checked additions and subtractions to fit. The positive basket total selects the Solidity cash branch.
5. **Claimant effect.** For positive cash, use the canonical configured collateral and the observations made by `Collateral.send` around its successful safe transfer from the coordinator to the call's sender. The balances must faithfully report token credits and debits for those accounts. The checks enforce both exact deltas. The named return and emitted cash in the public wrapper use the same local `cash`. The `paid` accumulator adds these local claimant credits and begins at zero. It does not measure unrelated transfers or net balances of claimants after the history.

The proof derives the selected coordinate, share and aggregate-unit updates, transfer amount and accepted sequence under these premises. Canonical address resolution, stable snapshot reads, successful external subcalls, token honesty, frame completeness and rollback are correspondence premises for applying the replay to concrete transactions. Eligibility and spendability of a proposed split or reordered execution must hold for that execution. No weight-sum budget or existence of a successful reorder is needed for the equality theorem.

## Focused replay

Run from the checkout with Python 3, Git, Lean 4.28.0 and native solc 0.8.35. Executable paths may also be supplied through `LEAN` and `SOLC`.

```sh
python3 -B formal/solidcore/inv13/ClaimHistory/replay.py \
  --lean /tmp/zoltar-solidcore-run/lean-4.28.0-linux/bin/lean \
  --solc /tmp/zoltar-solc-0.8.35
```

The runner verifies the literal property, compiles the baseline-pinned dependency closure to a typed AST, and reuses the parent checks for the exact public and record bodies and helper call arguments. It checks the extra read and effect anchors against that same AST. The Lean execution fragment is a source transcription with the premises above. Lean compiles the published arithmetic modules and this package in a temporary directory and audits the entry points' axioms. The [focused examples](Examples.lean) check both rounding layers and rollback filtering. The split and reordered histories both recover vector `(2, 2)` and total two units and one cash unit. Caller `103` receives the cash unit in the split history and caller `102` receives it in the reordered history. The transfer control changes only the recipient's ending balance, preserves the exact sender debit and verifies that the otherwise accepted history fails. The examples also check stale question operands and the supply cap.
