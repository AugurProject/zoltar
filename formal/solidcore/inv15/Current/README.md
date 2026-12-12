# INV-15 at main `4e35331bcc`

[CLAUSES.md](CLAUSES.md) maps each catalogue clause to the source and to the old and new
statements, records the witnesses that refute the old statements on main, and states
which clauses the proofs cover.

Run `./replay.sh` from this directory. The default executable paths are the
pinned Lean 4.36.0 and native solc 0.8.39 binaries supplied for this task.
Override them with `LEAN` and `SOLC` on another machine. The replay needs
Python 3, Bash, and the local Git objects for main
`4e35331bccf864d51559617cd82986ab517b20bc`. It builds in a temporary directory
and imports only Lean's standard library and this package. It compiles the
Solidity dependency closure of six code-generation roots under the main
compiler profile, checks the clock and carry storage layouts, checks every
compiled source byte and the four test fixtures against main and the
manifest, checks the statements of the projected clock bodies, and generates
Lean's two duration constants from the Solidity AST. As in
`solidity/ts/compile.ts`, OpenOracle's 0.8.28 pragma is compiled as 0.8.39;
the substitution happens only in the compiler input.

## Certificate

The Lean definitions are a hand-transcribed source projection. The compiler
check binds the projection's review to one exact revision and checks types,
layout, the statements of the projected bodies and the duration literals.
The Lean proof quantifies over projected state and timestamp inputs.
Dynamic call dispatch, state reachability, and equivalence of the projection
to arbitrary EVM executions remain proof obligations.

| Solidity | Lean |
| --- | --- |
| `_effectiveWallAnchor`: `wallAnchor - 1` for a ready nonorigin clock, else `wallAnchor` | `Clock.effAnchor`, with `Clock.anchorOk` for the checked subtraction |
| `_securityPoolTimeAt`, `securityPoolTimeForNative` | `Clock.forward`, `Clock.publicForward` |
| `nativeTimeForSecurityPoolTime` | `Clock.inverse` |
| `_forkAwareTimeAt` clamps a ready child's wall to its activation | `Clock.forkAware` |
| `securityPoolTime`, `forkSecurityPoolTime` | `Clock.live`, `Clock.atFork` |
| `_prepare`, `_finalize` clock writes | `prepare`, `activate` |
| `totalCostAttoRep` timestamp and elapsed | `Clock.gameWall`, `elapsed`, `costInput` |
| `_initializeReporterGame` carry | `initialCarry` |
| `resumeFromFork` clock prefix | `resumeStamp` |
| `getFinalQuestionResolution`, `_isFinalOnSecurityPoolClock` | `finalOn` |
| `QuestionForker.getQuestionOutcome` fixed cutoff | `fixedLogicalDeadline` |
| `_fixedQuestionEndDate`, `_fixedQuestionDeadline` | `fixedNativeDeadline` |
| custody `normalizeFinalAfter`, `_finalityInSecurityPoolTime` | `normalizeDeadline`, `logicalSchedule` |

- **Conversions and plateau.** For a registered running clock the two
  conversions are inverses at or after the respective anchors, with uint48
  input and output fit (`nativeRoundTrip`, `logicalRoundTrip`). The native
  anchor is the effective one: a ready child's map starts one second before
  its activation, so activation itself is the child's first security pool
  second. An unready nonorigin clock stays at the logical anchor for the
  whole uint256 wall domain (`preparationPlateau`); a running clock is flat
  through its effective anchor (`plateauExact`). The origin runs when
  unready and has no offset. Preparation takes the parent's fork-aware time
  at the actual fork. Activation replaces the deadline wall anchor with the
  activation timestamp: the child's time is unchanged through the second
  before activation and advances by one at activation
  (`activationContinuous`), and the fork-aware live clock of a ready child
  is never below that first second (`activeClockAfterAnchor`).
- **Ordinary and interrupted curve.** After a fork, `totalCostAttoRep`
  reads the native time of the live security pool clock. On the running
  segment that is the fork-aware fork time: the fork time, or the
  activation time when a ready child forked before activating
  (`gameWallAtFork`). The cost input then no longer moves
  (`forkedCostFrozen`). Ordinary elapsed is signed native elapsed and
  equals the logical difference when both endpoints are at or after the
  effective anchor. Forking before ordinary activation can preserve a
  negative offset down to `-ACTIVATION_DELAY`. While the continuation stamp
  is zero, the carry is unchanged. A successful resume writes the
  effective anchor, one second before activation, including when
  materialization is late (`resumeUsesAnchor`). With a nonzero stamp and a
  running child clock, the increment is the child's logical time minus its
  anchor (`resumedElapsed`). Another interruption recomputes the signed
  carry from the fork-aware fork time and clips it at the curve length.
  Numerical attrition and stake-leader behavior are separate concerns.
