import Trading38AllowanceMotion
import Trading38ContextDelegateSuccess
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38.Allowance
open Inv39
/-- One successful current public call advances both represented ledgers. -/
theorem publicDelegateBooksAt (c : Context) (ctx : PublicContext c) (s post : State) (A : Nat → Prop) (P : Nat → Nat → Prop)
    (b : Balances) (a : Allowances) (src dst value : Nat) (out : List Source.Value)
    (srcFit : src<2^160) (dstFit : dst<2^160) (callerFit : c.sender<2^160) (valueFit : value<R)
    (srcSeen : A src) (dstSeen : A dst) (pairSeen : P src c.sender)
    (lpSep : Separation A) (allowSep : AllowanceSeparation P)
    (apart : ∀ owner spender,P owner spender → Separate A owner spender)
    (before : Books A s b) (readback : AllowanceBooks P s a) (auth : AuthorizationHistory a) (fit : total b<R)
    (run : TypeCheck.CheckedContract.callTargetWithContext? 50000 pairModel (.name "transferFrom") c s [.word src,.word dst,.word value]=some (.returned post out)) :
    (a src c.sender=wordLimit-1 ∨ value≤a src c.sender) ∧ src≠0 ∧ dst≠0 ∧ value≤balance src b ∧ Books A post (move src dst value b) ∧
      AllowanceBooks P post (Trading38.spend a src c.sender value) ∧ AuthorizationHistory (Trading38.spend a src c.sender value) := by
  have atSlot := readback src c.sender pairSeen
  have oldFit : s.loadSlot (slot src c.sender)<R := atSlot ▸ auth.fits src c.sender
  obtain ⟨allowed,sn,dn,enough,books,stored⟩ := actualTransferFromAt c ctx s post A b src dst value out
    srcFit dstFit callerFit valueFit srcSeen dstSeen oldFit (fun _=>apart src c.sender pairSeen) lpSep before fit run
  have charged := spentBooks P s a src c.sender value allowSep pairSeen readback (auth.fits src c.sender)
  have moved := motionAllowanceBooks P (afterSpend s src c.sender (a src c.sender) value) (Trading38.spend a src c.sender value)
    src dst value sn dn charged (fun o sp seen=>(apart o sp seen).balances src srcSeen |>.symm)
    (fun o sp seen=>(apart o sp seen).balances dst dstSeen |>.symm)
  have finalBooks : AllowanceBooks P post (Trading38.spend a src c.sender value) := by
    apply AllowanceBooks.ofStorageEq _ moved
    simpa only [atSlot] using stored
  have permitted : a src c.sender=wordLimit-1 ∨ value≤a src c.sender := by
    by_cases finite : a src c.sender<R-1
    · exact .inr (by simpa only [atSlot] using allowed (by simpa only [atSlot] using finite))
    · have bounded : a src c.sender<R := auth.fits src c.sender
      left
      change a src c.sender=R-1
      omega
  exact ⟨permitted,sn,dn,enough,books,finalBooks,.spend auth src c.sender value permitted⟩
end Trading38.Allowance
