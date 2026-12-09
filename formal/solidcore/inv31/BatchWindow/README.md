# INV-31 whole-batch gas accounting

INV-31 promises that an ordinary failed sponsor operation leaves later eligible operations executable in declared order and under the sponsor’s identity. The existing Dispatch proof establishes caller and owner identities and the declared-order traversal. This package gives sufficient gas at the production feed's nonempty batch-entry GAS instruction for that traversal, including both feed return paths.

Let B be the sum of each operation's registered allowance L plus 100,000. For canonical successful calls and failures returning at most 512 bytes, **more than B + 183,913 gas** at that instruction suffices to execute all eligible operations, emit every slot's attempt event, clear the processing flag, and reach the feed implementation's successful stop. On main `4e35331bcc` the ledger wrapper, not the feed, rejects an unlisted operation, so such a slot is an eligible slot whose call returns false with a 100-byte error. The batch-entry check also uses the separately registered batch limit R, which can exceed B. The entry must pass its own check of more than R + 100,000. More than R + 183,913 is therefore sufficient in every case. The bound applies to the Ethereum Osaka gas schedule and transaction cap. As in ProductionWindow, gas made available to a callee refers to the canonical ledger clone at admissible call depth.

**The existing entry check alone suffices** for a batch of six or more slots, and for any batch whose allowances are each at most 613,432. The more precise condition covers additional batches. Starting with reserve 80,276, increase it by 16,886 for each completed slot. At each slot the current reserve plus the entire remaining budget after that slot must cover 70,538 plus ceil(L / 63). Every nonfinal slot meets this condition because each later slot contributes at least 100,000. At a final slot after five predecessors the reserve also covers the largest admitted margin of 93,651. The margin comes from the registered limits proved in Dispatch/Dispatch.lean. These are sufficient bounds. The unresolved cases are short batches with a larger last allowance relying on only the entry guard, and failures with larger returned data. No conclusion that such batches fail follows from the estimate.

## Gas remaining after earlier attempts

For any nonempty batch in the bounded-return domain, `prefixProgress` proves that every nonfinal eligible guard passes under the feed's entry check. Even if all earlier attempts fail, each nonfinal slot can count the still-unspent budget of at least one successor. A skipped final slot requires no additional guard. For an eligible final slot, this sufficient check uses actual costs through each preceding event:

    last preparation cost + ceil(last allowance / 63)
      ≤ 80,276 + (registered limit − sum of slot budgets)
        + 16,886 × preceding slots + sum of extra gas saved at those slots

For each preceding slot, the extra gas saved equals its allowance plus 83,114 minus its measured preparation and attempt costs. Skipped slots include their event in preparation. This difference is nonnegative by the production cost bounds. For example, with at least one preceding slot, a combined registration surplus and extra saving of 67,027 gas suffices for any admitted final allowance. `finalSlotCheck` and `afterPrefix` check the arithmetic, and `registeredReserve` carries the resulting balance through final cleanup. Applying the measured bound to a specific call requires its gas observations. A failed operation alone does not establish a minimum extra saving.

## Production path accounting

| Interval | Conservative gas charge |
| --- | ---: |
| Batch-entry sample through the first loop header | 19,724 |
| Previous attempt event to next eligible gas sample, including the sample | 70,538 |
| Previous event through a skipped slot's event | 70,538 |
| Previous event through an eligible slot's event | L + 83,114 |
| Final attempt event through callback feed termination | 26,423 |
| Final attempt event through recovery feed termination | 55,339 |

The checker prices each interval by an exhaustive search over the compiled control flow ([paths.py](paths.py)) instead of a hand-chosen covering. It follows internal calls through their pushed return addresses, explores both sides of every branch whose condition is not a constant, drops paths that revert, and bounds the one loop in a slot, the copy of the stored owner bytes, at 17 condition checks for at most 16 storage words. It takes the largest total over all successful paths. The same search reproduces the earlier hand-priced slot, getter, exit and recovery totals on the 0.8.35 bytecode they priced.

* The compilation uses the production main settings. The prelude covers the feed's two clone binding reads, `securityPool()` and `universeId()`, each an EXTCODESIZE check and a one-word EXTCODECOPY into scratch memory, then the staticcall, the canonical SecurityPool getter's selector dispatch for `capitalLedger(uint248)`, ABI validation, storage read and return, and the feed's result decoding. Both acceptance and rejection emit from the free pointer immediately before batch dispatch. The getter call buffer uses at most two words at that pointer, and the getter starts with fresh memory and uses five words. A cold read and cold access are charged even for already-warm locations. The getter has sufficient EIP-150 gas under the source's entry check.
* The slot estimate covers array indexing, time and price guards, short and long storage bytes and ABI construction. The encoder copies the stored owner bytes straight into the call buffer; there is no separate memory copy and no selector test in the feed. There are at most sixteen 32-byte storage reads for a 512-byte input and seventeen copy-loop condition checks. The checker charges every SLOAD cold and the bottom-of-loop increment even for the first slot. SHA3 is priced for two words and MCOPY for sixteen. The ABI buffer touches at most forty additional words, an envelope kept from the earlier code that also made a memory copy of the owner bytes. This also covers writing the event for a skipped slot. At a preceding attempted event the active memory already covers the current free pointer.
* The earlier production guard-to-event bound contributes L + 12,576 to an eligible slot, including child execution, event emission, memory expansion and copying. The whole-loop induction handles each outcome independently. The laterGuard theorem extracts the exact strict gas guard for any later eligible slot after an arbitrary prefix. The source maps the attempts to the stored sponsor and passes the index in declared order.
* On exit the feed clears processingReport and returns. The callback then returns without data. Both recovery entrypoints reach the same success path, read the pending report's fee and price fields, emit the 160-byte event and return without data. All storage costs include a conservative cold SSTORE allowance, without subtracting refunds. These endpoints are the feed implementation's return to its caller, before the enclosing clone or any subsequent outer-frame work.

## Limits and replay

Registration constrains input bytes, per-call gas and total registration budget. It does not choose how much gas a future caller supplies, or separately constrain all possible failure output lengths. All canonical successful wrappers return empty data. The conditional failure bound includes empty failures and standard bounded Solidity error data. The calculation begins at the dispatch entry sample, after report validation, selection and any shared-price update. It does not assert every registered batch always reaches this point with a sufficient balance.

The cut points and memory extents are reviewed against the pinned compiled control flow and optimized IR. The checker recompiles the feed and security pool, validates code digests, binds every cut point and internal call site to the source map, checks that no searched instruction lies in an immutable patch and that the only CODECOPY copies the constant event topic, and prices the searched paths. Lean checks the inequalities, slot induction and gas thresholds. The trust boundary includes the compiler and EVM semantics as described in ../ProductionWindow/README.md.

From the repository root with its locked dependencies installed, run:

```sh
python3 -B formal/solidcore/inv31/BatchWindow/replay.py --solc /path/to/solc-0.8.39 --lean /path/to/lean-4.36.0
```
