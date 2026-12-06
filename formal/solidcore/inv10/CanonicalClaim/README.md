# INV-10 clock reads at a canonical winning claim

For a successful first credit of a positive winning fill, a bidder with
no settled position gets the same observation, auction start, displayed
start, elapsed time and paid amount as the touched auction cohort. A
bidder with a live position keeps that position's ID. If an open
liquidation remains distressed, the complete read and the raw penalty
record are unchanged. A latest-healthy receiver that crosses into
distress opens at the claim time with zero elapsed time and paid penalty.
A merge that leaves the receiver healthy at a fresh price clears its
clock. These statements compare the same report and the same block time
at the claim boundary.

The [checked proof](CanonicalClaim.lean) connects the existing claim code
to inductions over the owner slots, independent floor and penalty mappings,
remaining auction inventory, and report and epoch writers. The ordinary
Solidity correspondence below interprets mappings and distinct struct
fields by their source semantics. It applies to canonical deployments and
committed calls. A reverting call restores its entry state.

## Bid, sender and receiving position

1. The ledger initializes once with an index bound to that ledger.
   Its public batch checkpoints before iterating the supplied bid IDs.
   Each iteration delegates in the ledger's storage context. The auction
   is read from the coordinator for this ledger's universe.
   `repairAuctions(universe)` returns that physical branch's auction.
   Finalization installs the same auction, its filled lot count, clearing
   REP per lot, and commitment per lot. Before finalization `bidPosition`
   can return only a zero fill. After finalization it returns the engine's
   recorded bidder and the difference of the two capped bid-prefix sums.
   This selects the bidder independently of the caller of materialization.
2. A repeated claim returns the slot immediately. A zero fill after the
   first claim updates the claim/count bookkeeping only. On a first
   positive fill, the delegate settles the recorded bidder, checks its
   exported flag, claims cohort fees, and reads that bidder's resulting
   position ID. Settlement touches a live leaf or clears an empty or
   retired slot. The fee calls do not write either clock. The resulting
   fresh or existing ID is recorded in that same bidder's slot.
   `sender_batch` proves equality of the entire projected result of a
   batch, even with repeated IDs, from the same state and timestamp for
   any two callers. This includes the bidder as caller.
3. From zero storage, every newly assigned owner slot obtains the fresh
   public ID allocated by index creation. The four assigning paths are
   ordinary authorization, an empty takeover receiver, import, and the
   empty winning receiver. A materialization into a live receiver stores
   its same ID. Settlement alone clears a slot. The separate cohort
   descriptor is installed once with another fresh ID. The floor writer
   runs only for a live receiver on a merge crossing. Direct takeover
   excludes the cohort and requires a nonzero adverse observation before
   it writes the penalty; this requires a bound node, hence an issued ID.
   The merge deletion also selects its own receiver. `Writers.coherent`
   therefore gives a zero floor and penalty at the cohort and at every
   future ID, even after earlier claims or unrelated takeovers.
4. Installation checks divisibility of scaled per-lot REP and stores
   count times each per-lot amount. The canonical multiplier and
   commitment minimum are positive. Each positive fill successfully
   subtracts its count from the descriptor and both exact products from
   the cohort's principal and commitment. Its index source keeps the
   cohort's price. An owner's ordinary economic mutation cannot select
   the descriptor through an owner slot. Direct retirement and takeover
   exclude that ID, and the adapter cannot settle as an ordinary owner.
   `inventory_words` proves the remaining balance and price equations
   after every such subtraction. `winning` constructs the existing
   claim theorem's winning inputs from the installation and report
   writers, the recorded bidder, the positive fill and the checked debit.

## Report, tree and clock writes

The origin starts with a zero report. A newly prepared child ledger and
index open import on creation. Accepted prices during import update the
ledger's cached liquidation price and expiry and leave the index at its
fresh defaults. Sealing observes that cached price exactly when it is
fresh at the seal timestamp. Every operating acceptance writes the new
cache and observes the same liquidation price in the bound index. At
expiry it first restarts the display clock. `operating_prices` permits
an expired unobserved quote after seal. `report_time` proves that the
latest observation and restart times are no later than the claim and that
a positive observed price has a nonzero epoch. An operating acceptance
increments the epoch even for an equal price or the same block timestamp.

At the index, fresh nodes have zero raw tags, newly allocated positions
have the current mutation epoch, a healthy suffix can write the current
epoch, and a push copies a parent's tag to a child only to raise the
child's tag, then clears the parent. Cure and clear can stamp the current
mutation epoch. In a credit the index first captures the touched cohort's
raw and mutation values. A live receiver replaces both locals with its
own touched maximum. A newly distressed crossing takes its predecessor.
The index writes the selected locals after insertion. `all_epochs` admits
these captures across subsequent writes. `path_bound` bounds the actual
raw leaf tag, any list of raw ancestor reads, and the independent mutation
word by the index epoch. This part needs no assumption about tree order.

