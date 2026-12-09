# INV-64 canonical REP rescue

Baseline main `4e35331bccf864d51559617cd82986ab517b20bc` (previously `e4a4e0456d`). This supplement covers
a successful direct call to ordinary `SecurityPoolCapitalLedger.deposit`
that reaches the distressed live-position branch. It uses
`Inv64.rescue_success` for index backing and clock clearing, and executes
a source-level model of the selected REP's actual `transferFrom` body.

## Token provenance

- **Child REP.** `Zoltar.ensureChild`, for a child without a registered token, creates the concrete
  `ReputationToken` with that Zoltar as constructor authority, initializes
  its universe, and installs the new address in the child record.
  `getRepToken` returns the stored address.
- **Repository genesis stand-in.** For universe zero, the Zoltar
  constructor stores the address supplied by the deployer. This case
  requires deployment evidence identifying that address as the concrete
  repository `GenesisReputationToken`. Its constructor mints the initial
  balances and sets the theoretical supply. The Zoltar constructor
  checks code presence and positive bounded theoretical supply. The
  address cast only changes the Solidity type used to refer to the address.
  Arbitrary externally supplied genesis tokens, including the configured
  external mainnet profiles discussed in the parent README, fall outside
  this proof. Applying it to those profiles would require a separate
  source or runtime correspondence for their own transfer path.
- **Ledger selection.** The pool obtains its Zoltar from the factory.
  `SecurityPool._createCapital` binds the universe, the exact `getRepToken`
  result, the pool and that Zoltar as words 0-3 of the ledger clone's code.
  `repToken()` reads binding word 1. The Lean `Binding` represents
  the clone's decoded universe and token, and requires the market and owner positions
  to come from the snapshot keyed by that same ledger and universe. At that checkpoint,
  the selected token’s observed state supplies the balances, allowances and supply used by the transfer. A child
  requires a Zoltar creation receipt for its universe and token. Genesis requires
  a verified stand-in deployment and the matching genesis registry token.
  These observations are execution premises supplied from the deployment. Both admitted origins dispatch
  to the repository ERC20 body through solc's checked inheritance chain,
  including through `ERC20Authorization` for child REP.

## Accounting and result

The direct ledger caller is the effective capital owner. The
`safeTransferFrom` wrapper calls the selected token with that owner as
source and the ledger as recipient. Inside the token, `msg.sender` is
the ledger clone, so allowance is charged to the owner–ledger pair.
The inherited body spends finite allowance, debits the sender, credits
the recipient, emits a transfer event and returns true. Its reachable
ordinary transfer path makes no external calls. The model includes the
unchecked uint256 credit and proves it does not wrap under the two
balance and supply bounds. The projected transfer yields a state only
when its source guards pass. The composed result requires that outcome
as part of ordinary rescue execution, so the index proof's success flag
does not stand in for REP transfer success.

`Inv64.CanonicalRescue.ordinaryRescue_success` preserves position ID,
owner and commitment, adds exactly the amount to indexed principal,
establishes fresh conservative backing, and clears both liquidation
clocks by setting the current mutation epoch. It also proves exact owner
wallet debit and ledger custody credit, unchanged total supply, the exact
finite allowance decrement or preservation of maximum allowance, and
unchanged allowances for every other pair. Every other owner's projected
position is unchanged. Every REP balance outside the distinct owner and
ledger addresses is unchanged.

The theorem takes a successful projected execution, the owner's live
position ownership and observation-epoch bound, the oracle-uncertainty
bound, distinct owner and ledger addresses, the sum of those two REP
balances bounded by total supply, and total supply bounded by uint256.
The transfer execution establishes sufficient balance and, for finite
allowance, sufficient approval. The pair bound is the needed consequence
of conservation for a reachable ERC20 state. Lean takes it as a premise
instead of proving it across all mint, burn and transfer histories.

The source correspondence still requires the installed canonical pool,
ledger, index and token runtimes, initialized open universe, positive
amount, live nonzero commitment, positive multiplier, valid owner pointer,
and successful execution of the omitted entry checks and arithmetic.
The INV64 state is the checkpointed live projection. Applying the result
at transaction boundaries uses the parent INV64 prefix correspondence
and preservation of the chosen REP balances and allowances through the
canonical accounting prefix and index replacement. Fee accrual and
lazy-index materialization are outside the projection. Lean checks the
source-level transition and its composition. Runtime reachability and
compiler-to-EVM refinement remain outside the proof. Report-sponsor
self-calls, the combined health-target entry, and owner/ledger aliasing
are outside this supplement's direct rescue claim.

## Focused replay

Use Bash, Python 3.10+, Lean 4.36.0 and native solc
0.8.39+commit.ce47f2c8. Run from a baseline source checkout containing
this supplement, with the binaries on PATH or supplied explicitly.

```sh
LEAN=/path/to/lean SOLC_039=/path/to/solc-0.8.39 \
  bash formal/solidcore/inv64/CanonicalRescue/replay.sh
```

The replay works offline without Git history or cached Lean modules. It
pins sorted Solidity paths and raw bytes plus the two parent INV64 proof
inputs to the baseline digest (the checked-out branch tree, which differs from main only
by the INV-35 test harness wrapper from `f8787e6eb6`; main carries no proof inputs), compiles the AST, checks the constructor
and transfer path, and reuses the parent source binder for the rescue
route and arithmetic. Like the parent binder, it normalizes the vendored
OpenOracle pragma for the local compilation after hashing the original
source. It builds in temporary storage and audits the exact reports for
the inherited and new public theorems. The two new general theorems use
only `propext` and `Quot.sound`. The two executable examples use no
axioms. They exercise a child token with finite allowance and a genesis
stand-in with maximum allowance, including a third holder whose balance,
position principal and allowance stay fixed.
