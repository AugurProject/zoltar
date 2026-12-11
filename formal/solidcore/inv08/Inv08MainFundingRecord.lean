import Inv08MainFundingScalarEffects
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainFunding
open MainExpiry MainPreview
private theorem pb {α β : Type} (value : α) (next : α → SolI β) : pure value >>= next=next value := rfl

def addedRecord (previous : Record) (amount tm : Nat) : Record :=
  ⟨tm,previous.rate+amount,previous.weight+amount*tm⟩

theorem accumulates (c : Context) (r : Runtime) (previous : Record) (amount tm : Nat)
    (mem : Snapshot r previous) (amountHere : r.lookupLocal? "ethAmount"=some (.word amount))
    (endHere : r.lookupLocal? "end"=some (.word tm)) (endWord : tm<R)
    (rateFit : previous.rate+amount<R) (weightFit : previous.weight+amount*tm<R) :
    Inv40.Reads c r (six (Inv32Shapes.Expr_binary Inv32Shapes.BinaryOp_add
      (Inv03.Bodies.clean (prior 1)) (Inv03.Bodies.wvar "ethAmount"))).value (previous.rate+amount) ∧
    Inv40.Reads c r (six (Inv32Shapes.Expr_binary Inv32Shapes.BinaryOp_add
      (Inv03.Bodies.clean (prior 2)) (MainIntegral.twice (Inv32Shapes.Expr_binary Inv32Shapes.BinaryOp_mul
        (Inv03.Bodies.wvar "ethAmount") (Inv03.Bodies.wvar "end"))))).value (previous.weight+amount*tm) := by
  have amountFit := lt_of_le_of_lt (Nat.le_add_left _ _) rateFit
  have readAmount := ReleaseQuote.readClean (localReads c r "ethAmount" amount amountHere) amountFit
  have readEnd := ReleaseQuote.readClean (localReads c r "end" tm endHere) endWord
  have rp := MainFundingMemory.clean (memoryMember c r previous 1 previous.rate mem (by decide) rfl)
    (lt_of_le_of_lt (Nat.le_add_right _ _) rateFit)
  have wp := MainFundingMemory.clean (memoryMember c r previous 2 previous.weight mem (by decide) rfl)
    (lt_of_le_of_lt (Nat.le_add_right _ _) weightFit)
  have productFit := lt_of_le_of_lt (Nat.le_add_left _ _) weightFit
  have mul := ReleaseQuote.binary readAmount readEnd .mul (by intro h;cases h) (by intro h;cases h)
    (Inv03.Expressions.mulWord c.checked _ _ amountFit endWord productFit)
  have scale := MainClone.double mul productFit
  have rate := MainFundingMemory.add rp readAmount (by change 0<2;decide) rateFit
  have weight := MainFundingMemory.add wp scale (by change 0<7;decide) weightFit
  exact ⟨MainClone.double (MainClone.double (MainClone.double rate rateFit) rateFit) rateFit,
    MainClone.double (MainClone.double (MainClone.double weight weightFit) weightFit) weightFit⟩

private theorem consRead (n : Nat) (c : Context) (r : Runtime) (kind : CastKind) (bits : Nat)
    (expr : Source.Expr) (rest : List Source.Expr) (value : Nat) (values : List Source.Value)
    (read : Expr.evalFuel n c r (.castOp kind bits expr)=pure (.word value,r))
    (tail : Expr.evalTupleListFuel (n+1) c r rest=pure (values,r)) :
    Expr.evalTupleListFuel (n+2) c r (.castOp kind bits expr::rest)=pure (.word value::values,r) := by
  have ref : Expr.memoryRefOrValueFuel (n+1) c r (.castOp kind bits expr)=pure (none,some (.word value),r) := by
    rw [Expr.memoryRefOrValueFuel,read]
    rfl
    all_goals simp
  rw [Expr.evalTupleListFuel,ref]
  simp only [pb,tail]

theorem tupleRhs (c : Context) (r : Runtime) (previous : Record) (amount tm : Nat)
    (mem : Snapshot r previous) (amountHere : r.lookupLocal? "ethAmount"=some (.word amount))
    (endHere : r.lookupLocal? "end"=some (.word tm)) (endFit : tm<2^48)
    (rateFit : previous.rate+amount<R) (weightFit : previous.weight+amount*tm<R) :
    Expr.eval c r (.tuple recordItems.value)=pure (.tuple (addedRecord previous amount tm).words,r) := by
  have endVal := MainClone.castBits (MainClone.castBits (MainExpiry.local48 c r "end" tm endFit endHere)
    48 (by decide) (by decide) endFit) 48 (by decide) (by decide) endFit
  have added := accumulates c r previous amount tm mem amountHere endHere (lt_trans endFit (by decide)) rateFit weightFit
  unfold Expr.eval
  rw [Expr.evalFuel]
  simp only
  have enough : Expr.evalTupleListFuel (Source.Expr.tuple recordItems.value).orderFuel c r recordItems.value=
      pure ((addedRecord previous amount tm).words,r) := by
    apply consRead _ c r _ _ _ _ _ _ (endVal _ (by decide))
    apply consRead _ c r _ _ _ _ _ _ (added.1 _ (by decide))
    apply consRead _ c r _ _ _ _ _ _ (added.2 _ (by decide))
    rfl
  rw [enough]
  rfl

end Inv08.MainFunding
