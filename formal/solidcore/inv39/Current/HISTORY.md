# Current REP public-call histories

`Rep039HistoryProved.lean` links finite histories of complete current REP public
mint/burn calls and observed reverted calls to the physical supply and balance
ledger. It includes the earlier [mint/capacity](MINT.md) and [burn](BURN.md)
roots, their exact generated inputs and all twenty selector fixtures.

## Admitted calls and derived guards

A successful mint/burn entry records the actual decoded named-call result,
word-sized caller and amount, address-sized participating account, and the
immutable-owner equality for that call. These are explicit call-domain
conditions. It does not record nonzero-account, sufficient-balance, cap,
intermediate-readback or successful-statement premises.

`successfulMint` derives the nonzero recipient and cap guard from the completed
current call. `successfulBurn` derives the nonzero account and sufficient
physical balance. Both then derive the physical ledger update and supply
words through their complete generated public bodies. The shortage proofs
reuse the current inherited ERC20 body with the current generic word reader;
they do not import the obsolete public mint/event binding.

A reverted entry can have any target, context, arguments and fuel. It records
only the actual reverted outcome. `Rep039Rollback.call` derives equality with
the entire initial state from the checked-contract call semantics, including
return-coercion failures and nonpayable entry rejection. The history does not
assume a per-call rollback identity. This generic theorem and its supporting
lemmas have only standard Lean axioms.

## One initial ledger and one footprint

`Execution.linked` takes one initial physical `Books`, a word-sized theoretical
supply at least as large as initial circulation, and one `SlotSeparation` for
all participating accounts. It derives every later physical readback,
solvency bound and theoretical-supply word bound, plus the exact abstract
supply transition for each actual call. Reverted calls contribute an unchanged
transition. No hash-injectivity claim is made outside the finite footprint.

`mintBudget` reuses the unchanged `Inv39.accountingHistory` algebra. At every
completed prefix, physical theoretical supply minus circulation equals initial
unused capacity minus the sum of successful mint arguments. That sum is
bounded by initial unused capacity. Burn does not replenish it. Mint entries
come from decoded successful calls; an attempted mint or a transfer event
cannot add to this sum.

`record` executes the complete current public call and constructs its checked
`Call` witness. `trace` assembles an `Execution` witness. The recorder checks
only the stated ABI, participation, zero-value and owner-domain conditions for
normal calls; it does not precheck balances or the cap condition. Reverted
calls are recorded directly. A static absence, unmatched interaction, fuel
failure or normal call outside the stated domain gives no recorded trace.
`Trace.ledger` and `Trace.budget` apply the initial-ledger results to these
proof-carrying traces.

Seven native trace fixtures retain physical counters, two account balances,
sentinel storage, event count, successful mint/burn sums and attempted-call
count. They cover mixed successes, insufficient balance, cap rejection,
overflow, zero amounts, nonpayable value, maximum-word exhaustion, empty
ledgers and zero accounts outside the participating footprint. One fixture
starts insolvent deliberately: after the original-state underflow rollback,
a smaller burn can succeed while the state remains insolvent. It lies outside
the initial-solvency premise, which is not removed or silently inferred.
All twenty earlier single-call fixtures remain unchanged.

## Replay and remaining correspondence

Use the same two exact generated model hashes, pinned main `4e35331bcc`,
SolidCore `e35dfa436c3855f16a9ed15d251ec5c640dd4399`, Lean 4.36.0 and locked
front end documented in [BURN.md](BURN.md):

```sh
python3 -B formal/solidcore/inv39/Current/replay_burn.py "$MODELS" "$SOLIDCORE" --with-history
```

This selects the combined history, mint and burn root. The default burn root
and opt-in mint root remain available. `--dry-run` authenticates and stages
sources but checks no Lean proof. Seventeen runner tests retain the previous
fifteen cases and check the history closure and CLI root selection.

The history admits normal mint/burn calls and observed reverted calls. It does
not yet classify successful transfers, approvals, signatures or initialization,
or derive owner provenance across a canonical creation-to-call history.
Embedding these standalone outcomes in coordinator/world execution and
excluding an enclosing caller's reverted subtree remain open. No entire
UNI-03/06/08/09 claim is counted complete; coverage remains **52/74**. Historical
INV-39 models, proofs, fixtures, source hashes and entrypoints are unchanged.

The optional `--with-transfer` root adds the [current public transfer and
interleaved history refinement](TRANSFER.md), embedding this history unchanged.