To identify *which* observation reached a particular leaf, use the
source forest induction for [tree writes](../../inv09/LeafWriters/README.md)
and the [clock-tree lemmas](../TreeClock/README.md). Between mutations a
live position occurs once in its batch. Its effective raw observation is
the maximum from root through leaf. The sorted price/ID keys and endpoint
prices make `_observeHealthy` select exactly the healthy suffix in each
of active/current/next. A push preserves each descendant's path maximum.
Touch pushes the saved parent path root-first. Detach bypasses the selected
leaf and its parent after touch. Rotations push the displaced node and pivot
before moving their edges, so a sibling's tag cannot be inherited by a
different subtree. Insertion pushes the descent path before splicing the
untagged new internal node. Thus writing a new or smaller raw tag *after*
insertion has its intended effect. On a shared cohort/receiver path, source
exhaustion or residual reinsertion preserves the other position's epoch
before its subsequent touch. On distinct paths or in distinct batches,
the same parent/child induction frames the untouched position. Promotion
preserves the numeric batch, even when its traversal label changes.

The tag argument holds for each realized rotation. For the deterministic
tree model's height comparisons, the corresponding heights also fit the
stored uint16. Starting with an empty forest, a leaf splice or sibling
bypass changes a path height by at most one. Repair visits the saved
ancestors in order, while both child subtrees are already balanced. A
taller outer grandchild (including the equal case on deletion) calls for
one rotation; a taller inner grandchild calls for two. Inspecting the
three or four constituent subtree heights gives child differences at
most one again and a resulting height change of at most one at the next
ancestor. An AVL subtree of height at least two has both children of
height at least its height minus two. Induction therefore gives at least
`2^96` leaves at height 192. There are fewer issued positive uint96 IDs
than that, with one live occurrence per ID. The stored heights stay
exact at stable cuts; the additional levels temporarily exposed during
local repair likewise fit uint16.

## Public results

- **Standalone.** The stored receiver threshold is the cohort's copied
  threshold. Both epoch fields are copied. The raw floor and penalty
  are keyed independently by ID; the cohort and new ID have zero in
  both mappings. `standalone_read` consequently equates the actual
  post-claim owner read with the complete touched cohort read. It needs
  no replay of the cohort's individual prior observations.
- **Open liquidation.** A nonzero public entry observation implies
  distress at the observed price and a receiver cutoff different from
  the current epoch. When the merged position stays distressed the
  fresh-crossing arm cannot run. Neither floor nor penalty changes, and
  normalizing both receiver epoch fields to their former maximum preserves
  the first adverse observation. `open_read` equates the entry and exit
  public reads and the raw penalty entry. A historical stale rekey is
  covered at its own cuts by [ClaimClockWrites](../ClaimClockWrites/README.md).
- **New distress.** A healthy observation stamps the receiver's current
  epoch. While the report remains the same, ordinary rekeys, queue moves,
  transfers, fee and tree edits and penalty bookkeeping preserve that
  stamp; a clear can restore it. `first_crossing` proves that the first
  writer to lower this cutoff in the same epoch starts an auction at its
  own write time and zeroes the paid amount. The now-distressed receiver
  has an open episode at subsequent distressed credits. For a credit
  with the latest stamp, `fresh_start` gives the new observation epoch,
  auction and display start equal to the claim time, zero elapsed, and
  zero paid. The compensation formula clamps elapsed time to one hour.
  At a common later time on framed post-claim storage, the sender
  comparison is exact. The separate bidder-alone comparison holds at a
  common principal: when adding the lots takes a previously healthy
  receiver below threshold, the per-lot threshold itself must be below
  the observed price. The fixed-price cohort then has an adverse
  observation no later than the claim. Its age at the comparison time
  is at least the new auction's age. [ClaimComparison](../ClaimComparison/README.md)
  proves the floor and vesting inequalities including integer rounding.
- **Fresh healthy merge.** The shared ledger and index prices agree at a
  fresh operating cut. The delegate's final healthy clear writes the
  current index epoch. The raw tag and mutation epoch bound gives
  `healthy_clear`: the actual receiver's observation, auction and
  displayed starts, and elapsed time are zero. The guard checks freshness
  strictly; an expired cached price cannot clear an open episode.
- **Ordinary birth, import and relapse.** Ordinary and imported owners
  allocate new IDs, initialize their own cutoff and acquire no prior
  ancestor tag on insertion. During canonical imports the index has no
  operating observation. Fresh seal supplies the first applicable
  observation at the seal time; expired seal waits for the next operating
  acceptance. For a continuing receiver a healthy acceptance or valid
  healthy clear records recovery. Revisiting the same price after recovery
  cannot look up the earlier episode by price. The lookup uses the epoch
  following the stored cutoff; even a new crossing that explicitly writes
  the predecessor opens at that crossing's floor. The [first-observation
  proof](../FirstObservation/README.md) and [receiver-history
  proof](../ReceiverHistory/README.md) cover the birth, transfer and
  recovery sequences. Different epochs in the same block may have equal
  numerical timestamps. Remaining continuously distressed preserves the
  original episode.

The kernel checks the source projections and their stated readbacks.
The identification of each successful deployed Solidity writer with those
projections, particularly reciprocal tree links and the selected raw
path, is the hand-checked source induction above. The evidence supports
the catalogue at ordinary Solidity source semantics. A kernel-checked
refinement starting from arbitrary bytecode executions remains open.

## Replay

From the repository root with native solc 0.8.35 and Lean 4.36.0:

```sh
python3 -IB formal/solidcore/inv10/CanonicalClaim/replay.py \
  --solc /path/to/solc-0.8.35 --lean /path/to/lean-4.36.0/bin/lean
```

Replay pins the production source to
`019f9fc495821e9f28599f1877b0b1dece7f4682`, checks 31 owner, cohort and
clock writer sites and the inherited claim and bid bindings, then rebuilds
the Lean dependencies and checks the exact axiom reports in scratch.
