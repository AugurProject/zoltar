# Which ancestors determine an inherited fixing?

> **Historical on main `4e35331bcc`.** This runner is not ported: it requires byte-identical bodies with `7e62bf553e` for `_prepare`, `ensureReady` and `SecurityPool.inheritedFixedOutcome`. Main changed `_prepare` (`SecurityPoolForkCoordinator.sol:268-288`) and deleted the `SecurityPool` wrapper; the question forker reads the coordinator directly (`QuestionForker.sol:219-224`). The catalogue claim on main is carried by the [Catalogue checker](../Catalogue/README.md).

The INV-16 catalogue names the pool coordinator's fixed-outcome encoding test
as its primary evidence. The test queries the coordinator, expects an absent
fixing before preparing a branch, and reads that same coordinator after
preparing siblings and grandchildren. The implementation documents the
first-ancestor rule inside the update that copies the **prepared parent's**
root. The public pool getter forwards to its own coordinator; the coordinator
reads the selected branch's root and its persistent question map. Thus the
executable catalogue property follows parent links in one pool's prepared
branch tree, starting at that pool's origin. A parent's fork question comes
from Zoltar. The fixing is the first outcome proposed for that question along
this pool path. [Catalogue and primary evidence](../../../../docs/reference/invariants.html#inv-16)
[Named test](../../../../solidity/ts/tests/statoblast/fixedOutcomeEncoding.test.ts)
[Coordinator](../../../../solidity/contracts/statoblast/SecurityPoolForkCoordinator.sol)

The start of that path matters. A pool can be created with an unforked native
child as its own origin. Its fresh coordinator has an empty fixed root there.
A native child can also exist before a particular pool prepares it. In both
cases the getter returns absence from an unprepared root, independently of
earlier native generations. The protocol guide gives a new pool in a child
universe as the way to introduce a new question after the parent's admission
closes. [Question admission after a fork](../../../../docs/explanation/statoblast.html#question-admission-after-fork)
[Deep independent origin test](../../../../solidity/ts/tests/statoblast/deploymentAndOwnForkEscalation.test.ts)

## Correspondence with the native branch

The two parent relations agree on a prepared path when each selected child
has the requested native parent and full raw outcome. The native registry
stores those two fields on installation. The parent must already have forked
to install a child; the parent's fork question cannot subsequently change
under the one-fork guard. This yields the native edge's third, historical
field in the proof. A child's *current* fork question can change when that
child itself forks. [Native fork and installation](../../../../solidity/contracts/Zoltar.sol)

The following distinctions apply to successful enclosing operations:

| Coordinator operation | Source evidence for this edge |
| --- | --- |
| New native child | The pool computes the key, reads a vacant token slot and invokes `deployChild(parent, outcome)`. Zoltar checks vacancy again and stores these operands in the new native row. Both modules read the same forked parent. |
| Fresh `ensureReady(child)` | The coordinator reads the parent and raw outcome from this child's native row, checks for a deployed token and requires that preparation returns this very child. Its query of the forked parent supplies the question. |
| Explicit preparation reusing a native child | `prepareForkChild` checks the pool's capital slot and the native token's presence. The occupied-token arm skips deployment. The coordinator stores the requested parent and raw outcome. Establishing agreement on this arm requires the retained row for this child or its installation operands. |
| Already prepared child | The coordinator returns before changing the fixing or the two parent-link fields. No fresh native agreement obligation is introduced for a getter over the retained record. |

[Pool setup and public getter](../../../../solidity/contracts/statoblast/SecurityPool.sol)
[Preparation and readiness](../../../../solidity/contracts/statoblast/SecurityPoolForkCoordinator.sol)

`History` permits any native registry already present when the pool starts
and any finite interleaving of new native installations, committed coordinator
publications and unchanged frames. It records the result of the per-publication
comparison for the proof. This comparison adds no contract guard. The
`committed` induction proves that occupied native rows retain their identity
and that every published coordinator record retains its comparison. The
`publish_after_deploy` and `publish_from_native` theorems extend a matched
parent path on the first two arms. `native_read` needs agreement only along
the queried branch. Other branches can reuse previously installed native
rows without furnishing provenance for this read. `coordinator_read`
requires no native agreement, even on the queried branch.
[Lean proof](BranchAncestry.lean)

The existing coordinator theorem proves the first-fixing, later-fork, fixed
Invalid and distinct-sibling clauses on logical committed histories. Its
siblings result includes a concrete two-install logical witness. This
package connects the first-fixing read to a native path under the local
conditions above. A particular deployment's sibling observation still needs
two eligible distinct child keys and successful installation.
[Coordinator proof](../SourceLineage/README.md)
[Native sibling evidence](../NativePrepare/README.md)

## Remaining premises

The source projection assumes authenticated pool, coordinator and native
calls, valid parent setup, successful map operations in source order, and
ordinary logical mapping and rollback semantics. The origin owns a capital
ledger; a fresh child requires a vacant capital slot. A prepared source
parent was frozen after its clock became ready. Physical storage layout and
bytecode-to-transition refinement remain separate proof obligations.
An unconditional identification of every explicit occupied-key request with
the native installation is not derived by either public guard. The fact
that native installations use a deterministic child key alone does not
settle the full-operand identity of a later request. The queried path's
existing records suffice to check that condition.

## Replay

From the repository root, use Lean 4.36.0 and native solc 0.8.35.

```sh
python3 -IB formal/solidcore/inv16/BranchAncestry/replay.py \
  --lean /path/to/lean --solc /path/to/solc
```

Replay compiles the Solidity sources at
`de6c1cb656cc47170132344b0bd4736ee5db6f91`, checks that the compiler-selected
ancestry operations retain their reviewed bodies, and rebuilds the inherited
logical proofs and the public results in a temporary directory.
