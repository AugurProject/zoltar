# Current REP public transfer and interleaved histories

`Rep039TransferProved.lean` refines the complete current REP public
`transfer(address,uint256)` by name and selector `0xa9059cbb`. Its checked body
assigns `owner = msg.sender` directly. The historical `_msgSender()` helper and
hoisted fetch are absent from this source and are not used by the new proof.
The current source, exact model hashes and historical proofs are unchanged.

## Complete public call

`publicTransfer` derives the actual private movement, `true` return, physical
balance update and unchanged theoretical supply from initial physical books,
finite slot separation, valid nonzero endpoints, sufficient balance and
word-sized circulation. It covers self-transfer without requiring distinct
endpoints. The old balance algebra handles debit-before-credit aliasing.

`successfulTransfer` derives the endpoint and debit guards from an observed
complete successful named call. It does not assume nonzero endpoints or
sufficient balance. Its result has the exact physical moved ledger, `true`
return and both physical supply words unchanged. The standalone theorem does
not require a theoretical-supply bound or initial solvency. Public transfers
do not require the immutable owner to be the sender.

`selectorEqualsName` checks the current selector and relates its complete
checked-contract call to the named entry for any context, fuel and word-valued
arguments. Ten selector fixtures retain balances, both counters, sentinel
storage, return value, event count and transfer amount. They cover non-owner
callers, self-transfer, zero amounts and endpoints, insufficient balance,
nonpayable value, maximum-word and full-balance transfers. A fixture with
zero theoretical supply and positive circulation retains the standalone
transfer theorem's broader domain.

## Larger history without changing the prior history

`Rep039TransferHistory.Call` embeds the preceding mint/burn/reverted `Call`
and adds actual successful public transfers. `Execution.ofPrior` embeds every
previous execution without dropping its premises or changing its outcomes.
All prior history definitions, theorems and seven trace fixtures are unchanged.

The extended `Execution.linked` and `mintBudget` derive physical prefix books,
solvency, word bounds and the same cumulative mint budget from one initial
ledger and one finite slot-separation footprint. Transfers contribute an
unchanged supply transition, even though they emit `Transfer`. They neither
consume nor replenish unused mint capacity. Mint/burn owner-domain facts and
decoded-word conditions retain their earlier scope; transfers have ordinary
address-sized caller/recipient conditions and no owner-equality premise.

The extended proof-carrying recorder delegates mint/burn calls to the prior
recorder and executes actual current public transfers. It checks ABI and
participation conditions for normal transfers, not balances or numerical
readiness. Reverted transfers use the generic full-state rollback proof.
Six further native traces interleave transfers, self-transfers, mints, burns
and failures. They cover cap exhaustion, maximum words, zero cases and an
explicitly insolvent initial state outside the history's solvency premise.
The combined root retains all twenty earlier selector fixtures and seven
trace fixtures, for thirty selector cases and thirteen mixed-trace cases.

## Replay and remaining correspondence

With the pinned inputs and environment from [BURN.md](BURN.md), run:

```sh
python3 -B formal/solidcore/inv39/Current/replay_burn.py "$MODELS" "$SOLIDCORE" --with-transfer
```

This selects transfer plus the unchanged [history](HISTORY.md),
[mint/capacity](MINT.md) and burn roots. Their previous options and default
remain available. `--dry-run` stages sources and checks no Lean proof.
Eighteen runner tests retain the previous cases and check the new closure and
CLI selection, including stronger-root precedence when flags are combined.

Successful delegated transfers, approvals, signatures and initialization are
not yet classified by this extended history. Canonical owner/deployment
provenance, enclosing caller rollback and coordinator/world embedding remain
open. These are source-interpreter decoded-call refinements, not a bytecode
or complete lifecycle equivalence. Coverage remains **52/74**; no complete
UNI-03/06/08/09 claim is added.

The optional `--with-delegate` root adds the [current delegated-transfer
refinement](DELEGATE.md), preserving this transfer history and its initial-ledger scope.
