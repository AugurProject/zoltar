import Inv08MainStorage
import Inv08ReleaseQuote
open SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainExpiry
open Expiry
private theorem bindOk {α β : Type} (v : α) (f : α → SolI β) : (pure v >>= f)=f v := rfl

theorem cleanValue (checked : Bool) (v : Nat) (fit : v<2^48) :
    uintCleanup? checked 48 (.word v) = .ok (.word v) := by
  have hw : v<R := lt_trans fit (by decide)
  norm_num at fit
  simp [uintCleanup?,uintCast?,Value.forceAbiLazy,Value.asStorageWord?,show SolidCore.Solidity.Shared.norm v=v from Nat.mod_eq_of_lt hw,
    Nat.not_le_of_gt fit,Nat.mod_eq_of_lt fit,Bind.bind,Except.bind]
theorem cleaned {c : Context} {r : Runtime} {e : Expr} {a : Nat} (read : Inv40.Reads c r e a) (fit : a<2^48) :
    Inv40.Reads c r (.castOp .uintCleanup 48 e) a := by
  intro fuel enough
  change e.orderFuel+1 ≤ fuel at enough
  cases fuel with
  | zero => omega
  | succ n =>
    rw [Expr.evalFuel,read _ (by omega)]
    simp only [bindOk,cleanValue _ _ fit]
    rfl
theorem local48 (c : Context) (r : Runtime) (name : String) (v : Nat) (fit : v<2^48)
    (look : r.lookupLocal? name=some (.word v)) : Inv40.Reads c r (w48 name).value v := by
  apply cleaned _ fit
  intro fuel enough
  cases fuel with
  | zero => change 1≤0 at enough; omega
  | succ n => exact Inv32Guards.readWord _ _ _ _ _ look

theorem ltEval (c : Context) (r : Runtime) (lo hi : Nat) (lf : lo<2^48) (hf : hi<2^48)
    (L : r.lookupLocal? "low"=some (.word lo)) (H : r.lookupLocal? "high"=some (.word hi)) :
    guard.value.eval c r = pure (.word (if lo<hi then 1 else 0),r) :=
  ReleaseQuote.binary (local48 _ _ _ _ lf L) (local48 _ _ _ _ hf H) .lt (by intro h; cases h) (by intro h; cases h)
    (Inv32QuoteExpr.lt _ _ _ (lt_trans lf (by decide)) (lt_trans hf (by decide))) _ (Nat.le_succ _)

theorem leEval (c : Context) (r : Runtime) (left right : String) (a b : Nat) (af : a<2^48) (bf : b<2^48)
    (L : r.lookupLocal? left=some (.word a)) (H : r.lookupLocal? right=some (.word b)) :
    (Expr.binary .le (w48 left).value (w48 right).value).eval c r = pure (.word (boolWord (decide (a≤b))),r) := by
  have op : BinaryOp.apply c.checked .le (.word a) (.word b) = .ok (.word (if a≤b then 1 else 0)) :=
    Inv32WideGuards.leWord _ _ (lt_trans af (by decide)) (lt_trans bf (by decide))
  simpa [boolWord] using! ReleaseQuote.binary (local48 _ _ _ _ af L) (local48 _ _ _ _ bf H) .le
    (by intro h; cases h) (by intro h; cases h) op _ (Nat.le_succ _)
def EndTable (c : Context) (state : State) (base : Nat) (ends : Nat → Nat) (last : Nat) :=
  ∀ (r : Runtime) (id : Nat), r.state=state → id≤last →
    r.loadStorageBasePath c (.slot base scheduleLayout) [.word 5,.word id,.word 0]=.ok (.word (ends id))

theorem records (c : Context) (state : State) (base last : Nat) (domain : last<2^48) :
    EndTable c state base (endAt state base) last := by
  intro r id same bound
  rw [←same]
  exact loadEnd c r base id (lt_trans (lt_of_le_of_lt bound domain) (by decide))

