# Current REP delegated transfer

`Rep039DelegateProved.lean` refines the complete current REP public
`transferFrom(address,address,uint256)` by name and selector `0x23b872dd`.
The checked body assigns the spender directly from `msg.sender`, spends the
allowance, invokes the actual private transfer and returns `true`. It does
not use the historical `_msgSender()` fetch. The proof checks the current
allowance layout and complete getter, approval and spend helper bodies.

## Initial physical conditions and complete call

`publicTransferFrom` derives a successful complete named call from physical
books, finite account-slot separation, valid endpoints and caller, sufficient
balance, word-sized circulation and a bounded physical allowance word.
The finite branch additionally needs sufficient allowance, nonzero spender
and allowance-key separation from the tracked balances and both supply words.
The maximum-word branch performs no allowance write and retains the original
conditional separation and nonzero-spender premises.

`actualTransferFrom` classifies an observed complete successful call. Given
the decoded-word bounds, initial physical books, bounded allowance word and
the same conditional storage separation, it derives sufficient balance,
sufficient physical allowance, the exact `true` return, the moved physical
balance ledger and both supply words unchanged. The endpoint and finite
spender/allowance guards follow from success. There is no initial
theoretical-supply bound, solvency or immutable-owner equality premise in
this standalone result.

`selectorEqualsName` checks the current selector and relates its complete
checked-contract call to the named entry for any context, fuel and word-valued
arguments. Private allowance execution follows the actual nested mapping
slot, checked guard, unchecked subtraction after the guard, approval helper
with event emission disabled, and subsequent transfer. Complete public
failure proofs restore the original state when a later transfer fails,
including any allowance charge already executed in its prefix.

Fifteen native selector cases retain balances, both supply words, the actual
allowance word, sentinel storage, return value, event count and transfer
amount. They cover finite and infinite allowances, inadequate allowance,
a later insufficient balance, self-transfer, zero amounts, zero endpoints,
nonpayable value, maximum-word and maximum-finite allowances, and a theory
word outside the earlier history's initial-solvency domain. They preserve
the source-model boundary where a zero spender fails the finite approval
branch but can pass the maximum-allowance branch. This behavior is not
replaced with an unconditional nonzero-spender premise.

## Replay and remaining history boundary

Use the exact two generated input hashes and pinned environment from
[BURN.md](BURN.md):

```sh
python3 -B formal/solidcore/inv39/Current/replay_burn.py "$MODELS" "$SOLIDCORE" --with-delegate
```

This selects delegated transfer plus the unchanged [public transfer](TRANSFER.md),
[history](HISTORY.md), [mint/capacity](MINT.md) and burn roots. Their previous
options and default remain available. `--dry-run` authenticates and stages
sources but checks no Lean proof. Nineteen runner tests retain previous
cases and check delegated-root closure and CLI precedence. The combined root
retains all thirty previous selector cases and thirteen mixed-trace cases,
for forty-five selector cases in total, with recursive axiom audits.

This result does not yet add normal delegated transfers to the earlier
one-initial-ledger history: deriving their allowance-word bounds and
conditional key-separation obligations across approvals and signatures
remains open. Exact physical allowance evolution for a larger interleaved
history, other successful token methods, canonical lifecycle and
coordinator/world correspondence also remain open. No entire UNI-03/06/08/09
claim is added; coverage remains **52/74**. Historical INV-39 evidence and
all existing current proof roots are unchanged.
