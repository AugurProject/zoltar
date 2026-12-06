# INV-49 committed fork funding

`Inv49.FundingHistory.literal` proves the [catalogue clause](../../../../docs/reference/invariants.html#inv-49) at `a3f6dcef0e` for the projected execution of a successful canonical `QuestionForker.forkZoltarWithOwnEscalationGame` call. Both components of the reporter key come from the authenticated question ledger. The wrapper's caller supplies the shortfall, and the threshold read for that universe feeds the pull, the reporter haircut, and the maximum passed to the native fork. The committed native fork records the same key and its receipt reports the same threshold.

For positive opening visible escrow `e` and an admission threshold `T`, the theorem gives the exact transfer list and the payer's REP decrease `max(0, T − e)`. It gives the committed triggering balance `max(e, T) − floor(T / forkBurnDivisor)`, the paid-haircut flag, and equality of the opening and committed winning-claim inventories. Every other key retains both its stored question snapshot and visible balance. The key includes the universe, so the frame also covers the same question ID in a different universe.

## Execution premises

The theorem uses `Committed` as a source-aligned projection of one successful transaction. The constructor computes its result from the live prologue, transfer, point write, native fork receipt and seal. `Checked` supplies the route observations and successful guards. Correspondence with the concrete contracts uses the following premises.

- The factory, pool, forker, question ledger, escalation game, reporter ledger and Zoltar are the canonical deployed modules. The route observations are faithful to the factory lookup, the pool's registered-ledger check, the ledger's canonical forker, the inherited-outcome and game checks, and the reporter ledger's pool authority check. The ledger's universe and question reads bind the key throughout this call.
- Opening reporter observations faithfully project the persistent question map and the earliest covering checkpoint. The two maturity passes can append only the current book's universe as owner, preserve earlier covering checkpoints, and operate at the tick of the corresponding pass. The live prologue observes a nonfinal claim with positive escrow. The fresh question snapshot is published through a point update of that book's root. The prior INV-49 proof supplies the visible-balance and claim frames for these operations.
- The selected REP token implements exact transfers and approvals with no callbacks that mutate protocol state. The payer is distinct from reporter custody and has the balance and allowance needed for a positive pull. The prologue, transfer and approval preserve theoretical supply through the native fork's pre-burn reread. External genesis REP must satisfy those token and supply premises. Both divisors are positive, and the observed threshold is positive.
- All checked Solidity operations succeed, including authorization, question and timing guards, width constraints, finality bucket and custody arithmetic, the native burn, the seal, and the wrapper's activation. The projection uses natural arithmetic for those successful operations. Burn and migration conversions debit reporter custody. With the canonical modules, those operations and activation cause no further payer debit, question snapshot write, or winning-claim write. The first seal converts remaining live custody into migration credit one for one, as in `Inv49.seal_credit`. The repeated reporter seal after activation is already sealed and has no remaining conversion. Reverts roll back the transaction and have no committed step in this model.

The replay checks the catalogue wording and source correspondence at the revision boundary, then kernel-checks the projected execution theorem. The deployment, storage projection, token behavior and success assumptions above are the boundary of the proof.

## Focused replay

```sh
LEAN=/tmp/zoltar-solidcore-run/lean-4.36.0-linux/bin/lean \
SOLC_035=/tmp/zoltar-solc-0.8.35 \
bash formal/solidcore/inv49/FundingHistory/replay.sh
```

The driver checks the literal clause in the pinned catalogue and working tree, and generates the threshold expression from the pinned Zoltar formula. It checks Solidity tree equality with the parent proof's pin, then reuses that proof's byte-checked import closure, native solc typed AST checks, and generated admission arithmetic. It compiles the new proof and examples with Lean 4.36.0 in a temporary directory outside the checkout. The examples exercise a positive shortfall, exact funding, overfunding, a same-universe neighbor, a foreign-finalized question, an unregistered ledger, and an inconsistent native supply observation. The axiom audit requires exactly the expected theorem reports and admits only `propext` and `Quot.sound`.
