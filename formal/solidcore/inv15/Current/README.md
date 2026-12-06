# INV-15 at source baseline `86a319552b`

Run `./replay.sh` from this directory. The default executable paths are the
pinned Lean 4.36.0 and native solc 0.8.35 binaries supplied for this task.
Override them with `LEAN` and `SOLC` on another machine. The replay needs
Python 3, Bash, and the local Git objects for the named baseline. It builds in
a temporary directory and imports only Lean's standard library and this
package. It compiles the current Solidity dependency closure and six selected
code-generation roots under the main profile, checks the clock and carry
storage layouts, checks all compiled source bytes against the baseline and
manifest, and generates Lean's two duration constants from the Solidity AST.
The OpenOracle 0.8.28 pragma substitutions occur only in the compiler input,
as in the main profile.

## Certificate

The Lean definitions are a hand-transcribed source projection. The compiler
check binds the projection's review to one exact revision and checks types,
layout, and the duration literals. The Lean proof quantifies over projected
state and timestamp inputs. Dynamic call dispatch, state reachability, and
equivalence of the projection to arbitrary EVM executions remain proof
obligations.

- **Conversions and plateau.** `Clock.lean` projects the coordinator's
  `_securityPoolTimeAt`, two conversion entries, `securityPoolTime`, and
  `forkSecurityPoolTime`. The two conversions are inverses for a registered
  running clock at or after the respective anchors, with uint48 input and
  output fit. The inverse uses a wide intermediate. An unready nonorigin
  clock stays at the logical anchor for the entire uint256 wall domain.
  The origin still runs when unready. A running clock is flat through
  the wall anchor. Preparation takes the parent's logical time at the
  actual fork and activation replaces the deadline wall anchor with the
  activation timestamp while retaining that logical time.
- **Ordinary and interrupted curve.** `Reporting.lean` projects
  `totalCostAttoRep`, `_initializeReporterGame`, `startFromFork`, and the
  clock prefix of `resumeFromFork`. Ordinary elapsed is signed native
  elapsed at the selected timestamp and equals the corresponding logical
  difference when both endpoints are on the running segment. Forking
  before ordinary activation can preserve a negative offset down to
  `-ACTIVATION_DELAY`. While the continuation stamp is zero, the carry is
  unchanged. A successful clock prefix writes the current wall anchor,
  including when materialization is late. With a nonzero stamp and a
  running child clock, the increment is the child's logical time minus
  its anchor. Another interruption recomputes the signed carry from that
  increment and clips it at the curve length. Queries select the actual
  nonzero fork timestamp even before resume. The certificate proves the
  three-way input to cost evaluation and signed representability under
  stated bounds. Numerical attrition and stake-leader behavior are
  separate concerns.
- **Deadlines and settlement units.** Ordinary deadlines add required
  elapsed to native activation. Resumed curve deadlines add the remaining
  nonnegative duration to the native anchor. Fixed continuations decode a
  nonzero stored logical cutoff or use native resume plus the response
  delay. The inherited fixed outcome with no game uses a logical cutoff,
  preferring reporter then settlement and falling back to checked
  `F(0) + FORK_RESPONSE_DELAY`. On the running segment, the corresponding
  native and logical comparisons agree, strictly. The fallback stays
  pending throughout preparation. Forking exactly at the deadline blocks
  finality. Custody normalizes past nonzero native deadlines to now before
  conversion and preserves zero. The reporter ledger and settlement
  notification use the same conversion when they receive that normalized
  deadline and resolve to the same coordinator and universe. Paused and
  unstarted games have the infinite deadline sentinel. Local nondecision
  returns its recorded native timestamp and bypasses curve elapsed.
- **Timestamp selection.** The live pool clock clamps a nonzero fork time
  to now. The game and fork-time helper use the recorded fork time
  directly. When the registry fork time is already in the past or equal
  to now, the clock and game endpoints agree. The finite fixtures exercise
  the difference for a future fork answer at the model boundary.

## Historical correspondence and remaining work

Compared against the historical INV-15 source pin `348eed4`, the coordinator
conversion and timestamp-selection bodies and `_prepare` match exactly,
as do `_initializeReporterGame`, `getQuestionOutcome`, the game elapsed and
deadline bodies, the resume delegate, and the custody deadline conversion
and normalization. The historical packed-clock and resumed-query cuts agree
with the current compiler layout. The earlier coordinator scratch covers
typed conversion execution with a registered packed word and a matched
origin response. Reporting scratch covers more execution slices with
explicit host, readiness, and history premises. Here those results serve
as evidence for the source projection, with no imported historical
execution certificate. In particular `_finalize` still overwrites the
wall anchor and marks the clock ready, but auction and premium processing
and the activation event have changed since that pin.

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
compiles the existing Solidity clock harness. The four pinned TypeScript fixtures also passed against the compiled contracts
(17 tests and 143 assertions). To reproduce this integration check from the
repository root with the pinned Bun dependencies installed, run:

```sh
bun run ensure-contract-artifacts
PATH="$PWD/node_modules/.bin:$PATH" bun ./tooling/testing/bun-test.mts \
  solidity/ts/tests/statoblast/escalationSecurityPoolClock.test.ts \
  solidity/ts/tests/statoblast/delayedForkCarry.test.ts \
  solidity/ts/tests/statoblast/securityPoolContinuationFinality.test.ts \
  solidity/ts/tests/statoblast/fixedOutcomeEncoding.test.ts
```
