# INV-39 on current canonical child REP

For a child initialized with theoretical supply `cap`, the current theoretical
supply minus circulating supply equals `cap` minus the sum of all committed
mints since initialization. The sum is bounded by `cap`. Each committed burn
reduces both supplies by its argument and preserves their difference. All four
transfer entry points preserve both supplies.

`Proof.lean` proves these statements for finite prefixes through `canonicalChild`,
`burnLowersBoth`, and `transferPreservesBoth`. A successful zero mint contributes
a zero entry. Reverted calls and calls whose changes an enclosing revert rolls
back contribute no mint. A mint is identified by its decoded entry point, so a
transfer event or an attempted mint cannot add to the sum.

## Committed calls at ordinary Solidity storage semantics

`Ordinary.catalogue` takes the initialized cap and an ordered tree of decoded
calls for that child. A failed frame drops its descendants. On the surviving
sequence, `applyCall` computes the balance writes and both supply counters
from the selector and movement operands. Its successful result supplies each
`Call` used in the induction. In particular, the balance bound needed at a
later burn follows from the same prefix. Adding the burned amount back to
each post-burn counter recovers the corresponding pre-burn counter. A
subsequent successful transfer preserves both counters, including when its
endpoints coincide. At the same committed prefix, `getTotalTheoreticalSupply()` returns
`s.theoretical` and `totalSupply()` returns `s.circulating`.

To project an ordinary source execution, use the child returned by the
successful factory creation and its initializer operand as described below.
Record each invocation on that receiver under its enclosing call frames. For
mint and burn use the account and value passed to the owner-only entry. For
an ERC20 transfer use the endpoints received by `_transfer` and its value.
The other returning entries contribute zero movement. The token's movement
writes call no external recipient between the debit and credit. Thus removing
a reverted frame before interpreting committed movements preserves the
starting state for its next sibling. The source argument relies on ordinary
Solidity storage, authenticated callers and rollback. Starting from deployed
bytecode additionally requires relating concrete calls, mapping slots and
getter returns to these logical operations.

## Source and execution boundary

`bind.py` checks the hashes of the complete current Solidity import closure of
Zoltar, compiles those exact inputs with solc, checks the initializer and fresh
CREATE2 site by resolved declaration and target, checks the storage layout and
movement call paths, and emits the exhaustive token selector type used by Lean.
The fixed hashes bind the reviewed statement bodies, including constructor
arguments and ordering, modifier bodies, the snapshot and registry reads and
writes, and write paths outside the checked movement edges.

The connection between the pinned Solidity bodies and the Lean transitions is
a source-level argument. The compiler AST checks establish the particular
source and selector census. Lean checks the transition algebra and lifecycle
induction. A machine-checked bytecode or generated SolidCore execution
refinement is outside this replay.

- **Fresh child and its initializer.** `Zoltar.ensureChild` computes the child
  ID and returns it at once when the registry already holds a token for it.
  Otherwise the parent must be forked and the outcome must pass validation
  before Zoltar deploys with that ID as salt and `address(this)` as constructor argument. The token constructor
  installs that nonzero immutable owner. ERC20's base constructor writes only
  the name and symbol, so the fresh token has zero circulation and empty
  balances. The next external call after construction is `initialize` on
  the local creation result, with the parent's stored snapshot as the cap.
  Neither construction nor initialization calls an untrusted contract. Init
  updates identifiers and metadata and writes the cap, leaving circulation and
  balances untouched. Zoltar then registers the same token. A failed
  transaction rolls back creation, initialization, and registration together.
- **No later successful initialization.** The token checks the caller against
  the immutable Zoltar address. The only resolved initializer use in the
  closure is the one on the creation result. Zoltar has no arbitrary calldata
  forwarding or delegated execution. The low-level route through
  `SafeERC20Ops` encodes fixed ERC20 selectors. Reentering Zoltar cannot change
  the target of an initializer to an existing token. An existing registry entry makes
  `ensureChild` return before any deployment for the same ID. EVM occupied-address creation rejection
  also rules out successful CREATE2 into the same live address, including if
  distinct inputs map to it. The canonical token has no code replacement or
  destruction route. These facts give `Frame.deploy` on a vacant address and
  exclude its use after installation. The token alone allows repeated
  initialization by an arbitrary owner with that authority.
- **Mint and burn.** Both entry points check the immutable owner. A successful
  mint passes the checked sum and cap, then `_mint` rejects address zero and
  `_update` increases circulation and credits the recipient. A successful
  burn rejects address zero, checks the debit against the balance, uses
  unchecked ERC20 circulation subtraction, then checks and subtracts the same
  amount from the theoretical counter. Lean carries the sum of balances from
  genesis and proves that the unchecked credits and burn subtraction agree with
  natural arithmetic. It reuses `Inv39Balances` and `Inv39History`.
- **Transfers and other selectors.** `transfer`, `transferFrom`,
  `transferWithAuthorization`, and `receiveWithAuthorization` reach
  `_transfer` with both addresses nonzero on success. Its debit precedes
  its credit, including for self-transfers. `transferFrom` may first spend
  allowance. Signed transfers may first write the authorization flag.
  Approval, permit, and cancellation write only allowances, nonces, or flags.
  Getters read state. No such write changes the two counters, and the
  non-movement writes preserve balances.

The projection uses ordinary EVM caller authentication, CREATE2 freshness,
fresh storage, atomic rollback, and sequential committed call effects. For
physical storage, assume separation of the two supply words and all balance
keys from each other as appropriate, and from other written keys, including
allowances, authorization storage, and constructor/initializer string
storage. This is a premise on the actual keys of the history, rather than a
global claim about Keccak. The call abstraction ranges over successful
decoded ABI inputs and allows extra successes where an omitted authorization
check would fail. Failure effects are identity on the token projection. The
child cap may be any uint256 snapshot. No positive-cap premise or proof of
parent snapshot economics is needed. Canonical deployment excludes external
genesis REP and independently owned REP tokens.

## Replay

From any directory, invoke this package's `replay.sh` with Lean 4.36.0 and native
solc 0.8.39 on PATH, or set `LEAN` and `SOLC`. It also uses Python 3, Bash, and
ripgrep. Use `INV39_CACHE` to point to a trusted compatible directory containing
`Inv39History.olean` and `Inv39Balances.olean`. Without that setting, replay builds
those two source modules in a temporary directory. Both routes compile the
new selector module and current proof and print the root axiom dependencies.
No historical token execution modules are required.
