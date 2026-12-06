# INV-61 · Checkpoint and claim frames

Baseline `0074213168624d703af58bceadf2f2a096f6149b`. The [catalogue](../../../../docs/reference/invariants.html#inv-61) compares individual winning-bid amounts for a fixed award credited to the aggregate position. It requires each amount to match the pre-claim preview and starts a new comparison at later accrual.

- `accounting_accrues` derives the effective cohort increment from its index leaf before and after the checkpoint. The modeled sequence follows the source: optional stale-price stop, holding-fee checkpoint, then one allocation of the combined purchase and resolution vesting returns. The fee allocator adds to existing index tags without changing their weights or moving positions. Both the floor share and exact right remainder are monotone in the combined pending balance. Consequently each allocation is monotone at the cohort leaf, including when a new tag changes how old and new fees round together. Zero effective increment gives equality of the projected auction states and permits the checkpoint inside the fixed comparison. Nonzero earnings elsewhere are compatible with that equality.
- `fixed_claim` and `two_orders` link the public `earnedAttoEth` field at the opening snapshot and immediately before removal to the same per-bid credit across successful schedules. INV61 ClaimOrder supplies order independence. INV22 Delivery connects the booked amount to the recorded bidder, the fee removal return and tree, and the cleared aggregate index balance. The checked booking bound follows from successful ordinary settlement and award writes.
- `surviving_credit` proves that removal keeps every other bid's existing preview and live lots. `later_claim` proves that a checkpoint with a positive effective increment starts a new comparison on the detach remainder and that a subsequent winner differs from the removed bid. A subsequent winning step supplies positive remaining weight. A claimed bid's public fee field is zero.
- `fixture` starts with two unit-lot winners and an award of 5 split into 2 and 3. A checkpoint credits 4 to another index leaf before the first removal. After removal, 17 units at a shared index branch send 5 to the smaller cohort, taking the surviving bid's preview and removal amount to 8.

The public field denotes the total outstanding per-bid auction fee balance at the snapshot. If there are old pending or owned fees, the theorem compares that same starting state in both orders. Integer division on combined balances can differ from applying each award in isolation. A pre-transaction public preview belongs to the same comparison when the intervening checkpoint has zero effective cohort credit. Later positive allocation can change the quote. Eligibility is determined by the surviving lots after materialization, and later fees are allocated to those surviving lots.

## Source and model boundary

The replay pins the catalogue and Solidity sources. It checks ordered anchors in solc AST-selected function bodies for the public view, accounting callbacks, vesting returns, proportional allocation, and tag additions. It compiles the published Delivery and ClaimOrder projections at the pinned baseline. The index model takes successful tag writes and their destinations as local observations. Global earnings, branch eligibility and root budgets are supplied by the canonical calls. The proof derives effective leaf increments from the resulting tag model, including rounding through ancestors.

Successful materialization uses Delivery's canonical installed cohort, valid index forest with unique leaf IDs, fixed bid routing, matching fill and removal flags, and checked fee operations. The claim relation covers batch slots and the materialization part of a successful takeover. Index settlement, touch, detach and reinsertion must realize Delivery's evaluated-leaf correspondence, including clearing the cohort credit and preserving other leaf entitlements. Subsequent checkpoint observations use the actual post-removal forest, including changed cohort weight. A successful takeover suffix or other intervening operation is eligible for the comparison when it preserves the projected fee state or is represented by the modeled frames. The proof is at these committed state boundaries. It does not derive reachability, external call success, Solidity-to-Lean refinement, or the full takeover suffix from bytecode.

## Replay

From the repository root, with native Lean 4.36.0 and solc 0.8.35:

```sh
python3 -IB formal/solidcore/inv61/Checkpoint/replay.py \
  --lean /path/to/lean --solc /path/to/solc-0.8.35
```

The driver uses temporary files, checks the proof with warnings as errors, and audits the results for axioms. The compiler input adjusts exact 0.8.28 pragmas in imported OpenOracle sources for AST extraction. The production files are byte-pinned before adjustment and the checked function bodies are unmodified. No historical suites are invoked.
