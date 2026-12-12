# INV-67 for positive calls and zero burns that release no units

`prefix_no_profit` proves that at every finite prefix, raw collateral paid to the actor plus all its individually requested public redemption quotes is at most the raw collateral it deposited. The actor can receive the minted shares or direct them to another beneficiary on any purchase. Opening cash and carry may be positive, other holders may share the same questions, and a burn may redeem the last book units. The same theorem proves that every positive holding has deadline zero and no frozen claim. [Lean theorem](Proof.lean)

The prefix contains successful purchases and positive complete-set redemptions, with any number of zero burns that leave the settlement accounting unchanged. The zero-burn guard checks the selected question at the actual burn clock. It allows expired or scheduled questions with zero units, questions that have yet to mature, and questions already frozen. A committed zero burn on an unfrozen mature question with positive units belongs to the separate reservation analysis. [Zero-burn reservation](../Reservation/README.md)

The source pulls the entire book deposit from the caller and mints all three outcome amounts to the named recipient. `batch_actor` and `recipient_balances` project that address-keyed mint onto the payer’s actual balances. A self-purchase increases each outcome balance by the issued amount. A purchase for a different beneficiary leaves all three payer balances unchanged. On either route the selected question receives the same credited units, supply and cash, and the payer’s deposit counter increases by the full amount. [Recipient binding](bind_recipient.py) · [Lean proof](Proof.lean)

The induction tracks actual holdings, question histories and the scaled portfolio budget together. For each purchase it applies the existing ordinary public mint’s potential bound and proves that crediting fewer shares to the actor can only reduce the resulting potential. At a positive burn, the three checked subtractions require enough of every outcome in the payer’s actual position. The question history derives the active unscheduled route, so the proof can use the corresponding public payout and writes. Zero burns that release no units preserve both counters and the budget. The argument applies independently at each call, allowing arbitrary interleavings of beneficiary purchases, self-purchases and burns. [Public calls](../PublicRun/Correspondence.lean) · [Scheduled claims](../ScheduledClaims/Selection.lean)

At the endpoint the proof reads each question with its recorded deadline, frozen data and supplied timestamp. It accepts both public stored and through-clock quote branches with a valid clock and zero effective fee debits. For a positive position the source read equals its ordinary quote. A zero-share read returns zero on every applicable branch. Opening frozen token rows can be included separately from the active book’s weight. They begin with zero actor holdings and stay unchanged across these calls. The theorem sums the successful individual reads against a single endpoint. [Quote routing](../PublicQuote/Correspondence.lean)

## Applying the result

Use one existing operational, unsealed, funded book with zero opening actor holdings. Match each paid purchase to its payer, recipient and issued shares, each burn to its three actual balances, the settlement writes and cash send to the successful source branch, and the token and question keys across calls. Include every actor position once in the observation list.

Supply the well-formed accounting boundaries used by the portfolio theorem. They include supply and aggregate unit bounds, backed carry and the funding target. The bookkeeping clock in the ordinary accounting projection is fixed; the physical clock may advance between calls when fee materialization and the endpoint’s effective fee read leave all economic quantities unchanged. The sequence excludes fork transitions, fee accrual, reporting, share transfers and other intervening operations. A purchase fee paid separately is outside the book deposit count. Establishing these projections for every deployed EVM transaction, and bounding an effective partial reservation on a zero burn, remain separate obligations.

## Replay

From the repository root with Lean 4.36.0 and native solc 0.8.39 on PATH, run

```sh
bash formal/solidcore/inv67/OrdinaryPrefixes/replay.sh
```

Set `LEAN` and `SOLC_039` to select the binaries. The replay verifies the payer-to-recipient forwarding and ERC-1155 balance keys, the ScheduledClaims source dispatch and arithmetic/quote source bindings, rebuilds the imported Lean modules in scratch space and checks five theorem axiom reports.
