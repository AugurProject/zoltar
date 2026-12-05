# INV-28 accepted observation writes

This module extends the published [accepted-observation model](../Inv28.lean) for the [INV-28 catalogue entry](../../../../docs/reference/invariants.html#inv-28) at `0909d7166e77fc1360747c3a330e8f9103e1251e`.

`settleReport` forwards the authenticated escrow callback amounts and the loaded candidate to `_completeReport`. `recoverReport` forwards the amounts read from the stored game and the loaded candidate to the same body. The recovery read's settlement marker gates entry. Validation supplies the observation timestamp from the final report timestamp plus the configured settlement time. The pending-report wrapper forwards to `recoverReport`.

For either route, the Lean theorems quantify over arbitrary prestate storage and inputs to the positive accepted slice.

- At equal time the canonical write trace is empty and the checkpoint is skipped. The sponsor's operation dispatch remains in the trace and the expiry read is preserved for the same configuration and chain ID.
- At a newer timestamp the trace writes funded ETH exposure, funded REP exposure, incremented epoch, timestamp and price, in that order. The checkpoint sees the resulting tuple and receives the new price and expiry before operation dispatch. The checked arithmetic theorem identifies the corresponding word and clock values. Successful recovery reads fit both product bounds because the amounts are uint128.
- `accepted_correspondence` projects the source-bound trace to the existing model's canonical tuple, checkpoint and operation dispatch. `first_price_both_orders` applies the equal-time frame after each first completion and derives different resulting prices when the two candidates' prices differ.

## Source and execution premises

The replay pins the baseline compiler input closure and published Lean model, checks the exact catalogue property, and asks solc for the AST and storage layout. It checks both route call sites, the accepted prefix and deferral gate, the strict branch, ordered write operands, checkpoint and dispatch, expiry formulas, and processing-lock scope. It also checks that the five declarations have distinct full-word slots and that their direct write sites occur only in this branch. The Lean trace is generated from these AST statements and slot locations. The oracle compiler pragmas are widened in memory for source and layout extraction.

The correspondence uses the actual candidate, amount pair, validation result and block/configuration values at the named source sites. It takes successful acceptance from `_validateSettledReport` as a premise, including authentic responses to its reads, freshness, profitability, and the computed price. It also assumes ordinary Solidity execution of the pinned feed code in the feed's storage context, genuine successful route entry, and committed execution through the tail. External calls are represented by invocation events. Their internal state, operation eligibility and effects, gas, and transaction rollback are outside this model. Ordinary external calls use their own storage, and a nested feed completion hits the processing guard before any canonical write.

`checkedWrites` represents successful checked subtraction, multiplication, epoch increment and the clock guard. In the converse direction these conditions are premises for the modeled newer branch. In the forward direction they follow from a successful modeled run. Successful profitability provides the subtraction bound, and recovery's typed reads provide the product bounds. The uint48 clock guard makes the expiry cast exact and ensures the expiry addition fits uint256. For the equal-time getter, `expiry` preserves both a successful value and any arithmetic failure under the same validity window. Frame statements about arbitrary addresses concern the projected canonical-write trace. In particular the real feed can still write the candidate outcome, pending report ID and processing flag.

## Focused replay

Use Python 3.9 or later, Lean 4.28.0 and solc 0.8.35. Tool arguments can be absolute paths or commands on PATH.

```sh
python3 -IB formal/solidcore/inv28/ObservationWrites/replay.py \
  --lean /path/to/lean --solc /path/to/solc
```

Replay generates and compiles the source-bound Lean module in a temporary directory, treats Lean warnings as errors, and audits each new theorem for kernel axioms. It needs no package install, network, or Git object history.
