# INV-09 retained eligibility at request return

At one conservative price, a healthy owner requests a positive target below
its current commitment. The ledger may serve the request in the same call.
[RequestOwner.lean](RequestOwner.lean) proves that the ending mixed eligibility
plus the requested reduction equals the opening mixed eligibility. It locates
the selected physical node in the final cohort and executes the eligibility
cursor on that leaf. The returned word is the requested target. For immediate
Ready service, the full healthy commitment after the same call covers the
demand passed into its preview.

[Dispatch.lean](Dispatch.lean) follows the ID and timestamp guards on the
ledger, then the index's NotRetiring and Ready tests. The proof uses the
promotion cut for a blocked preview. Only the Ready case needs a detach and
service suffix. The existing ReadyExecution proofs also cover standalone
service and full exits.

[Cohorts.lean](Cohorts.lean) derives the root read made after the index
increments nextBatch. Starting at a newly initialized clone, every position
batch, the current selector and the local batch saved across split reinsertion
are at most nextBatch. Every root above nextBatch stays zero. The proof allows
an imported child to move nextBatch forward. It accounts for every root
assignment made by insertion, detachment, and attachment during repair.
When the current root is empty, the effective promotion reads the old next
root into current and reads an empty root at the successor. This also covers
an empty current tree whose stored batch selector is nonzero.

## Replay

From the repository root with native solc 0.8.39 and Lean 4.36.0 on disk:

```sh
python3 -IB formal/solidcore/inv09/RequestOwner/replay.py \
  --solc /path/to/solc-0.8.39 --lean /path/to/lean-4.36.0/bin/lean
```

Replay compares the Solidity inputs to main
`4e35331bccf864d51559617cd82986ab517b20bc`, checks the fresh-clone start (main's
`SecurityPool._createCapital` creates the index clone and the ledger's one-time
`initialize` calls the `onlyCapitalLedger` index initializer, which requires
`nextBatch == 0` and sets it to 1), checks the cohort selector and
tree-helper operands against the solc AST, rebuilds the parent ReadyExecution
proofs and the request-return imports in scratch, and checks the five exact
transitive axiom reports.

## Execution correspondence still required

The input cut starts after settlement and any cure. The earlier
RetirementAccounting proof relates the healthy cure branch to this cut. To
apply the new theorem to deployed Solidity, identify the owner and canonical
index, link its storage reads and writes to the cohort history, and supply the
represented tree and writer-key history at those same cuts. Specifically,
the tree edit arguments describe the active detach and queued insertion on
request, the fee/health-only touch on a blocked preview, and the ordered
suffix of a Ready execution. The caller must link the actual preview's fee
checkpoint, price, demand and prefix reads to that invocation. Solidity word
decoding supplies the target's uint256 bound. The repository has no general
theorem constructing these witnesses from a successful compiled ledger call.

## Lean 4.36 axiom delta

Under Lean 4.36 one report gains `Classical.choice`; [axioms.txt](axioms.txt) pins exactly this delta.

| Theorem | Lean 4.28 | Lean 4.36 |
|---|---|---|
| `Inv09.RequestOwner.contributes.cursor` | `propext, Quot.sound` | `propext, Classical.choice, Quot.sound` |

The axiom enters through Lean core: `contributes.cursor` → `Nat.instLawfulEqOrd` → `Nat.instTransOrd` (`Init.Data.Order.Ord`) → `Classical.choice`. The chain was reproduced by compiling a provenance probe that walks the constants used by each declaration's type and value (including theorem bodies) to the axiom. The migration's tactic edits are axiom-free, and the statements are unchanged.
