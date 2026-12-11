import Trading38Frames
import Trading38Calls
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38
open Inv39

/-- One separation premise for the finite account and foreign-write footprints of the whole trace. -/
structure Footprint (A : Nat → Prop) (foreign : List Nat) : Prop extends Separation A where
  foreignBalances : ∀ slot,slot∈foreign → ∀ a,A a → Shared.norm slot≠Shared.norm (balanceSlot a)
  foreignCounter : ∀ slot,slot∈foreign → Shared.norm slot≠Shared.norm 2

/-- Concrete LP primitive writes. Positive lock debits are not excluded here: the ordinary
    caller/authorization proof is supplied separately by Calls. -/
inductive StorageRun (A : Nat → Prop) (foreign : List Nat) : State → Balances → State → Balances → Prop where
  | refl (s : State) (b : Balances) : StorageRun A foreign s b s b
  | mint {start s : State} {initial b : Balances} (h : StorageRun A foreign start initial s b)
      (dst amount : Nat) (seen : A dst) (nonzero : dst≠0) (fits : total b+amount<R) :
      StorageRun A foreign start initial (afterTo (afterFrom s 0 amount) dst amount) (Trading38.mint dst amount b)
  | transfer {start s : State} {initial b : Balances} (h : StorageRun A foreign start initial s b)
      (src dst amount : Nat) (srcSeen : A src) (dstSeen : A dst) (srcNonzero : src≠0) (dstNonzero : dst≠0)
      (enough : amount≤balance src b) :
      StorageRun A foreign start initial (afterTo (afterFrom s src amount) dst amount) (move src dst amount b)
  | burn {start s : State} {initial b : Balances} (h : StorageRun A foreign start initial s b)
      (src amount : Nat) (seen : A src) (nonzero : src≠0) (enough : amount≤balance src b) :
      StorageRun A foreign start initial (afterTo (afterFrom s src amount) 0 amount) (Trading38.burn src amount b)
  | frame {start s : State} {initial b : Balances} (h : StorageRun A foreign start initial s b)
      (slot value : Nat) (seen : slot∈foreign) : StorageRun A foreign start initial (s.storeSlot slot value) b

theorem StorageRun.preserves {A : Nat → Prop} {foreign : List Nat} {start post : State} {initial b : Balances}
    (run : StorageRun A foreign start initial post b) (sep : Footprint A foreign)
    (before : Books A start initial) (initialFits : total initial<R) : Books A post b ∧ total b<R := by
  induction run with
  | refl => exact ⟨before,initialFits⟩
  | mint h dst amount seen nonzero fits ih =>
    have current := ih before initialFits
    refine ⟨mintedBooks _ _ _ dst amount sep.toSeparation seen nonzero current.1 fits,?_⟩
    simpa [Trading38.mint,Inv39.mint] using fits
  | transfer h src dst amount srcSeen dstSeen srcNonzero dstNonzero enough ih =>
    have current := ih before initialFits
    refine ⟨transferredBooks _ _ _ src dst amount sep.toSeparation srcSeen dstSeen srcNonzero dstNonzero current.1 enough current.2,?_⟩
    rw [movePreserves src dst amount _ enough]
    exact current.2
  | burn h src amount seen nonzero enough ih =>
    have current := ih before initialFits
    refine ⟨burnedBooks _ _ _ src amount sep.toSeparation seen nonzero current.1 enough current.2,?_⟩
    rw [Trading38.burn,Inv39.burn src amount _ enough]
    exact Nat.lt_of_le_of_lt (Nat.sub_le _ _) current.2
  | frame h slot value seen ih =>
    have current := ih before initialFits
    exact ⟨current.1.outside slot value (sep.foreignBalances slot seen) (sep.foreignCounter slot seen),current.2⟩

/-- Physical readback from a represented initialized history. Calls supplies the separately
    derived ordinary authorization history; this does not assert a generated public-API lift. -/
theorem physicalPermanent (accounts foreign : List Nat) (start post : State) (recipient scale : Nat)
    (b : Balances) (a : Allowances) (sep : Footprint (fun x=>x∈accounts) foreign)
    (lockSeen : lock∈accounts) (represented : Books (fun x=>x∈accounts) start (initialized recipient scale))
    (enough : minimum<scale) (fits : scale<R)
    (run : StorageRun (fun x=>x∈accounts) foreign start (initialized recipient scale) post b)
    (calls : Calls recipient scale b a) :
    minimum≤post.loadSlot (balanceSlot lock) ∧ minimum≤post.loadSlot 2 ∧ post.loadSlot 2≠0 := by
  have initial := initialization recipient scale enough
  have books := (run.preserves sep represented (initial.1.symm ▸ fits)).1
  have locked := permanentlyLocked recipient scale enough fits b a calls
  rw [books.balances lock lockSeen,books.issued]
  exact ⟨locked.1,locked.2.1,locked.2.2.2⟩

#print axioms StorageRun.preserves
#print axioms physicalPermanent
end Trading38
