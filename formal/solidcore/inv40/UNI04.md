# UNI-04: deterministic child universe IDs

[Catalogue claim](../../../docs/reference/invariants.html#uni-04) · [Proof entrypoint](Uni04Proved.lean)

`Uni04.childIdentity` proves that the complete current public
`getChildUniverseId(uint248,uint256)` selector returns exactly
`keccak256(abi.encode(parent, outcome)) % 2^248`. `Uni04.samePair` proves that
repeated calls with the same pair return the same ID, independently of storage,
sender and timestamp. The public call preserves storage. These statements cover
all ABI-valid parent and outcome words, with zero call value; no fork, outcome
validation or initialized-universe premise is required by this pure getter.

The refinement follows the actual generated public body, its captured internal
library call, both ABI words, the Keccak operation, fixed-bytes coercion and the
nested integer casts. `Uni04.publicInternalCall` also checks and executes the
production internal getter entry used by other coordinator functions. The
library and public bodies have respective fuel bounds `n+6` and `n+11`; their
internal-call wrappers use `n+7` and `n+12`. Both generated parameters have the
interpreter's uniform uint256 representation; the metadata audit separately
checks the uint248 and uint256 ABI cleanup widths and selector `0x994e47ee`.
Encoding uses two full 32-byte big-endian ABI words, rather than packed encoding.

The eight native fixtures execute the public selector: five independently
calculated ABI/Keccak values (including maximum valid inputs), one changed
sender/timestamp, a dirty parent rejected with panic 17, and a nonpayable call
reverted with empty data. Sentinel storage slots survive every fixture. The
known pairs `(1,1)` and `(1,2)` have distinct IDs, as in the catalogue example.
No general injectivity of different hash inputs is assumed or proved. The
raw-value adapter fixtures do not establish calldata decoder behavior.

The source baseline remains main `4e35331bcc`, native solc
`0.8.39+commit.ce47f2c8`, SolidCore
`e35dfa436c3855f16a9ed15d251ec5c640dd4399` and Lean 4.36.0.
The existing [current source checker](Current/bind_source.py) pins the 19-file
coordinator/utility import closure, including `Zoltar.sol` and `UniverseIds.sol`.
The generated model is produced by `check_contracts.py` from those current
sources. Complete body, linkage, signature and selector checks in this proof
bind the execution theorem to that model; this is a source-interpreter
refinement, not an EVM bytecode or gas theorem. The interpreter rebases the
account balance at public entry, so the state theorem deliberately states
storage preservation rather than whole-state equality.

```sh
python3 formal/solidcore/prove_inv32.py "$MODELS" "$SOLIDCORE" --with-universe-id
bash formal/solidcore/inv40/Current/replay.sh
```

The generated models must include `Zoltar` and the driver's mandatory trading
math harness. This option does not request the threshold utility, stream,
settlement or index models. Explicit threshold and full-stream requests retain
all their previous obligations. Recursive axiom audits allow only the existing
standard axioms and Boolean native-evaluator facts for generated checks and
fixtures; the encoding and truncation lemmas use only standard axioms.

The existing compiled owner test can be run separately:

```sh
bun run ensure-contract-artifacts
bun ./tooling/testing/bun-test.mts --preload ./bun-test-setup.ts \
  --test-name-pattern 'child universe ids remain deterministic' \
  ./solidity/ts/tests/zoltar.test.ts
```
