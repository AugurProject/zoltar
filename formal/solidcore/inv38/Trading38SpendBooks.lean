import Trading38SpendCall
import Trading38AllowanceBooks
import Trading38AuthorizationFits
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38.Allowance
open Inv39
/-- Finite readback for both the maximum-allowance no-write path and the finite debit. -/
theorem spentBooks (P : Nat → Nat → Prop) (s : State) (a : Allowances) (owner spender value : Nat)
    (sep : AllowanceSeparation P) (seen : P owner spender) (before : AllowanceBooks P s a)
    (fit : a owner spender<R) :
    AllowanceBooks P (afterSpend s owner spender (a owner spender) value) (Trading38.spend a owner spender value) := by
  change AllowanceBooks P (afterSpend s owner spender (a owner spender) value)
    (if a owner spender=R-1 then a else Trading38.approve a owner spender (a owner spender-value))
  by_cases finite : a owner spender<R-1
  · have notMax : a owner spender≠R-1 := Nat.ne_of_lt finite
    rw [afterSpend,ite_eq_left finite,ite_eq_right notMax]
    exact replacedBooks P s a owner spender (a owner spender-value) sep seen before (Nat.lt_of_le_of_lt (Nat.sub_le _ _) fit)
  · have maximum : a owner spender=R-1 := by omega
    rw [afterSpend,ite_eq_right finite,ite_eq_left maximum]
    exact before

/-- The actual current internal spend derives its allowance readback from one initial readback. -/
theorem actualSpend (P : Nat → Nat → Prop) (n : Nat) (c : Context) (r : Runtime) (a : Allowances)
    (owner spender value : Nat) (x y z : String)
    (O : r.lookupLocal? x=some (.word owner)) (S : r.lookupLocal? y=some (.word spender)) (V : r.lookupLocal? z=some (.word value))
    (ownerFit : owner<2^160) (spenderFit : spender<2^160) (valueFit : value<R)
    (ownerNonzero : a owner spender<R-1 → owner≠0) (spenderNonzero : a owner spender<R-1 → spender≠0)
    (enough : a owner spender<R-1 → value≤a owner spender) (auth : AuthorizationHistory a)
    (sep : AllowanceSeparation P) (seen : P owner spender) (before : AllowanceBooks P r.state a)
    (fields : c.storageFields=pairModel.core.context.storageFields) (events : c.eventDecls=pairModel.core.context.eventDecls) :
    ∃ next,Stmt.eval (n+15) pairModel.core.table c r (.internalCall [] spendKey [.var x,.var y,.var z])=pure (.normal next) ∧
      next.locals=r.locals ∧ AllowanceBooks P next.state (Trading38.spend a owner spender value) := by
  have fit : a owner spender<R := auth.fits owner spender
  obtain ⟨next,called,locals,stored⟩ := spendCall n c r owner spender (a owner spender) value x y z O S V
    (before owner spender seen) fit enough ownerFit spenderFit ownerNonzero spenderNonzero valueFit fields events
  exact ⟨next,called,locals,AllowanceBooks.ofStorageEq stored (spentBooks P r.state a owner spender value sep seen before fit)⟩
end Trading38.Allowance
