# INV-58 canonical withdrawal accounting

This Lean slice applies the [Withdrawal accounting theorem](../Withdrawal/README.md)
to an installed OpenOracle, child-universe feed and report escrow whose configured
pair is a Zoltar-deployed child REP and the repository's WETH9.

```sh
python3 formal/solidcore/inv58/CanonicalWithdrawal/replay.py \
  --lean /path/to/lean --solc /path/to/solc
```

Replay uses Lean 4.36.0 and solc 0.8.35. It pins the reviewed inputs to
`d34bf4232f0e9e89f292bf1be529fa4435046077`, reuses the published Withdrawal
catalogue and compiler checks, checks WETH9's public mapping and both transfer
bodies in the compiler output, and checks the installation source edges against
the pinned source. It compiles the published Lean dependencies in a temporary
directory, then checks the new proof and examples with warnings treated as
errors and checks the exported theorem axiom sets.

## Installation and opening state

`Installation` ties the factory's configured oracle and registered feed to the
same pool and child universe. The factory’s immutable Zoltar address selects
the child-token registry, and the feed clone’s decoded universe and REP must
match the same pair. The feed implementation stores the oracle and
the pool's collateral address. The feed clone encodes the child universe and its
REP address together using the value from Zoltar's registry. Escrow creation
passes those exact oracle and token addresses and records the creating feed in
the escrow. The instance code observations require the reviewed OpenOracle,
feed, escrow, child REP and WETH9 implementations. In particular, the feed
factory's WETH configuration alone gives no evidence about the code installed
at the pool's collateral address.

`Checkpoint i` supplies both token balance maps and the oracle holder table
from one withdrawal entry in installation `i`. The table is first indexed by
the oracle address, then by owner and token. After settlement and any
intervening activity, take a fresh snapshot at withdrawal entry. For a
withdrawal inside a callback, use that nested entry and account for rollback by
any enclosing frame. The opening claim is the escrow's aggregate holder slot
and external residual balance. Their provenance is outside this proof.

## Transfer and withdrawal guarantees

- Child REP inherits the getter and ordinary transfer from the repository ERC20.
  With nonzero endpoints its ordinary update debits the sender from the
  balance mapping and credits the live destination in the same mapping. REP's
  unchecked credit is modeled modulo 2²⁵⁶. The checkpoint bounds the sum of
  REP balances of the distinct involved accounts by a uint256 word. This is
  the local consequence of a valid supply covering those balances. The proof
  uses the bound at entry and derives the bound for the residual credit after
  the oracle send.
- WETH9's getter reads its public balance mapping. Its `transfer` calls
  `transferFrom` internally with `src = msg.sender`, bypassing the allowance
  branch. The checked debit precedes the checked credit in the same mapping.
  A self-transfer reads the debited slot before crediting it back. A destination
  overflow reverts the token call. Both tokens emit a transfer event on a
  successful transfer and execute no external call on this path.
- `dispatch_eq_send` and `leg_eq` connect those bodies to Withdrawal's
  transition, including insufficient funds and WETH9 overflow. The oracle
  skips a zero release and the escrow skips a zero residual. The projection
  tracks balance values and omits events and no-op storage writes.
- `single_success` gives the sentinel, cleared escrow balance, exact recipient
  and oracle balances, and unchanged unrelated entries. It preserves the
  unselected holder slot and the unselected token's entire external balance
  map, and proves that a redirect requires the sponsor. `batch_success`
  gives the two deliveries relative to the same opening state.
- `single_rollback` and `batch_rollback` restore the opening projection,
  including the first leg if the second leg fails. `independent_after_rollback`
  allows any caller to deliver a leg that succeeds from the restored state to
  the sponsor and preserves the other claim. The examples exercise both tokens,
  a redirect to the oracle, a successful batch and a failed second leg
  followed by independent delivery.

## Boundary

The source projection is hand-translated. The replay verifies the reviewed
sources and selected compiler bindings. Applying it to a deployment requires
evidence of the installed code, configured identities and coherent opening
state. The model uses EVM call context and atomic rollback as semantics. It
assumes sufficient gas for the modeled call path and abstracts transaction
inclusion, events and storage outside the projected accounts. It assumes the
local REP supply bound at entry and proves its use through the two transfers.
The proof starts at withdrawal entry and makes no availability or solvency
guarantee.

For other configured collateral or externally supplied genesis REP, the
installation and transfer conclusions here apply only with evidence for the
specific reviewed implementations. Pool admission and an address registered as
genesis leave the transfer semantics open. Applying the published Withdrawal
result to such a token on a selected leg requires a truthful balance read,
exact transfer effects and a frame with no additional writes to the modeled
slots or balances, including effects of any nested calls. A batch requires
those facts for both legs. A single canonical leg uses the selected token's
code path, so preservation of the idle token depends on distinct addresses
and the selected leg's write frame rather than the idle token's transfer
implementation. The end-to-end theorems here instantiate the child REP and
WETH9 pair.
