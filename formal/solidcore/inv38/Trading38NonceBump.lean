import Trading38NonceMapping
import Trading38AuthSeq
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38.Auth
open Inv39
private theorem ib {α β : Type} (value : α) (next : α → SolI β) :
    EvmCompiler.Simulation.Interaction.bind (pure value) next=next value := rfl
theorem resolveNonce (c : Context) (r : Runtime) (name : String) (account fuel : Nat)
    (localValue : r.lookupLocal? name=some (.word account)) :
    Expr.resolveLValueFuel (fuel+2) c r (.storageIndex "nonces" (.var name))=
      pure (.storageIndex "nonces" (.word account),r) := by
  simp only [Expr.resolveLValueFuel,Inv32Guards.readWord _ _ _ _ _ localValue,Bind.bind,ib]

def nonceL (owner : Nat) : ResolvedLValue := .storageIndex "nonces" (.word owner)
def bump := Source.Expr.incDec .add true (some (.uint 256)) (.storageIndex "nonces" (.var "owner"))
def bumpStmt := Stmt.varDecl .uint256 "nonce" (some bump)
theorem nonceWrite (c : Context) (r : Runtime) (o v : Nat) (layout : NonceLayout c) :
    (nonceL o).write c r (.word v)=.ok {r with state:=r.state.storeSlot (nonceSlot o) (Shared.norm v)} := by
  simp only [nonceL,ResolvedLValue.write,writeNonce c r o v layout]
theorem nonceRead (c : Context) (r : Runtime) (o : Nat) (layout : NonceLayout c) :
    (nonceL o).read c r=.ok (.word (r.state.loadSlot (nonceSlot o))) := by
  simp [nonceL,ResolvedLValue.read,ResolvedLValue.readRaw,readNonce c r o layout,Bind.bind,Except.bind,Runtime.derefMemoryValue]
theorem bumpWrites (c : Context) (r : Runtime) (o : Nat) (output : Source.Value × Runtime)
    (layout : NonceLayout c)
    (ran : (nonceL o).applyIncDecCleanup c r .add true (.uint 256)=.ok output) :
    ∃ v, output=(.word (r.state.loadSlot (nonceSlot o)),{r with state:=r.state.storeSlot (nonceSlot o) v}) := by
  unfold ResolvedLValue.applyIncDecCleanup at ran
  simp only [nonceRead c r o layout,Bind.bind,Except.bind,Value.oneLike?] at ran
  cases added:BinaryOp.apply c.checked .add (.word (r.state.loadSlot (nonceSlot o))) (.word 1) with
  | error err=>simp [added] at ran
  | ok x=>
    simp only [added] at ran
    cases clean:ValueCleanup.apply c.checked (.uint 256) x with
    | error err=>simp [clean] at ran
    | ok y=>
      obtain ⟨v,rfl⟩ := Frame.cleanupWord _ _ _ _ clean
      simp only [clean,nonceWrite c r o v layout,ite_true] at ran; cases ran; exact ⟨_,rfl⟩

theorem bumpDecl (n o : Nat) (c : Context) (r : Runtime) (t : FunctionTable)
    (O : r.lookupLocal? "owner"=some (.word o)) (layout : NonceLayout c) :
    Fold.Ensures (Stmt.eval (n+1) t c r bumpStmt) (normal fun q=>∃ v, q=({r with state:=r.state.storeSlot (nonceSlot o) v} : Runtime).declareLocal "nonce" (.word (r.state.loadSlot (nonceSlot o)))) := by
  let P := normal fun q=>∃ v,q=({r with state:=r.state.storeSlot (nonceSlot o) v} : Runtime).declareLocal "nonce" (.word (r.state.loadSlot (nonceSlot o)))
  have rhs : bump.eval c r=(liftM ((nonceL o).applyIncDecCleanup c r .add true (.uint 256)) : SolI (Source.Value × Runtime)) := by
    change Expr.evalFuel (3+1) c r (.incDec .add true (some (.uint 256)) (.storageIndex "nonces" (.var "owner")))=_
    rw [Expr.evalFuel,resolveNonce c r "owner" o 1 O]; rfl
  unfold bumpStmt; rw [Stmt.eval]; dsimp only; rw [rhs]
  cases ran:(nonceL o).applyIncDecCleanup c r .add true (.uint 256) with
  | error err=>exact Fold.pureValue (Result.reverted r err) P trivial
  | ok pair=>
    obtain ⟨v,rfl⟩ := bumpWrites _ _ _ _ layout ran
    exact Fold.pureValue (Result.normal _) P ⟨v,rfl⟩
end Trading38.Auth
