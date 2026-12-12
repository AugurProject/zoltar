# INV-52 · Frozen history allocation

The production writer audit and complete Solidity snapshot are pinned twice. The main mode pins main `4e35331bccf864d51559617cd82986ab517b20bc` under solc 0.8.39, and compares the frozen-history library with its main blob. The historical mode pins `3cb143ecc5d02b4683f8d2639c0fa1993a699673` under solc 0.8.35, and compares the library with its byte-identical historical proof input at `348eed4c77022d0a0bc7350e4575b24e36e26830`. On main the library differs from that input only in its pragma. The library property is proved in a source-level storage model. Every successful append from a reachable store increments the ID by one, populates that previously empty row with the new checkpoint, and leaves every other row unchanged. For every old head (including zero) and every deadline, the source-level ceiling relation returns the same unique value before and after the append.

[Inv52.lean](Inv52.lean) contains the proof. Reachability starts with default storage and allows appends from zero or **any** allocated head. Each successful append with such a head preserves strict backward links. Both ceiling loops therefore terminate and can only read rows from the old store when started at an old head. `catalogue` combines these facts using the unbounded loop-return relation. `joins_iff`, `join_fields` and `leaf_fields` give the precise equal-size decision and row contents. `sibling_branches` shows that two successful appends from the same parent build their rows independently, preserve the parent lookup, and preserve the first child lookup. The argument allows either append to join and places no order constraint on timestamps across siblings.

## Implementation correspondence

[Inv52Source.lean](Inv52Source.lean) checks definitional equality of the entire independently written source shape against the fresh Solidity AST import. That includes the two struct declarations, storage references, every statement in both internal functions, and their argument and return types. The imported source also passes SolidCore type checking.

| Pinned Solidity behavior | Lean model |
| --- | --- |
| The zero key and unallocated keys read default mapping rows. Storage references select live rows. All reads used to build the new row precede the mapping assignment. | `emptyNode`, `Valid`, `newNode` |
| The value must be nonzero. A nonzero head requires a strictly greater timestamp. The join runs only if the next ID is nonzero and the two sizes match. | `append`, `joins` |
| The two uint48 additions and the uint64 preincrement are checked. The preincrement writes the counter and assigns the named return ID. The last statement assigns the complete named struct to that key. | `append`, `insert`, `allocation`. On normal return, the returned ID equals the post-store `lastId`. |
| The early guard returns zero. The first loop follows an eligible `next` edge. The second loop follows an eligible right child first, then an eligible left child, and otherwise returns the current value. An edge is eligible if its ID is nonzero and its timestamp is at least the deadline. | `eligible`, `nextRoot`, `nextChild`, `Finishes`, `Returns` |

Word fields are interpreted as their unsigned natural values. The proof quantifies over naturals, which includes all Solidity-typed arguments and deadlines. The model formalizes normal return. Short-circuited reads may appear as pure total map reads in the model. There is no intervening call or storage mutation in the guards. The lookup implementation takes no allocation-counter input.

[Inv52Probe.lean](Inv52Probe.lean) executes the imported library via [HistoryProbe.sol](HistoryProbe.sol) using the existing SolidCore interpreter. The five successful appends include two equal-size joins made from the same head, with the second sibling timestamp below the first sibling timestamp. After each append the probe compares all allocated rows and row zero, along with lookup results at 12 deadlines per head, against the proof model. The repository's existing Anvil fork-history test separately checks production-compiled code against a sorted-list oracle.

## Production heads

The replay checks the complete sources of the frozen-history users and pins the path and content of every Solidity source under solidity/contracts to the audited snapshot. The audited writer paths are listed below.

| Store owner | First head | Fork copy | Append |
| --- | --- | --- | --- |
| SecurityPoolSettlementBook | `createBook` initializes a fresh book with default head zero | `createChildBook` copies the local sealed source head into a fresh child | `_freezeMatured` reads the destination book's head, calls its own history store, and installs the returned ID in that book |
| SecurityPoolReporterLedger | `initialize` registers the origin with default head zero | `createChild` initializes the absent child with the sealed source's head in the same ledger | `_freezeMatured` reads and replaces the local book's head using its own history store |
| SettlementPersistentMapHarness (test) | Constructor saves zero | Any retained array entry can select the parent | `appendFrozen` saves the returned ID in the same instance's root array |

