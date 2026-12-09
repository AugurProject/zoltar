# INV-15 catalogue clauses on main

This file maps each clause of the INV-15 catalogue entry at main
`4e35331bccf864d51559617cd82986ab517b20bc` to the source, to the old and new Lean
statements, and to witnesses for every old statement that is false on main. A changed
helper theorem counts as evidence for a clause only where this file says so.

## Catalogue text

`docs/reference/invariants.html:1849-1853` at `4e35331bcc`, verbatim:

> Logical and native time conversions are mutual inverses on the running segment at or
> after the anchors, within the timestamp domain. All native times in a preparation
> plateau map to the same logical instant. A claim involving elapsed reporting time must
> use the correct clock.

The text is unchanged from the revision of the previous proof. Only the evidence link
changed.

## Source pointers (main)

All lines are in `solidity/contracts/statoblast/SecurityPoolForkCoordinator.sol` unless
another file is named.

| Source | Behaviour |
| --- | --- |
| `_securityPoolTimeAt` `:190-199` | `anchor + (running && wall > effAnchor ? wall - effAnchor : 0)`, reverting above uint48 |
| `_effectiveWallAnchor` `:200-202` | `wallAnchor - 1` for a ready non-origin clock, otherwise `wallAnchor` |
| `securityPoolTimeForNative` `:208-210` | the plain forward conversion |
| `nativeTimeForSecurityPoolTime` `:211-217` | `effAnchor + t - anchor`, requiring `t ≥ anchor` and a uint48 result |
| `_forkAwareTimeAt` `:183-187`, `securityPoolTime` `:175`, `forkSecurityPoolTime` `:203` | a ready child's wall is first clamped to at least `wallAnchor` |
| `_prepare` `:268-276`, `_finalize` `:363-376` | preparation writes the provisional anchor with `ready = false`; activation writes `wallAnchor = block.timestamp` (`:372`) and then `ready = true` (`:375`) |
| `EscalationGameDepositDelegate.resumeFromFork` `:165-177` | resume stamp `nativeTimeForSecurityPoolTime(u, anchor)` |
| `EscalationGameCalculations.totalCostAttoRep` `:87`, `getFinalQuestionResolution` `:115`, `_isFinalOnSecurityPoolClock` `:128`, `_fixedQuestionDeadline` `:55` | consumers of elapsed reporting time |

`check.py` checks these bodies statement by statement against the Lean definitions.

## Clause 1: mutual inverses on the running segment

**Old statements.** `nativeRoundTrip`: for `wallAnchor ≤ wall`, the round trip returns
`wall`. `logicalRoundTrip`: for `anchor ≤ t`, the round trip returns `t`. Both used the
stored `wallAnchor`.

**New statements.** The same two compositions, using `effAnchor` and the premise
`anchorOk`. `nativeRoundTrip` holds for every `wall ≥ effAnchor`, and `logicalRoundTrip`
for every `t ≥ anchor`, whenever the results fit uint48.

**Coverage.** Proved for both readings of "the anchors". If the anchors are the stored
pair `(anchor, wallAnchor)`, every native time at or after `wallAnchor` lies in the
proved domain, because `effAnchor ≤ wallAnchor`, and every logical time at or after
`anchor` is covered. If the anchors are the coordinator's effective pair, the domains
match exactly.

What changed is the pairing of segments, not the inverse property. The stored wall
anchor maps to `anchor + 1`, and `anchor` maps back to `wallAnchor - 1`. Under the stored
reading, the native segment `[wallAnchor, ∞)` is in bijection with `[anchor + 1, ∞)`
rather than `[anchor, ∞)`. The clause does not say which logical time the native anchor
maps to, so this one-second offset neither satisfies nor contradicts any stated clause.
It is main's documented convention: activation is the branch's first second.

**Premise outside Lean.** `anchorOk`: a ready child never has `wallAnchor = 0`.
`_finalize` writes `block.timestamp` before setting `ready`, and the origin uses no
subtraction. The Lean proofs take this as a hypothesis. It holds whenever
`block.timestamp > 0`.

**Old pairing refuted (`Witnesses.lean`).** At activation 250, the stored wall anchor
maps to `anchor + 1`: `child.publicForward 250 = some 91`. The round trip from 0 returns
249, not the stored anchor 250.

**Main bytecode.** `fixedOutcomeEncoding.test.ts` "repeated forks retain the original
outcome" checks offsets `-2, -1, 0, 1, 75, 40 days` around a real activation. For each
offset `o`, the forward conversion is `anchor + max(0, o + 1)` and the inverse is
`wall - 1 + max(0, o + 1)`. All three cases pass on main.

## Clause 2: the preparation plateau maps to one instant

