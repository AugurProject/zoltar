# INV-39 initialized child REP lifetime

At Solidity baseline `6cbd126b8c`, `sourceLifetime` starts with a successful
factory installation of a selected child. The registry points to the occupied
CREATE2 receiver, whose returned storage has zero circulation, empty books,
and the parent snapshot as theoretical supply. For the same receiver, let
`M` be the sum of mint arguments whose effects survive all enclosing frames.
The theorem proves that the committed sequence contains no initializer,
`M ≤ cap`, circulation is at most theoretical supply, and

```text
getTotalTheoreticalSupply() - totalSupply() = cap - M
```

`FactoryExecution.freshInstall` supplies the checked installation edge.
Each subsequent leaf with the factory as immediate sender requires a matching
`factoryDispatch` result for that exact invocation, including within a
wrapper and at the trace root. For a non-initializer call, the observation checks the selector against the
factory's audited allowlist and uses the supplied receiver and argument words.
Establishing that the factory reached that call with those operands is a
source-trace premise. The selected receiver is occupied at
that boundary. An initializer dispatch consumes a fresh CREATE2 result,
so it cannot target the selected receiver. `successfulInitializerCaller`
inverts the checked initializer body and proves that a successful caller
equals the observed immutable owner. Applying both facts to the same
source leaf excludes a successful reset. The Solidity audit checks the
CREATE2 and initializer sites, immutable owner, parent-indexed snapshot,
forwarding payloads, and storage write census.

## Source execution

An invocation retains the receiver, numeric selector, ABI words and frame
outcome. Native solc supplies the selector and static argument widths.
Wrapper frames set the immediate sender for their children. The checked
evaluator uses the core sender/receiver context for initialize, mint, burn,
transfer, transferFrom and approve. The other entries retain the observed
block environment and encoded calldata. All observed REP calls have zero
call value.

The typed entry binds the checked name, context and ABI operands. The
adapter derives mint and burn guards from their checked returns. Transfer,
transferFrom, and both authorization movement selectors debit and credit the
tracked endpoints and preserve both supply words. TransferFrom checks the
finite and unlimited allowance branches. Permit, cancellation, approval and
all thirteen read selectors preserve both supply words. Permit carries its
allowance value in calldata and contributes zero movement. The result also
identifies the final checked supply getter results with the two storage
words in the headroom equation.

`SourceFrame.refines` composes those projections in execution order.
Reverting a wrapper restores its entry state and discards all descendants
from the committed sequence. The trace still records attempted mint
arguments. The mixed fixture evaluates a deployed token, rolls back a nested
mint of 4, commits a mint of 7, grants an allowance of 11, transfers 2
directly and 1 through that allowance, burns 1, and reads the recipient
balance. It checks final circulation of 6, theoretical supply of 22,
headroom of 16, an allowance of 10 and balances of 3 at each endpoint.
A separate fixture evaluates a direct owner initializer return and proves
that the occupied receiver excludes that call from the source trace.

The implication proved by `sourceLifetime` starts with a checked factory
installation and a `SourceFrame` chain for its selected receiver. That chain
supplies decoded leaves, their checked evaluator outcomes, owner reads and
matching factory dispatch observations. Successful entries additionally
supply tracked endpoint membership, relevant slot separation, and the
word-width or map well-formedness premises required by their checked proof.
The theorem derives ledger effects and supply equalities at those leaves.
The remaining implication is to take an arbitrary world execution after
installation and supply
`SourceFrame A owner live caller (installed.accounts live) trace post`
for its selected receiver, with one account scope `A` satisfying the
installation and separation premises for the entire execution. This
requires wrapper and factory-site reachability, physical slot separation
for the accessed keys, and an EVM-to-source refinement when starting
at the EVM. The transfer supply frame in this proof follows through
the tracked balance refinement.

## Focused replay

Run `bash formal/solidcore/inv39/TokenLifetime/replay.sh` with Lean 4.36.0 and
native solc 0.8.35 on PATH, or set `LEAN` and `SOLC`. Point
`INV39_FACTORY_CACHE` at the trusted output directory of the published
`FactoryExecution/replay.sh` compilation. Run that replay with
`INV39_FACTORY_OUTPUT` set to a new directory, which it fills with its checked
sources, objects and `SHA256SUMS` after a successful run. Set `LEAN_PATH` to that replay's trusted helper and pinned
SolidCore library paths. The script rechecks the Solidity closure, freshly
lowers the ABI and factory fragment, compares the upstream generated
inputs, and compiles the lifetime package and the relevant public proof
dependencies against the factory model. It compares the recursive axiom
output against `axioms.txt` exactly.

## Lean 4.36 axiom report

[axioms.txt](axioms.txt) is the reviewed Lean 4.36 report and `replay.sh` compares against it exactly.
[axioms-4.28.txt](axioms-4.28.txt) keeps the Lean 4.28 report. Lean 4.28 recorded native evaluation as
`Lean.ofReduceBool` and `Lean.trustCompiler`; Lean 4.36 records each `native_decide` use as a
generated certificate axiom. For 27 of the 28 statements the standard axioms equal the 4.28 set
without those two axioms, and certificates appear exactly where the 4.28 report had native
evaluation: 72 certificates from 46 owners, each a closed `e = true` axiom generated for its owner,
used by that owner and defined in a module this replay rebuilds. No report contains `sorryAx`.

| Theorem | Lean 4.28 | Lean 4.36 |
|---|---|---|
| `Inv39.TokenLifetime.framingSelectorNames` | `propext` | `propext, Classical.choice, Quot.sound` |

`framingSelectorNames` gains both axioms through Lean core: `String.instLawfulEqOrd`
(`Init.Data.String.Compare`) → `Classical.Order.instBEq` → `Classical.propDecidable`, and
`Std.instLawfulBEqOrdOfLawfulOrderOrdOfLawfulOrderBEq` → `forall_congr` → `funext`. Its statement is
unchanged. The certificates and chains were reproduced by compiling audit and provenance probes over
the replay's own build.
