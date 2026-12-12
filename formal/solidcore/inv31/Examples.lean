import Inv31

namespace Inv31.Examples

private def deposit : Operation := ⟨300000, [0xb6, 0xb5, 0x5f, 0x25]⟩
private def withdraw (amount : UInt8) : Operation :=
  ⟨300000, [0x88, 0x4e, 0x17, 0xf3, amount]⟩
private def forbidden : Operation := ⟨300000, [3, 4, 5, 6]⟩
private def short : Operation := ⟨300000, [1, 2, 3]⟩

private def batch : Batch :=
  ⟨2400000, 10, 10, 100, [deposit, withdraw 99, forbidden, short, withdraw 2, withdraw 5]⟩

private def ctx : Context := ⟨3, 7, 11, 11, 12, 100, 8000000, fun _ => 500000⟩

private def ledger : Ledger Nat :=
  ⟨fun _ => 10, fun _ => true, fun _ => false, fun owner op gas balance =>
    if owner != 7 || gas != 300000 then none
    else if op.data.take 4 == deposit.data then some (balance + 5)
    else
      let amount := (op.data.getLastD 0).toNat
      if amount ≤ balance then some (balance - amount) else none⟩

-- A distinct settler triggers a success, a reverting self-call, two calls the ledger
-- wrapper rejects (a forbidden selector and short calldata), a success that depends on
-- the earlier deposit, and a subsequent revert.
example : complete ctx batch ledger 8 true 0 = some
    ([⟨3, 7, 0, true, true⟩, ⟨3, 7, 1, true, false⟩, ⟨3, 7, 2, true, false⟩,
      ⟨3, 7, 3, true, false⟩, ⟨3, 7, 4, true, true⟩, ⟨3, 7, 5, true, false⟩], 3) := by
  decide

-- Appending the deposit selector cannot authorize a different four-byte prefix.
example : listed ⟨300000, forbidden.data ++ deposit.data⟩ = false := by decide
example : wrapper ctx ctx.feed ledger ⟨300000, forbidden.data ++ deposit.data⟩ 0 = none := by decide
example : wrapper ctx ctx.feed ledger short 0 = none := by decide
-- An uninitialized ledger rejects even a listed operation from the canonical feed.
example : wrapper ctx ctx.feed { ledger with initialized := fun _ => false } deposit 0 = none := by
  decide

example : wrapper ctx 8 ledger deposit 0 = none := rfl
example : capitalOwner ctx.ledger 8 (some ctx.funder) = 8 := rfl
example : eligible batch 101 10 deposit = false := rfl
example : eligible batch 100 9 deposit = false := rfl
example : eligible batch 100 11 deposit = false := rfl

-- At equality the strict gas guards revert the modeled enclosing completion.
example : complete {ctx with entryGas := 2500000} batch ledger 8 true 0 = none := by decide
example : complete {ctx with callGas := fun i => if i == 4 then gasThreshold (withdraw 2)
    else 500000} batch ledger 8 true 0 = none := by decide

example : complete ctx batch ledger 8 false 0 = some ([], 0) := rfl

end Inv31.Examples
