# INV-11 finite journal key certificate

[JournalKeys.lean](JournalKeys.lean) certifies the request scope of an ordered
coordinator journal. Each prepare and choose contributes its raw
`(source, outcome)` request, including calls that take the prepared shortcut.
Each query adds its own request. Unrelated slot events contribute no request.
The checker computes the child key with the published `ChildSlots.nativeKey`
and compares the resulting key and source pairs. This uses the two padded ABI
words, Keccak-256 and the low 248 bits. A successful check proves
`Separate nativeKey (scope history)` and covers every projected slot event.
Equal keys for one source still share one set of counters and one cumulative
floor. The check is quadratic in the finite number of occurrences.

At each query, `gross_readback` takes the journal prefix ending just before
that occurrence. With the published `branches(child).parentCash` read aligned
to the prefix fold and the source's committed-choice premises, it proves that
the read is the floor of frozen cash times cumulative chosen commitment at
that key divided by frozen commitment. It also identifies the full
commitment-and-gross pair with the published INV-11 allocation. A query may
read a key with no choices. Query coverage and slot separation use the whole
journal, including queries at earlier cuts and requests after them.

For INV-12 composition, align the slot projection of the occurrence list with
`Trace.events`, which includes the prefix before the target's freeze.
`journal_valid` supplies the finite coverage field of `Journal.Valid`.
`journal_funding` instantiates the published funding theorem with the
certificate. The same validity and separation proofs supply the key premises
of the published first-funding frame, residual and full-allocation theorems.

## Native installation evidence

[Installation.lean](Installation.lean) handles the two branches of the pool's
native token check when the coordinator first prepares a slot. The checker
matches the canonical Zoltar emitter, exact computed child, and nonzero REP
token against a supplied committed `DeployChild` receipt. A zero pre-read
requires the receipt at the nested installation cut with the exact request.
A nonzero pre-read requires an earlier receipt with the same token retained
and the same parent. The earlier outcome may differ if the two requests have
the same key. This receipt may come from a standalone public deployment
outside the coordinator scope. `prepare_provenance` separately covers the
coordinator's prepared shortcut, which keeps the previously prepared slot
and never enters the pool's token check.

For `startBranch`, record the raw parent and outcome passed to `_prepare`
after the freeze. For an unprepared non-origin child, `ensureReady` instead
reads the outcome and parent from the native universe row, requires an
installed token and checks that `_prepare` returns the requested child.
The prepared and origin paths of `ensureReady` skip that call.

On first coordinator preparation, the pool calls `_createCapital(child)`
after the conditional native deployment. The capital deployer reads
`implementation.zoltar().getRepToken(universeId)` at that point. This nonzero
read supplies `NativePrepare.afterToken`. The deployer packs that universe
and token into the new ledger clone, whose `repToken()` reads the token
binding. The pool records the returned clone under the same universe.

## Applying the certificate to a committed history

- Recover a complete, ordered slot history from construction through the
  last covered cut on the canonical pool, Zoltar and coordinator. Decode
  ABI-width arguments and preserve raw outcomes on shortcuts. Include
  successful prepares and choices only after their enclosing transaction
  commits, including successful child import. Account for other reachable
  writers and establish the storage frame for ignored actions.
- Bind source freeze operands, choice exports, and query keys and
  `parentCash` values to the canonical reads and writes at their exact cuts.
  Establish positive fork times, readiness, successful arithmetic,
  rollback, and the published committed-choice premises. INV-12 additionally
  needs its represented inventory, delivery and first-recovery premises.
- Authenticate each receipt against the canonical emitter, executed call and
  committed storage installation, with a unique within-transaction cut as
  well as transaction order. Bind each fresh coordinator preparation to
  the nested pool branch and its actual pre- and post-token reads. Prove the
  token persists from an earlier receipt to the reuse read. A pre-existing
  token without a matching child installation, including a construction
  token, needs separate evidence before this receipt checker can certify
  the preparation. Lean checks the supplied receipt data and ordering.
  Authentication of chain data and completeness of the projection are
  application premises.

## Replay

Use Python 3.10+, Git, Chromium for the inherited catalogue check, and the
published import baseline objects listed in the [INV-12 Journal replay](../../inv12/Journal/README.md#focused-replay). From the repository root, run:

```sh
python3 -IB formal/solidcore/inv11/JournalKeys/replay.py \
  --lean /path/to/lean-4.36.0/bin/lean --solc /path/to/solc-0.8.35 \
  --solidcore /path/to/built/SolidCore
```

The driver authenticates published sources and proof inputs against
`23c2caa6923a45a9c0456e27c8398dc08e8349f0`, runs the published focused
binders, and rebuilds the published Lean proof imports in scratch storage.
It uses ChildSlots' pinned native-key compiled modules from the supplied
SolidCore build and Lake dependencies. The driver additionally checks the
source anchors for the public gross getter and the native installation and
reuse paths. Lean treats warnings as errors, and the audit allows only
`propext`, `Quot.sound` and `Classical.choice`.

[Examples.lean](Examples.lean) checks two native sources with interleaved
choices, repeated preparation and two reads of the same key with gross cash of one and two raw units.
It checks native creation and reuse against example receipts and uses an
explicit small key function to exercise a same-source alias.
