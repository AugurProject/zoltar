# Trading INV-38: current LP ledger refinement

[Catalogue claim](../../../docs/reference/trading/invariants.html#invariant-38) · [Proof entrypoint](Trading38Proved.lean)

This is a partial checkpoint for permanently locked liquidity. It checks the
complete current inherited ERC-20 `_update` body and its actual internal-call
execution, the complete `_mint`, `_burn` and `_transfer` wrappers, and the
complete public `transfer` entrypoint and successful public `approve` calls,
with mint, burn, transfer and allowance storage readback. Successful public
`transferFrom` calls now derive both physical ledgers and their source guards.
It also checks actual internal spending and complete public rejection of positive lock debits after
ordinary approval histories. Actual interleaved ordinary approvals and
delegated transfers now derive the ordinary call history and physical readback together. The successful public
initializer and pair liquidity-call/callback correspondence remain open, so this checkpoint does not
increase catalogue coverage.

## Checked results

- `Update.updateExecution` executes the complete generated body at `fuel+7`.
  `Update.updateCall` executes its actual pair-table entry at `fuel+8`, restores
  caller locals and preserves the exact storage-write result through logging.
- `actualMint`, `actualBurn` and `actualTransfer` derive arithmetic readiness from
  represented account balances and total supply. Their successful current
  generated calls produce the corresponding physical books. Self-transfers use
  the debit-before-credit source order.
- `Motion.movement` and `Motion.call` execute the complete current inherited
  wrappers at `fuel+12` and `fuel+13`. `wrappedMint`, `wrappedBurn` and
  `wrappedTransfer` derive their successful physical books from the same finite
  separation and represented-balance premises as the primitive update proofs.
- `Transfer.publicTransfer` executes the complete current public `transfer`
  function by name at fuel 50,000, including its direct `msg.sender` read,
  parameter cleanup, `_transfer` call and Boolean return. The public entrypoint's
  context uses the current pair's layouts and event declarations.
- `Transfer.publicLock` derives the nondecreasing physical lock balance,
  retention of the minimum and unchanged total supply for a complete successful
  public transfer by an ordinary caller. Its lock minimum is physical readback
  from the pre-state, not an assumed postcondition.
- `Allowance.approveCall` executes the complete current four-argument `_approve`
  at `fuel+6`; `approve3Call` executes its event-enabling three-argument wrapper
  at `fuel+11`. Zero-owner and zero-spender rejection paths remain checked.
  The internal allowance getter executes at `fuel+4`, with its existing fitting
  stored-word premise.
- `Allowance.actualApproval` derives the exact nested allowance write from any
  successful current public `approve` call in the valid-word domain. The public
  body reads `msg.sender` directly. Its source semantics also admit ordinary
  approvals before initialization.
- `Allowance.PublicApprovals.preserves` derives allowance readback, preserved LP
  books and the ordinary authorization history from actual successful public
  approvals. One admitted-pair separation premise and foreign-key separation
  cover the trace; intermediate readbacks are conclusions. Its `locked` theorem
  preserves the physical lock balance and total supply, and keeps represented
  lock-owned allowances zero. Initial physical readback and an ordinary initial
  authorization history are explicit.
- `AuthorizationHistory.fits` derives every allowance word bound from the
  existing ordinary authorization history. `Allowance.spendCall` executes the
  complete current spending helper at `fuel+15`, including finite allowance
  charges, maximum-allowance no-write behavior and rejection paths.
  `actualSpend` derives physical allowance readback from initial readback,
  history-derived word bounds and the source's successful spending guards.
- `Allowance.publicLockDebitDenied` executes the complete current public
  `transferFrom` rejection when a positive lock debit has zero allowance. It
  reverts before the transfer and restores the original public-call state.
  `PublicApprovals.noPositiveLockDebit` derives that final physical zero
  allowance from actual ordinary approval histories, initial authorization
  readback and one admitted-pair separation premise. It requires no LP-balance
  premise. The existing zero-value spending cases remain admitted.
- `Transfer.actualPublicTransfer` derives endpoint and balance guards from any
  successful complete current public transfer. Rejection proofs cover zero
  endpoints and insufficient balances without assuming readiness.
- `Allowance.actualTransferFrom` derives finite-allowance, endpoint and balance
  guards from any successful complete current public call. Its exact storage
  result charges finite allowances before moving LP balances and preserves the
  maximum-allowance no-write path. `publicDelegateBooks` derives both physical
  ledgers and the ordinary authorization history from initial readback.
- `Allowance.DelegatedHistory.preserves` lifts actual interleaved public approval
  and delegated-transfer calls, deriving all intermediate physical readbacks and
  ordinary call-history guards. One finite account/pair separation footprint and
  initial readbacks cover the trace. `physicalLocked` consequently proves the
  physical 1,000-unit minimum and positive, bounded supply. The initial logical
  call history is explicit; this does not assert complete public initialization.
- `Allowance.PublicHistory.preserves` additionally includes actual direct transfers
  interleaved with approvals and delegated transfers. It derives both physical
  ledgers and the ordinary call history; `physicalLocked` derives the physical
  lock minimum and positive, bounded supply from the same initial readbacks and
  one finite footprint.
- `Auth.actualPermit` checks the complete current public `permit` by name at
  fuel 50,000, including parameter cleanup, deadline guard, direct slot-5 nonce
  increment, signature/hash prefix and approval. The actual signature library
  and domain-separator bodies certify that the prefix preserves storage reads and the
  watched owner, spender and value. No namespaced REP authorization-storage
  helper or storage-reference local is substituted.
- `Auth.actualPermitBooks` derives preserved LP books, the allowance update and
  ordinary authorization from that successful permit, initial physical readbacks
  and an ordinary initial authorization history. Its initial storage and
  transient maps are well formed. One finite nonce-key separation premise
  frames the admitted LP and allowance keys. The existing no-lock-signature
  domain requires the permit owner to differ from the lock. This is a
  single-call result. `actualPermitWf` additionally derives well-formed output
  maps, including the actual precompile-world adoption; approval, direct and
  delegated transfer entrypoints now derive the same property.
- `TokenHistory.preserves` lifts actual interleavings of all four token methods:
  `approve`, `transfer`, `transferFrom` and `permit`. One initial physical
  readback, ordinary call history and well-formed state supply all intermediate
  readbacks, checked arithmetic and map well-formedness as conclusions. One
  finite account/pair/nonce footprint covers the trace. There is no per-step
  well-formedness or zero-lock-allowance premise.
- `TokenHistory.physicalLocked` derives the physical 1,000-unit minimum,
  positive bounded supply and zero represented lock-owned allowances from that
  actual token history. Its `noPositiveLockDebit` executes the complete current
  rejection of a subsequent positive delegated lock debit. Zero-value lock
  spending remains admitted. `Auth.AuthorizationCalls` independently covers
  approval/permit-only histories without an initialized-LP history premise.
- `ContextHistory.preserves` generalizes the four-method history to changing
  block and transaction contexts at one fixed contract address. Each call uses
  the current layouts and event declarations and carries no call value. The
  same initial readback, ordinary-call and well-formedness premises derive all
  intermediate invariants. `TokenHistory.contextual` embeds the earlier history
  without dropping any premise. Physical lock and subsequent positive-debit
  rejection also hold in compatible arbitrary contexts.
- `actualWrappedMint` and `actualWrappedBurn` derive endpoint, checked supply
  addition and available-balance guards from successful current private-wrapper
  execution. Their exact storage effects preserve allowance readback and both
  well-formed storage maps.
- `LiquidityHistory.preserves` interleaves those actual wrappers with complete
  four-method token-call segments. One initial readback, ordinary-call history
  and well-formed state derive all intermediate invariants; no per-step
  arithmetic-readiness or well-formedness premise is added. Burns retain the
  ordinary domain `src ≠ lock`; private `_burn` itself has no such source guard.
  The combined history proves the physical minimum lock, positive bounded
  supply, subsequent positive lock-debit rejection and public reinitialization
  refusal. `ContextHistory.liquidity` embeds the earlier token history.
- `actualSeedMints` refines both actual private seed mints, allowing local-variable
  staging between them. Successful execution derives the nonzero recipient and
  scale word bound, initialized LP books, unchanged prior allowances and
  well-formed maps. A recipient equal to the lock remains admitted.
- `SeedHistory.preserves` additionally includes an actual ordinary approval/permit
  prefix before those mints and later `LiquidityHistory` segments. One pre-seed
  zero physical LP ledger, allowance readback, ordinary authorization history and
  well-formed state derive every later invariant. An initialized `Calls` witness
  and scale word bound are conclusions. Physical minimum lock, positive bounded
  supply and subsequent public debit/reinitialization refusal follow. The
  surrounding successful public initializer's lifecycle/share-transfer execution
  and its connection to this seed phase remain open.
- `Initializer.sourcePrefix` checks the exact current public initializer prefix
  through its supply guard, retaining the entire later suffix. The complete
  current internal `totalSupply` getter and guard execution reject every
  positive representable supply with `Already initialized`, before lifecycle
  or share-transfer calls. `ContextHistory.rejectsInitializerGuard` supplies
  that positive bounded supply from the actual history. Equality of the
  guard-entry supply remains explicit; this is not a full initializer-call
  correspondence.
- `Reinit.publicDenied` evaluates the complete current public initializer with
  positive bounded physical supply and valid word arguments in a compatible
  zero-value context. Every packed-flag and deadline branch rejects, restoring
  the original state. No foreign-call premise is used. The existing prefix
  guard now lifts through parameter cleanup, both modifier wrappers and the
  public-call rollback. `ContextHistory.noReinitialization` derives this result
  after the actual token history, without a guard-entry supply equality or an
  assumed clear entry flag or valid deadline.
- `initializedBooks` and `physicalInitialization` prove both primitive mint
  writes, including a recipient equal to the lock. The logical supply is the
  scale, and both mints to the lock increase its balance by that full scale.
- `permanentlyLocked` proves the 1,000-unit minimum, nonzero supply and word bound
  over ordinary authorization and ledger histories. Zero-value `transferFrom`
  calls naming the lock remain admitted. Additional transfers to the lock
  increase its balance by the transferred amount.
- `StorageRun.preserves` proves physical readback for concrete primitive writes
  and foreign-slot writes under one finite trace-footprint separation premise.
  It does not exclude positive lock debits. `physicalPermanent` combines that
  readback with the separately derived ordinary history.

The native audit checks the actual pair's complete inherited update body,
parameter and return bindings, balance/supply layouts and `Transfer` declaration.
It also checks the allowance getter, both approval wrappers, public `approve`,
spending-helper and `transferFrom` body shapes, allowance layout and `Approval`
declaration. Internal spending, complete successful public delegated transfers,
their interleaved approval histories and public lock-debit refusal are refined.
The original 11 fixtures execute the generated helper and public selectors:
distinct and coincident mint recipients, a lock donation, a self-transfer, full circulating
burn, excess-burn rejection, checked mint overflow, permitted zero-value and
rejected positive lock spending, and reinitialization rejection after a burn or
coincident mints. Rejections preserve the observed LP fields and entry flag.
The fixture seed is represented state; it does not assert execution of the
complete initial-liquidity transaction. Fourteen additional fixtures execute
complete inherited wrappers and the current `transfer(address,uint256)` selector
`0xa9059cbb`: successful mints, donation, self-transfer and burn, the four
wrapper zero-address rejections, checked overflow, and public success and
rejection paths. The original fixtures and counterexamples remain unchanged.
Ten further public approval fixtures cover ordinary writes, maximum and zero values, replacement,
zero-address rejections, pre-initialization approvals and retention of an
existing lock-owned allowance. Two of those ten are deliberate outside-domain
witnesses: the unrestricted source adapter accepts an approval from caller 1,
and an operator can then debit its locked LP. They retain the existing ordinary
caller restriction rather than inventing a contract guard against caller 1.
Eight spending fixtures additionally cover finite and maximum allowances,
self-transfers, insufficient allowance, balance and zero-recipient failures
that roll back a preceding allowance charge, successful zero-value lock
spending, and positive lock-debit rejection after an actual ordinary approval.
All earlier 35 fixtures remain unchanged. Ten further complete permit fixtures
use independently signed public secp256k1 test vectors and the actual built-in
precompile, with chain ID 1, source-context self address 4 and timestamp 100.
They cover valid, maximum and zero approvals, replay, expiry, wrong signer,
nonce overflow, invalid signature parts and nonpayable rollback. All earlier
43 fixtures remain unchanged. Six additional mixed-call fixtures exercise permit
followed by finite/maximal delegated spending, direct transfer, approval
clearing, self-transfer and positive lock-debit rejection across the precompile
boundary. All 53 earlier fixtures remain unchanged. Three further fixtures vary timestamps from 100 through 102 across successful
spending/clearing, expired second-permit rollback and positive lock-debit
rejection after maximum approval. All 59 earlier fixtures remain unchanged.
Four additional public initializer-selector fixtures cover reentrancy, expiry,
a false low-byte entry flag with nonzero upper bits, and nonpayable rollback.
All 62 earlier fixtures remain unchanged. Four further fixtures interleave public
approval/spending with private mint/burn, reject public reinitialization after
that mixed execution, and cover a mint to the lock followed by ordinary burn.
The fourth is an explicit outside-domain witness: private `_burn(lock, 1000)`
can reduce the lock to zero. No nonexistent guard is assumed. All 66 earlier
fixtures remain unchanged. Two further fixtures execute a public approval before
both private seed mints, preserving allowance 7 with distinct and coincident
recipients. All 70 earlier fixtures remain unchanged. There are 72 fixtures in total.

## Domain and remaining boundary

The logical histories use the source's successful arithmetic guards and valid
ABI words. The ordinary authorization model assumes that callers do not
originate from address 1 and that no successful LP permit is signed by address 1.
It proves that lock-owned allowances remain zero, hence successful spending from
the lock has amount zero. Pre-initialization approvals by other owners need not
be empty. Physical proofs use finite account/key separation, not global hash
injectivity.

`TokenHistory` and `Auth.AuthorizationCalls` use `Transfer.callContext`, with
the current model's default block environment. The single-permit lemmas accept
an arbitrary compatible source context; the signed fixtures separately use
chain ID 1 and timestamp 100. `ContextHistory` permits a different block or
transaction context at each step, with current contract tables, zero call value
and a fixed contract address. `LiquidityHistory` additionally includes actual
private mint/burn execution, with ordinary burns excluding the lock. The current
pair removal site burns `msg.sender`; lifting that source-site correspondence
through the complete public call and its callbacks remains open.

The final logical balances must be shared by the ordinary call history and the
concrete-write history. Their correspondence is not yet derived from complete
successful public initialization and pair liquidity-call/callback executions. Actual
interleavings of all four token methods and the private mint/burn wrappers derive physical correspondence,
ordinary call history and well-formed maps from one initial state. The initial
logical call history and physical readbacks remain explicit for `TokenHistory`
and `LiquidityHistory`. `SeedHistory` derives that logical start from actual
seed calls and one pre-seed zero LP/readback state. None establishes the complete
successful public initializer, addition or removal.
Initial physical zero/readback and foreign-slot separation are explicit. The generated primitive
refinement does not silently turn the source census into that missing history
lift. No calldata-decoder, EVM bytecode or gas theorem is claimed.

## Source correspondence and replay

The baseline remains main `4e35331bcc`, native solc `0.8.39+commit.ce47f2c8`,
SolidCore `e35dfa436c3855f16a9ed15d251ec5c640dd4399` and Lean 4.36.0.
[Current/check.py](Current/check.py) compiles the canonical main profile, checks
89 import-closure inputs (83 raw source pins plus vendor aliases), and verifies
43 inherited function/modifier bodies and their 19 storage writes. Only
`ERC20._update` writes LP balances or supply. The pair's mint sites are exactly
the two initializer mints and one addition mint; the sole burn site is removal.
The checker rejects update overrides, runtime assembly, storage aliases,
delegatecalls, extra writers, changed layouts and changed selectors.

```sh
python3 -B formal/solidcore/inv38/Current/check.py "$PWD" "$SOLC_039"
python3 -B formal/solidcore/prove_inv32.py "$MODELS" "$SOLIDCORE" --with-lp-ledger
SOLC_039="$SOLC_039" python3 -B -m unittest discover \
  -s formal/solidcore/inv38/Current -p test_check.py
```

The models must include the current pair and mandatory trading math harness.
Shared balance helpers are staged without requesting the REP-token model.
An explicit `--with-pair` still requires the existing reserve-backing refinement.
The root audit allows only standard axioms for the pure histories/readback, and
standard axioms plus Boolean native-evaluator facts for current generated checks
and fixtures.

Existing compiled owner coverage includes the minimum lock after all circulating
LP exits, direct/router initialization with distinct or coincident recipients,
LP transfers, dust exits and permit/allowance replay and deadline boundaries:

```sh
bun run ensure-contract-artifacts
bun ./tooling/testing/bun-test.mts --preload ./bun-test-setup-ui.ts \
  --test-name-pattern '100,000-raw-share seed|initialization separates minted liquidity|transferring LP tokens|dust LP position exit|enforces LP deadlines' \
  ./solidity/ts/tests/trading/pairRouter.integration.test.ts
```