The audited inheritance chain includes settlement state, pricing, book and writer, and the reporter ledger. Replay rejects any new or changed Solidity source, including descendants introduced through aliased imports. A source change requires re-auditing the writer boundary before updating the snapshot digest. It pins the inherited pricing implementation and the DelegateCall helper that dispatches the two writer calls. The settlement book constructs its immutable delegate writer. Its two delegated entry points, `writeQuestion` and `addFeeRate`, update question or fee-rate storage. The inherited `_frozenBookId` only reads the frozen store. The reporter's whole-book assignment occurs at child creation. Neither production owner deletes books or accepts a raw external head.

Induct separately for each owning instance. Initially every head is zero. Copying a local head preserves its membership in the same store. At append, the destination book therefore supplies zero or a previously allocated ID. The allocation theorem installs a fresh ID and preserves all old rows. Installing that ID in the destination book preserves the induction hypothesis for every book. Reverts preserve the prior state. This covers a seal that appends before copying its final head and any number of subsequent sibling appends. Production claims query a book's current head. The library's preservation theorem also covers retained handles to superseded heads.

## Replay

From the repository root, use Bash, Python 3, GNU coreutils, native solc and Lean 4.36.0. solc 0.8.39 selects the main mode and its pins (`*-main.*`). solc 0.8.35 selects the historical mode, which needs a checkout whose `solidity/contracts` is the audited historical snapshot, for example `git archive 7b21d74f8c solidity/contracts`. The regression harness replays it that way. Each mode pins only its own snapshot's Solidity sources. Both modes run the current checker and SolidCore, pinned in `checker.sha256` and `solidcore.sha256`. The generated `Inv52Profile` fixes the pragma and compiler profile that `pinned_source` expects in each mode.

```bash
SC=/path/to/built/solidity-lean \
LEAN=/path/to/lean \
SOLC=/path/to/solc-0.8.39 \
bash formal/solidcore/inv52/replay.sh
```

Use a previously built SolidCore checkout at `e35dfa436c3855f16a9ed15d251ec5c640dd4399` from DarkFlorist/solidity-lean. The replay verifies the Solidity digest, baseline byte identity, SolidCore source and importer digests, and Lake dependency revisions. It reuses the supplied checked `.olean` imports as build inputs. It generates and compiles only the INV-52 modules under a fresh directory in `${TMPDIR:-/tmp}`. The Lean proof audit allows only `propext`, `Classical.choice` and `Quot.sound`. Prior invariant proof replay is deferred.

The focused Anvil check can be rerun using the repository dependencies and Anvil.

```bash
bun run ensure-contract-artifacts
PATH="$PWD/node_modules/.bin:$PATH" bun ./tooling/testing/bun-test.mts \
  solidity/ts/tests/statoblast/securityPoolSettlementBook.test.ts \
  --test-name-pattern 'constant-work frozen history'
```

## Remaining obligations

The exact AST equality and the executable fixture bind the proof to the pinned source. A universal refinement theorem from the SolidCore operational interpreter to the source-level storage and loop model remains open. The storage proof uses Solidity's logical mapping and struct semantics. Packed physical slots, compiler and EVM refinement, gas bounds, and out-of-gas behavior are outside the proof.

The reachability theorem assumes an initially default store, append heads that are zero or previously allocated, and writes through this library. At the pinned baseline the reporter and settlement call sites append to their retained `frozenRoot` and copy that root on fork. The production-head argument above uses Solidity logical storage and ordinary delegate execution. A machine-checked proof of the complete calling transactions is outside this package. The ceiling claim is preservation of the implementation's return value across appends. Full equivalence to a sorted-list specification for newly created heads is covered by the focused runtime test and remains outside the universal proof.
