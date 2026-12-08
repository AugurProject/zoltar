# INV-10 matched-principal timing on a winning claim

Baseline `e7bc73a447afe4be33589ea130c8313536ff07eb`.

`recorded_claim_pair` starts with one post-checkpoint state and one recorded positive winning bid. Both claim iterations consume the same finalized fill, per-lot capital, fee bid and cohort. The bidder-alone state clears just the recorded bidder's receiving pointer and keeps the target and other claim inputs. The actual iteration settles and credits the live slot of that same bidder, even when a third party calls materialization. `history_at_checkpoint` links the cohort read to its installation, sealing, operating reports and detach. `matched_claim_reads` applies CommittedClaim's `fresh_distress_same_winner`, which uses `Comparison.same_bid_no_faster`, and transports it through ClaimSettlement's public writes and owner/index readbacks.

A latest-healthy receiver that crosses into distress on credit opens at the claim timestamp and reads zero elapsed time and zero paid penalty. The bidder-alone leaf inherits the cohort's first applicable adverse observation, with an auction start no later than the claim and zero paid penalty. With the credited state framed, both elapsed reads are evaluated at a common timestamp on or after the claim. The capped elapsed numerators order the fractions of the same one-hour duration. The vested amounts are ordered when evaluated at a common principal and zero paid penalty. `fresh_read_reward` links the opening read and hour boundary to the exact vested-minus-paid budget used in takeover.

Absolute REP budgets can differ with principal. The fixture uses a partial fill of one out of two requested lots. The same canonical closing quote of 1.01 × PRICE_PRECISION and 1% uncertainty yield a conservative auction price of ceil(101 × PRICE_PRECISION / 99) and a liquidation price of PRICE_PRECISION at seal. With a 20,000 BPS multiplier and 1,000 commitment per lot, the collateral floor rounds to 2,042 REP per lot on the two-unit grid. The cohort is healthy at seal (1,000,100) and first enters distress on the accepted report at 1,000,250. The merged leaf enters distress at claim time (1,000,300). At 1,000,600, the merged and standalone leaves have 300 and 350 seconds elapsed. With their own credited principals (6,442 and 2,042) and assuming cure preserves those principals, the respective budgets are 536 and 198. The actual transfer also depends on the takeover sizing path. Cash, fee distributions and final rewards are outside the timing comparison.

`healthy_claim_read` covers the fresh-price healthy clear and zero observation/start/elapsed read. The penalty mapping is independently keyed by timestamp. `same_price_relapse_read` follows the credited pointer through a later represented checkpoint and separates the first relapse's observation and wall-clock start from the earlier occurrence of the very same price. The healthy winning claim fixture starts with a receiver distressed since seal. At claim time it reads 200 seconds elapsed, then credit at the fresh liquidation price of PRICE_PRECISION clears the observation, elapsed time, and reward budget. The relapse fixture accepts recovery at 1,000,410 and then revisits the adverse claim price at 1,000,420. The read at 1,000,450 reports observation 4 and 30 seconds elapsed. The restart on expiry affects the displayed start, while compensation uses the auction start.

## Execution premises

- The source bridge starts after the accounting checkpoint. It takes successful and correctly bound ledger, delegate, adapter and index calls, sealed imports, an unexported bidder, and enough unclaimed count, fee ownership and funded lots. Bid prefix and clearing are recorded inputs. The projection preserves principal, commitment, and position identity through settlement as represented by ClaimSettlement. The live receiver must be distinct from the cohort. Fees, retirement accounting, and checked arithmetic and casts must satisfy the source guards.
- The cohort trace takes a represented ordered tree, unique IDs, successful detach and equality with the touched storage projection, including the cohort ID, threshold, and clock fields. The receiver comes from the actual indexed slot after settlement. Its latest accepted healthy tag is represented by `AcceptedReceiver`. The branch uses the receiver's actual pre-credit capital and threshold, assumes the post-credit threshold is below the index price, and proves the observation change. The report times and display restart must be through the checkpoint. The standalone allocation uses an unused monotone ID with a default penalty entry.
- Future same-observation reads frame the owner, index, report and penalty state while advancing wall-clock time. For a later relapse, the theorem instead takes the accepted recovery and adverse suffix with a represented later checkpoint, the same committed owner pointer, and the resulting live leaf. The recovery, first relapse, and adverse suffix are successive acceptances from the claim report. Their timestamps are ordered from the claim through the read checkpoint. The credited leaf’s mutation epoch must be at most the accepted recovery epoch (the claim report’s epoch plus one). The retained merge floor bound and the absence of intervening balance or penalty changes as specified by that projection are substantive premises. Deterministic negative checks reject a pre-claim framed read, reversed report timestamps, and a relapse later than the read checkpoint.
- Takeover reads the observation, elapsed time and paid record before cure, then reads the principal after cure. Applying the budget result to that call requires matching those sampled reads and reaching the reward calculation. The post-cure principal and subsequent reward-sizing inputs come from the execution. The fixtures discharge the stated projection guards with positive positions and a positive cleared lot. Full EVM reachability, including external token and fee effects, is outside the proof.

## Scoped replay

```sh
python3 -IB formal/solidcore/inv10/ClaimComparison/replay.py \
  --lean /tmp/zoltar-solidcore-run/lean-4.36.0-linux/bin/lean \
  --solc /tmp/zoltar-solc-0.8.35
```

Replay pins the inherited proof inputs and Solidity sources. It checks the oracle rounding formulas in compiled AST bodies and pins the feed source that supplies the canonical closing quote. It also checks ordered clauses in compiled AST bodies for bid admission and clearing readback, cohort installation, selected receiver and threshold, liquidation reads and the takeover budget. The upstream coordinator install call is checked in its pinned source because its import graph includes an exact Solidity 0.8.28 pragma. The source correspondence is manual. Lean rebuilds only the imported projection and these modules, treats warnings as errors, and audits the exact axiom set of each named theorem and fixture.

## Lean 4.36 axiom delta

Under Lean 4.36 two reports lose `Quot.sound`; `replay.py` pins exactly the smaller sets.

| Theorem | Lean 4.28 | Lean 4.36 |
|---|---|---|
| `Inv10.ClaimComparison.alone_run` | `propext, Quot.sound` | `propext` |
| `Inv10.ClaimComparison.recorded_claim_pair` | `propext, Quot.sound` | `propext` |

Both statements are unchanged. `recorded_claim_pair` reaches `Quot.sound` only through `Inv10.ClaimSettlement.recorded_winning_write`, whose Lean 4.36 set loses the same axiom (see the ClaimSettlement README). The proof of `alone_run` is unchanged, so its smaller set comes from the Lean 4.36 and pinned SolidCore declarations its `simp` calls use. The migration rewrote only the proof of `readAt_elapsed`, which neither theorem uses, and its set is unchanged. Every other theorem and fixture keeps its exact Lean 4.28 set.
