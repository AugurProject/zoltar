import Rep039MintNecessity
import Rep039MintMovement
import Inv39ZeroCall
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32FloorStart
namespace Rep039.Mint
open Inv39

theorem goZero (n : Nat) (c : Context) (r : Runtime) (amount : Nat)
    (A : r.lookupLocal? "account"=some (.word 0)) (V : r.lookupLocal? "valueAttoRep"=some (.word amount))
    (fit : amount<R) :
    ∃ next,Stmt.eval (n+15) model.core.table c r go.value=pure (.reverted next (.error "ERC20 mint receiver must not be the zero address")) := by
  let t := model.core.table
  let one := r.pushScope.declareLocal "_ic_arg_0" (.word 0)
  let two := one.declareLocal "_ic_arg_1" (.word amount)
  have a := Inv32Hoist.declEval (n+13) t c r.pushScope "_ic_arg_0" .address (.var "account") 0
    (Inv32Guards.readWord _ _ _ _ _ A) (by rfl)
  have v := Inv32Hoist.declEval (n+13) t c one "_ic_arg_1" .uint256 (Inv03.Bodies.wvar "valueAttoRep").value amount
    (Inv32Guards.clean _ _ _ _ _ fit (Inv32Guards.readWord _ _ _ _ _ V)) (by rfl)
  obtain ⟨done,called⟩ := Motion.zeroCall n c two .mint 0 0 amount "_ic_arg_0" "" "_ic_arg_1" rfl
    (by intro h;cases h) rfl (by decide) fit (Or.inl rfl)
  simp only [Motion.exprs,reduceCtorEq,ite_false] at called
  have failed := Inv32Revert.capture _ t c two done _ [] _ called
  refine ⟨done.popScope,?_⟩
  apply Inv32Revert.blockRevert
  exact (seqStep _ _ _ _ _ _ _ a).trans ((seqStep _ _ _ _ _ _ _ v).trans
    (Inv32Revert.stop _ _ _ _ _ _ [] _ failed))

theorem zeroRejected (s : State) (sender self amount : Nat)
    (senderFit : sender<R) (authorized : s.immutable? "zoltar"=some (.word sender))
    (amountFit : amount<R) (allowed : s.loadSlot circulating.slot+amount≤s.loadSlot theoretical.slot)
    (fit : s.loadSlot theoretical.slot<R) :
    TypeCheck.CheckedContract.callTargetWithContext? 50000 model (.name "mint") (callContext sender self) s
      [.word 0,.word amount]=some (.reverted s (.error "ERC20 mint receiver must not be the zero address")) := by
  let c := callContext sender self
  let r := CheckedWordCall.initial c s
  let inner := (enter r 0 amount).pushScope.pushScope.pushScope
  have guard := guardRun 49988 c inner.pushScope _ amount _ rfl rfl rfl fit allowed rfl
  obtain ⟨done,run⟩ := goZero 49980 c inner.pushScope amount rfl rfl amountFit
  have failing := Inv32Revert.blockRevert 49995 model.core.table c inner done _ _
    ((seqStep _ _ _ _ _ _ _ guard).trans (Inv32Revert.stop _ _ _ _ _ _ [] _ run))
  have wrapped := wrapRejected 49995 model.core.table c r 0 amount amountFit senderFit rfl authorized _ _ failing
  exact dispatchRejected _ _ _ _ _ _ _ wrapped

/-- Initial physical ledgers suffice: source success derives endpoint and cap guards. -/
theorem successfulMint (s post : State) (A : Nat → Prop) (b : Balances) (sender self account amount : Nat)
    (out : List Source.Value) (senderFit : sender<R) (authorized : s.immutable? "zoltar"=some (.word sender))
    (valid : account<2^160) (seen : A account) (amountFit : amount<R) (sep : SlotSeparation A) (book : Books A s b)
    (solvent : total b≤s.loadSlot theoretical.slot) (fit : s.loadSlot theoretical.slot<R)
    (actual : TypeCheck.CheckedContract.callTargetWithContext? 50000 model (.name "mint") (callContext sender self) s
      [.word account,.word amount]=some (.returned post out)) :
    out=[] ∧ Books A post (setBalance account (balance account b+amount) b) ∧
      total b+amount≤s.loadSlot theoretical.slot ∧ post.loadSlot theoretical.slot=s.loadSlot theoretical.slot ∧
      post.loadSlot circulating.slot=s.loadSlot circulating.slot+amount := by
  have issuedFit : s.loadSlot circulating.slot<R := by rw [book.issued];exact lt_of_le_of_lt solvent fit
  have allowed := capGuardNecessary s post sender self account amount out senderFit authorized amountFit issuedFit fit actual
  have nz : account≠0 := by
    intro zero
    subst account
    have failed := zeroRejected s sender self amount senderFit authorized amountFit allowed fit
    rw [actual] at failed
    cases failed
  have allowedBook : total b+amount≤s.loadSlot theoretical.slot := by simpa only [book.issued] using allowed
  obtain ⟨_,run,books,cap,issued⟩ := publicMintBoth s A b sender self account amount senderFit authorized valid nz seen sep book allowedBook fit
  rw [actual] at run
  cases run
  exact ⟨rfl,books,allowedBook,cap,issued⟩

#print axioms successfulMint
end Rep039.Mint
