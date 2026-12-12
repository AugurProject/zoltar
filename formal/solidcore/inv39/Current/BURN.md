# Current generated REP burn

`Rep039BurnProved.lean` refines the complete current child REP `burn(address,uint256)`
call, by name and selector `0x9dc29fac`, against the standalone generated
`contracts/ReputationToken.sol` source unit. It checks the complete public body,
immutable-owner guard, inherited private burn, theoretical-supply subtraction,
and `Burn` emission. It reuses the physical ERC20 ledger refinement without
requiring the historical public mint body or its removed `Mint` event.

For a word-sized authorized sender, nonzero address-sized account, initial
physical `Books`, finite `SlotSeparation`, sufficient account balance and a
word-sized theoretical supply at least as large as circulation,
`publicSelector` derives a successful complete public call. Its result has the
account debited by the argument and both physical supply words reduced by that
same argument. These premises are initial ledger and storage conditions;
intermediate expression, write, event and call readiness are derived.

Ten native fixtures execute the actual selector. They cover ordinary, zero and
exhausting burns; wrong owner; zero account; insufficient balance; theoretical
underflow after the private burn; nonpayable value; and maximum-word and empty
ledgers. Failure fixtures inspect the original counters, account balance,
sentinel and empty event list, including rollback of the preceding private
burn on theoretical underflow. Success fixtures retain both events and the
`Burn` amount and resulting theoretical supply. The root recursively checks
that theorem axioms are standard Lean axioms or Boolean native-check
certificates; its pure helper audit admits only standard axioms.

## Replay and fixed inputs

With Lean 4.36.0 and the existing locked Lean front end on `PATH`, run:

```sh
python3 -B formal/solidcore/inv39/Current/replay_burn.py "$MODELS" "$SOLIDCORE"
```

`MODELS` contains the namespace-normalized current solc 0.8.39 outputs from
pinned main `4e35331bccf864d51559617cd82986ab517b20bc`. The entrypoint requires
SolidCore revision `e35dfa436c3855f16a9ed15d251ec5c640dd4399` and authenticates
two generated input files before staging any proof:

| Input | SHA-256 |
| --- | --- |
| `contracts/ReputationToken.sol/ReputationToken.lean` | `4701ef0d29bed67abdadb0715d12306a90fb672bbec7bde538c0595c4b818a7b` |
| `contracts/trading/test/TwoWayConstantProductMathHarness.sol/TwoWayConstantProductMathHarness.lean` | `8a2a2cb6c5aa1cad7b3a2eb24e38cd7ce6466fc103af4e2a93fedba55b3d5eeb` |

It stages only the required import closure in a fresh temporary directory and
compiles each module serially with warnings treated as errors. Any input,
dependency or compilation failure stops the replay. `--dry-run` authenticates
and stages sources but explicitly checks no Lean proof. The focused runner
tests exercise closure selection, input mutation, missing inputs/dependencies,
cycles, duplicate required modules, stale compiled files, dry-run isolation,
Core revision mismatch and immediate compilation-failure propagation.

This component supplies the child-token burn side needed by UNI-03/08/09. It
does not yet connect Zoltar's external call/world adoption to this execution,
derive its initial ledger from canonical creation and all intervening calls,
or establish a complete public fork history. Coverage remains **52/74**.
The historical INV-39 model, public proof, entrypoint, manifest and fixtures
are unchanged; their obsolete mint-event binding is not used by this replay.

The optional `--with-mint` root adds the [current mint and unused-capacity
refinement](MINT.md), including the unchanged burn root and all ten burn fixtures.
