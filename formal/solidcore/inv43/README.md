# INV-43 creation bytecode round trip

The replay checks [the round-trip theorem](Inv43/NamedDeposit.lean),
`Inv43NamedDeposit.checkedNamedDepositToLoad`. For payloads of 1 through
49,150 bytes, the checked store splits the input and emits two CREATE
requests. The source responder decodes each request, runs the selected
constructor and deposits its collected output at a fresh address. The
first carrier holds STOP followed by the first half, rounded down, and the
second holds STOP followed by the remaining bytes. For a one-byte input,
the first carrier contains only STOP. The source-extracted load reads the
two addresses returned by store and reconstructs the original payload.

## Replay

Run from any directory:

```bash
REPO=/path/to/zoltar \
SC=/path/to/patched/solidity-lean \
SOLC_035=/path/to/solc-0.8.35 \
LEAN=/path/to/lean-4.28.0/bin/lean \
bash /path/to/inv43/replay.sh
```

- `REPO` is a Git checkout. The runner copies the current worktree's
  `solidity/contracts/statoblast/CreationCodeStorage.sol` and
  `formal/solidcore/solidcore.patch`, verifies their pinned SHA-256 digests,
  and checks that the current HEAD blobs match. The source pins come from
  `8614a4459107197f0edd1dc0685dcc98f3266cd3`. A shallow checkout works with
  the same input bytes. Every generator reads the same verified source copy.
- `SC` is SolidCore at the repository pin
  `6f899b80263ba63aa69b46aed4907c9e37e0b06e` with that patch applied. Use the
  pin and patch recipe in [the common replay](../replay.sh) and prepare the
  dependency artifacts with `lake build +SolidCore.Solidity.Checked:olean +EvmYul.SharedStateOps:olean`.
  The load proof uses the pinned EvmYul EXTCODECOPY implementation directly. The runner verifies the patched Lean tree, importer inputs and
  Lake manifest by digest, checks that the patch can be reversed, and checks
  each Lake package's HEAD against the manifest. The SolidCore source snapshot
  can omit its own Git metadata.
- Use Lean 4.28.0, native solc `0.8.35+commit.47b9dedd`, Python 3.10+,
  Bash, Git, and GNU coreutils and findutils. `LEAN` defaults to `lean` and
  `SOLC_035` to `solc-0.8.35`. For elan, you can obtain the actual binary
  with `ELAN_TOOLCHAIN=leanprover/lean4:v4.28.0 elan which lean`.
- The runner creates a fresh output directory under `TMPDIR` (defaults to
  `/tmp`), outside the input trees. It prints the output path and leaves the
  generated inputs, Lean objects, and per-module logs there. It builds INV-43
  with an isolated Lean search path, serial elaboration, warnings as errors,
  and a 90-second cap per Lean module. Dependency preparation is separate.

The three generators check the imported split prefix against its original AST,
lower the store and carrier constructor together with both CREATE assignments
bound to their original declarations, and check the load frame and operands
against the source AST. The generated inputs are checked against
[`generated.sha256`](generated.sha256). [`Audit.lean`](Inv43/Audit.lean)
starts from the final theorem module, checks transitive axiom dependencies of
all declarations in the imported INV-43 modules, and prints the final
theorem's axiom dependencies.

## Model and trust boundary

The theorem uses the patched SolidCore checked interpreter for the store and
constructor and uses the pinned EvmYul code-size and copy definitions for the
source-extracted load. It trusts
solc's AST, the checked importer and assembly lowering, and the Lean compiler
for the closed `native_decide` checks of generated source shapes and selected
functions. The audit allows
`propext`, `Classical.choice`, `Quot.sound`, `Lean.ofReduceBool`, and
`Lean.trustCompiler`. Cached dependency oleans are trusted to have been built
from the declared sources and revisions with Lean 4.28.0. The source digests
and revision checks provide source identity only.

The environment supplies fresh successful addresses, constructor states and
substates. The responder derives the runtime code from each request's ABI
arguments and the selected constructor's output. It installs that code
using the source model's account update with zero returned gas. The second
request uses the first reply's post-world. The proof of this responder
covers the checked source model. Correspondence with the concrete EVM's
CREATE address selection, execution of compiled initcode and deposit
transition remains open. The checked
named-entry API assumes zero call value, enough evaluation fuel and memory
allocation allowance. The load assumes the specified destination layout and
pointer room. The theorem covers successful read-back under these premises.
Compiled bytecode correspondence, an enclosing Solidity caller, and concrete
gas and allocation success remain outside its scope.
