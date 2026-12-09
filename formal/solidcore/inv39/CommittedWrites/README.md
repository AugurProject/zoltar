# INV-39 committed word refinement

`committedHeadroom` turns a committed word history from an empty child registry
into `FactoryHistory.RegistryHistory`. The output entries are the pointwise
projection of the physical observations, including the actual registry key,
target, caller, mint amount, and initialization snapshot. The final theorem
reads the two supply words from the account selected by the final physical
registry word.

- `Refinement.lean` applies the observed registry edit and writes the child
  account at the observed CREATE2 result. It checks the result against the
  canonical address, the initializer receiver against that result, and the
  registry edit against the exact slot and stored word. Availability excludes
  the occupied factory and every live child. Later invocations check their
  observed receiver against the loaded registry address. Distinctness frames
  other children, and a discarded attempt contributes one idle edge.
- `WordJournal.lean` derives initial child vacancy from separated factory
  constructor writes. At child installation it starts with empty
  preconstructor storage and checks the constructor at the observed CREATE2
  address. Its returned storage must match the two short-string writes.
  The checked initializer starts at that same exit. The ordered storage
  replay uses the call's key and REP number, the two metadata byte writes,
  and a final cap store of the parent snapshot read before installation.
  Separation covers the writes in that replay, including metadata chunk
  ranges computed from the preceding headers.
- `RepCalls.lean` connects the returned internal `_update` execution to
  the two actual stores using the existing update and ledger lemmas. A mint
  guard bounds the supply addition and credit. A burn reads the theoretical
  cap after `_update` and applies the checked subtraction. Transfers credit
  after debiting, including self-transfers. The decoded direct route fixes
  the source to the caller. Delegated transfers distinguish finite and
  unlimited allowance. Authorized routes consume the source's nonce, and
  receipt with authorization fixes the caller to the recipient.
- `CommittedExamples.lean` exercises two child installs, committed mints,
  and a speculative reuse discarded by the enclosing execution. Both installs
  pass the checked constructor's returned state to the checked initializer.
  Each step installs the initializer's returned account and reads its cap.
  Four decoded transfer examples move funds between distinct accounts and
  read back finite allowance and authorization writes. Both authorization
  routes preserve the upper bytes when consuming a nonce (0x100 to 0x101),
  and the consumed low byte prevents reuse. Negative examples
  reject inconsistent install observations, creation at the factory, and
  normalized overlap with a tracked balance slot.

## Execution boundary

The theorem takes a decoded chronological journal for the canonical factory
and selected child keys. The adapter supplies the observed CREATE2 result,
account occupancy, executed registry and constructor writes, initializer
receiver and cap store, ordinary factory writes, and the enclosing commit
boundary. It supplies decoded wrapper operands, guard results, and the
returned internal update frame. Authorization timestamps and signer recovery
are adapter observations. The journal checks their relationships and the
allowance and authorization edits used by each route. Connecting arbitrary
EVM traces to those observations remains a source-level obligation.

The generic installation proof takes checked successful returns and concrete
storage replay premises. For the constructor, the pre-state must have empty
storage, the exit must carry the factory immutable, and its entire storage
map must match the fixed short name and symbol writes. For the initializer,
the adapter supplies the REP number and written name and symbol bytes.
Its entire returned storage map must match the ordered replay from the actual
constructor exit through the snapshot store, and the replay's normalized
slots must separate from the tracked balances and circulation. The examples
check the return and full storage replay for both children and discharge
the separation premises for their concrete slots. The generic proof still
requires a trace adapter to establish the ordered replay and separation for
each input. Focused replay uses the initializer footprint, internal update,
and layout certificates rebuilt against the current REP.

Registry token slots must separate the selected keys and avoid the normalized
slots of ordinary factory writes. Constructor and auxiliary writes must
avoid the tracked token slots, and initializer metadata must avoid the
tracked balances and circulation. Participating balance slots must be
pairwise distinct and separate from both supply slots. Distinct contract
accounts have distinct storage, and the genesis token is outside the child
slice. Separation concerns the actual keys and writes in the trace and
requires no global Keccak or CREATE2 injectivity assumption.

## Focused replay

Run `replay.sh` with `SOLIDCORE` set to a build of [DarkFlorist/solidity-lean](https://github.com/DarkFlorist/solidity-lean)
at `e35dfa436c3855f16a9ed15d251ec5c640dd4399` and
`INV39_CACHE` set to the trusted baseline helper directory containing its
staged Lean sources and corresponding oleans. Set `LEAN`, `SOLC`, and
`FORGE` if Lean 4.36.0, native solc 0.8.35, and Foundry are outside PATH.
The script checks the pinned Solidity closure, exact factory call and
write counts, storage layout, the exact 23 REP selectors, and both balance
writes. It also runs the existing refreshed-pin negative tests for factory
registry and route drift. It freshly lowers REP, verifies the source digest,
and rebuilds the imported helpers that depend on REP. The other helper
oleans and SolidCore package oleans come from the trusted caches. The new
proofs, examples, and recursive axiom audit compile in a temporary directory.

Helper compiles can be reused across replays only through the
[shared compile cache](../../inv-pr3/README.md#shared-compile-cache), which matches every compiler input exactly. The replay
rejects the former `INV39_CURRENT_CACHE`, which matched helper sources only.
