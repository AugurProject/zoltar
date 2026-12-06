# INV-49 on both configured Augur supply branches

`ParentSupply.admission` establishes all four INV-49 observations at wrapper return for the configured Yes and No genesis REP tokens, both before and after the Augur parent fork ends. At equality the completed-fork branch applies. The two threshold reads agree, so a payer supplies exactly the escrow shortfall. No winning claim is issued for the top-up, the trigger retains the larger of escrow and threshold less the haircut, and every other question balance is preserved. [Wrapper property](../Admission/Admission.lean)

## How the getter stays stable

Both configured REPv2 children have the same parent universe. The bound Augur clock returns the EVM block timestamp used by the admitting invocation. At or after the parent fork end, the child returns its own ERC-20 supply. Earlier, Solidity 0.5.15 adds that supply to its parent's theoretical supply with uint256 wrapping. The parent's REP has no parent universe. Its getter adds its own issued supply to legacy REP supply and subtracts the legacy balances of addresses one and zero. The parent uses checked addition and subtraction. `parent_read` gives the precise bounds for that read to return.

Legacy REP delegates to the implementation selected by its controller. The two delegated getters read supply and balances in the legacy token's storage. The selected child, root REP, legacy delegator, controller, delegated implementation, parent universe, clock, Augur and child universes have distinct addresses. Child `transferFrom` changes the child's balance and allowance entries. Its Augur logger checks the registered universe and token, then emits events. Child `approve` changes the allowance entry. Neither operation writes a getter dependency. `transfer_frame`, `approval_frame` and `funding_reads` derive the preserved read from the projected writes, including the zero-due route.

## Records and application

The replay checks both manifest token selections and pinned Blockscout source/runtime records. The Time contract has no verified source in the record. Its pinned runtime dispatches `getTimestamp()` to `TIMESTAMP`. The archive check verifies the installed runtimes and getter routing at two Ethereum mainnet cuts. At each cut it recomputes the parent getter from issued supply and the legacy words and checks both child getters against that result and the block timestamp.

| Ethereum block | Parent fork state | Observed Yes theoretical supply | Observed No theoretical supply |
| --- | --- | ---: | ---: |
| 25,670,000 | Before end | 11140045124890941531597171 | 4620122307877586732537922 |
| 25,677,103 | After end | 6545760433666705616389974 | 1786227400866527400056 |

Both rows use raw 18-decimal units. They attest the external token dependencies at those block hashes. Neither row is an admission transaction. Application at a different cut requires the same installed runtime identities, clock and ancestry wiring, including the legacy controller's selected implementation for a pre-end read, and authentic input storage words. The common wrapper theorem continues to take a successful committed canonical invocation with its authenticated participants, valid reporter storage projection, sufficient balances and approvals, successful logger authorization, successful arithmetic and activation. Other constructor-supplied genesis implementations retain their own behavioral interface. [Admission scope](../Admission/README.md)

## Other genesis tokens

[Supported.admission](Supported.lean) gives a sufficient token interface for the same four admission conclusions. A successful transfer checks the balance, allowance, addresses and credit width, and moves the requested units. Approval writes only the selected allowance. The proof permits spending the maximum allowance or preserving it. The theoretical-supply getter can be any partial function of issued supply and an environment held fixed across the observed calls. Both balance moves and approvals preserve issued supply, which makes the reporter and native thresholds agree. The wrapper still requires a successful committed call.

Applying this result to another implementation requires establishing those transfer and approval effects and showing that the getter's other inputs stay fixed through funding, approval and any callbacks. The constructor supply-range check alone supplies neither fact. The two configured REPv2 profiles have the separate runtime and getter evidence above.

## Replay

From the repository root, use native solc 0.8.35 and Lean 4.36.0.

```sh
LEAN=/path/to/lean SOLC_035=/path/to/solc-0.8.35 \
  bash formal/solidcore/inv49/ParentSupply/replay.sh --rpc https://mainnet.gateway.tenderly.co
```

By default the binder downloads the Blockscout records by address. To reuse cached responses pass `--records DIRECTORY`. That directory contains the two child token records and two child universe records named `ADDRESS.source`, and `augur.source`, `parent.source`, `parentRep.source`, `legacy.source`, `controller.source`, `implementation.source` and `time.source`. Omitting `--rpc` skips the historical archive checks. With cached records, the source and proof replay then runs offline. The replay recompiles the inherited wrapper and storage bindings on the merged Solidity tree at `da5ce82203` and checks all eight theorem axiom reports.