theorem readMember (c : Context) (r : Runtime) (base i value : Nat) (I : i<R)
    (pointer : r.lookupLocal? "schedule"=some (scheduleRef base))
    (load : r.loadStorageBasePath c (.slot base scheduleLayout) [.word i]=.ok (.word value)) :
    Inv40.Reads c r (memberP i).value value := by
  have baseLookup : r.lookupStorageBase? "schedule"=some (.slot base scheduleLayout) := by
    simp [Runtime.lookupStorageBase?,pointer,scheduleRef]
  intro fuel enough
  change 3≤fuel at enough
  obtain ⟨n,rfl⟩ := Nat.exists_eq_add_of_le enough
  rw [Nat.add_comm]
  change Expr.evalFuel (n+3) c r (.index (.var "schedule") (.word i))=_
  rw [Expr.evalFuel]
  simp only [Expr.hasStorageRoot,Expr.hasStorageRefRoot,baseLookup,Option.isSome_some,Bool.false_eq_true,ite_false,ite_true]
  rw [Expr.resolveLValueFuel,Expr.resolveLValueFuel,baseLookup]
  simp only [bindOk]
  rw [Expr.evalFuel,show normWord i=i from Nat.mod_eq_of_lt I]
  change (do let v ← liftM ((ResolvedLValue.storageSlotPath base scheduleLayout [.word i]).read c r)
             pure (v,r) : SolI (Value × Runtime))=_
  simp only [ResolvedLValue.read,ResolvedLValue.readRaw,load,Bind.bind,Except.bind]
  rfl

theorem readEnd (c : Context) (r : Runtime) (base : Nat) (name : String) (id value : Nat)
    (pointer : r.lookupLocal? "schedule"=some (scheduleRef base))
    (localId : r.lookupLocal? name=some (.word id))
    (load : r.loadStorageBasePath c (.slot base scheduleLayout) [.word 5,.word id,.word 0]=.ok (.word value)) :
    Inv40.Reads c r (endField name).value value := by
  have baseLookup : r.lookupStorageBase? "schedule"=some (.slot base scheduleLayout) := by
    simp [Runtime.lookupStorageBase?,pointer,scheduleRef]
  intro fuel enough
  change 7≤fuel at enough
  obtain ⟨n,rfl⟩ := Nat.exists_eq_add_of_le enough
  rw [Nat.add_comm]
  change Expr.evalFuel (n+7) c r (.index (.index (.index (.var "schedule") (.word 5)) (.var name)) (.word 0))=_
  rw [Expr.evalFuel]
  simp only [Expr.hasStorageRoot,Expr.hasStorageRefRoot,baseLookup,Option.isSome_some,Bool.false_eq_true,ite_false,ite_true]
  rw [Expr.resolveLValueFuel,Expr.resolveLValueFuel,Expr.resolveLValueFuel,Expr.resolveLValueFuel,baseLookup]
  simp only [bindOk]
  rw [Expr.evalFuel]
  simp only [bindOk]
  rw [Inv32Guards.readWord _ _ _ _ _ localId]
  simp only [bindOk]
  rw [Expr.evalFuel]
  simp only [bindOk]
  change (do let v ← liftM ((ResolvedLValue.storageSlotPath base scheduleLayout [.word 5,.word id,.word 0]).read c r)
             pure (v,r) : SolI (Value × Runtime))=_
  simp only [ResolvedLValue.read,ResolvedLValue.readRaw,load,Bind.bind,Except.bind]
  rfl
  intros;rename_i impossible;cases impossible

theorem latestRead (c : Context) (r : Runtime) (base value : Nat)
    (pointer : r.lookupLocal? "schedule"=some (scheduleRef base))
    (stored : latestAt r.state base=value) (fit : value<2^48) :
    Inv40.Reads c r (Expiry.clean48 (memberP 1)).value value := by
  subst value
  exact cleaned (readMember c r base 1 _ (by decide) pointer (loadLatest c r base)) fit

theorem settledRead (c : Context) (r : Runtime) (base value : Nat)
    (pointer : r.lookupLocal? "schedule"=some (scheduleRef base))
    (stored : settledAt r.state base=value) (fit : value<2^48) :
    Inv40.Reads c r (Expiry.clean48 (memberP 2)).value value := by
  subst value
  exact cleaned (readMember c r base 2 _ (by decide) pointer (loadSettled c r base)) fit

#print axioms readMember
#print axioms readEnd
end Inv08.MainExpiry
