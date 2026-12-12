# INV-19 · Gross and net repair auction proceeds

> **Historical.** The proof in this directory is historical evidence for the engine/adapter split at `6b9947bbfe`; main merged that split into one clone. [Current](Current/README.md) proves INV-19 on main `4e35331bcc`.

At Solidity baseline `6b9947bbfea88b1730d7bb82846cbe6b410a1cba`, let
`F` be the engine's stored filled lots, `L` its configured lot size, and
`S` the adapter's immutable original shortfall, all in raw units where
applicable. On a successful canonical close, the engine debits and the
adapter receives `G = F × L`. The fork receives `min(G, S)` and
the burn address receives `G - min(G, S)`. These two credits sum to the
engine receipt and return the adapter to its pre-receipt collateral balance.
For `S = 1`, positive gross gives the fork one unit and the burn address
`G - 1`. Zero gross gives both zero.

## Source correspondence

- `finalizeBranch` and `ensureReady` reach the same coordinator
  `_finalize`. A ready branch returns early. The origin and a branch
  without an auction have no auction proceeds. For a new branch, `_start`
  can create a single adapter with the coordinator as authority and the
  checked difference between required fork cash and assigned parent cash
  as shortfall. Canonical creation also requires a shortfall at least as
  large as the configured minimum commitment. A literal one-unit shortfall
  can reach this adapter only with a one-unit minimum.
- The adapter creates its engine with itself as controller and passes the
  same collateral token. Opening initializes the engine with the selected
  lot size. The coordinator closes the stored adapter at the deadline.
  An unopened adapter calls `finalizeUnopened`, which leaves the fresh
  clearing zero. An opened but ineligible auction passes zero capacity.
  Zero capacity and zero funded lots return zero gross, and a positive
  fill computes checked `filledLots * lotAttoEth`. Engine `finalize`
  stores that clearing, increments withdrawn collateral on the positive
  branch, and sends the gross to the adapter before returning.
- The adapter burns any checked excess over its immutable shortfall,
  caps its return value, and sends the net to the coordinator. The stored
  engine clearing remains gross. The coordinator uses the returned net
  for settlement approval, and `createChildUniverse` pulls that net from
  the coordinator and includes it with the assigned parent cash. The
  fork credit in the theorem is the incoming transfer before this onward
  pull. The burn recipient is `Constants.BURN_ADDRESS`. Its receipt is a
  balance credit to that address.
- Each positive leg uses `Collateral.send`. `SafeERC20Ops` requires
  contract code and call success, and accepts empty returndata or a
  successfully decoded true boolean. The caller also checks both raw
  balance equations using checked addition. Zero sends return before
  calling the token. If a checked operation, transfer, or later step
  reverts, the enclosing successful-close premise is unavailable and
  EVM rollback applies.

## Proof boundary

The binder pins the Solidity input bytes to the named Git tree, typechecks
with solc, and checks ordered anchors and checked arithmetic context in
the relevant AST body ranges. The projection is a manual correspondence
to those bodies. Lean reuses the tracked INV-62 arithmetic bridge to the
SolidCore checked interpreter and proves conservation from the three
successful local transfer observations. It assumes canonical deployment
wiring and distinct accounts for the engine, adapter, coordinator and
burn address. For actual token balances it assumes truthful, stable
`balanceOf` observations and no independent collateral balance changes
between the adapter's receipt and its outgoing sends. The latter frame
holds for the production WETH9 test token. For other tokens the local
delta checks establish the reported balances at the individual transfer
boundaries. REP inventory, ranking, quote freshness, authorization,
liveness, and downstream capital state are outside the proved arithmetic.

## Replay

Run from the root with native solc 0.8.35, Lean 4.36.0 and a build of [DarkFlorist/solidity-lean](https://github.com/DarkFlorist/solidity-lean)
at `e35dfa436c3855f16a9ed15d251ec5c640dd4399`. The replay builds only this proof and the
shared checked arithmetic bridge in temporary storage and audits the
exported theorems' axioms.

```sh
LEAN=/path/to/lean SOLC_035=/path/to/solc-0.8.35 SOLIDCORE=/path/to/solidity-lean \
  bash formal/solidcore/inv19/replay.sh
python3 -B formal/solidcore/inv19/test_compiled.py . /path/to/solc-0.8.35 /path/to/anvil /path/to/cast
```

The compiled test uses the real engine, adapter, and WETH9 transfers with
controlled fork and quote dependencies. Its Anvil instance lifts the
deployment size limit for the test harness, which embeds adapter creation
code. It checks literal one-unit shortfall, one-unit excess, partial fill,
no bids, stale-quote cancellation and unopened close. Every case seeds the
adapter with seven units to distinguish proceeds from existing balance.

The repository tests in `securityPoolAuctionFeeLotSizing.test.ts` and
`securityPoolCollateralRepairAuction.test.ts` exercise the coordinator's
settlement path for full, partial, cancelled and zero-fill auctions.

```sh
bun run ensure-contract-artifacts
bun ./tooling/testing/bun-test.mts \
  --test-name-pattern 'exact conservation|week-old opening quote|inventory cannot back fills nothing|partial fill burns the unsold REP' \
  solidity/ts/tests/statoblast/securityPoolAuctionFeeLotSizing.test.ts \
  solidity/ts/tests/statoblast/securityPoolCollateralRepairAuction.test.ts
```