- **Deadlines and settlement units.** Ordinary deadlines add required
  elapsed to native activation. Resumed curve deadlines add the remaining
  nonnegative duration to the native resume stamp. Once forked, finality
  requires the native deadline to have passed and the live security pool
  clock to be strictly after the deadline's security pool time; on the
  running segment this is a comparison of the deadline with the fork-aware
  fork time (`finalUsesSelectedWall`). A fork at the deadline at or after
  activation blocks finality (`forkAtDeadlineInterrupts`). Fixed outcomes
  use the reporter cutoff, then the settlement cutoff, and otherwise the
  branch anchor `securityPoolTimeForNative(u, 0)` with no added delay
  (`fixedFallbackDeadline`). The game translates the same cutoff to native
  time; the fallback is the effective anchor (`fixedNativeFallback`,
  `fixedStoredDeadline`). The fallback stays pending through preparation
  (`preparationFallbackPending`) and is reached from activation on
  (`fixedFallbackMatures`, `fixedFallbackAtActivation`). Custody
  normalizes past nonzero native deadlines to now before conversion and
  preserves zero.

### Statements that changed from the `86a319552b` projection

- `nativeRoundTrip`, `logicalRoundTrip`, `plateauExact`, `resumeAnchor`,
  `runningDifference` and the carry theorems use the effective anchor in
  place of the wall anchor.
- `activationContinuous` previously stated that the activated child reads
  the parent's fork time at activation. On main the child reads it through
  the previous second and one second more at activation.
- `wallsAgree` (live and game walls agree after a past fork) is replaced by
  `gameWallAtFork`: the game now reads the live clock's native time, which
  is the fork-aware fork time.
- `forkedCostFrozen` now needs the fork to be in the past at both reads,
  because the game reads the live clock, which clamps the fork time to now.
- `finalUsesSelectedWall` and `forkAtDeadlineInterrupts` now model the
  security pool clock comparison. The interruption needs a fork at or
  after activation: a ready child that forked before activating freezes at
  its first second, so a deadline at its anchor is final.
- The fixed-question fallback was the anchor plus `FORK_RESPONSE_DELAY` (in
  native time, resume plus the delay). It is now the anchor itself.
  `fixedNativeDeadline` no longer takes the resume stamp.

## Historical correspondence and remaining work

The historical INV-15 source pin `348eed4` and the `86a319552b` projection
no longer match main. Main added the effective anchor and the fork-aware
clamp to the coordinator, reads the game's cost timestamp and fork finality
on the security pool clock, and drops the response delay from the fixed
fallback (mostly `79eeb9bb2d`). The historical coordinator and reporting
execution scratch covered the earlier bodies, so it is not evidence for
this projection. The replay checks the projected statements of main's
bodies directly.

### Deployed execution obligations

- Derive the projected clock state and the same universe/root across
  coordinator, facade, registry, game, reporter ledger, and settlement
  calls. Establish actual fork time provenance, the freshness and ready
  state of the chosen child, and preservation of the logical anchor
  through activation and intervening effects.
- Derive the ordinary endpoint ordering from reachability. Below the wall
  anchor, signed native subtraction can differ from clamped logical
  subtraction. A finite counterexample documents this boundary. For
  continuation import the source start must be nonzero and fit uint48,
  so a paused source with a zero stamp is rejected by this entry. Link the
  stored resume stamp to the same running clock through any later forks.
- Execute the authorization, funding, initialization, delegate dispatch,
  scheduling, registration, and fee refresh around the projected clock
  operations. Establish that successful callback and transaction histories
  preserve the relevant game slots so the projected stamp
  is available in later queries.
- Establish that populated reporter and settlement cutoffs come from this
  clock and are retained with the right units through delay, migration and
  repeated fork sealing. The strict comparison and normalization lemmas
  consume cutoff values and do not prove their production or conservation.
  Apply the projection only when the reached casts and checked arithmetic
  fit, including the native deadline additions, signed required-elapsed
  subtraction, and checked uint48 fallback. Reverted calls and gas behavior
  are outside this certificate.

`Fixtures.lean` checks the domain boundaries and clock scenarios with kernel
computation and audits the principal theorems' transitive axioms. The replay
compiles the existing Solidity clock harness and pins the four TypeScript
fixtures. Their compiled-contract run was recorded at the `86a319552b`
projection and has not been repeated for main. To reproduce this integration check from the
repository root with the pinned Bun dependencies installed, run:

```sh
bun run ensure-contract-artifacts
PATH="$PWD/node_modules/.bin:$PATH" bun ./tooling/testing/bun-test.mts \
  solidity/ts/tests/statoblast/escalationSecurityPoolClock.test.ts \
  solidity/ts/tests/statoblast/delayedForkCarry.test.ts \
  solidity/ts/tests/statoblast/securityPoolContinuationFinality.test.ts \
  solidity/ts/tests/statoblast/fixedOutcomeEncoding.test.ts
```
