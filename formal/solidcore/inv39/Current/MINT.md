# Current generated REP mint and unused capacity

`Rep039MintProved.lean` checks the complete current public
`mint(address,uint256)` by name and selector `0x40c10f19` against the same
standalone REP model as the [burn refinement](BURN.md). Its exact body contains
the immutable-owner modifier, the checked cap guard and the inherited private
mint. There is no public `Mint` event in the current source. The private mint
emits the inherited `Transfer` event.

With an authorized word-sized caller, a nonzero address-sized recipient,
physical `Books`, finite `SlotSeparation` and a word-sized cap admitting
`total balances + amount`, `publicSelector` derives a successful complete
public call. It credits the recipient and increases physical circulating
supply by the argument, preserving the physical theoretical supply. The
private getter call, hoisted operands, arithmetic, guard and movement execute
from these initial premises; no intermediate execution premise is assumed.

`capGuardNecessary` proves the converse guard obligation for a successful
complete named call. Given authorization, word-sized amount and bounded
initial physical supply words, success implies
`circulating + amount ≤ theoretical`. For a sum outside the word range, the
checked addition reverts with panic `0x11`. For a representable sum above the
cap, the actual require reverts with `Mint exceeds theoretical supply`.
Both cases restore the original state through the complete public wrapper.
This necessity theorem does not assume the cap condition or initial solvency.

`Rep039Capacity` composes the actual public selectors with the unchanged
physical ledger. Mint consumes exactly its argument from unused capacity and
keeps circulating supply within the cap. Burn reduces both physical supply
words equally and preserves unused capacity. The pure arithmetic lemmas have
only standard Lean axioms.

Ten new native selector fixtures cover ordinary, zero, cap-exhausting and
maximum-word mints; wrong owner; zero recipient; above-cap and overflow
failures; nonpayable value; and empty ledgers. They inspect physical counters,
account balances, sentinel storage and event data, including original-state
rollback on every failure. The combined root also imports the unchanged ten
burn fixtures and their axiom audit. Its recursive audit permits only
standard Lean axioms and Boolean native-check certificates.

## Replay

Use the existing pinned inputs, Lean front end and SolidCore revision documented
in [BURN.md](BURN.md):

```sh
python3 -B formal/solidcore/inv39/Current/replay_burn.py "$MODELS" "$SOLIDCORE" --with-mint
```

The opt-in root includes mint, cap-guard necessity, unused capacity and the
previous burn root. The default remains the burn-only root. Both authenticate
the same two exact model hashes and reject a different SolidCore revision.
`--dry-run` stages the selected closure and checks no Lean proof. Fifteen runner
tests retain the thirteen previous authentication, staging and failure tests
and add selected-root closure and forwarding checks.

The result supplies child-token call components for UNI-03/06/08/09. Canonical
creation and intervening-call histories, coordinator external-call/world
adoption, migration-credit accounting and the full fork lifecycle still need
their current-source correspondence. These results do not close those entire
catalogue claims; coverage remains **52/74**. Historical INV-39 proofs, models,
fixtures, source hashes and entrypoints remain unchanged.

The optional `--with-history` root adds the [current public-call history
refinement](HISTORY.md), with derived success guards, full-state rollback,
physical prefix readbacks and a cumulative mint budget from one initial ledger.
