# INV-49 wrapper activation

Baseline `0d3cbe291c`. [The activation proof](Activation.lean) starts at the
first reporter seal of a successful canonical
`QuestionForker.forkZoltarWithOwnEscalationGame` call. It derives
`GenesisFunding.ActivationFrame` at the second reporter seal, uses the
committed reseal theorem to obtain a zero remainder, and carries the resulting
token state, genesis counters, reporter book, and migration credit through the
rest of the wrapper.

The wrapper passes one question ledger to both the admission and activation
calls. Admission keys the reporter write by that ledger's immutable universe and
question ID. Activation goes through that ledger's installed accounting pool,
re-authenticates the same ledger as the callback sender, and passes its universe
to the coordinator. The fresh-freeze branch freezes capital, seals settlement
at the native fork time converted by the coordinator, synchronizes capital
demand, and calls the same reporter. The reporter selects that universe's book,
skips maturity because the first seal set `isSealed`, and reads migration credit
at its own address in that universe. The certified credit equals the book's
live inventory, so the reseal skips the approval and token burn and emits the
freeze event. The coordinator then records backing and commitment and marks the
fork frozen. The question ledger updates its local system state if needed.

[The source binder](bind.py) verifies the pinned Solidity inputs and call order,
then traverses the solc AST from each intervening call, including modifiers and
the fee and settlement subcalls. View and pure calls use Solidity's read-only
semantics. Library writes are charged to the caller's storage. The binder
rejects unresolved mutating calls, assembly, contract creation and unbound
mutable interface dispatch on this path. It checks the coordinator's local
assignments separately to distinguish the fork record and reentrancy flag from
the universe clock. The resulting conservative storage footprints admit
arbitrary changes within their listed domains. Lean derives the frame by
reading the complementary locations. The committed admission path supplies the
first seal and the equality of live and first-seal ticks. `linkedReads` ties the
coordinator's fork-time read and the reporter's visible escrow to the same
invocation. On zero remainder, the reporter skips approval and burn and its
return preserves the coordinator clock. This clock frame and the suffix write
footprint give clock equality through wrapper return. The final theorem also
preserves the reporter’s visible balance at every key.

## Execution boundary

The theorem covers a successful call that reaches the reporter in the fresh
coordinator branch. A coordinator with an already-frozen record returns before
that call. The proof assumes successful authorization, clock registration and
readiness, and canonical installations at the observed addresses, including the
ledger's bound accounting pool, the pool's coordinator and reporter, and the
capital, Services, settlement, settlement book, commitment index and fee
streams. The mutable interface calls must dispatch to those implementations,
including in the capital and fee stream clones, and their storage contexts must
be disjoint from the protected storage. These are deployment assumptions. The
binder checks the write scope of the installed bodies under that dispatch.
Accounting amounts outside the protected projection and reachability through
the whole protocol are outside the theorem.

The initial funding, admission and first seal retain `GenesisFunding.Committed`'s
token and execution premises. A deployer-supplied genesis token must satisfy
`TokenBehavior`, including stable linked supply reads and the exact effects of
successful approvals and distinct-account transfers. The projection also
requires those external calls to preserve the linked protocol observations and
to return successfully under `SafeERC20Ops`. Repository
`GenesisReputationToken` uses the committed deployed model with its constructor
allocation, pair/word bounds and transfer/approval guards. The activation
interlude introduces no further ERC-20 behavior premise: it has no mutating
token dispatch, and zero remaining skips the reseal token calls. Map and
checkpoint representations and compiler-to-EVM refinement retain the inherited
proof boundaries.

## Scoped replay

```sh
LEAN=/tmp/zoltar-solidcore-run/lean-4.36.0-linux/bin/lean \
SOLC_035=/tmp/zoltar-solc-0.8.35 \
bash formal/solidcore/inv49/Activation/replay.sh
```

The replay compiles committed prerequisites and this package in a temporary
directory and compares the seven kernel reports with the exact checked report.
The [examples](Examples.lean) exercise a first seal converting 5 and reaching
migration credit 21, an intervening settlement write, a zero reseal, and the
converted fork timestamp and visible question read in the final world.
A changed clock at reporter return fails the zero-reseal frame.

## Lean 4.36 axiom report

`axioms.txt` is the reviewed Lean 4.36 report; `axioms-4.28.txt` keeps the Lean 4.28 report it replaces. Every root now depends on `propext, Classical.choice, Quot.sound`. Under Lean 4.28, `calls_read` and `activationFrame` depended on `propext` alone and the other five roots on `propext, Quot.sound`.

The statements are unchanged. A provenance probe compiled against the replay's own build walks the constants used by each declaration's type and value (including theorem bodies). It finds every new axiom in the Lean 4.36 core string order, which the slot comparisons and the `patch` definition use:

- `Classical.choice`: `String.instLinearOrderPackage` [Init.Data.String.Compare] → `Std.LinearOrderPackage.ofLE` → `Std.instLawfulOrderMinOfIsLinearPreorderOfLawfulOrderLeftLeaningMin` → `Classical.propDecidable`; or `String.instLawfulEqOrd` [Init.Data.String.Compare] → `Std.instOrientedOrdOfLawfulOrderOrd` → `Classical.Order.instBEq` → `Classical.propDecidable`.
- `Quot.sound` (for `calls_read` and `activationFrame`): `Std.instLawfulBEqOrdOfLawfulOrderOrdOfLawfulOrderBEq` [Init.Data.Order.LemmasExtra] → `forall_congr` → `funext` → `Quot.sound`.

The migration's only proof edit here replaces a structure-injectivity `simp` in `successfulWrapper` with `unfold` and `rw`. Neither adds an axiom, and the probe's path for that root does not pass through it.
