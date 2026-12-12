import Trading38UpdateCall
import Trading38Frames
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38
open Inv39

theorem mintReady (A : Nat → Prop) (s : State) (b : Balances) (dst amount : Nat)
    (sep : Separation A) (seen : A dst) (nonzero : dst≠0) (before : Books A s b) (fits : total b+amount<R) :
    Update.fromBounds s 0 amount ∧ Update.toBounds (afterFrom s 0 amount) dst amount := by
  let mid := s.storeSlot 2 (total b+amount)
  have atMid : Represents A balanceSlot mid b :=
    writeOutsideBalances _ _ _ _ _ _ before.balances (fun a ha=>(sep.counter a ha).symm)
  simp only [Update.fromBounds,Update.toBounds,afterFrom,nonzero,ite_false,ite_true,before.issued]
  change total b+amount<R ∧ mid.loadSlot (balanceSlot dst)+amount<R
  rw [atMid dst seen]
  exact ⟨fits,Nat.lt_of_le_of_lt (Nat.add_le_add_right (balanceLE dst b) amount) fits⟩

theorem burnReady (A : Nat → Prop) (s : State) (b : Balances) (src amount : Nat)
    (sep : Separation A) (seen : A src) (nonzero : src≠0) (before : Books A s b)
    (enough : amount≤balance src b) (fits : total b<R) :
    Update.fromBounds s src amount ∧ Update.toBounds (afterFrom s src amount) 0 amount := by
  have counter : (s.storeSlot (balanceSlot src) (balance src b-amount)).loadSlot 2=total b :=
    (loadUnchanged _ _ _ _ (sep.counter src seen)).trans before.issued
  simp only [Update.fromBounds,Update.toBounds,afterFrom,nonzero,ite_false,ite_true,before.balances src seen]
  rw [counter]
  exact ⟨⟨enough,Nat.lt_of_le_of_lt (balanceLE src b) fits⟩,⟨Nat.le_trans enough (balanceLE src b),fits⟩⟩

theorem transferReady (A : Nat → Prop) (s : State) (b : Balances) (src dst amount : Nat)
    (sep : Separation A) (srcSeen : A src) (dstSeen : A dst) (srcNonzero : src≠0) (dstNonzero : dst≠0)
    (before : Books A s b) (enough : amount≤balance src b) (fits : total b<R) :
    Update.fromBounds s src amount ∧ Update.toBounds (afterFrom s src amount) dst amount := by
  let left := balance src b-amount
  let bal := setBalance src left b
  let mid := s.storeSlot (balanceSlot src) left
  have old := Nat.lt_of_le_of_lt (balanceLE src b) fits
  have midRep : Represents A balanceSlot mid bal :=
    setRepresents _ _ _ _ _ _ srcSeen (Nat.lt_of_le_of_lt (Nat.sub_le _ _) old) sep.accounts before.balances
  have supply : total bal=total b-amount := Inv39.burn src amount b enough
  have bound := balanceLE dst bal
  have amountBound := Nat.le_trans enough (balanceLE src b)
  have fitsTo : balance dst bal+amount<R := by omega
  simp only [Update.fromBounds,Update.toBounds,afterFrom,srcNonzero,dstNonzero,ite_false,before.balances src srcSeen]
  change (_ ∧ _) ∧ mid.loadSlot (balanceSlot dst)+amount<R
  rw [midRep dst dstSeen]
  exact ⟨⟨enough,old⟩,fitsTo⟩
end Trading38
