# INV-21 Winner cursor

This runner checks INV-21 on main `4e35331bccf864d51559617cd82986ab517b20bc`. There the
bid engine is the clone `SecurityPoolRepairAuction` (#1923). The cursor is
`nextUnclaimedWinningBid`, which calls `_nextUnclaimedWinner` (lines 368-373 and 434-443). The
per-bid flag is `claimed`, and each tree node caches `claimedWinningLots`. The historical model
named these `feesRemoved` and `cache`. The cursor model is unchanged. One operation was added:
on main, `claimBid` also marks a bid without filled lots.

## Catalogue clause and coverage

[Catalogue](../../../docs/reference/invariants.html#inv-21) at `4e35331bcc`, verbatim:

> From a frozen auction book, repeatedly requesting the next unclaimed winning bid visits each
> remaining winner exactly once in price and time priority. A winning claim between cursor
> calls removes that bid from future results. Bid settlement alone preserves cursor
> eligibility. Bid IDs themselves need not increase.

| Sentence | Theorem |
| --- | --- |
| Each remaining winner once, in price and time priority | `public_history`: results are pairwise in (minimum REP, bid ID) order with no repeated ID, every live winner at the terminal call is visited, and the sweep takes at most the initial live-winner count plus one call |
| A winning claim removes the bid from future results | `catalogue_updates`, second conjunct |
| Settlement alone preserves eligibility | `catalogue_updates`, first conjunct (`refund_cursor`) |
| IDs need not increase | A remark, not an obligation. The fixture examples in [Inv21Fixture.lean](Inv21Fixture.lean) (lines 18-19) return bid 2, then bid 1. |

`empty_claim_cursor` is new. A first claim of a bid without filled lots, which main's `claimBid`
also records, sets its flag and changes no cursor read: such a bid is never a live winner, and
no counter changes. `empty_claim_fixture` checks this for a losing bid.

## Changed statements

- **`Update`:** gains the constructor `claimEmpty`, with premises: registered slot, `s.fill cap = 0`,
  and the flag still clear. Previously only positive-fill claims set the flag. On main every
  first claim does (`claimBid`, lines 275-280). `updates_preserve` covers the new case. No
  existing theorem statement changed.
- **`History.beforeFirst`:** now also represents bids claimed before finalization. Before
  finalization `bidPosition` reports zero fill, and only a settled bid can be claimed. A bid
  settles before finalization only with a positive `earlyRefundAttoEth`, so by INV-54
  (`inv54/Current`, `public_catalogue`) it fills zero lots at the frozen close. Each such
  claim is therefore a `claimEmpty` update from the initial snapshot, and the counters stay
  zero.

## Source correspondence

[check.py](check.py) first runs the INV-51 binding ([inv51/check.py](../inv51/check.py)). That
binding pins the auction's import closure and the catalogue to main, and checks:

- the tree statements and `claimBid`'s path loop;
- a storage writer census of every function;
- the compiler layout.

It then checks the INV-21 property text. It also checks, statement by statement, the cursor
read `nextUnclaimedWinningBid`, `_nextUnclaimedWinner`, `_unclaimedWinningLots`,
`_acceptedPrefix` and `_bidPrefix`, and that both cursor functions are `view`.

| Source | Projection |
| --- | --- |
| `nextUnclaimedWinningBid`, `_bidPrefix` | Cutoff zero at the start, otherwise the raw prefix plus the bid's raw lots (`locate`, `Slot.stop`). |
| `_nextUnclaimedWinner`, `_unclaimedWinningLots`, `_acceptedPrefix` | `search`: stop at the sentinel or when the subtree ends at or before the cutoff. Also stop when clipped accepted lots minus the node counter are zero. Then left, own (`cutoff < stop`, not claimed, positive accepted fill), right. |
| `claimBid` | The first claim sets `claimed`. With positive fill it adds the fill at every node on the `_before` path to the bid (`Snapshot.claim`, `removalPath`). Otherwise it does nothing further (`Snapshot.claimEmpty`). |
| `refundBid` | Writes only `settled` (`Flags.refund`). |
| `finalize`, `submitBid` | The tree, bids, `bidCount` and `clearing.filledLots`, the fixed cap, are frozen after finalization. The writer census checks that. |

Ledger routing (`SecurityPoolCapitalLedger.claimRepairAuctionBids`, lines 127-135, and
`takeOverRepairAuctionBid`, line 385, delegating to
`SecurityPoolCapitalRepairAuctionDelegate.claimBid`, line 54) reaches `claimBid` once per first
claim. A reverted outer call contributes no projected writes. The correspondence from EVM
execution to the decoded snapshots, gas sufficiency and successful reads are execution premises,
as before.

## Replay

```sh
LEAN=/path/to/lean SOLC_039=/path/to/solc-0.8.39 python3 -B formal/solidcore/inv21/check.py
SOLC_039=/path/to/solc-0.8.39 python3 -B formal/solidcore/inv21/test_check.py
```

The INV-51 decoded-tree modules are pinned by content digest. The INV-21 modules build with
warnings as errors. The listed theorems are audited against `propext`, `Classical.choice` and
`Quot.sound`. [test_check.py](test_check.py) mutates the cursor statements in memory and checks
that each mutation is rejected.
