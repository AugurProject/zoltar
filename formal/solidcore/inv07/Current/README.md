# INV-07 · Remaining backing after redemption

This proof follows the INV-07 finding in the coverage audit at
`686672cf6d44c7faf0a87c5d2ede0d65bf7fd1c0`. It reuses the historical helper's
residue argument and applies it to the current settlement book's cash, fee
escrow, carry, and unit writes.

For a partial burn of `b < U`, let `N` and `N'` be pre- and post-release net
scaled backing. Both denominators are positive, so
`N * (U - b) <= N' * U` proves per-unit backing does not decrease.
The difference `N' * U - N * (U - b)` is strictly below `U * S`, where
`S = 10^9`.

| Path | Payout and post-state |
| --- | --- |
| Funded active release with carry enabled | Pays `floor(b * N / (U * S))`, escrows whole raw units from the accumulated carry, and leaves the reduced carry in the book. Net backing falls by `floor(b * N / U)`, so the cross-multiplied residue is exactly `(b * N) mod U < U`. |
| Runoff or carry-disabled active release | Pays the same floor and retains the incoming carry and escrow. Net backing falls by the payout times `S`. |
| Partial frozen withdrawal | Uses the same raw floor with zero carry. The post-state uses the debited frozen cash and reduced frozen unit count. |
| Last active release | Pays all raw book cash, clears cash, units, and carry, and preserves fee escrow. A maturity reservation puts that payout and its units in the new frozen tranche. |
| Last positive frozen burn | Pays all raw frozen cash and clears the tranche's cash and units. A frozen burn of zero always pays zero, including on an empty tranche. |

The partial-release results include zero units burned. On a nonempty
active book, zero burn pays zero and preserves units and net backing.
A partial maturity reservation uses the same active release rule and
initializes frozen cash and units from the payout and reserved units.

The checker runs INV-66's typed Solidity source binding against the working
tree. The binding requires a byte match with its pinned settlement import
closure and invariant catalog at `de4776bf5475d37aee5fe609764b6f04eac959f6`.
It verifies the release branch and carry writes, the maturity reservation,
the routes in `redeem`, and the frozen cash helper and balance writes.
It extracts the scale from the linked library. The checker compiles the
arithmetic helper extracted from `Inv07Proved.lean` and the current INV-66
module, then checks the composition and audits its public theorems for Lean's
standard axioms.

The model starts at the release or withdrawal boundary after any fee
checkpoint and question materialization. It assumes successful calls,
representable operands and backed active carry, and takes the burn amount,
selected book or frozen tranche, and pre-release funding decision as inputs.
Its arithmetic uses the floor specification of Solidity's `mulDiv`.
Authentication, state reachability, fee checkpoints, funding-target and
fee-mode metadata, and external collateral transfers are outside the projection.

## Run the focused checker

Use Bash, Python 3, Git with the INV-66 pin available, Lean 4.36.0 and native
Solidity 0.8.35+commit.47b9dedd. The checker uses temporary files outside the
checkout. It needs no generated SolidCore modules or historical suite replay.

```sh
LEAN=lean SOLC_035=solc bash formal/solidcore/inv07/Current/check.sh
```

The existing Anvil fixtures can be checked separately from the repository root.

```sh
bun run ensure-contract-artifacts
PATH="$PWD/node_modules/.bin:$PATH" bun ./tooling/testing/bun-test.mts \
  --preload ./bun-test-setup.ts \
  solidity/ts/tests/statoblast/invariantMath.test.ts \
  solidity/ts/tests/statoblast/securityPoolSettlementBook.test.ts \
  solidity/ts/tests/auditSettlementBookFuzz.test.ts \
  --test-name-pattern 'a partial redemption preserves|last redemption pays|exhausted questions quote zero|partial burns of nearly exhausted|fractional redemption carries|quotes the first partial final redemption|partial redemption preserve frozen budgets|settlement book ETH accounting'
```

The selection covers raw-floor arithmetic, rounding to zero, active residual
and dust carry, frozen reservation and payout, and mixed funded/runoff/frozen
lifecycles against the eager reference model. Other fixture cases cover
separate boundaries such as pricing, fee schedules, fork routing and history,
access control, precision caps, or gas budgets.
