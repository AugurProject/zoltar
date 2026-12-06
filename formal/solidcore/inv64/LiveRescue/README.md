# INV-64 at the live-position read

`Inv64.LiveRescue.catalogue` proves both implications of the catalogue safety
property for every projected deposit at the live-position read, including
the two REP implementations used by the configured profiles. The replay
compiles the Solidity sources at `007d38df2d340043442fd757e9dc2a3a08d80bff`.
It extracts the distress comparison, freshness comparison and complete
backing comparison from the compiler AST into Lean. The existing INV-64
binder checks the surrounding statements, the floor and ceiling operations,
the entry selectors and owner resolution, the same-ID replacement, the
index clock readers and the token call. The price-history binder checks
the compiler-resolved writers of the cached and observed price words.

For a position with a positive commitment below the liquidation price and
a positive security multiplier, a stale timestamp or deposit below the
exact conservative-price shortfall yields failure. The frame restores the
entire projected opening, including both clock reads at the same timestamp.
When the price is fresh and the amount meets the threshold, the guards
admit the deposit at equality. The separate `threshold` theorem proves the
biconditional for every amount when the remaining calls and arithmetic
complete. In particular a successful combined deposit must also complete
its target update.

The success theorem derives the two guard conditions from the result.
It proves the recomputed price, unchanged commitment, ID and owner, and
the exact increase in indexed principal. Completed price-writer history
establishes that the installed index observed the current liquidation
price while the ledger was open and fresh. The public clock getters
therefore return zero for every value of the prior epoch and clock floors.
The other indexed positions are unchanged in the ownership projection.

The token frame covers repository child REP, testnet genesis stand-ins and
the configured Yes and No Augur REPv2 child tokens. Each successful transfer
writes only the source and destination balance slots. This conclusion covers
aliased endpoints and requires no total-supply or aggregate-balance premise.
The replay verifies the configured genesis token, logger and universe records
and the current deployment manifests with the existing genesis evidence checker.

## Application to a deposited position

The starting point is the effective owner's live position after checkpoint
and settlement. Application to a transaction requires the installed ledger,
index, token and observed storage at the same call cut, a canonical
nonaliasing owner-to-live-position map, and ordinary EVM call-frame rollback.
For a sponsored operation the cut follows report acceptance and any earlier
batch items. Caller resolution, settlement and the transfer must identify
the same effective owner. The price history must describe that installed pair
and the accepted report must supply the two cached prices, a valid
uncertainty and the actual expiry. The projection groups all additional
arithmetic and call failures into one completion flag. The successful target
suffix on the combined selector only changes the owner's health target.

The [settlement execution proof](../SettlementExecution/README.md) traces the
checkpoint, claim, touch and same-ID replacement under the live-tree and
installation premises. The [configured genesis evidence](../README.md#genesis-rep-transfer-evidence)
identifies the external token and its successful logger path. Instantiating
the theorem for an actual deployment requires those bindings. The Zoltar
constructor also admits other genesis token code after a supply read. Its
checks alone cannot establish that an arbitrary such token preserves other
owners' balances or refrains from callbacks. A bytecode-to-projection
refinement for arbitrary transactions is still open.

## Replay

Run from the repository root with native Solidity 0.8.35, Lean 4.36.0 and Git
history containing the published proof baselines.

```sh
python3 -IB formal/solidcore/inv64/LiveRescue/replay.py \
  --lean /path/to/lean --solc /path/to/solc
```

Pass `--records /path/to/records` to reuse the five digest-checked Blockscout
responses offline. The runner rebuilds all imported Lean modules in temporary
storage and compares the six local axiom reports with their expected sets.
