# INV-49 child REP wrapper activation

Baseline `690838129c`. [The public theorem](ChildActivation.lean) composes
`CanonicalFunding.successful` with the activation in
`QuestionForker.forkZoltarWithOwnEscalationGame`. The admitted question and
activation share the ledger's immutable universe and question ID. The
theorem carries the native child REP debit, circulating and theoretical
supply reductions, fork snapshot, and reporter migration credit through
the public return. It also carries the payer's debit and allowance, the
reporter's funded balance net of the admission haircut, the haircut flag,
and the frame for claims and other questions.

The first seal credits the native admission amount plus the remaining
live inventory converted one-for-one. Activation calls the same reporter
against the same book and migration slot. The sealed book skips maturity,
and the proved equality of migration credit and live inventory makes the
second conversion zero. That branch skips both approval and token burn.
The binder reuses Activation's solc-derived footprints for the admission
and wrapper return, capital freeze, settlement seal, demand synchronization,
and the activation shell. The frame lets those calls change locations in
their footprints. The protected projection survives both the interlude and
the suffix. Live reporter maturity uses the current block's wall time
because the native universe is still unforked. The native fork writes that
same wall time. First reporter seal and settlement convert it through the
same coordinator clock and universe, and the final world retains that clock.

## Reachability and execution premises

The wrapper requires an unfixed inherited outcome. Admission authenticates
the registered ledger and its forker and requires the escalation game to
allow its own fork. The reporter requires an unsealed and unforked book
and a live positive question balance. Native admission requires
`forkTime == 0`, a deployed token, elapsed parent response and question
periods, and a nonzero threshold covered by the approved maximum.
Activation still calls accounting when the question ledger already reports
`PoolForked`. That ledger-local flag only skips the last state write.
The coordinator's separate `fork.frozen` early return is unreachable on
this canonical route. Setting that flag requires a nonzero native fork
time for the same universe. A deployed native universe never resets its
fork time, and the canonical admission path and its returns cannot set
the coordinator flag. The Lean run takes the opening implication
from the reachable deployment and derives the fresh branch using the
native admission guard.

The theorem is over a successful source projection. It retains
CanonicalFunding's factory history, canonical token implementation,
faithful map and maturity observations, checked arithmetic and funding
guards. The registry must select the factory child, whose address must
differ from the configured genesis token because Zoltar dispatches the
burn by token address. INV-64 supplies the canonical child ERC-20 pull
semantics. The native REP burn debits the reporter and decreases both
supplies. Successful call guards include the token's Zoltar authority,
valid approvals, checked subtraction and sufficient custody for each
burn. The maturity append choices and post-maturity live inventory are
observations of this invocation.

Deployment premises include a common Zoltar across the reporter and
coordinator, the reporter's clock route through the same accounting pool,
its registered and ready clock, and the canonical module implementations
and disjoint storage contexts used by Activation's footprint binder.
The model uses the one clock conversion extensionally, including its
successful width check. Full deployment reachability, the economics
of a nonzero child shortfall, the persistent data structure layouts, and
compiler-to-EVM refinement remain outside the projection.

## Replay

```sh
LEAN=/tmp/zoltar-solidcore-run/lean-4.36.0-linux/bin/lean \
SOLC_035=/tmp/zoltar-solc-0.8.35 \
bash formal/solidcore/inv49/ChildActivation/replay.sh
```

The driver compiles the necessary committed proof modules and the new
package in temporary storage and checks the exact kernel axiom report.
The positive fixture applies the public theorem to a finite pull of 3,
native burn of 10, and first-seal conversion of 4. It checks migration
credit 12, zero second conversion, both supply counters, the trigger
question, its clock, and the visible balance of a foreign question. The trigger retains 8 units and its same-universe neighbor retains 4, accounting for all 12 units of final live inventory.
