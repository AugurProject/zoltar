# Current REP approval and delegated-transfer histories

`Rep039AllowanceHistoryProved.lean` combines actual successful current REP
public approvals and delegated transfers with arbitrary observed reverted
calls. The proof derives every intermediate physical ledger and storage-word
bound from one initial state and a fixed separated account/allowance footprint.
It retains all earlier current REP roots and exact generated-model pins.

## Exact writes and initial-state induction

`transferCallFramed`, `delegateBodyFramed` and `publicTransferFromFramed`
follow the same complete current bodies as the earlier transfer/delegation
proofs and additionally expose exact physical storage. A delegated transfer
first executes the actual finite/infinite allowance branch, then the actual
sender and receiver balance writes. No source body or earlier theorem changes.

`actualDelegateWf` derives normalized storage after an observed successful
complete delegated call from initial physical books, bounded total balances,
address/amount bounds, key separation and one initial storage invariant.
The old allowance bound follows from that invariant. The endpoint, finite
spender/allowance and balance guards follow from the observed successful call.
No per-step allowance readback, sufficient-balance, nonzero-spender or
execution-readiness premise is added. In particular, the source's maximum
allowance branch still performs no allowance write and permits the existing
zero-spender source-model case.

`AllowanceHistory.Execution.linked` interleaves successful complete approvals
and delegated transfers, plus arbitrary complete reverted calls. Its initial
conditions are one physical balance ledger, normalized storage, a word-sized
total balance, account-slot separation and separation of the participating
allowance keys from those balances and both supply counters. Participation is
recorded against fixed predicates for accounts and owner/spender pairs. The
pair-separation condition is explicit; it does not assert mapping hash
injectivity or collision freedom for arbitrary addresses.

Induction derives the moved physical balance ledger, normalized storage and
bounds for all storage reads at every represented prefix. It also derives
unchanged total balances and unchanged circulating/theoretical supply words.
The theorem needs no initial theoretical-supply bound, solvency or immutable
owner equality. Reverted calls restore the full original state through the
existing generic rollback theorem, including any earlier allowance charge
inside a rejected call.

The executable recorder executes each actual named call before constructing
its proof-carrying step. Normal-call checks cover only decoded input bounds,
participation and zero sent value; it does not test affordability or manufacture
an allowance-readiness witness. The trace's ledger theorem applies the same
one-initial-state induction.

## Native cases and replay

Eight actual mixed traces cover finite spending, an insufficient balance after
an allowance charge, insufficient allowance, replacing an allowance between
spends, infinite allowance across repeated spends, zero-owner/nonpayable
approval rollback, zero-value spending and the maximum-allowance zero-spender
case. Observations retain physical balances, both supply words, two allowance
keys, sentinel storage, event count and the recorder's abstract balances.
All fifty-four prior selector cases and thirteen prior mixed-trace groups
remain unchanged.

Use the exact pinned environment in [BURN.md](BURN.md):

```sh
python3 -B formal/solidcore/inv39/Current/replay_burn.py "$MODELS" "$SOLIDCORE" --with-allowance-history
```

This selects the combined history plus all previous current REP roots.
Default and earlier options remain unchanged. `--dry-run` authenticates and
stages sources but checks no Lean proof. Twenty-one runner tests retain the
existing rejection cases and check the additive root and CLI precedence.
Recursive axiom audits allow only the existing standard axioms and checked
native Boolean decisions.

## Remaining boundary

This combines approvals and delegated transfers only. Successful mint, burn,
ordinary transfer, permit and initialization calls are not yet all interleaved
in this history. It proves exact per-call storage and physical balance
correspondence, without claiming a complete abstract allowance-map history
or canonical lifecycle/coordinator-world adoption. No entire UNI-03/06/08/09
claim is added; coverage remains **52/74**. Existing premises, pins, tests,
counterexamples and historical evidence are unchanged.
