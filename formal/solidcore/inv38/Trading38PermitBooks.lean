import Trading38AllowanceBooks
import Trading38PublicPermit
import Trading38DelegatedBooks
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38.Auth
open Inv39
/-- The nonce is foreign only to the LP and allowance keys admitted by this proof. -/
structure NonceSeparation (A : Nat → Prop) (P : Nat → Nat → Prop) (owner : Nat) : Prop where
  balances : ∀ x,A x → Shared.norm (nonceSlot owner)≠Shared.norm (balanceSlot x)
  issued : Shared.norm (nonceSlot owner)≠Shared.norm 2
  allowances : ∀ x y,P x y → Shared.norm (nonceSlot owner)≠Shared.norm (Trading38.Allowance.slot x y)

theorem permitBooks (A : Nat → Prop) (P : Nat → Nat → Prop) (s post : State) (b : Balances)
    (a : Allowances) (owner spender value : Nat) (fit : value<R)
    (lp : Books A s b) (readback : Trading38.Allowance.AllowanceBooks P s a)
    (sep : Trading38.Allowance.AllowanceSeparation P) (seen : P owner spender)
    (nonceSep : NonceSeparation A P owner) (pairSep : Trading38.Allowance.Separate A owner spender)
    (effects : permittedSlots s owner spender value post) :
    Books A post b ∧ Trading38.Allowance.AllowanceBooks P post (Trading38.approve a owner spender value) := by
  obtain ⟨nv,equalReads⟩ := effects
  let mid := s.storeSlot (nonceSlot owner) nv
  have lpMid : Books A mid b := lp.outside _ _ nonceSep.balances nonceSep.issued
  have readMid : Trading38.Allowance.AllowanceBooks P mid a := by
    intro x y admitted
    exact (loadUnchanged _ _ _ _ (nonceSep.allowances x y admitted)).trans (readback x y admitted)
  let final := mid.storeSlot (Trading38.Allowance.slot owner spender) value
  have lpFinal : Books A final b := lpMid.outside _ _ pairSep.balances pairSep.issued
  have readFinal := Trading38.Allowance.replacedBooks P mid a owner spender value sep seen readMid fit
  refine ⟨⟨?_,?_⟩,?_⟩
  · intro x admitted
    exact (equalReads (balanceSlot x)).trans (lpFinal.balances x admitted)
  · exact (equalReads 2).trans lpFinal.issued
  · intro x y admitted
    exact (equalReads (Trading38.Allowance.slot x y)).trans (readFinal x y admitted)
/-- A successful complete current permit updates authorization without touching the LP ledger. -/
theorem actualPermitBooks (c : Context) (s post : State) (A : Nat → Prop) (P : Nat → Nat → Prop)
    (b : Balances) (a : Allowances) (owner spender value deadline vv rr ss : Nat) (out : List Source.Value)
    (ow : owner<2^160) (sw : spender<2^160) (vf : value<R) (df : deadline<R) (byte : vv<256)
    (wf : StorageMap.WF s.storage) (tf : StorageMap.WF s.transient) (noValue : c.value=0)
    (fields : c.storageFields=pairModel.core.context.storageFields) (events : c.eventDecls=pairModel.core.context.eventDecls)
    (lp : Books A s b) (readback : Trading38.Allowance.AllowanceBooks P s a) (auth : AuthorizationHistory a)
    (ordinary : owner≠lock) (sep : Trading38.Allowance.AllowanceSeparation P) (seen : P owner spender)
    (nonceSep : NonceSeparation A P owner) (pairSep : Trading38.Allowance.Separate A owner spender)
    (run : TypeCheck.CheckedContract.callTargetWithContext? 50000 pairModel (.name "permit") c s
      (permitArgs owner spender value deadline vv rr ss)=some (.returned post out)) :
    Books A post b ∧ Trading38.Allowance.AllowanceBooks P post (Trading38.approve a owner spender value) ∧
      AuthorizationHistory (Trading38.approve a owner spender value) := by
  have effects := actualPermit c s post owner spender value deadline vv rr ss out ow sw vf df byte wf tf noValue fields events run
  obtain ⟨afterLP,afterAllowance⟩ := permitBooks A P s post b a owner spender value vf lp readback sep seen nonceSep pairSep effects
  exact ⟨afterLP,afterAllowance,.approve auth owner spender value ordinary vf⟩
end Trading38.Auth
