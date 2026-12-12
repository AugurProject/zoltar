# INV-31 · Sponsor dispatch after an ordinary call failure

> Ordinary failure of one budgeted sponsor operation leaves later eligible operations executable in declared order and under the sponsor’s identity. The caller who settles a report cannot gain the sponsor’s owner rights.

The current replay binds the audited Solidity files at main `4e35331bcc`. On main the feed no longer filters operation selectors. Its dispatch condition is the inclusive deadline and the canonical price bounds, and it calls the capital ledger for every such slot. The ledger wrapper's `onlyPriceFeed` guard requires an initialized ledger and the pool's canonical feed, and the wrapper rejects any operation outside its listed owner selectors before setting the owner override. An unlisted operation is therefore dispatched and returns false, as an ordinary failure. `exact_call`, `next_dispatch` and `later_eligible_slot` now take an initialized ledger and a listed operation as premises for the funder-invocation result, and `unlisted_call_fails` states that the wrapper rejects an unlisted operation. The dispatch proof already admits either low-level return flag and uses the resulting world for the next eligibility check. The replay still assumes a selected completion and measures parent gas on the compiled fixture.

| Literal clause | Evidence |
| --- | --- |
| Budgeted sponsor operation | `registered` inverts a successful registration observation to get the same report ID, nonzero registering caller, exact submitted batch and admission checks. The imported `current_budget` gives the static batch and count bounds. |
| Ordinary failure leaves later eligible operations executable | An observed false return in the authenticated bounded call gives the suffix the world that existed just before that call and emits a failed attempt at its index. `adjacent_after_failure` composes that result with successful selected completion. If the immediately following slot is eligible, completion implies actual dispatch and strictly enough observed gas at its guard. `later_eligible_slot` applies to an arbitrary split of the surviving suffix and gives the exact return flag and resulting world at that slot. `next_dispatch` also gives a forward local result from eligibility, wrapper readiness and sufficient observed remaining gas. |
| Declared order and sponsor identity | `settled_order_and_authority` gives the exact ordered sequence of report ID, sponsor and stored index, including skipped slots. `exact_call` binds the feed-to-ledger call and ledger self-call of a listed operation to the registering sponsor, exact payload and declared gas operand. Owner-sensitive operations resolve to that sponsor. Permissionless operations retain their ordinary account selection. |
| Settler cannot gain sponsor owner rights | With the same completion observations, changing the settler does not alter the loop result. An external settler keeps their own identity even while the override is present. A settler distinct from the canonical feed cannot call the wrapper directly as the feed. A settler who already is the sponsor retains their existing authority. |

## Meaning of completion and remaining gas

The composition starts from committed registration and a selected, nondeferred feed completion. The baseline binds that selection and its stored candidate to the pinned production feed, including the callback and recovery paths. The loop result represents the projected world and attempt events of a successful enclosing completion. An ordinary failure is a low-level false return with control back in the feed and the called frame reverted. The result uses the current canonical price at each slot, including changes made by earlier successful operations. Exact inner execution carries the canonical feed link and an idle ledger with a clear owner override as premises. The wrapper clears the override on success and a revert restores the pre-call storage.

At the next consecutive eligible dispatch, `afterReturn = spent + guardGas` accounts for the parent work between the first resumed instruction and the next `gasleft()`. The strict check is `guardGas > allowance + ceil(allowance / 63) + overhead`. Successful selected completion implies that check passed at each eligible slot. In the forward direction the same inequality suffices for the next local dispatch with an authenticated ready wrapper. The call may still report failure. Admission limits and a false call return alone provide no lower bound for the next guard. A proof that a particular outer transaction will complete would also need sufficient gas through intervening checks, event emission, cleanup and enclosing code, plus the relevant route and state premises. A successful OpenOracle settlement receipt alone does not establish that the feed completion committed.

### Forward bound for the whole loop

`dispatch_from_entry` constructs a successful projected loop result from
committed registration and the entry guard. It derives the order and sponsor
of every event, and a lower bound on gas at the terminal cut. Its proof
allows an arbitrary low-level result and rechecks eligibility against the
world left by the preceding slot.

