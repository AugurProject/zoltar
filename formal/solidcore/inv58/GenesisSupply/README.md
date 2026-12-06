# INV-58 repository Genesis REP supply

This slice discharges the coverage argument of
`GenesisWithdrawal.RepEvidence.genesis` for the repository
`GenesisReputationToken` at `e7bc73a447afe4be33589ea130c8313536ff07eb`.

`deployState` takes the constructor's holder and balance arrays. Its loop
checks the lengths, zero inputs, duplicate holders, word limits and mint cap.
The proof starts with empty ERC20 storage, tracks the checked ERC20 supply
and the separate constructor accumulator, and shows that both equal the
sum of the input balances. The constructor installs that accumulator as the
immutable theoretical supply.

The public history reuses the repository REP transfer and checked
`transferFrom` models. The debit precedes the destination read, so the
conservation argument includes self-transfers. The finite allowance spend,
infinite allowance path, approval, read frames, failed calls, and enclosing
rollback are represented. Every committed prefix admits a finite balance
representation with total equal to the constructor supply. For any
duplicate-free endpoint list, `history_census` bounds its observed sum by
the actual ERC20 `totalSupply` and equates that supply to the immutable
word. The census may contain fewer accounts than the full token state.

`Observation` connects the token's initialized history to one opening
checkpoint. Balance and total-supply reads use the same address selected by
Zoltar's universe-zero registry read. The exact runtime comparison uses the
immutable word derived from those constructor inputs. `repEvidence`
specializes the census theorem to the two or three distinct withdrawal
addresses. `public_genesis_withdrawal` constructs the existing installation
and applies the public single-withdrawal accounting theorem.

## Scoped replay

```sh
python3 -B formal/solidcore/inv58/GenesisSupply/replay.py \
  --lean /path/to/lean --solc /path/to/solc
```

Replay requires native Lean 4.36.0, native solc 0.8.35, and the repository's
locked Bun dependencies. It pins the source inputs and imported models,
checks the declaration-resolved inherited call and writer census and complete
public ABI, and audits each public theorem for axioms. The Anvil fixture
deploys the token and Zoltar, checks finite allowance spending and enclosing
rollback, and compares real registry, balance and supply reads and the exact
deployed runtime against the compiled template with its immutable inserted.
The Lean example uses the fixture's address roles and history in a modeled
escrow opening and proves delivery of 30 REP to the sponsor. Its mutation
changes the oracle balance from 80 to 81 while retaining the registry, runtime
and supply observations, and proves that the mutated read cannot be linked
to the fixture history.

## Execution correspondence

The proof assumes authentic same-checkpoint observations. Connecting an
arbitrary chain receipt and trace to the constructor arrays, the ordered
calls of the selected token, and their enclosing commit outcomes remains an
execution correspondence obligation. This includes successful deployment,
address and caller provenance, the universe-zero registration, ABI decoding,
storage reads, and frame rollback. The source census and executable fixture
check the reviewed projection and one deployment. The other withdrawal
contracts, their installation and holder reads, and prior report or
settlement reachability retain the existing withdrawal premises.
