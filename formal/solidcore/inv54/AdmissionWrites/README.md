# INV-54 admission writes

[AdmissionWrites.lean](AdmissionWrites.lean) connects a successful ordinary
controller `submitBid(uint256,uint256)` to the opening-to-quote proof for
[INV-54](../../../../docs/reference/invariants.html#inv-54), against
`2ab8fc01d4e8b692bebe31b62ca5f281ea5a984c`.

- `Route.refines` takes the public caller and operands, pull operands,
  nested engine caller and operands, time, fork read, backing balance,
  deposit store, ordered insertion, return words and committed store tail.
  It establishes the `Submission`, post-admission `Snapshot` and
  `AuctionRep` from the pre-state. INV-51 Committed supplies the ordered
  counter, row, leaf, recursive insertion and root publication. Its
  refinement supplies the abstract insertion and cache bound.
- `Route.extend` places these results at the same occurrence and before
  memory named by the receipt and fork read. The engine's checked counter
  increment and forwarded return give the entire public uint256 key, with
  the internal uint96 ID justified by the counter bound. The selected owner,
  zero settlement and fee bytes follow from the low 176 bits of the bid
  header write. The two uint256 bid amount words have separate lanes.
  Every other narrow owner and settlement byte frames, and the exact
  nonselected public key frames even if its low 96 bits match the new ID.
- `abi_return_after_admission` uses that edge at the admitted bid's public
  key, with the derived owner and settlement reads. Its return receipt uses
  the observed admission occurrence. The Open/QuoteCut bridge supplies the
  original-cap floor-zero preview and encoded quote.
  `abi_return_at_later_cut` follows the same returned key through
  intervening admissions and refunds. At that later read it keeps the
  actual original admission receipt and both clauses of INV-54, including
  zero fill under smaller caps and higher floors on committed extensions.

## Storage separation and execution correspondence

`SeparationAt` applies to physical word addresses, including modular slot
addition. It extends INV-51's existing narrow mapping assumptions with
scalar-to-row separation and pointwise separation for the observed full
key. The nonselected-key premise distinguishes that key from the written
bid's three words, the node words and the scalar slots. The ordered tail
after root publication must avoid the projected cells, including that
full key. In the canonical source the tail covers the engine's
`bidderIds[bidder].push(bidId)`; the outer controller subsequently registers
the bidder on the capital ledger. These assumptions do not establish
global Keccak injectivity.

For a concrete execution, authenticate the controller and engine deployment
and link, the same-call public and nested calldata and returns, successful
lock, fork and floor guards, collateral pull and backing balance read,
engine body and ledger registration, and enclosing commit. Supply the
successful guard evaluator correspondence, including the bounded
`_pricePrefix` walk, and the ordered packed storage trace for the deposit,
counter, row, insertion, root and bidder-index writes. Supply the frame
for omitted operations and justify slot separation at the actual Solidity
padded-key mapping addresses. The pre-admission packed `AuctionRep`,
including unused links, is still needed for insertion refinement. `opening_rep` derives it at genesis
from OpeningWrites. An admission returns the next such representation; any intervening writer
needs its own frame or refinement. Opening and subsequent mutations
still require the published opening and QuoteCut correspondence, including
chronological coverage. The ABI conclusion concerns the checked source
interpreter. Bytecode refinement, gas bounds and authentication of chain
execution remain external.

[AdmissionExample.lean](AdmissionExample.lean) checks a first admission
with caller 9, one lot, minimum 84 and return word 1. It checks readback
at word 1 and framing at the distinct full-width word `2^96 + 1`.
The general fixture uses explicit separation premises. A separate computation applies the production mapping address calculation to the projected insertion. It reads owner 9 at key 1 and zero at the high-bit key before and after insertion.

## Focused replay

Use the published [QuoteRead SolidCore revision](../QuoteRead/README.md#focused-replay)
with Lean and Lake 4.36.0, native solc 0.8.35 and Forge 1.5.1.

```sh
LEAN=/path/to/lean-4.36.0-linux/bin/lean \
SOLC=/path/to/solc-0.8.35 \
FORGE=/path/to/forge \
SOLIDCORE=/path/to/solidity-lean \
python3 -IB formal/solidcore/inv54/AdmissionWrites/replay.py
```

The driver checks the pinned source import closure, ordinary submit call,
uint256 return, ordered engine body, prefix/insertion helpers and packed
layout. It rebuilds the published quote slice and the focused Lean closure
in scratch. Axiom audits constrain the admission and example proofs to
`propext`, `Quot.sound` and `Classical.choice`; the ABI theorem additionally
inherits the published native QuoteRead binding axioms.

## Lean 4.36 axiom report

Lean 4.36 replaces `Lean.ofReduceBool` and `Lean.trustCompiler` with per-proof certificate axioms. The replay allows them only on the roots that used native reduction under Lean 4.28: `abi_return_from_open`, `abi_return_after_admission` and `abi_return_at_later_cut`. Each must use certificates from exactly the checked prefix, wrapper and min bindings (`checked_binding`, `checked_present`, `checked_wrapper_binding`, `checked_min_binding`).

Under Lean 4.36 one report gains an axiom; the replay pins exactly the larger set.

| Theorem | Lean 4.28 | Lean 4.36 |
|---|---|---|
| `Inv54.AdmissionWrites.opening_rep` | `propext, Quot.sound` | `propext, Classical.choice, Quot.sound` |

The statement and proof of `opening_rep` are unchanged; the migration edits elsewhere in `AdmissionWrites.lean` are `erw`/`exact` rewrites for field widths and add no axioms. A provenance probe compiled against the replay's own build walks the constants used by each declaration's type and value (including theorem bodies) and finds the new axiom in Lean 4.36 core: `BitVec.instLinearOrderPackage` [Init.Data.BitVec.Package] → `Std.LinearOrderPackage.ofLE` [Init.Data.Order.PackageFactories] → `Std.instLawfulOrderMinOfIsLinearPreorderOfLawfulOrderLeftLeaningMin` [Init.Data.Order.Lemmas] → `Classical.propDecidable` [Init.Classical] → `Classical.choice`.
