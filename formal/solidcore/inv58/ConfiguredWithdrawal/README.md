# INV-58 withdrawal with configured genesis REP

The two mainnet profiles configure Augur REPv2 as genesis REP.
Both the escrow and OpenOracle call its public `transfer` from their own
balances on a REP withdrawal. That entry debits the caller, credits the
destination using its balance **after** the debit, emits the event, and
calls the Augur logger. It returns true on success. A rejected logger call
reverts the token writes. Neither direct send uses the allowance mapping.
The same-account case therefore restores the original balance even for the
largest representable opening word.

[Direct.lean](Direct.lean) checks that those writes and the logger outcome
give the same result as the transfer in the [withdrawal accounting
proof](../Withdrawal/README.md). `single` derives the authorization guard
and exact accounting for the oracle credit and residual balance at the
public return. `batch_projection` applies the REP leg to the actual return
of the collateral leg. That leg preserves both REP sender balances.
`retry` proves that rollback restores the original accounts and any caller
can subsequently deliver the supported, deliverable leg to the sponsor.
Its accounting result frames the oracle claim and balances of the other
asset. The example releases five collateral units from the oracle and two
from the escrow. A failed REP logger call rolls the batch back, after which
the independent collateral delivery pays seven and the REP claim word
remains eleven.

The proof models the pinned token, universe and Augur logger code under
ordinary successful ERC-20 and EVM frame semantics. The logger checks its
caller and universe, reads the registered REP token and emits events.
Transaction-time runtime identities, constructor bindings and coherent
opening reads are deployment premises. The collateral leg uses the
existing withdrawal accounting model and needs the corresponding transfer
and balance-read behavior of the installed collateral. The recipient
restriction is independent of who supplies gas. Delivery requires the
selected token's calls to succeed.

## Replay

Run the following command using Lean 4.36.0 and native solc 0.8.35.
For offline replay, supply the two token and two universe Blockscout
smart-contract JSON records as `ADDRESS.source` using the checksummed
addresses in [the identity checker](../../inv64/check-genesis-rep.py).
Save the record for its `AUGUR` address as `augur.source`. Each record
is available at `https://eth.blockscout.com/api/v2/smart-contracts/ADDRESS`.
The replay runs the [manifest checker](../../inv49/GenesisFunding/check-external.py)
exactly as published at `7f150772e8`, against the deployment manifests of that
revision. It verifies both configured constructor words, source hashes and
runtime hashes.
The replay also checks the inherited Solidity bindings and the exact axiom
sets for all five new theorems.

```sh
python3 -IB formal/solidcore/inv58/ConfiguredWithdrawal/replay.py \
  --records "$records" --lean "$lean" --solc "$solc"
```
