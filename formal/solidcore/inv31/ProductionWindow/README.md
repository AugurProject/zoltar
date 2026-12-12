# INV-31 production dispatch gas window

An eligible operation passing the per-operation guard in the canonical feed can forward its complete registered gas allowance to the capital ledger clone. Let L be the allowance and M = ceil(L / 63). Gas is measured immediately after the guard's GAS instruction. The following bounds apply to the production Osaka bytecode.

| End of interval | Gas consumed at most | Gas remaining at least |
| --- | ---: | ---: |
| First instruction after CALL, either outcome, any return length | L + 2,850 | M + 97,151 |
| Immediately after the attempt event, canonical successful operation | L + 5,526 | M + 94,475 |
| Immediately after the attempt event, either outcome returning at most 512 bytes | L + 12,576 | M + 87,425 |

The guard requires strictly more than L + M + 100,000 gas. The event bounds apply to ordinary Ethereum Osaka transactions within the 16,777,216 gas cap. Full forwarding describes gas made available to the first ledger clone frame at an admissible call depth. The clone's own work and delegated execution share that allowance.

## Source and bytecode

The replay uses the repository's main source loader, compiler transformation and production settings from solidity/ts/compile.ts. At main `4e35331bcc` it uses solc 0.8.39, via IR, an enabled optimizer with zero runs, and the Osaka target. It rechecks the full feed runtime template digest, the guard's Solidity source-map entry, immutable patch locations and optimized IR for allocation, the zero-value CALL and its result. The separate Dispatch fixture uses solc's default optimizer settings.

* The sender checks a uint32 allowance. Both checked additions fit uint256. On the passing path the instruction intervals in PRE cost exactly 250 gas. They include a 32-byte CODECOPY of the attempt event's topic, a constant stored in the runtime's last word, into scratch memory. That copy is priced with its one copy word. The ledger clone is ordinary EIP-1167 code. Even cold, its zero-value CALL costs at most 2,600 gas before allocating gas to the callee. The CALL has zero output memory length.
* For a word-aligned base B and n bytes of owner data, the ABI encoder writes the 132-byte head and then copies the stored bytes as whole storage words from B + 132: one inline word for fewer than 32 bytes, including none, and ceil(n / 32) words otherwise. The CALL input ends at B + 132 + 32 ceil(n / 32). Rounding the encoding length to a word gives the new free pointer, which is within the paid high-water mark by encodedRegion. The one MLOAD before the CALL reads the existing length header.
* For available gas A after prefix and account-access cost, EIP-150 caps the callee allocation at A − floor(A / 64). The passing guard implies that cap is at least L. The actual charged child gas is at most L on both normal return and exceptional termination.
* In the ledger, selector 0xb79d4b8d implements the no-output wrapper. It requires the canonical feed, an idle ledger, a nonzero sponsor and a listed operation selector before its self-call. Its successful path returns zero bytes, and the canonical clone forwards the result. For an empty result the feed takes the short return path. Writing the event value at the free pointer grows memory by at most one word. A failure returning up to 512 bytes uses at most sixteen copy words plus one length word and one event word. The 512-byte return condition in the third row is an independent hypothesis. Registration bounds the stored input length.
* The fixed post-return paths through the 32-byte LOG4 cost 2,282 gas for an empty return and 2,478 gas for a nonempty return, including the event topic's constant CODECOPY. Copy costs another three gas per word. For w paid words the cumulative expansion charge is 3w + floor(w² / 512). In a capped transaction w is at most 100,000, so eighteen further words add at most 7,200 gas.

The evidence comprises a production compilation and disassembly, reviewed fixed control-flow paths and opcode tariffs, and Lean proofs for the integer bounds. The EVM instruction semantics, solc's correspondence between optimized IR and bytecode, and the canonical deployment bindings form the trusted boundary. The checker verifies immutable substitutions cannot touch the priced paths. For the Osaka tariffs and transaction scope see [EIP-150](https://eips.ethereum.org/EIPS/eip-150), [EIP-2929](https://eips.ethereum.org/EIPS/eip-2929), and [EIP-7825](https://eips.ethereum.org/EIPS/eip-7825).

## Catalogue status and replay

Registration bounds stored data and the sum of operation allowances plus their fixed overheads. The gas supplied to the later callback or recovery is independently chosen. The first-guard prelude, transition from an attempt event to the next eligible guard (including skipped entries), post-return work for arbitrary failure data, and final settlement cleanup still need production bounds for whole-batch completion. The earlier Dispatch induction takes entry and interval hypotheses. These windows establish the portion between a passing guard and the specified endpoint.

From the repository root with its locked dependencies installed, run:

```sh
python3 formal/solidcore/inv31/ProductionWindow/replay.py --solc /path/to/solc-0.8.39 --lean /path/to/lean-4.36.0
```
