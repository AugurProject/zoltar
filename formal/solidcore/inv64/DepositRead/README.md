# INV-64 deposit entry and live-position read

Baseline `15756c53d663ceadedf1b860bfd733d58d5775a2`.

`entry_to_live_rescue` starts with entry authorization, the effective owner's
original position pointer and checkpointed leaf, and the inputs to the
arithmetic guards. It constructs the successful settlement and derives the
read and rescue branch. It does not take a surviving pointer or a successful
rescue read as a premise. Conversely, `live_read` proves that any successful
settlement with a nonzero pointer kept the original ID, touched an existing
nonretired leaf with positive commitment, released zero REP, credited the
claim's fees, and preserved the fields used by the same-ID `accountOf` read.

| Source step | Checked projection |
| --- | --- |
| `deposit` and `depositAndSetHealthTarget` | Both enter the same guarded `_deposit`. An external caller keeps its address even with a populated sponsor slot. A report first authenticates the universe's canonical feed and sets the nonzero sponsor before the ledger self-call. |
| Accounting and claim | The checkpoint's canonical fee and demand paths precede settlement. `claim` reads the leaf after `_touch`, releases its REP only on the first retired claim, moves its fees, and returns zero commitment on retirement. The ledger checks the free-REP and fees additions and the retirement-cash subtraction. A zero commitment clears the pointer. A previously claimed retired position can still credit pending fees while releasing zero REP. |
| Branch and prices | `accountOf` loads the surviving ID. The saved maximum is compared strictly with the cached liquidation price. The fresh guard uses strict expiry and the candidate maximum must meet the cached conservative price. The accepted report formulas supply the floor and ceiling, respectively. |
| Replacement and clock | The call passes the same ID and commitment with old REP plus amount. The index's closed-batch limit accepts equal commitment. The ledger recomputes the same maximum, then rereads the cached liquidation price in its clear condition. The conservative bound implies this lower bound, so the healthy mutation epoch is written. The effective health epoch is the maximum along the path from the leaf to its root. Pushing a parent tag preserves that maximum. Both clock reads return zero with the accepted observed price, or with the effective epoch bound used by INV-64. |

`projected_execution` connects the prefix and exact replacement to
`Inv64.rescue` with its existing token-effect and suffix-success interface.
This leaves the original transfer domain and rollback theorem in place,
including the separately documented mainnet genesis correspondence.
`canonical_execution` specializes the bridge to the existing repository
ERC-20 binding for child REP and the genesis stand-in. The child fixture
applies `SupplyHistory.ordinaryRescue_success` to a committed mint and
transfer history, deriving both balance bounds through that proof.
`commitAttempt` expresses rollback to the entry snapshot for a failed suffix,
including any tentative settlement. For a sponsored operation that snapshot
is local to the attempt, after price acceptance and any earlier batch items.

## Remaining correspondence

- The inputs are a projection of a successful canonical accounting checkpoint
  and a well-formed index. `withCheckpointFees` exposes the frame on the
  rescue-relevant storage fields. The effective fee is supplied after
  checkpointing and root-to-leaf tag propagation. The replay checks the
  applicable source paths, but does not execute the service book, fee stream
  or full tree or prove that their writes project to this frame. The actual
  index must be bound to the ledger, imports must be sealed, and the
  successful tree touch and rekey must satisfy their internal bounds.
- The accepted-report and cache observations must come from the same
  universe and checkpoint. The bridge takes the cache equalities and either
  the observed-price correspondence or the effective health-epoch bound as
  inputs. The actual leaf owner's correspondence to the owner's pointer
  is a canonical storage invariant. The settlement proof preserves the
  observed owner field through the same-ID read and replacement.
- Wallet and allowance observations must refer to the bound REP at the transfer
  checkpoint. Authentication, decoded calldata and successful external calls
  are source-level correspondence. The replay does not refine EVM bytecode,
  run deployed transactions, or establish whole-protocol reachability.

## Focused replay

```sh
LEAN=/tmp/zoltar-solidcore-run/lean-4.36.0-linux/bin/lean \
SOLC=/tmp/zoltar-solc-0.8.35 \
bash formal/solidcore/inv64/DepositRead/replay.sh
```

Native solc checks the pinned contracts and the source bodies used by the
projection. Native Lean checks direct and sponsored entry, rejection of a
spoofed report, retirement exactly exhausting cash and clearing the pointer,
underfunded retirement debit, and fresh rescue at exact conservative backing on
both repository token routes. The axiom audit allows only standard Lean
axioms on the proof and fixture roots.
