# Current REP public approval

`Rep039ApprovalProved.lean` refines the complete current REP public
`approve(address,uint256)` by name and selector `0x095ea7b3`. The body
assigns the owner directly from `msg.sender`, invokes the actual three-argument
approval helper with event emission enabled and returns `true`.

## Physical write and storage invariant

`actualApproval` derives the exact `true` return and complete post-storage
from an observed successful named call and decoded address/word bounds.
It needs no initial balance ledger, supply bound, old allowance, solvency,
owner authorization or per-step execution-readiness premise. The current
zero-owner and zero-spender guards follow from successful execution.

`approvalReadback` derives the addressed allowance value and frames every
other normalized-disjoint key. `approvalBooks` preserves the physical
balance ledger and both supply counters under the explicit separation of
that allowance key from the tracked balances and supply words. No mapping
hash injectivity is assumed. The approval replaces the previous allowance,
including a previous maximum-word allowance.

`StorageWords.wfStore` and `normRead` prove that normalized physical storage
is preserved by writes and gives word-bounded reads. `approvalWf` applies
these laws to the actual complete public call. `ApprovalHistory.Execution.linked`
derives the same books, unchanged supply counters, storage well-formedness
and bounds for every final storage read from one initial ledger and storage
invariant. Its steps contain actual normal approvals, decoded input bounds
and explicit allowance-key separation, or arbitrary observed reverted calls.
Reverted calls restore the full initial state by the existing generic rollback
proof. No per-step old-allowance bound or old-allowance readback is assumed.
Every prefix represented by an execution has the same result.

The history classifies approval and reverted calls only. It does not yet
combine normal delegated transfers, mint, burn, ordinary transfers,
signatures or initialization into one history. The existing separate token
histories remain unchanged. In particular, derived word bounds here do not
claim the complete delegated-history or world-adoption boundary is closed.

## Selector replay

Nine native cases execute the actual selector: ordinary replacement,
zero amount, maximum amount, replacement of an infinite allowance,
zero owner, zero spender, both zero, nonpayable rollback and self approval.
They retain both supply counters, physical holder balance, addressed allowance,
sentinel storage, return classification and event count. Selector resolution
is related to the named entry for any context, fuel and word-valued arguments.

Use the exact two generated input hashes and pinned environment in
[BURN.md](BURN.md):

```sh
python3 -B formal/solidcore/inv39/Current/replay_burn.py "$MODELS" "$SOLIDCORE" --with-approval
```

This selects public approval plus the unchanged delegated-transfer, transfer,
history, mint/capacity and burn roots. Default and prior options are unchanged.
`--dry-run` authenticates and stages sources but checks no Lean proof.
Twenty runner tests cover the existing rejection boundaries, additive closure
and CLI precedence. The combined root retains the prior forty-five selector
cases and thirteen mixed-trace groups, with nine additional approval cases
and recursive standard/native-Boolean axiom audits.

No entire UNI-03/06/08/09 claim is added. Coverage remains **52/74**;
canonical lifecycle, successful-call world correspondence and the larger
interleaved allowance/signature history remain open. Historical INV-39
sources, exact generated input pins and all previous current proof roots
are unchanged.
