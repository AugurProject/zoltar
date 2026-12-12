# INV-49 child activation opening state

[OpeningState.lean](OpeningState.lean) proves that a constructed canonical
coordinator's `forks[u].frozen` implies a nonzero timestamp for `u` in
its immutable Zoltar. The proof starts with construction and proceeds in
source write order. `successfulWrapperFromHistory` supplies the implication
to `ChildActivation.successfulWrapper`. Its opening premises are a reachable
history, a constructed coordinator, the zero read of the native admission
guard, and a deployment registry read equal to the journal's token address
at the admitted child's ledger key. The existing registry premise joins that
read to the funding registry at the same key. The accounting and call
observations remain explicit. `openingToken` derives that the address in the journal is the
funded child's nonzero installation target. The zero timestamp forces the fresh
coordinator branch.

## Storage writers at 2ab8fc01d4

[bind.py](bind.py) byte-pins the Solidity tree and reuses ChildActivation's
native-solc AST checks. It inventories whole-record assignments, field
assignments, storage aliases, and calls receiving those aliases in the two
storage owners. The binder also checks the same-key freeze read and flag
write, the token and time getters, and the reporter's use of the admission key.
The journal records the actual token address from construction or successful
creation, with zero denoting a vacant slot. The proof uses the following effects.

| Source | Effect on the projection |
| --- | --- |
| `Zoltar.constructor` | Installs the nonzero genesis token with timestamp zero. Other universe slots are empty. |
| `SecurityPoolForkCoordinator.constructor` | Binds the pool and Zoltar and registers the origin clock. The frozen mapping has its default false values, even if Zoltar already has forked universes. |
| `Zoltar.forkUniverse` | Checks the zero sentinel and a present REP token, then stores the block timestamp for the same key. The constructor gives genesis its token. For other keys, `getEarliestForkTime` checks token presence. Reads between the guard and store use canonical local or static calls. The burn occurs after the store. |
| `Zoltar.deployChild` | Writes the sole runtime whole-universe replacement. The parent must have forked and the destination token slot must be empty. Child ID computation, canonical REP creation and initialization do not reenter Zoltar between that test and the replacement. Successful creation installs a nonzero token and timestamp zero. |
| `Zoltar.splitMigrationRep`, including `prepareAndSplitMigrationRep`, and `SecurityPool.prepareForkChild` | Test the destination's token slot. First use takes the deployment path. An installed destination skips deployment, including a destination that has itself forked. Later mint or pool setup does not touch its native timestamp. A direct repeat of `deployChild` fails its empty-slot guard. |
| `SecurityPoolForkCoordinator._freeze` | Reuse returns immediately. A fresh call takes `forks[u]`, reads `zoltar.getForkTime(u)`, checks it is nonzero and uses that timestamp for settlement. The only assignment to the flag follows the capital freeze, settlement seal, demand synchronization, reporter freeze and snapshot reads. |

The direct callers of `_freeze` are `freeze`, `choose`, `prepareBranch`,
`prepareSourceMigration`, `startBranch`, `ensureReady` and
`recoverUnchosenCash`. In `ensureReady` the freeze key is the recorded
parent, and the proof uses that same key for the timestamp read and flag
write. Recovery, migration-preparation, branch and clock updates preserve
the frozen field. The inventory includes storage aliases passed to private
helpers. The source getter returns the timestamp from the universe record
at the supplied key.

`nativePersistence` first proves that nonzero timestamps always have a
nonzero token address, and that their exact value persists. The empty-token guard
therefore rules out a timestamp reset even if a derived ID collides with an
occupied slot. This covers collisions with every occupied destination ID. A timestamp of zero,
if supplied by the execution, makes no persistence claim. The second
induction uses persistence across the effects between the read and flag
write and preserves the invariant for other keys. Journal sequencing threads
the actual intermediate projection. A reverted frame restores its opening
projection, including effects of successful descendants, while effects
before a caught revert remain available to the caller. A flag that was
tentatively written before a later failed guard cannot establish a committed
opening flag.

## Remaining correspondence facts

The theorem applies to a source-projected chronological journal. For a
concrete deployment, the selected pool must really use the constructed
canonical coordinator and the coordinator's immutable Zoltar must be the
canonical Zoltar used by the reporter and the admitted child. The constructor
and setup source bind these roles, including the coordinator deployer's
creation code. Authenticating deployed addresses and bytecode remains a
deployment obligation. A concrete trace must supply the ordered writes and rollback
boundaries with faithful storage keys, call targets and observations. Effects
from nested calls on the selected instances belong in that order. Other
operations project to a frame only when they leave the tracked locations
alone. The journal abstracts other guards that determine whether execution
reaches each effect. Its child-ID parameter is instantiated by the native
hash/truncation rule when projecting a concrete trace. The projection may use any
collision behavior. The concrete trace supplies the constructor's genesis token
address and each successful child creation target. These address observations
and the equality between the opening journal read and the funding registry read
are explicit correspondence inputs.

The wrapper uses the ledger's authenticated universe key, the observed
opening native guard, and the existing ChildActivation funding, clock and
call-return facts. Applying the theorem to a specific chain still requires
its deployment history and a faithful trace projection. A trace extractor
and compiler-to-EVM refinement are outside this source projection.

## Focused replay

```sh
LEAN=/tmp/zoltar-solidcore-run/lean-4.36.0-linux/bin/lean \
SOLC_035=/tmp/zoltar-solc-0.8.35 \
bash formal/solidcore/inv49/OpeningState/replay.sh
```

Replay checks the exact kernel axiom reports and applies the composed public
theorem to ChildActivation's positive accounting fixture using a constructed
opening. The funding and opening fixtures share the first split's route, derived
key, and creation target. The freeze continuation starts at that same opening.
Lean controls reject the public opening join for a vacant child and for a child
whose only installation was rolled back. Further fixtures cover split and pool
reuse after the child has forked, another child's first deployment between the
freeze read and write, a repeated freeze, and a reverted enclosing frame.

The foreign-read control starts with universe 0 forked and quantifies over
every journal continuation from the opening. None can end with universe 1
frozen at timestamp zero. Replay audits this theorem and compiles a temporary
mutation that allows the freeze guard to read any key. It checks that Lean
rejects the proof at the inference that needs the freeze key's timestamp.

## Lean 4.36 axiom report

`axioms.txt` is the reviewed Lean 4.36 report; `axioms-4.28.txt` keeps the Lean 4.28 report it replaces. Only `Inv49.OpeningState.publicRunFromHistory` changes, from `propext` to `propext, Classical.choice, Quot.sound`.

`OpeningState.lean` is unchanged, so the statement and proof are the same. A provenance probe compiled against the replay's own build walks the constants that `#print axioms` visits (each declaration's type and value, including theorem bodies, and each inductive's constructors). It finds both new axioms through the constructor `Inv49.ChildActivation.PublicRun.mk` and the inductive `Inv49.ChildActivation.Calls`. Its constructor `Calls.next` mentions `Inv49.ChildActivation.patch`, which uses the Lean 4.36 core string order:

- `Classical.choice`: `String.instLinearOrderPackage` [Init.Data.String.Compare] → `Std.LinearOrderPackage.ofLE` → `Classical.propDecidable`.
- `Quot.sound`: `Std.instLawfulBEqOrdOfLawfulOrderOrdOfLawfulOrderBEq` [Init.Data.Order.LemmasExtra] → `forall_congr` → `funext`.
