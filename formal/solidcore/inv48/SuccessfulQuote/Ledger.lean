import Inv39Balances
import Quote

namespace Inv48.SuccessfulQuote

open Inv39 (Balances balance total setBalance balanceSet totalSet balanceLE move movePreserves)
open Inv32Division (R)

structure Ledger where
  rows : Balances
  supply : Nat

/-- Committed balance effects of the canonical ERC20 update branches.
    Frames with no committed balance write leave the ledger unchanged. -/
inductive Reachable : Ledger → Prop where
  | empty : Reachable ⟨[], 0⟩
  | mint {pre : Ledger} (history : Reachable pre) (recipient : Nat) (amount : Word)
      (checked : pre.supply + amount.val < R) :
      Reachable ⟨setBalance recipient ((balance recipient pre.rows + amount.val) % R) pre.rows,
        pre.supply + amount.val⟩
  | burn {pre : Ledger} (history : Reachable pre) (sender : Nat) (amount : Word)
      (enough : amount.val ≤ balance sender pre.rows) :
      Reachable ⟨setBalance sender (balance sender pre.rows - amount.val) pre.rows,
        (pre.supply - amount.val) % R⟩
  | transfer {pre : Ledger} (history : Reachable pre) (sender recipient : Nat) (amount : Word)
      (enough : amount.val ≤ balance sender pre.rows) :
      Reachable ⟨
        let debited := setBalance sender (balance sender pre.rows - amount.val) pre.rows
        setBalance recipient ((balance recipient debited + amount.val) % R) debited, pre.supply⟩

theorem ledger_conservation {state : Ledger} (history : Reachable state) :
    total state.rows = state.supply ∧ state.supply < R := by
  induction history with
  | empty => exact ⟨rfl, by decide⟩
  | @mint pre _ recipient amount checked ih =>
    obtain ⟨sum, _⟩ := ih
    have holder := balanceLE recipient pre.rows
    have fits : balance recipient pre.rows + amount.val < R := by omega
    dsimp
    rw [Nat.mod_eq_of_lt fits, Inv39.mint, sum]
    exact ⟨rfl, checked⟩
  | @burn pre _ sender amount enough ih =>
    obtain ⟨sum, word⟩ := ih
    have fits : pre.supply - amount.val < R := by omega
    dsimp
    rw [Nat.mod_eq_of_lt fits, Inv39.burn _ _ _ enough, sum]
    exact ⟨rfl, fits⟩
  | @transfer pre _ sender recipient amount enough ih =>
    obtain ⟨sum, word⟩ := ih
    let debited := setBalance sender (balance sender pre.rows - amount.val) pre.rows
    have remaining : total debited = pre.supply - amount.val := by
      change total (setBalance sender (balance sender pre.rows - amount.val) pre.rows) = _
      rw [Inv39.burn _ _ _ enough, sum]
    have holder := balanceLE recipient debited
    have debit := balanceLE sender pre.rows
    have fits : balance recipient debited + amount.val < R := by omega
    change total (setBalance recipient ((balance recipient debited + amount.val) % R) debited) = pre.supply ∧ _
    rw [Nat.mod_eq_of_lt fits]
    exact ⟨(movePreserves sender recipient amount.val pre.rows enough).trans sum, word⟩

theorem ledger_pair_fits {state : Ledger} (history : Reachable state)
    {sender recipient : Nat} (distinct : sender ≠ recipient) :
    balance sender state.rows + balance recipient state.rows < R := by
  obtain ⟨sum, word⟩ := ledger_conservation history
  have residual := balanceLE recipient (setBalance sender 0 state.rows)
  rw [balanceSet, ite_eq_right (Ne.symm distinct)] at residual
  have partition := totalSet sender 0 state.rows
  omega

end Inv48.SuccessfulQuote
