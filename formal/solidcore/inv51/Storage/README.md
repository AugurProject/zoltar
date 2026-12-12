# INV-51 packed storage updates

`Inv51Layout` records the relative word slots, bit offsets and widths used
by the auction. The scoped checker compares these declarations with native
solc's `storageLayout` and checks the ordered typed-AST statements in
`_refresh`, `_amount128`, `_rotateLeft` and `_rotateRight`.

`Inv51Packed` models a storage word as 256 bits. Its replacement
operation clears the field mask and inserts the shifted value. The
per-bit theorem preserves every bit outside that mask, including padding.
`Inv51Refresh` lifts the four writes (left link, right link, height and
subtree lots) to decoded nodes. Each write preserves the rest of the
node, including removed lots and both fee fields, and frames other node
and bid cells. A successful refresh writes the exact natural-number
cache values under the Solidity width checks. `Inv51StoredBridge`
relates those values to `Stored.refresh` given matching input metadata.

`Inv51RotationWrites` proves both link replacements and the effect of
refreshing the old root before the pivot. Its success theorem identifies
the returned pivot and the final decoded records for both nodes and
frames every other node and every bid word. When neither updated ID is
zero, this frame includes the zero sentinel.

`Separated` is an explicit assumption on final mapping word addresses
after slot addition modulo 2²⁵⁶. It covers distinct word coordinates
within the node mapping and all node-to-bid word pairs. The caller
supplies the mapping base function and the separation hypothesis.
Interpreter execution and transaction rollback are outside this local
storage proof.

From a clean checkout, run the [insertion checker](../Insertion/README.md#validation).
It builds the storage proofs and their dependencies from source.

```sh
LEAN=/path/to/lean SOLC_035=/path/to/solc python3 -B formal/solidcore/inv51/Insertion/check.py
```

Run the scoped checks with Lean 4.36.0, native solc
0.8.35+commit.47b9dedd, and the current inv51 dependency build containing
`Inv51Stored.olean` and its imports. The checker compiles and audits only
the new Storage modules.

```sh
LEAN=/path/to/lean SOLC_035=/path/to/solc INV51_OLEANS=/path/to/inv51/build \
  python3 formal/solidcore/inv51/Storage/check.py
```
