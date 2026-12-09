# INV-64 clock readback at a fresh rescue

At a committed cut of the canonical ledger and its installed index, a fresh
ledger outside import mode has the same liquidation price as the index's
observed price. The distinction matters when a child accepts a report during
imports. Its cached price changes immediately, while its index can still
hold zero or an earlier price.

At construction all four storage words start at zero. In
`SecurityPoolCapitalLifecycleDelegate.acceptPrice`, a successful report
writes the price and expiry and calls `observeHealthy(liquidationPrice)` when
the ledger is open. The index stores that argument in `observedPrice`.
Beginning imports suspends the agreement condition. Finishing imports clears
the flag and observes the cached price if it is still fresh. If the report
expires exactly at sealing, advancing the block timestamp cannot make it
fresh again. The next fresh report synchronizes the prices. Reverting an
enclosing call restores its entry storage. The proof applies at completed
writer cuts and uses ordinary contract storage, authenticated ledger/index
wiring and nondecreasing block timestamps.

`fresh_observation` checks this induction. After a successful distressed
deposit the ledger passes the recomputed maximum healthy price to the index
for the original ID. The backing guard places that price at or above the
conservative price. The published price inequality places the liquidation
price at or below it. Therefore `_distressObservation` returns zero at its
first comparison against `observedPrice`. `rescue_clocks` derives zero for
both public clock reads for arbitrary position epochs, auction start floors
and restart values. The proof also covers sealing while fresh and a seal at
exact expiry followed by a new report.

This result concerns the clock clause at a fresh, repaired leaf. Applying it
to a deposit requires the successful same-ID replacement and the observed
price and leaf reads from that installed pair. The existing
[settlement proof](../SettlementExecution/README.md) addresses replacement,
fee settlement and failure rollback. REP delivery and token identity have
their own premises.

## Replay

From the repository root with Python 3, Lean 4.36.0 and native solc 0.8.39:

```sh
python3 -IB formal/solidcore/inv64/ObservedPrice/replay.py \
  --lean /path/to/lean --solc /path/to/solc
```

At main `4e35331bcc` the replay reuses the parent INV-64 binder, which it requires to
be pinned to the same revision, and rebinds the published INV-64 guard,
replacement, prices and getter checks. It checks the compiler-resolved
direct writers of the four words, the two observation call sites and their
branch conditions, rebuilds the parent proof, and checks both local axiom
reports. The projection from the completed Solidity writers to the four
storage words uses ordinary Solidity source semantics.
