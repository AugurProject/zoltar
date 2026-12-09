# INV-11 · Cash follows chosen commitment

At a fixed source snapshot with cash `C` and commitment `K > 0`, the
coordinator assigns a branch `⌊C × k / K⌋` in gross parent cash, where
`k` is the sum of the exported commitments of owners who chose that
branch. The proof covers every finite prefix of successful choices,
including an empty branch. Permutations and regroupings of the same
owner choices preserve the result. Groups contribute commitment
subtotals to a single division. For example, with `C = 3`, `K = 2` and
two owners choosing with one unit each, the branch grows from 1 to 3
gross cash units.

## Production correspondence

- `SecurityPoolForkCoordinator._freeze` returns immediately for a frozen
  source. On its first successful execution it stores
  `(fork.backing, fork.commitment) = capital.freeze()`. The capital ledger's
  `freeze` runs once (it requires an unfrozen ledger), checkpoints accounting and
  returns `commitmentIndex.totals()`. The commitment field sums the active,
  current retirement and next retirement roots. This full commitment is
  `K`. It includes commitment that has yet to select a child. The
  subsequent demand synchronization changes demand and leaves the
  frozen commitment field intact.
- The coordinator gets `C` from `SecurityPoolSettlement.sealUniverse` at
  the fork's security pool timestamp. The settlement book first accrues
  through that time and reserves matured claims as applicable, then
  seals. `_collectFees` reads the first field of `ledger.totals`, which
  is the sealed book's remaining live cash. That snapshot field is named
  `demandAttoEth`. Fee collection, where authorized, debits the separate
  fee escrow. Settlement copies the snapshot cash into
  `availableForkCashAttoEth` and returns it to the coordinator. The
  coordinator's `fork.cash` stays fixed as the available cash is later
  spent.
- `choose` freezes first and selects the deterministic child for the
  source and outcome. It rejects a repeated owner. The canonical
  capital ledger delegates `exportChoice(msg.sender)`. After settling
  that owner, a live commitment index account exports the leaf's full
  commitment. REP and the remaining retirement commitment travel in
  separate fields. The child import requires a nonzero commitment and
  REP. On success the coordinator adds the exported commitment to the
  child's running total, recomputes `branch.parentCash` via the
  three-argument `Math.mulDiv`, and increments `fork.assignedCash` by
  the change. The accounting increment uses the two cumulative floors.
- Once the choice window closes, branch start uses `parentCash` to
  compute any repair shortfall. On activation the coordinator passes
  `parentCash` as `parentContributionAttoEth` and the repair proceeds
  separately to `createChildUniverse`. The latter debits the gross
  contribution from source availability and supplies gross contribution
  plus repair proceeds to the new child book. The proved field is
  `parentCash`, evaluated before that funding step.

## Lean model and assumptions

`freeze_reads_snapshot`, `refreeze_preserves_snapshot`, and
`frozen_source_share` connect the snapshot inputs to the gross amount.
`cash_follows_chosen` establishes the fold invariant and `gross_floor`
gives the two bounding inequalities for its quotient. `reordering`
proves equality for permutations of owner, outcome and commitment
records. `grouping` proves that any partition whose flattened list is a
permutation yields the same amount using the sum of group subtotals.
`same_branch_totals` also covers different group representations with
the same branch commitment total and the same frozen inputs.

The projection assumes canonical coordinator, capital, index and
settlement wiring, a fresh branch with zero choice fields, and a
consistent source-and-outcome to child mapping without aliasing between
distinct branches. It treats the post-checkpoint index root totals and
the post-seal book cash as observations of the Solidity snapshot. The
choice records are successful exports with fixed owner, outcome and
exported commitment across the compared executions, with each owner
appearing once per source. Only successful traces are compared. Order
can affect whether a call meets the deadline or other guards, and moving
the first freeze can change its inputs.

The source binding is a manual typed-source projection. It uses
natural numbers for successful checked additions and the documented
full-precision floor semantics of the pinned three-argument
`Math.mulDiv` for positive denominator and a representable quotient.
The proof assumes Solidity's checked arithmetic and rollback of failed
calls. The scope ends at gross allocation. Reachability, index and
book internals, word-level refinement of `mulDiv`, and downstream
repair funding are outside the model.

## Replay

From a Git checkout containing the pinned baseline, use Python 3.9 or later, native solc
0.8.39, Lean 4.36.0 and headless Chromium (`chromium` on PATH, or set
`CHROMIUM` to its executable). All list and arithmetic lemmas come from
the Lean distribution. Replay builds its generated source module in a
fresh directory.

```sh
python3 -IB -m unittest discover -s formal/solidcore/inv11
python3 -IB formal/solidcore/inv11/replay.py \
  --solc /path/to/solc-0.8.39 --lean /path/to/lean
```

Replay uses Chromium's HTML parser to check the whitespace-normalized
Required property of the unique live catalogue entry. Comments,
template contents and script text cannot supply the claim. Metadata and other
entries can change independently. It pins the current tracked Solidity
inputs to main `4e35331bccf864d51559617cd82986ab517b20bc` (accepting only the
branch's INV-35 test harness wrapper at its exact blob) and compiles them in
memory under the main 0.8.39 compiler profile. It checks ordered clauses within typed AST
body ranges, writes the corresponding Lean definitions in temporary
storage, and kernel-checks this package against the existing imports.
Its public theorem audit allows only `propext`.

## Focused production fixtures

```sh
bun run ensure-contract-artifacts
export PATH="$PWD/node_modules/.bin:$PATH"
bun ./tooling/testing/bun-test.mts \
  --test-name-pattern 'branch cash uses cumulative|different choices split cash|fully chosen branch activates|shortfall below the minimum' \
  solidity/ts/tests/statoblast/securityPoolForkCoordinator.test.ts
bun ./tooling/testing/bun-test.mts \
  --test-name-pattern 'a partial fill burns the unsold REP' \
  solidity/ts/tests/statoblast/securityPoolCollateralRepairAuction.test.ts
```

The coordinator harness runs the production coordinator, capital ledger
and settlement book with a controlled native fork. The cases cover an
odd cash snapshot, both owner orders, same and distinct branches,
duplicate-choice rejection, and gross cash reaching settlement without
repair proceeds. The partial-fill fixture exercises the activation
boundary with positive repair proceeds and checks child cash before and
after a separate top-up.
