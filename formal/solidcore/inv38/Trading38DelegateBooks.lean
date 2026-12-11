import Trading38AllowanceMotion
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38.Allowance
open Inv39
/-- One successful current public call advances both represented ledgers. -/
theorem publicDelegateBooks (s post : State) (A : Nat → Prop) (P : Nat → Nat → Prop)
    (b : Balances) (a : Allowances) (src dst caller self value : Nat) (out : List Source.Value)
    (srcFit : src<2^160) (dstFit : dst<2^160) (callerFit : caller<2^160) (valueFit : value<R)
    (srcSeen : A src) (dstSeen : A dst) (pairSeen : P src caller)
    (lpSep : Separation A) (allowSep : AllowanceSeparation P)
    (apart : ∀ owner spender,P owner spender → Separate A owner spender)
    (before : Books A s b) (readback : AllowanceBooks P s a) (auth : AuthorizationHistory a) (fit : total b<R)
    (run : TypeCheck.CheckedContract.callTargetWithContext? 50000 pairModel (.name "transferFrom") (Transfer.callContext caller self) s [.word src,.word dst,.word value]=some (.returned post out)) :
    (a src caller=wordLimit-1 ∨ value≤a src caller) ∧ src≠0 ∧ dst≠0 ∧ value≤balance src b ∧ Books A post (move src dst value b) ∧
      AllowanceBooks P post (Trading38.spend a src caller value) ∧ AuthorizationHistory (Trading38.spend a src caller value) := by
  have atSlot := readback src caller pairSeen
  have oldFit : s.loadSlot (slot src caller)<R := atSlot ▸ auth.fits src caller
  obtain ⟨allowed,sn,dn,enough,books,stored⟩ := actualTransferFrom s post A b src dst caller self value out
    srcFit dstFit callerFit valueFit srcSeen dstSeen oldFit (fun _=>apart src caller pairSeen) lpSep before fit run
  have charged := spentBooks P s a src caller value allowSep pairSeen readback (auth.fits src caller)
  have moved := motionAllowanceBooks P (afterSpend s src caller (a src caller) value) (Trading38.spend a src caller value)
    src dst value sn dn charged (fun o sp seen=>(apart o sp seen).balances src srcSeen |>.symm)
    (fun o sp seen=>(apart o sp seen).balances dst dstSeen |>.symm)
  have finalBooks : AllowanceBooks P post (Trading38.spend a src caller value) := by
    apply AllowanceBooks.ofStorageEq _ moved
    simpa only [atSlot] using stored
  have permitted : a src caller=wordLimit-1 ∨ value≤a src caller := by
    by_cases finite : a src caller<R-1
    · exact .inr (by simpa only [atSlot] using allowed (by simpa only [atSlot] using finite))
    · have bounded : a src caller<R := auth.fits src caller
      left
      change a src caller=R-1
      omega
  exact ⟨permitted,sn,dn,enough,books,finalBooks,.spend auth src caller value permitted⟩
end Trading38.Allowance
