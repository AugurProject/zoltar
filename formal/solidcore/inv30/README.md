# INV-30 · Growth-proof withdrawal floor

> A secondary accepted growth proof can constrain the sponsoring owner’s withdrawals during that accepted epoch. The owner’s minimum price reflects the higher applicable price. A later accepted epoch invalidates the earlier overlay.

The package checks this catalogue claim against the current tree. The ten Solidity files in `sources.sha256` were audited at main `4e35331bccf864d51559617cd82986ab517b20bc`. The checker reads those files and the INV-30 entry directly from the working tree. Changes elsewhere in the catalogue, including status and evidence metadata, do not invalidate the claim check.

## Source correspondence

- `SharedPoolPriceFeed._completeReport` records the report outcome before running operations. `reportAuthorization` looks up the supplied report ID in both the feed candidate map and the settled oracle game. It requires an escrow, accepted outcome, an allowed base fee, a fresh observation and enough final collateral for the requested exposure. Lean's `eligible` models those checks. `reportFloor` converts the settled ratio with a floor at 10¹⁸ precision, then applies the conservative uncertainty adjustment with a ceiling. The returned epoch is the feed's current canonical epoch. An accepted growth report may come from an earlier observation, as in the main compiled fixture.
- `SecurityPoolCapitalLedger.setCommitmentWithReport` reaches `SecurityPoolCapitalLifecycleDelegate.authorize` on the nondecreasing commitment branch. The report's live exposure check uses the greater of current demand and post-growth total commitment. The ledger requires the returned epoch to equal its cached accepted epoch. `growth_binds_report_and_epoch` derives the accepted outcome, epoch equality and exact slot update from the successful transition.
- The effective owner in a direct call is its caller. In an authenticated batch, the feed supplies the batch candidate's stored sponsor to the canonical ledger. `executeReportOperation` sets `reportOwner` for the ledger's self-call, which `_capitalOwner` resolves to the sponsor. The operation calldata independently selects the growth proof report ID. Lean represents these IDs separately because `reportAuthorization` has no caller-to-sponsor equality check. The settlement caller supplies neither the effective owner nor the report price.
- The owner slot saves the greater of the pre-write applicable owner price and the report price. `installed_price` and `sponsor_withdrawal` derive that same maximum at read time. This preserves a higher existing floor in the current epoch and uses the canonical price as the baseline when the prior slot has a different epoch. `other_owner` proves that unrelated owner prices are unchanged by this write.
- `withdrawPrincipal` spends free REP first. On the pledged branch, `_requiredRep` reads `ownerConservativePrice(_capitalOwner())` and `requiredRepOf` rounds up at each of its three conversions. `floor_can_constrain` constructs a successful projected growth from 50 to 100 ETH of commitment. The secondary report is accepted, has an earlier observation than the canonical report, and remains eligible for post-growth exposure. The witness uses 1% uncertainty, above the combined protocol and reporter fees. Raw prices of 0.99 and 1.98 give conservative prices of 1 and 2. Growth installs the latter quote in the current epoch. At a security multiplier of 10,500 BPS and a health target of 10,000 BPS, the 230 REP position meets the growth requirement of 210 REP. A 50 REP pledged withdrawal would leave 180 REP, which passes the canonical-price guard at 105 REP and fails the growth-floor guard at 210 REP. Both guards use the same commitment and withdrawal amount. Other withdrawal guards still apply.
- `equal_time_preserves_epoch` proves that acceptance at the canonical observation timestamp skips the checkpoint, retaining the feed epoch and the ledger state, including the cached epoch.
- `equal_time_batch_growth_preserves_floor` composes that checkpoint result with successful growth in the authenticated sponsor's batch. The operation retains the ledger epoch and stores the maximum of the sponsor's prior applicable price and the selected report price. The slot is active in that epoch and the sponsor's applicable price can stay the same or rise.
- A strictly newer accepted observation increments the feed epoch, and the feed calls its universe's capital ledger `acceptPrice` with that epoch (the ledger admits only the canonical feed). The lifecycle delegate stores the passed epoch as `acceptedPriceEpoch` and writes the new conservative price. The saved slot persists, but the equality check on read makes it inapplicable. `successful_growth_expires` composes a successful growth write with this checkpoint. `later_epoch_ignores_saved_floor` covers any current epoch strictly above a saved slot's epoch. A later growth call can write a new floor.

## Proof boundary

The Lean transition system is a manually audited projection of the hash-bound sources. The checker establishes source identity and checks theorems in the Lean kernel. Compiled-contract fixtures independently exercise the Solidity paths. The correspondence does not include translation to Lean from Solidity or EVM bytecode.

The projection assumes the canonical feed, ledger, delegate and oracle wiring for one universe, immutable settled-game amounts and report time, and EVM rollback of failed operations. `grow` models the floor update conditional on the rest of the operation committing, including ledger open/fresh, retirement, health and index checks. `complete` takes the observed acceptance decision as input and models a committed canonical checkpoint when its timestamp is strictly newer. The sources establish strict timestamp ordering for checkpoints and a checked increment for the epoch. Natural-number arithmetic represents successful checked Solidity operations, with valid divisors, valid uncertainty, in-range word values, no checked overflow, and `old ≤ total`. Addresses and report IDs are equality keys. The proof makes no claims about liveness, fee or gas adequacy, free-only withdrawals, or whether the other withdrawal guards permit a particular transfer.

## Reproduce

From the repository root, use Python 3 and Lean 4.36.0. Replace `/path/to/lean` with the Lean executable.

```sh
python3 -IB formal/solidcore/inv30/check.py --lean /path/to/lean
python3 -IB -m unittest discover -s formal/solidcore/inv30 -v
```

All thirteen named theorems are audited. The only permitted dependencies are Lean's `propext` and `Quot.sound`. The checker rejects missing or duplicate theorem reports and all other axioms, including `sorryAx`.

With the repository dependencies present, run the focused compiled-contract fixtures against current artifacts.

```sh
bun run ensure-contract-artifacts
bun ./tooling/testing/bun-test.mts \
  --test-name-pattern 'growth proof keeps|only a feed-accepted report|equal-time rival settlements|ordered sponsor withdrawals|pending request is locked|a funded report prices growth only' \
  solidity/ts/tests/statoblast/{securityPoolSharedFeed,sharedPriceFeedBaseFeeDeferral,securityPoolReportOperations,securityPoolCapitalSetCommitment}.test.ts
```

The main fixture observes the higher floor and matching epoch, tests the pledged-withdrawal restriction, then advances the canonical epoch and succeeds with the previously rejected amount. The companion fixtures cover feed acceptance before authorization, sponsor identity on settlement by another caller, equal-time operation eligibility, and the funded commitment entrypoint's retirement and reduction guards.
