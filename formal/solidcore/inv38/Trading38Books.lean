import Trading38Locked
import Inv39BalanceSlots
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38
open Inv39

def balanceSlot (account : Nat) := mappingStorageSlot 0 (Shared.norm account)
structure Separation (A : Nat → Prop) : Prop where
  accounts : ∀ a b,A a → A b → Shared.norm (balanceSlot a)=Shared.norm (balanceSlot b) → a=b
  counter : ∀ a,A a → Shared.norm (balanceSlot a)≠Shared.norm 2
structure Books (accounts : Nat → Prop) (s : State) (b : Balances) : Prop where
  balances : Represents accounts balanceSlot s b
  issued : s.loadSlot 2=total b

def afterFrom (s : State) (src amount : Nat) : State :=
  if src=0 then s.storeSlot 2 (s.loadSlot 2+amount)
  else s.storeSlot (balanceSlot src) (s.loadSlot (balanceSlot src)-amount)
def afterTo (s : State) (dst amount : Nat) : State :=
  if dst=0 then s.storeSlot 2 (s.loadSlot 2-amount)
  else s.storeSlot (balanceSlot dst) (s.loadSlot (balanceSlot dst)+amount)

private theorem counterUnchanged (s : State) (a value : Nat)
    (apart : Shared.norm (balanceSlot a)≠Shared.norm 2) :
    (s.storeSlot (balanceSlot a) value).loadSlot 2=s.loadSlot 2 := loadUnchanged _ _ _ _ apart

theorem mintedBooks (accounts : Nat → Prop) (s : State) (b : Balances) (dst amount : Nat)
    (sep : Separation accounts) (seen : accounts dst) (nonzero : dst≠0)
    (before : Books accounts s b) (fits : total b+amount<R) :
    Books accounts (afterTo (afterFrom s 0 amount) dst amount) (mint dst amount b) := by
  let mid := s.storeSlot 2 (total b+amount)
  have atMid : Represents accounts balanceSlot mid b :=
    writeOutsideBalances _ _ _ _ _ _ before.balances (fun a ha=>(sep.counter a ha).symm)
  have fitsPay := Nat.lt_of_le_of_lt (Nat.add_le_add_right (balanceLE dst b) amount) fits
  simp only [afterFrom,afterTo,nonzero,ite_false,ite_true,before.issued]
  change Books accounts (mid.storeSlot (balanceSlot dst) (mid.loadSlot (balanceSlot dst)+amount)) _
  rw [atMid dst seen]
  refine ⟨setRepresents accounts balanceSlot mid b dst _ seen fitsPay sep.accounts atMid,?_⟩
  rw [counterUnchanged _ _ _ (sep.counter dst seen),mint,Inv39.mint]
  exact loadChanged _ _ _ fits

theorem burnedBooks (accounts : Nat → Prop) (s : State) (b : Balances) (src amount : Nat)
    (sep : Separation accounts) (seen : accounts src) (nonzero : src≠0)
    (before : Books accounts s b) (enough : amount≤balance src b) (fits : total b<R) :
    Books accounts (afterTo (afterFrom s src amount) 0 amount) (burn src amount b) := by
  let left := balance src b-amount
  let bal := setBalance src left b
  let mid := s.storeSlot (balanceSlot src) left
  have fitsOld := Nat.lt_of_le_of_lt (balanceLE src b) fits
  have fitsLeft := Nat.lt_of_le_of_lt (Nat.sub_le (balance src b) amount) fitsOld
  have midRep : Represents accounts balanceSlot mid bal :=
    setRepresents _ _ _ _ _ _ seen fitsLeft sep.accounts before.balances
  have counterMid : mid.loadSlot 2=total b := (counterUnchanged _ _ _ (sep.counter src seen)).trans before.issued
  simp only [afterFrom,afterTo,nonzero,ite_false,ite_true,before.balances src seen]
  change Books accounts (mid.storeSlot 2 (mid.loadSlot 2-amount)) _
  rw [counterMid]
  refine ⟨writeOutsideBalances _ _ _ _ _ _ midRep (fun a ha=>(sep.counter a ha).symm),?_⟩
  rw [burn,Inv39.burn src amount _ enough]
  exact loadChanged _ _ _ (Nat.lt_of_le_of_lt (Nat.sub_le _ _) fits)

theorem transferredBooks (accounts : Nat → Prop) (s : State) (b : Balances) (src dst amount : Nat)
    (sep : Separation accounts) (fromSeen : accounts src) (toSeen : accounts dst)
    (fromNonzero : src≠0) (toNonzero : dst≠0) (before : Books accounts s b)
    (enough : amount≤balance src b) (fits : total b<R) :
    Books accounts (afterTo (afterFrom s src amount) dst amount) (move src dst amount b) := by
  let left := balance src b-amount
  let bal := setBalance src left b
  let mid := s.storeSlot (balanceSlot src) left
  have old := Nat.lt_of_le_of_lt (balanceLE src b) fits
  have midRep : Represents accounts balanceSlot mid bal :=
    setRepresents _ _ _ _ _ _ fromSeen (Nat.lt_of_le_of_lt (Nat.sub_le _ _) old) sep.accounts before.balances
  have supply : total bal=total b-amount := Inv39.burn src amount b enough
  have bound := balanceLE dst bal
  have amountBound := Nat.le_trans enough (balanceLE src b)
  have fitsTo : balance dst bal+amount<R := by omega
  simp only [afterFrom,afterTo,fromNonzero,toNonzero,ite_false,before.balances src fromSeen]
  change Books accounts (mid.storeSlot (balanceSlot dst) (mid.loadSlot (balanceSlot dst)+amount)) _
  rw [midRep dst toSeen]
  refine ⟨setRepresents _ _ _ _ _ _ toSeen fitsTo sep.accounts midRep,?_⟩
  rw [movePreserves src dst amount b enough,counterUnchanged _ _ _ (sep.counter dst toSeen)]
  exact (counterUnchanged _ _ _ (sep.counter src fromSeen)).trans before.issued

end Trading38
