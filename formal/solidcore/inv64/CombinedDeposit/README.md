# INV-64 combined deposit and health target

Production baseline `54f79323fc4810b9b24a6d0e1508f96904d53623`.

`Inv64.CombinedDeposit.succeeds` constructs a successful projected
`SecurityPoolCapitalLedger.depositAndSetHealthTarget(amount, target)` on
the distressed live-position branch identified by the INV-64 audit. It
derives the settled live read from the original owner pointer, adds
`amount` to that position, and composes the canonical REP transfer and
lifecycle delegate. The wallet debit, ledger credit and indexed principal
increase all equal `amount`. The ID, owner and commitment survive. Only
the effective owner's target changes, and both final ledger getters
`liquidationStarted(id)` and `liquidationElapsed(id)` return zero.

A direct external caller remains the owner even when the sponsor slot
contains an address. The sponsored route uses the canonical feed and
ledger for the same universe, the stored sponsor and combined selector,
the accepted or permitted canonical-price branch, the batch's deadline
and inclusive price bounds, a positive operation gas limit whose cost plus 100,000 gas fits in the stored batch budget, and the two dispatch gas guards. The ledger checks the
feed and vacant sponsor slot, installs the sponsor for the guarded
self-call, and clears the slot after success. The delegate sees the same
effective owner while the slot is still installed.

After the transfer, the delegate checks the protocol target floor. For an
increase on the surviving position, it checks freshness and compares the
**updated** principal with the requirement at the owner's conservative
price. The requirement uses three ceiling divisions and checks the
word-sized quotients. The owner's funded floor contributes only when its
epoch matches the accepted price epoch. The delegate writes the target
without another replacement or clock mutation.
`completed_target_guard` exposes the check on the final position, and
`child_budget` derives the canonical transfer's amount bounds from a
committed child-token history using SupplyHistory.

## Correspondence premises

- The source projection starts at the selected ledger attempt. It takes
  decoded combined calldata and canonical installed ledger, index, feed,
  lifecycle delegate and token correspondence as inputs. For sponsorship,
  the attempt refers to a selected item of a successfully registered batch. Registration checks the aggregate budget across all items. Report validation,
  its recorded outcome, the selected sponsor, and actual gas observations
  come from that execution. Earlier items and report state are part of
  the pre-attempt snapshot.
- DepositRead supplies the initialized, idle, open and authorized entry
  guards, the successful checkpoint projection and live pointer/leaf
  correspondence. Its tree and accounting premises still apply, including
  sealed imports and successful replacement. The model takes the coherent
  cache, the effective leaf health-epoch bound, the accepted and funding
  epoch observations, and the checked arithmetic inputs at that checkpoint.
- The selected REP state and allowance are observed at the transfer
  checkpoint. The theorem requires a successful canonical token transfer
  and distinct owner and ledger addresses. For child REP, `child_budget`
  supplies the balance and supply bounds when the checkpoint readers
  correspond to the bound token's committed history. The genesis case
  requires the repository stand-in binding and separate balance and supply
  bounds. External genesis implementations need their own correspondence.
- The Lean relation covers positive success through the target write and
  subsequent clock reads on the same ledger observation. It uses
  source-level correspondence with the installed contracts and does not
  establish deployment reachability or refine EVM bytecode.

## Scoped replay

```sh
LEAN=/tmp/zoltar-solidcore-run/lean-4.36.0-linux/bin/lean \
SOLC=/tmp/zoltar-solc-0.8.35 \
bash formal/solidcore/inv64/CombinedDeposit/replay.sh
```

Replay extracts the proof dependencies from the pinned commit, checks the
native solc AST and builds only the required native Lean modules in a
temporary directory. The lowerings needed by this projection come from the
existing source binders and require no SolidCore build. The axiom audit
checks the public proof roots and both public fixtures. The fixtures apply
the accounting theorem on the direct and sponsored routes using one
committed child history. They raise the target to 11000 bps with exactly
134 raw REP units at the active funded owner price and an 11,000 BPS security multiplier, including 53 received in the
combined call. Both fixtures check the final balances, spent allowance,
target, position and zero clock reads.
