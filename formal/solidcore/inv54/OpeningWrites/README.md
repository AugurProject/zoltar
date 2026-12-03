# INV-54 opening writes

[OpeningWrites.lean](OpeningWrites.lean) derives `QuoteCut.Opening` for the
same deployed pair, engine memory and full-width bid key used by the quote
cut. The canonical engine constructor sets the controller and collateral
token immutables. Engine storage starts at zero. The successful nested
`startRepairAuction` executes six ordered stores through INV-51's packed
storage primitive and returns empty data. The five operands come from the
controller read **after** its possible lot resizing. The fifth store writes the inventory
rounded down to the REP grid to slot 4. The sixth writes `repGrid` to slot 5. The original cap is the
stored `targetLots` operand at this boundary.

`Represented.genesis` derives the empty tree, count, immutable opening terms
as seen by the engine's packed reads, finalized flag, zero owner at ID zero,
empty selected owner and zero sentinel links. `Represented.frame` gives the
entire unchanged word at any cell outside the six stores, including the
selected `bids[key]` word. `Represented.opening` builds the receipt from the
same authenticated observation and derives the deadline, one-day window, lot
bound and nonzero grid. `abi_return_from_open` passes that opening to the
published `QuoteWrapper.abi_return_at_cut`. It keeps the original-cap
floor-zero preview, both smaller-cap conclusions and the ABI return in the
same result.

[OpeningExample.lean](OpeningExample.lean) reuses the checked INV-20
final-day funded opening with lot value 100, cap one, inventory 100 and grid
21. The concrete model opens at the one-day boundary, then admits two
one-lot bids at 84 and 63. Bid 2 displaces bid 1. The public theorem
application establishes that the ABI call for ID 1 returns the encoded word
100 at fuel 154. The fixture evaluates its finite storage reads using the
published mapping function. Its two `BidFrame` parameters express the
non-aliasing needed by the published submission interface for **every other**
96-bit ID. The opening itself checks its four concrete mapping addresses
and takes no such parameters.

## Correspondence premises

For chain use, supply an authenticated observation for the same transaction
and nested frames. Authenticate the controller and engine's deployed code,
constructor link and immutables, the zero engine storage before the nested
start (a fresh creation with no intervening engine storage changes), and the
controller's entry, time, return and enclosing commit. Authenticate
successful execution through the controller lock, unopened check, fork and
saleable-lot checks, the funded quote reads, resizing, floor write and
inventory check, the final funded check, the nested return, and the final
opened write and return. The timestamp is the frame timestamp, the floor
is the value stored by this open, and the final controller reads are the
actual five calldata operands for the start to the immutable engine. Use
the engine's actual sender, receiver and empty successful return. Project
the ordered source-level writes and the entire engine storage at the
committed opening boundary. The projection equates this storage to replay
from the engine pre-state. Mapping cells read by genesis must avoid the
six scalar stores. No post-opening snapshot or empty owner fact is an input.

The compiler binding checks the pinned constructor, open dispatch edge,
operand order, success guards, storage layout and source store order. The
Lean source projection checks their consequences. The authentication
predicate and later cut receipts require execution evidence. Bytecode
refinement, gas bounds, independent oracle and controller-loop execution,
transaction inclusion and subsequent segment reconstruction remain
correspondence premises. The example uses model receipts.

## Replay

From the repository root, use a checkout prepared with the exact
[QuoteRead SolidCore revision and patch](../QuoteRead/README.md#focused-replay).
Set `SOLIDCORE` to that checkout and run with Lean and Lake 4.28.0, native solc
0.8.35 and Forge 1.5.1.

```sh
LEAN=/tmp/zoltar-solidcore-run/lean-4.28.0-linux/bin/lean \
SOLC=/tmp/zoltar-solc-0.8.35 \
FORGE=/tmp/zoltar-flatten/bin/forge \
SOLIDCORE=/tmp/quote-read-clean.oTGoHUTe/core \
python3 -IB formal/solidcore/inv54/OpeningWrites/replay.py
```

Replay pins the Solidity import closure and QuoteWrapper files at
`54f79323fc4810b9b24a6d0e1508f96904d53623` and checks that the controller and
engine match the inputs of the published quote slice. It generates the
six-slot layout module and extends the published scoped replay in scratch to
check the new modules. The frame uses `propext` and `Quot.sound`. The generic
genesis and opening theorems also use `Classical.choice`. The ABI composition
and concrete examples additionally use `Lean.ofReduceBool` and
`Lean.trustCompiler` from the published bindings or closed fixture checks.
Replay checks the exact sets by theorem name.
