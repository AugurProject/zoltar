# INV-22 · Ownership through detachment

> **Historical only.** This proof covers the fee mechanism that main removed in #1923, so
> it does not describe main `4e35331bccf864d51559617cd82986ab517b20bc`. The current proof
> on main's per-lot fee accumulator is in [Current/README.md](Current/README.md).


The evidence uses production baseline `7c5ca6df326927b85d51dfdb025da728bef215b7`.
The collateral fee budget reconciles across arbitrarily interleaved credits and
claims. Each first winning claim books the bid's immediate preview to its
recorded bidder and makes that bid ineligible for every later cohort credit.
The bidder may still earn on its ordinary position or on another winning bid.

The catalog refers to two tokens. Production has one **fee** stream here,
denominated in settlement collateral (`AttoEth` in the identifiers), and one
REP **principal** budget. The proof reconciles these two token budgets and
the separate commitment accounting. For REP and commitment the detached
amounts count the gross movement at materialization. Later retirement,
takeover, withdrawal, and migration can change the live position or move REP
custody.

## Reconciliation

The same `Trace` drives the cohort and owner ledgers. A live claim derives a
`bidAward` posting from the recorded bidder and the engine's detachment
result. `posting_claim` identifies that result with the immediate preview.
An absent, losing, or removed path posts nothing. The only owner-side inputs
are ordinary-position credit, settlement, payout, and fee-preserving position
edits.

For each owner, `owner_reconciliation` proves that the ending sum of pending,
booked, and paid collateral equals its starting sum plus its ordinary
credits and the increase in that owner's cumulative cohort awards. Booking
settles ordinary pending fees before adding the award. Payout settles pending
fees, clears the booked balance, and records the disbursement against the
authorizing owner. `ledger_budget` proves that live cohort collateral fees
plus the sum of those owner balances increase only by new cohort and ordinary
credits. Historical detached fees are already represented in owner balances
and do not enter this sum again. `position_budgets` independently reconciles
gross REP principal and commitment using the same trace's remaining and
detached lots.

A stronger interpretation in which an unclaimed bid's preview can only rise
is false. The checked `pending_preview_can_fall` example uses left, own and
right weights `2, 1, 2`. Increasing the pending collateral budget from 2 to 3
moves the middle preview from `⌊6/5⌋ − ⌊4/5⌋ = 1` to
`⌊9/5⌋ − ⌊6/5⌋ = 0`. All 3 units remain accounted for after its claim. The
protected credit is the amount through the actual detachment. An earlier
preview is a quote at that earlier budget.

## Replay

From the repository root, use native solc 0.8.35, Lean 4.36.0 and the pinned
SolidCore cache required by INV-62.

```sh
python3 -IB formal/solidcore/inv22/replay.py \
  --solc /path/to/solc-0.8.35 \
  --toolchain /path/to/lean-4.36.0 \
  --solidcore /path/to/solidity-lean
```

The compiled-contract checks cover the position split, individual auction
capital, and cohort fuzz histories. From the repository root with the
lockfile dependencies installed, prepare the artifacts and run all three files.

```sh
bun run ensure-contract-artifacts
PATH="$PWD/node_modules/.bin:$PATH" bun ./tooling/testing/bun-test.mts \
  solidity/ts/tests/statoblast/securityPoolAuctionPositionSplit.test.ts \
  solidity/ts/tests/statoblast/securityPoolCapitalAuction.test.ts \
  solidity/ts/tests/auditAuctionCapitalCohortFuzz.test.ts
```

The driver checks the production tree and catalog against the baseline. It
compiles production inputs for their typed AST and checks the input blobs,
auction partition, and claim arithmetic. It uses the INV-62 AST extraction
for the position and retirement fields and imports the INV-61 and INV-62
lemma modules as dependencies. It calls no historical replay drivers or test
suites. Lean checks the new modules and reports their theorem axioms. It also checks
`Controls.lean`, which exercises a repeat claim after a checkpoint, two
winning bids for one owner, an unrelated winner with ordinary fees, repeat
payout, and the final collateral, REP, and commitment totals. The driver
uses temporary files.

## Source correspondence

- **Install and identify.** The fork coordinator installs one positive-fill
  cohort for its canonical auction adapter. The capital delegate imports an
  active index leaf for the adapter with `lots × repPerLot` principal and
  `lots × commitmentPerLot` commitment. The closed engine's bid paths and
  recorded bidders stay fixed. Its live weights are the winning-prefix
  intersections minus removed lots, including the partially filled margin.
