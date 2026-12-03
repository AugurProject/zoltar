# INV-12 first recovery execution

At `85cb643c6991d2bc6c78609464d4c0d0724868cf`, `committedFullChoice` bounds the physical `neutralCash` word by the number of positive children minus one, given complete choice coverage and a nonempty child set. It identifies the word at the private `_recoveryQuestion` return and at outer commit with the neutral basket in the corresponding `CommittedAllocation.firstRecovery` history.

[lower.py](lower.py) compiles the pinned coordinator import closure with native solc and checks the emitted Yul IR digest and storage layout. Compiler input reuses the Choices replay's OpenOracle pragma adaptation and checks the original source blobs against the pin. The lowerer translates the funding-arm assignments into Lean, inlines the storage helpers, and retains the checked subtraction, both branch conditions and the stored amount's reload for the withdrawal. The mapping helper hashes the cleaned source and base slot 2 as two 32-byte words, using SolidCore's Keccak. The leaf addresses use modular word addition. The layout check binds cash, assigned cash, neutral cash and the packed flags to offsets 2, 4, 5 and 7.

[RecoveryExecution.lean](RecoveryExecution.lean) proves the branch and storage effects for arbitrary input heaps. On an unfunded row with sufficient cash it derives that byte 1 becomes one, all bits outside that byte are preserved, and offset 5 contains the natural subtraction. All slots outside the two writes are unchanged locally. A zero result skips withdrawal. A positive result requests the decoded settlement address, zero value, selector `0xd20e92db`, the same source, and the reloaded amount. The ABI projection captures the four selector bytes and two input words of the 68-byte call, with zero output bytes. The local model stops at the external call boundary. The Yul digest binds the surrounding encoding and decoding instructions, and the proof is at the emitted IR level.

## Execution evidence required at the cuts

- The committed stream and recovery history must cover the same coordinator instance and source. They must include all relevant writers and rollback decisions, match the freeze, timed entries and terminal recovery, and satisfy the published index, branch key and inventory premises. Coverage of the frozen inventory by the committed choices is an explicit hypothesis.
- The concrete heap and settlement pointer are sampled after the public lock entry, inline freeze, native deadline check and successful settlement address lookup. Supply the physical reads of the funding byte and cash for that history and the assigned word for the final committed prefix. That terminal call has the history's source, timestamp, question, owner and shares.
- On the positive arm, the address passes the code check and the exact withdrawal call succeeds. On both arms the ledger address, book ID, scaled question and live right checks succeed and the two written words carry through to the private return. The public continuation consumes shares, records the recovery, pays collateral, exits the lock and commits through its ancestors while framing those words. Supply the call observation and these two frame relations. The theorem derives the values carried across the frames from the lowered instructions.
- The scoped replay proves the conditional correspondence at those cuts. External responders, whole-transaction trace refinement and completeness of the execution history remain evidence requirements when applying the theorem to a deployment.

## Replay

Run from the root with Lean 4.28.0, native solc `0.8.35+commit.47b9dedd` and the patched [SolidCore build](../CommittedAllocation/README.md#focused-replay).

```sh
python3 -B formal/solidcore/inv12/RecoveryExecution/replay.py \
  --lean /path/to/lean --solc /path/to/solc --solidcore /path/to/solidcore
```

Replay rebuilds the pinned committed-allocation dependencies in scratch space and audits the exact Lean axiom sets. The universal theorem uses `propext`, `Classical.choice` and `Quot.sound`. [RecoveryExamples.lean](RecoveryExamples.lean) evaluates the lowered execution for positive and zero baskets, an already-funded row and subtraction underflow. The successful cases use nonzero neighboring flag bytes, a populated high byte, a preexisting neutral word and a mapping base near the end of the word range to exercise slot wraparound.