**Old and new statements.** `preparationPlateau` is unchanged: an unready, registered,
non-origin clock maps every wall to `anchor`. `plateauExact` now characterizes the
plateau of any clock as `¬running ∨ wall ≤ effAnchor`.

**Coverage.** Proved for the plain conversion (`securityPoolTimeForNative`) during
preparation. After activation, the walls up to `activation - 1` still map to `anchor`,
by `plateauExact`.

The fork-aware reads (`securityPoolTime`, `forkSecurityPoolTime`) clamp a ready child's
earlier walls to the activation second. The new `forkAwarePlateau` proves that they all
read the single instant `anchor + 1`. The clause therefore holds for each conversion,
but the two conversions use different instants for pre-activation times: `anchor` for
the plain conversion and `anchor + 1` for the fork-aware reads. The clause does not
require the two to agree.

**Witnesses (`Witnesses.lean`).** `child.atFork 120 = child.atFork 240 = some 91`, while
`child.publicForward 120 = child.publicForward 240 = some 90`.

## Clause 3: elapsed reporting time must use the correct clock

The clause is normative and names no specific clock, so no single theorem proves it.
The Lean side records which clock each consumer uses, and `check.py` binds those
consumer bodies:

| Consumer | Clock |
| --- | --- |
| Cost wall (`totalCostAttoRep`) | `nativeTimeForSecurityPoolTime(securityPoolTime(u))` (`gameWallAtFork`) |
| Finality after a fork (`_isFinalOnSecurityPoolClock`) | security-pool clock comparison (`finalUsesSelectedWall`) |
| Resume stamp | `effAnchor` (`resumeUsesAnchor`) |
| Fixed fallback | branch anchor without delay (`fixedFallbackDeadline`, `fixedNativeDeadline`) |
| Ordinary elapsed time | `ordinaryElapsed`, `logicalCutoff` |

These helper statements describe main. They do not prove the clause, because the
catalogue does not define "the correct clock". The clause stays **partially
formalized**.

## Old statements that are false on main

Each row has a kernel-checked counterexample in `Witnesses.lean`, evaluated on the
source-bound model, and a main-bytecode test where one exists.

| Old statement | Counterexample on main | Bytecode evidence |
| --- | --- | --- |
| `activationContinuous`: the child reads the parent's fork time at activation | `child.logicalAt 250 = 91 ≠ 90` | `fixedOutcomeEncoding` offset 0 |
| `resumeAnchor` / `resumeUsesAnchor`: the resume stamp is `wallAnchor` | stamp 249 ≠ 250 | `fixedOutcomeEncoding` inverse at offset -1 |
| `wallsAgree`: the cost wall after a fork is the raw fork time | fork at 240 before activation 250 gives cost wall 250 | none isolates the cost wall; the `Witnesses.lean` example on the source-bound `totalCostAttoRep` body is the only witness |
| `forkAtDeadlineInterrupts` (no premise): a fork at the deadline blocks finality | fork and deadline at 240 before activation: `finalOn child 240 300 240` | `nestedChildFork.test.ts` "a game whose deadline is the parent fork second resolves consistently in a child forked before activation" |
| `fixedFallbackDeadline` / `fixedNativeDeadline`: the fallback is the anchor plus the response delay | fallback is the anchor, 90, native 249 | `forkCoverageBranchPaths.test.ts` "a counterfeit operational pool in a prepared but unready branch falls back to the branch anchor deadline" |

New premises and whether the catalogue covers them:

- `anchorOk` holds in every reachable state, as described under clause 1.
- `forkAtDeadlineInterrupts` now requires `forkAware deadline = deadline`, that is, a
  deadline at or after activation. The catalogue says nothing about finality when a fork
  lands on a deadline. The premise is therefore neither implied nor contradicted by any
  clause, and the theorem remains a helper under clause 3. A fork before activation
  making the branch-anchor deadline final is intended behaviour on main, as the
  `nestedChildFork` test shows.
- `forkedCostFrozen` now requires the fork to be at or before both reads. This
  restricts a helper about the clamp. It does not narrow clause 1 or clause 2.

## Replay

`replay.sh` compiles `Witnesses.lean` after `Fixtures.lean`, and `check.py` pins the
three test files cited here to main. To rerun the bytecode evidence:

```bash
bun run ensure-contract-artifacts
PATH="$PWD/node_modules/.bin:$PATH" bun ./tooling/testing/bun-test.mts \
  solidity/ts/tests/statoblast/fixedOutcomeEncoding.test.ts \
  solidity/ts/tests/statoblast/nestedChildFork.test.ts \
  solidity/ts/tests/statoblast/forkCoverageBranchPaths.test.ts \
  -t 'repeated forks retain the original outcome|deadline is the parent fork second|branch anchor'
```

The bytecode run on main passed 5 tests with 72 expectations.