Choose a margin covering each operation’s rounded-up one-sixty-third
allowance. Let the prelude cover the gas spent between the entry check and
the first slot. The prelude and margin together must fit within the fixed
entry overhead. From each slot to its successor, gas consumption must fit
within that slot’s allowance plus the fixed overhead. The interval includes
the ledger call when dispatched, its return, and the intervening feed work.
A skipped slot uses a cut at its loop iteration. The last successor is a
terminal parent-frame cut. Under these bounds, the source admission budget
leaves strictly more than each eligible slot’s required gas, including
after an ordinary failure, and strictly more than the margin at the end.
The bounds are sufficient conditions on parent execution costs. A universal
bound on those costs across compiler outputs, and success of any enclosing
work after the terminal cut, remain separate obligations.

`dispatch_registered` computes the largest forwarding margin from the stored operations. The 6,000,000-gas batch ceiling includes at least 100,000 gas of overhead per slot, so an individual allowance can be at most 5,900,000 gas. Its rounded-up one-sixty-third margin is at most 93,651 gas. Consequently a prelude costing at most 6,349 gas fits the entry overhead for every admitted batch. Smaller actual allowances leave more room. The trace example derives its 1,588-gas margin directly from registration. The per-slot cost bounds and the observed prelude cost remain execution premises.

### Exact condition after an ordinary failure

`executable_after_failure` starts with a prefix that reached a failed call.
For the remaining operations, `dispatchBudget` follows the price in the
current world, the sponsor's call outcome, and the original list index.
For each eligible slot it adds the cumulative parent gas spent up to that
guard to the strict dispatch threshold plus one. The maximum of these
amounts is the exact opening gas required by the **modeled guards** for
that cost and outcome sequence. A failed operation restores the world.
Its consumed gas stays in the cumulative cost. No premise assumes the
suffix already completed. The separate order and authority theorems
identify the actual sequence and the registering sponsor.

The compiled example checks the last slot at the exact threshold and one
unit below it in Lean, using the cumulative cost observed in the trace.
The equivalence is conditional on the cost and call observations. Deriving
a universal bound on those costs from the registered budget, including
parent work outside the explicit guards, remains open.

## Compiled normal-path witness

The fixture compiles the original registration and refund bodies, dispatch loop, ledger wrapper with its feed guard, initialization check and selector allowlist, and owner resolver under solc 0.8.39. Its feed answers the security-pool reads, `capitalLedger` and `priceFeed`, that the production loop and wrapper make. The baseline binding separately pins the full production source. Fixture funding assigns a report in place of token transfers and escrow creation. Fixture settlement selects that stored report directly, with constant price and universe. A minimal principal withdrawal supplies the ordinary business rule, and unused selectors only supply their signatures. The witness uses the compiler's default optimizer settings and an isolated Osaka Anvil node. The gas measurements apply to that fixture.

The sponsor registers withdrawals of 2, 4 and 3 from principal 5 and a distinct account settles. The middle withdrawal returns an ordinary insufficient-principal revert after the first withdrawal has left 3. The final withdrawal consumes that 3. The replay checks receipts, stored sponsor and report, attempt logs, principal writes and the final balance. The opcode trace checks the exact target, ordered payloads, zero call value, sponsor argument, self-call target and payload, requested and received allowance, and actual low-level return bits `[true, false, true]`. Compiler source maps identify the guard samples. Parent gas after the middle call is 7,869,115, with 15,438 spent through the next guard, leaving 7,853,677 against the strict threshold of 201,588. The forward example uses all three guard samples and the gas remaining after the parent return instruction. It checks the interval bounds and uses a margin of 1,588 gas. The trace observations feed the Lean examples and the checker audits their axioms.

## Replay

From the repository root with Python 3 and `html5lib==1.1`, Chromium, and the repository's Anvil 1.5.1 installed:

```sh
python3 -B formal/solidcore/inv31/Dispatch/replay.py \
  --lean /tmp/zoltar-solidcore-run/lean-4.36.0-linux/bin/lean \
  --solc /tmp/zoltar-solc-0.8.39
```

Use `--anvil /path/to/anvil` for a different installation location. The replay builds in a temporary directory, treats Lean warnings as errors, and audits eleven baseline theorems, thirteen extension theorems and six normal-path examples. The permitted kernel axiom dependencies are `propext`, `Classical.choice` and `Quot.sound`. The theorem premises express the source-to-model and execution assumptions. The compiler trace corroborates the extracted source path for the fixture.
