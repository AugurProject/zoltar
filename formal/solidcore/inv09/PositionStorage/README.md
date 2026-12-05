# INV-09 position storage

[PositionStorage.lean](PositionStorage.lean) proves that a selected public ID
keeps the node key allocated by `_create`, and that a request followed by
Ready partial retirement supplies the observed REP to the ledger's final
repricing and writes it back to the same node. The account read also supplies
the requested target as the commitment. `created_request_service` composes
these facts. An earlier history may change economic words before the request.
The comparison uses REP at the request cut, after any cure.

`request_catalogue` and `service_catalogue` construct
`Catalogue.LiveFrame` from local snapshot read correspondence and the writer
proof. For service, the checked price calculation on the actual interim
account operands yields the calculation on the before-snapshot REP and
stored target, as used by `ServiceFrame.ReadySuffix.retained`. The caller
links that stored target to the decoded leaf's retained amount and supplies
the Catalogue tree edits, membership and ordering, reservation and query
observations, and writer-book agreement.

## Writer projection

| Execution phase | Ordered word projection |
| --- | --- |
| `_create` | Read the prior counters and use their checked successors. Initialize the node's REP, commitment, price and target, then install the node key in the new position. Insertion and queue bookkeeping follow the binding write. |
| `requestRetirement` | Touch first and resolve the position pointer. Detach from active, record the new batch and retirement order, write the selected node's retained amount, insert into next, then sync the reservation. |
| Ready partial `retire` | Touch and promote before resolving the position pointer. Detach and clear the reservation. Copy the retained word to commitment. In `_reinsert`, clear the retained word then clear batch, insert and sync. The nonzero result boundary is the served ID. |
| Ledger `accountOf` and `_replace` | Read REP and commitment through the same ID in the live account arm. Compute the checked maximum healthy price. Index replacement touches, resolves the pointer and detaches, then writes REP, commitment and price in that order. Reinsertion skips the retained-clear arm because retained is already zero. Reservation sync and optional liquidation cleanup follow. |

Solc supplies the field offsets and the layout check verifies the packed
fields used in the projection. A side-write block holds the actual ordered
writes outside the explicit economic assignments, with whole-word values
for packed updates. It allows tree links, fee, maximum-price and packed
metadata writes at the selected key, position metadata writes outside the
binding word, and auxiliary storage writes. A refresh can write economic
words only at a distinct branch key. The creation projection omits metadata
initialization and projects the whole struct assignments in source field
order. Those assignments are modeled as source-level word effects.

## Execution premises

- Interpret the symbolic addresses in one index instance with disjoint
  physical words wherever the proof distinguishes addresses. This includes
  distinct mapping keys and struct offsets, distinct mappings and
  auxiliary slots, and separate ledger storage. The replay checks solc's
  layouts. Collision freedom for the accessed hashed slots is a premise.
- Use successful, authorized calls with the actual counter values, fresh
  successor keys, valid operands and checked arithmetic. Between creation
  and request, the writer census identifies `_create` as the sole
  position-binding writer. Other creations must have distinct IDs. The
  optional history can contain arbitrary economic changes subject to that
  binding restriction. The composed request/service trace is adjacent at
  the modeled cuts. In a later service with intervening economic changes,
  apply `service_catalogue` at its own entry and use the REP observed there.
- Supply actual ordered writes from the touch, detach, insertion, repair
  and bookkeeping calls. Refresh destinations must be branch keys distinct
  from the selected leaf, including fresh branch allocations. The proof
  uses this key separation and the source layout to derive unchanged
  reads. Successful tree traversal, promotion, fee accounting and the
  full Catalogue/ServiceFrame tree correspondence remain execution inputs.
- The service takes Ready with a positive retained target, returns the
  original ID, reaches the nonzero-pointer and nonretired arm of
  `accountOf`, and finishes checked pricing and replacement. Any failure
  or full retirement falls outside the partial suffix. The proof
  abstracts the live-account guard and uses the resulting direct REP and
  commitment reads. Subsequent owner withdrawal and independent economic
  writes are outside the cut.

The result is a source-bound storage projection. It uses execution
correspondence at the cuts and for realized side writes in place of a
bytecode interpreter. No premise equates the endpoint binding or REP reads.

## Focused replay

Run from the checkout root with native solc 0.8.35 and Lean 4.28.0.

```sh
python3 -IB formal/solidcore/inv09/PositionStorage/check.py \
  --solc /tmp/zoltar-solc-0.8.35 \
  --lean /tmp/zoltar-solidcore-run/lean-4.28.0-linux/bin/lean
```

The checker pins the production source closure at
`f0c26b3d710af1ef98b4db5c20e25cb8ee9eca1f`, checks writer and call
bindings and the storage layout, then regenerates and checks the required
Lean modules in scratch and audits the transitive axioms.
