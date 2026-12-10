import Inv45Model
import Inv08ReleaseQuote
import Inv08GenericReads
import Inv32Compound
import Inv32QuoteExpr
import Inv32Blocks

open SolidCore.Solidity.Source Inv32Division
namespace Inv45.MainTrim

private theorem pb {α β : Type} (a : α) (k : α → SolI β) : pure a >>= k = k a := rfl
private theorem eb {α β : Type} (a : α) (k : α → SolI β) :
    (↑(Except.ok a : Except RevertData α) : SolI α) >>= k = k a := rfl

def clean (e : Expr) := Expr.castOp .uintCleanup 256 e
def test := Expr.binary .eq (clean (clean (.binary .mod (clean (.var "fractionalPart")) (.word 10)))) (.word 0)
def divide : Stmt := .exprStmt (.assignment (some .div) (some (.uint 256)) (.var "fractionalPart") (.word 10))
def down : Stmt := .exprStmt (.incDec .sub true (some (.uint 256)) (.var "width"))
def work : Stmt := .block [divide, down]
def loop : Stmt := .whileLoop test work

def slots (r : Runtime) (w q : Nat) :=
  (r.declareLocal "fractionalPart" (.word q)).declareLocal "width" (.word w)

macro "trim_store" r:term : tactic => `(tactic|
  cases H : ($r).locals <;> simp [slots,Runtime.assignLocal?,Runtime.assignLocalRaw?,Runtime.lookupLocal?,Runtime.declareLocal,Runtime.pushScope,
    LocalEnv.assign?,LocalEnv.lookup?,LocalEnv.declare,Frame.lookup?,Frame.assign?,Value.coerceLike?,H])

private theorem lit (c : Context) (r : Runtime) (v : Nat) (fit : v<R) : Inv40.Reads c r (.word v) v := by
  intro fuel enough
  cases fuel with
  | zero => simp [Expr.orderFuel] at enough
  | succ n => rw [Expr.evalFuel];rw [show normWord v=v from Nat.mod_eq_of_lt fit]

private theorem modWord (c : Bool) (a : Nat) (fit : a<R) :
    BinaryOp.apply c .mod (.word a) (.word 10) = .ok (.word (a%10)) := by
  have word : SolidCore.Solidity.Shared.modWord a 10 = a%10 := by
    simp only [SolidCore.Solidity.Shared.modWord,SolidCore.Solidity.Shared.liftEvmBinary,EvmYul.UInt256.mod]
    change (((a%R)%R)%10)%R = _
    simp [Nat.mod_eq_of_lt fit,Nat.mod_eq_of_lt (lt_trans (Nat.mod_lt a (by decide)) (by decide : 10<R))]
  simp [BinaryOp.apply,BinaryOp.applyWord,BinaryOp.preservesFixedBytesWidth,
    Value.forceAbiLazy,checkedMod,Bind.bind,Except.bind,word,show SolidCore.Solidity.Shared.norm 10=10 by decide]

private theorem testRead (c : Context) (r : Runtime) (q : Nat) (fit : q<R)
    (located : r.lookupLocal? "fractionalPart"=some (.word q)) :
    Inv40.Reads c r test (if q%10=0 then 1 else 0) := by
  have value := Inv08.ReleaseQuote.readClean (Inv08.localReads c r _ _ located) fit
  have raw := Inv08.ReleaseQuote.binary value (lit c r 10 (by decide)) .mod
    (by intro h;cases h) (by intro h;cases h) (modWord c.checked q fit)
  have remFit : q%10<R := lt_trans (Nat.mod_lt q (by decide)) (by decide : 10<R)
  have rem := Inv08.ReleaseQuote.readClean (Inv08.ReleaseQuote.readClean raw remFit) remFit
  exact Inv08.ReleaseQuote.binary rem (lit c r 0 (by decide)) .eq
    (by intro h;cases h) (by intro h;cases h) (Inv32WideGuards.eqWord c.checked _ _ remFit (by decide))

private theorem decrement (n : Nat) (t : FunctionTable) (c : Context) (r dst : Runtime) (w : Nat)
    (located : r.lookupLocal? "width"=some (.word (w+1))) (fit : w+1<R)
    (store : r.assignLocal? "width" (.word w)=some dst) :
    Stmt.eval (n+1) t c r down=pure (.normal dst) := by
  have ns : r.lookupStorageBase? "width"=none := by simp [Runtime.lookupStorageBase?,located]
  have resolve : Expr.resolveLValueFuel 2 c r (.var "width")=pure (.local "width",r) := by
    rw [Expr.resolveLValueFuel,ns,located]
  have read : (ResolvedLValue.local "width").read c r=.ok (.word (w+1)) := by
    simp [ResolvedLValue.read,ResolvedLValue.readRaw,located,Runtime.derefMemoryValue,Bind.bind,Except.bind]
  have wr : (ResolvedLValue.local "width").write c r (.word w)=.ok dst := by
    simp [ResolvedLValue.write,store]
  have op := Inv32QuoteExpr.subWord c.checked (w+1) 1 fit (by decide) (by omega)
  rw [Nat.add_sub_cancel] at op
  have cl : (ValueCleanup.uint 256).apply c.checked (.word w)=.ok (.word w) :=
    Inv32Guards.cleanupWord c.checked w (by omega : w<R)
  have act : (ResolvedLValue.local "width").applyIncDecCleanup c r .sub true (.uint 256)=.ok (.word (w+1),dst) := by
    simp [ResolvedLValue.applyIncDecCleanup,read,wr,Value.oneLike?,op,cl,Bind.bind,Except.bind]
  have expression : Expr.eval c r (.incDec .sub true (some (.uint 256)) (.var "width"))=pure (.word (w+1),dst) := by
    change Expr.evalFuel 3 c r _=_
    rw [Expr.evalFuel,resolve]
    simp only [pb,act]
    rfl
  change Stmt.eval _ _ _ _ (.exprStmt _)=_
  rw [Stmt.eval];dsimp only;rw [expression];rfl

private theorem step (n : Nat) (t : FunctionTable) (c : Context) (r : Runtime) (w q : Nat)
    (Q : q<R) (W : w+1<R) :
    Stmt.eval (n+2) t c (slots r (w+1) q) work=pure (.normal (slots r w (q/10))) := by
  let first := (slots r (w+1) q).pushScope
  let mid := (slots r (w+1) (q/10)).pushScope
  let final := (slots r w (q/10)).pushScope
  have a : Stmt.eval (n+1) t c first divide=pure (.normal mid) := by
    apply Inv32Compound.stmt n t .div c first mid "fractionalPart" q 10 (q/10)
      (Inv32Scalar.literal 10) (by decide) (by dsimp [first];trim_store r) rfl
      (Inv32Eval.divideWords _ _ _ Q (by decide) (by decide))
      (lt_of_le_of_lt (Nat.div_le_self ..) Q) (by dsimp [first,mid];trim_store r)
  have b := decrement n t c mid final w (by dsimp [mid];trim_store r) W (by dsimp [mid,final];trim_store r)
  have list : Stmt.evalList (n+1) t c first [divide,down]=pure (.normal final) := by
    apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ a).trans
    apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ b).trans
    rw [Stmt.evalList]
  change Stmt.eval _ _ _ _ (.block _)=_
  rw [Stmt.eval];dsimp only;rw [list];rfl

/-- Numeric zero stripping, with a structural width bound for the interpreter. -/
def trim : Nat → Nat → Nat × Nat
  | 0, q => (0,q)
  | w+1, q => if q%10=0 then trim w (q/10) else (w+1,q)

theorem run (fuel : Nat) (t : FunctionTable) (c : Context) (r : Runtime) (w q : Nat)
    (positive : 0<q) (fraction : q<10^w) (word : q<R) (width : w<R) :
    Stmt.evalWhile (fuel+w+3) t c (slots r w q) test work =
      pure (.normal (slots r (trim w q).1 (trim w q).2)) := by
  induction w generalizing q with
  | zero => simp at fraction;omega
  | succ w ih =>
      have cond := testRead c (slots r (w+1) q) q word (by trim_store r)
      by_cases last : q%10=0
      · rw [ite_eq_left last] at cond
        have ten : 10≤q := by
          by_contra small
          rw [Nat.mod_eq_of_lt (by omega)] at last
          omega
        have nonzero : 0<q/10 := Nat.div_pos ten (by decide)
        have below : q/10<10^w := by
          apply (Nat.div_lt_iff_lt_mul (by decide : 0<10)).mpr
          simpa [Nat.pow_succ] using fraction
        have next := ih (q/10) nonzero below
          (lt_of_le_of_lt (Nat.div_le_self ..) word) (by omega)
        have body := step (fuel+w+1) t c r w q word width
        have ev : Expr.eval c (slots r (w+1) q) test=pure (.word 1,slots r (w+1) q) :=
          cond _ (by decide)
        rw [show fuel+(w+1)+3=(fuel+w+3)+1 by omega,Stmt.evalWhile,ev]
        change (do match ← Stmt.eval (fuel+w+3) t c (slots r (w+1) q) work with
          | .normal z | .continued z => Stmt.evalWhile (fuel+w+3) t c z test work
          | .broke z => pure (.normal z)
          | result => pure result)=_
        rw [body,pb]
        simpa [trim,last] using next
      · rw [ite_eq_right last] at cond
        have ev : Expr.eval c (slots r (w+1) q) test=pure (.word 0,slots r (w+1) q) :=
          cond _ (by decide)
        rw [show fuel+(w+1)+3=(fuel+w+3)+1 by omega,Stmt.evalWhile,ev]
        change (pure (Result.normal (slots r (w+1) q)) : SolI Result)=_
        simp [trim,last]

theorem normalized (w q : Nat) (positive : 0<q) (fraction : q<10^w) :
    let result := trim w q
    result.1 ≤ w ∧ 0<result.2 ∧ result.2<10^result.1 ∧ result.2%10≠0 ∧
      q=result.2*10^(w-result.1) := by
  induction w generalizing q with
  | zero => simp at fraction;omega
  | succ w ih =>
      by_cases last : q%10=0
      · have ten : 10≤q := by
          by_contra small
          rw [Nat.mod_eq_of_lt (by omega)] at last
          omega
        have nonzero : 0<q/10 := Nat.div_pos ten (by decide)
        have below : q/10<10^w := by
          apply (Nat.div_lt_iff_lt_mul (by decide : 0<10)).mpr
          simpa [Nat.pow_succ] using fraction
        obtain ⟨le,pos,fit,nonzeroLast,restore⟩ := ih (q/10) nonzero below
        change (trim (w+1) q).1≤w+1 ∧ _
        simp only [trim,ite_eq_left last]
        refine ⟨by omega,pos,fit,nonzeroLast,?_⟩
        rw [show w+1-(trim w (q/10)).1=(w-(trim w (q/10)).1)+1 by omega,Nat.pow_succ]
        calc q = (q/10)*10 := by have := Nat.mod_add_div q 10;omega
             _ = ((trim w (q/10)).2*10^(w-(trim w (q/10)).1))*10 := congrArg (·*10) restore
             _ = _ := Nat.mul_assoc _ _ _
      · simp only [trim,ite_eq_right last,Nat.sub_self,Nat.pow_zero,Nat.mul_one]
        exact ⟨le_refl _,positive,fraction,last,True.intro⟩

theorem examples : trim 18 12000000000000000=(3,12) ∧ trim 18 12345=(18,12345) ∧
    trim 18 100000000000000000=(1,1) := by decide

end Inv45.MainTrim