- **Checkpoint and settle.** The public batch and bid takeover checkpoint
  before materialization. Book and stream income reaches
  `creditProportionalFees` through the capital ledger. Accepted price,
  health, demand, fee streams and index membership may vary. Each projected
  checkpoint takes the resulting increment to the cohort's index preview as
  input. Credits to other positions and unassigned collateral are outside
  that amount. The index's `_preview` and `_touch` pass the same root-first
  split to children, with the right receiving the exact complement. `claim`
  then returns and zeros the leaf's fees.
- **Remove one bid.** `materializeBid` uses `bidPosition(bidId).bidder`, even
  when a third party calls it. It settles the bidder's existing position,
  claims the cohort's index fees and passes exactly that amount through
  `claimAndRemoveFees` to `allocateAndRemoveFees`. The latter credits root
  pending, pushes before reducing weights, clears the target's owned fees,
  updates removed-lot counters and sets `feesRemoved`. A push can only add to
  a surviving bid's already booked `ownedAttoEth`. Lean uses INV-61's
  arbitrary-tree conservation and immediate preview equality. The new
  `history` theorem allows a fresh cohort credit at any point. New credit can combine with pending fees before a division. The
  theorem compares each claim with its own immediate pre-claim preview.
- **Move the position.** The delegate subtracts filled lots and calls
  `moveRepairAuctionShare` with the exact nonzero per-lot products. The index
  checks proportionality using `mulDiv` and `mulmod`. It touches, detaches,
  deducts and reinserts the same source leaf if any commitment remains.
  The bidder receives a fresh leaf when its settled slot is empty, otherwise
  the existing owned leaf receives the additions. Existing pending positions
  add the same commitment to the retained amount and retain their batch and
  requested reduction by INV-62. A new leaf starts in batch zero with no
  retirement request. The separate health policy gives a fresh leaf the
  cohort's observation and mutation epochs. A merge starts from the
  receiver's epochs, can restart distress and clear its stale penalty, and
  can end liquidation at a healthy fresh price. Those branches affect
  subsequent eligibility, which is an input to subsequent checkpoints.
- **Keep earned collateral with its owner.** The delegate adds the engine's
  return to the bidder's booked fees. The index move itself transfers only
  REP and commitment. In particular, even a direct controller move with
  uncleared index fees keeps those fees on the source leaf, including an
  emptied source. At exhausted cohort weight, no new cohort credit is
  possible, and the final winning claim drains the engine. A payout settles
  the owner's index leaf, zeros the owner's booked fees and sends that
  amount to an authorized recipient chosen by that owner. Booked, pending,
  and already paid amounts reconcile separately for each owner.
- **Allow intervening operations.** Index insertion, removal, replacement,
  retirement, takeover and cure propagate old tags before changing their
  affected membership or weights. Rotations push both pivot nodes. The
  local index lemmas show that these edits preserve previewed fees on
  existing leaf IDs. New positions start at zero and removed leaves keep
  their claimable fees. Deposits, price observations, position operations
  and payout may change the next receiver's state. Use its settled state
  at the next claim. These operations frame the fixed bidder and bid weights;
  their checkpoints are separate credit steps. Export requires all of that
  owner's bids to be claimed. Freeze and backing release preserve the
  original cohort accounting while moving custody independently. A takeover
  suffix acts on the materialized position and leaves booked fees with the
  winner. Refunds write separate settlement fields. Losers and repeat claims
  can checkpoint but have no claim-side fee transfer.

## Assumptions and proof boundary

- Canonical controller, delegate, adapter and index wiring, distinct
  position/leaf IDs, well-formed commitment index aggregates and active
  membership, and a valid closed auction bid tree. The frame from production
  operations to the projected events is audited against source. The local
  tree lemmas apply to the fee projection of these valid index states.
- Successful checked transitions only. The proof uses natural arithmetic
  within the Solidity word domains, including `uint128` engine and leaf fee
  limits, the index's depth bound, and nonzero division denominators on
  actual positive-weight splits. Execution depends on guards, token calls,
  balance bounds and available gas. A reverting suffix rolls back the
  materialization and its checkpoint along with the rest of the transaction.
- Installation starts with zero auction fee state and no detached credit.
  The history theorem also permits a partially materialized valid state.
  For a partial history, starting owner balances must represent any earlier
  detached credits. Aggregate reconciliation uses a duplicate-free list
  covering all owners touched in the trace and needs every starting balance
  included to describe the full system. Cohort and ordinary position shares
  come from the protocol's eligibility accounting as inputs. Funded
  collateral payouts assume the canonical token semantics.
- The typed checks bind selected operands and storage expressions. The
  source audit above supplies the remaining correspondence. The quantified
  results cover bookkeeping and fee ownership. Open clauses include
  refinement from arbitrary Solidity execution, global eligibility and
  funding, successful token transfer, health clocks, bytecode equivalence,
  and REP custody after the materialization move. The REP budget covers only
  gross principal because these paths accrue fees exclusively in collateral.
