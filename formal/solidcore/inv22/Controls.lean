import Inv22

namespace Inv22.Controls

private def side : Inv61.Tree := .node .empty .empty 2 0 0
private def initial : State := ⟨.node side side 1 0 0, 0, 0, 0, fun _ => 0⟩
private def ownerOf : Path → Nat
  | [false] => 8
  | _ => 7

private def ledger : Ledger := fun owner => if owner = 7 then ⟨3, 5, 1⟩ else ⟨0, 0, 0⟩
private def first : List Event := [.checkpoint 10, .claim [], .owner 7 .payout]
private def rest : List Event :=
  [.checkpoint 8, .claim [], .owner 8 (.ownCredit 4), .claim [false], .claim [true],
   .owner 8 .payout, .owner 8 .payout]

-- The first claim settles ordinary fees and books the middle bid before payout.
example : (reconcile ownerOf initial ledger first 7).paid = 11 := by decide +kernel

-- A repeated claim sees the path removed even after another checkpoint.
example :
    let removed := step ownerOf (step ownerOf initial (.checkpoint 10)) (.claim [])
    (posting ownerOf (checkpoint removed 8) (.claim [])).isNone = true := by decide +kernel

-- The same bidder can still earn from a distinct winning bid.
example :
    let final := reconcile ownerOf initial ledger (first ++ rest) 7
    final.pending = 0 ∧ final.booked = 8 ∧ final.paid = 11 := by decide +kernel

-- An unrelated bidder's award and ordinary credit pay out exactly once.
example :
    let final := reconcile ownerOf initial ledger (first ++ rest) 8
    final.pending = 0 ∧ final.booked = 0 ∧ final.paid = 12 := by decide +kernel

example : ledgerTotal [7, 8] (reconcile ownerOf initial ledger (first ++ rest)) = 31 := by decide +kernel

-- Fee payout and rebooking have no effect on the lot-derived budgets.
example :
    let final := (first ++ rest).foldl (step ownerOf) initial
    remainingCash final = 0 ∧ final.detachedCash = 18 ∧
      final.detachedLots * 11 = 55 ∧ final.detachedLots * 13 = 65 := by decide +kernel

end Inv22.Controls
