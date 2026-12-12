# INV-09 retirement service

`Inv09.Service.successful_service_preserves_demand` applies from the ledger's call to
`commitmentIndex.retire` through the successful end of `_serveRetirement`, including
the final replacement of a partial exit. It proves that the post-service full
eligible sum covers the demand read at that call, at the same conservative price.

## Source correspondence

- `FullRead.exactSum` reuses the decoded-storage cursor proof for the three full
  cohort reads and the checked additions. `ready_guards` derives the demand,
  priority and reduction inequalities from a normal Ready preview. The
  reduction uses the checked subtraction of the retained target from live
  commitment. When demand exceeds healthy commitment the preview cannot reach
  Ready. The guard's saturating spare is therefore the exact difference in
  the Ready branch.
- Ordinary creation and authorization, ledger replacement (including deposit),
  lifecycle withdrawal, fork choice import, and the final takeover source and
  receiver writes use `maximumHealthyPriceOf` with the ledger multiplier.
  Positive cure replacements call `repBackedAmount` directly with the new
  commitment as divisor. These all use the same two floor divisions. The
  model applies to positive live commitments and successful arithmetic.
- Repair-auction installation stores a per-lot price on the aggregate.
  Materializing a standalone winner copies the price and subtracts proportional
  REP and commitment from the aggregate. The exact first-division congruence
  checked at installation cancels the lot factor in both divisions.
  `lot_price` and `remaining_cohort_key` cover the positive winner and residual
  counts. Merging with an existing position prices the resulting REP and
  commitment directly.
- A full exit has no final live leaf and needs no repricing witness. In a
  partial Ready exit, `retire` writes the saved target into commitment, leaving
  REP unchanged. `_reinsert` clears the retained word and moves the position
  into batch zero. The leaf can still have its old price at that intermediate
  point. The ledger reads the new commitment and unchanged REP for the same
  position and replaces its key. `final_boundary_healthy` derives health at the
  service price from the incoming writer and successful replacement.
- The selected service suffix passes `demandAttoEth` and `conservativePrice`
  to the index and leaves those words unchanged. The index service calls,
  account readback and final replacement have no external callbacks that
  update ledger demand or price. The snapshot is after any accounting
  checkpoint or optional cure in the caller.

## Residual assumptions

- The theorem takes a writer certificate for the incoming healthy partial leaf.
  Recovering that certificate requires identifying the audited producer,
  the same ledger multiplier and preservation of the observed leaf words
  through subsequent operations. The checker verifies the current source
  closure and indexed call sites. It does not derive certificates from
  arbitrary EVM storage or prove reachability. Repair-auction certificates
  also use the observed lot accounting and successful products.
- The caller supplies the linked storage observations for the preview's
  actual roots, including the zero-current-root case, their ordering, and the
  selected account's leaf membership. The final tree witness supplies the
  leaf multiset frame across touch, promotion, detach, reinsertion and rekey.
  The proof does not establish that frame or the resulting cache and ordering
  invariants from arbitrary storage.
- The decoded earlier-reservation word is arbitrary nonnegative input.
  Fenwick consistency and queue priority across mutations remain separate
  obligations. Backing preservation for Ready needs only the guards applied
  to that word.
- The checker pins the Solidity implementation of floor `Math.mulDiv`.
  Lean uses its arithmetic contract on successful inputs, without verifying
  the assembly. It assumes successful preview, service and (for partial
  exits) final replacement. Public transaction authorization, custody,
  revert behavior, entrypoint checkpoints, and later changes in demand or
  price are outside this projection.

## Run

From the repository root, with native solc 0.8.39 and Lean 4.36.0:

```sh
python3 -IB formal/solidcore/inv09/Service/check.py \
  --solc /tmp/zoltar-solc-0.8.39 \
  --lean /tmp/zoltar-solidcore-run/lean-4.36.0-linux/bin/lean \
  --imports /path/to/checked/current/inv09/modules
```

Supply the current checked `Completion.olean` and its dependency objects in
`--imports`. If omitted, the checker builds the current dependencies in
scratch. It uses the parent source pin, checks the service-specific binding
with the native solc AST, and checks the Service proof, examples and axiom
dependencies. Historical replay is deferred.
