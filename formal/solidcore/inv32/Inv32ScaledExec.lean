import Inv32MainBodies
import Inv32CompareCall
import Inv32MainArith
/-! Execution of main's `_scaledProduct(a, b, factor)` body in the generated model: it returns
the three words of `Inv32MainArith.scaled`. -/
open SolidCore.Solidity.Source Inv32Division Inv32FloorStart Inv32Actions Inv32Scalar Inv32QuoteExpr
  Inv32CompareValues Inv32FloorFastPath
namespace Inv32ScaledExec

def ss := match Inv32MainBodies.Scaled.body with | .block [_,_,_,_,_,_,.block s] => s | _ => []

inductive Part | prod | low
def high : Part → String | .prod => "productHigh" | .low => "carry"
def low : Part → String | .prod => "productLow" | .low => "bottom"
def xName : Part → String | .prod => "a" | .low => "productLow"
def yName : Part → String | .prod => "b" | .low => "factor"
def core (x y h l : String) : List Stmt := [temp av x,temp bv' y,.varDecl .uint256 hi none,.varDecl .uint256 lo none,
  .captureReturn [hi,lo] (.internalCall [hi,lo] Inv32Bodies.Mul512.key [.var av,.var bv']),
  .assign (.var h) (.var hi),.assign (.var l) (.var lo)]
def steps (p : Part) : List Stmt :=
  .varDecl .uint256 (high p) none :: .varDecl .uint256 (low p) none :: core (xName p) (yName p) (high p) (low p)
def sumDecl := Stmt.varDecl .uint256 "sum" (some (add "high" "carry").core)
def bump := Stmt.exprStmt (.incDec .add true (some (.uint 256)) (.var "top"))
def wrap := Stmt.ifElse (smaller "sum" "high").core bump .skip
def ret := Stmt.returnValues [(w "top").core,(w "sum").core,(w "bottom").core]
def last := core "productHigh" "factor" "top" "high"
theorem shape : ss = steps .prod ++ steps .low ++ [.block last,.unchecked (.block [sumDecl,wrap,ret])] := by rfl
theorem outer : Inv32MainBodies.Scaled.body = .block [cleanParam "a",cleanParam "b",cleanParam "factor",
    .skip,.skip,.skip,.block ss] := by rfl

def slots (p : Part) (x y highV lowV highT lowT : Nat) : Frame :=
  [(lo,.word lowT),(hi,.word highT),(bv',.word y),(av,.word x),(low p,.word lowV),(high p,.word highV)]
def products (p : Part) (x y : Nat) := slots p x y (x*y/R) (x*y%R) (x*y/R) (x*y%R)
set_option maxRecDepth 12000
macro "store_scaled" : tactic => `(tactic|
  simp [slots,high,low,xName,yName,hi,lo,av,bv',Runtime.withFrame,Runtime.pushScope,Runtime.assignNamedValuesRef?,
    Runtime.assignLocalRefAware?,Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.declareLocal,LocalEnv.declare,
    LocalEnv.lookup?,LocalEnv.assign?,Frame.lookup?,Frame.assign?,Value.coerceLike?])
theorem pair (n : Nat) (c : Context) (r : Runtime) (frame : Frame) (p : Part) (x y : Nat)
    (hx : x<R) (hy : y<R) (X : (r.withFrame frame).lookupLocal? (xName p) = some (.word x))
    (Y : (r.withFrame frame).lookupLocal? (yName p) = some (.word y)) (tail : List Stmt) (enough : 6≤n) :
    Stmt.evalList (n+2) Inv32Dispatch.model.core.table c (r.withFrame frame) (steps p ++ tail) =
    Stmt.evalList (n+2) Inv32Dispatch.model.core.table c (r.withFrame (products p x y ++ frame)) tail := by
  let t := Inv32Dispatch.model.core.table
  let r0 := r.withFrame frame
  let r1 := r0.declareLocal (high p) (.word 0)
  let r2 := r1.declareLocal (low p) (.word 0)
  let r3 := r2.declareLocal av (.word x)
  let r4 := r3.declareLocal bv' (.word y)
  let r5 := r4.declareLocal hi (.word 0)
  let r6 := r5.declareLocal lo (.word 0)
  let st := fun a b v w => r.withFrame (slots p x y a b v w ++ frame)
  let h := x*y/R
  let l := x*y%R
  have xv : r2.lookupLocal? (xName p) = some (.word x) := by cases p <;> exact X
  have yv : r3.lookupLocal? (yName p) = some (.word y) := by cases p <;> exact Y
  have cap := Inv32Temps.captured n c r6 (st 0 0 h l) av bv' hi lo x y hx hy rfl rfl
    (by cases p <;> dsimp [st,r6,r5,r4,r3,r2,r1,r0,h,l] <;> store_scaled) enough
  have H := Inv32Temps.copy (n+1) t c (st 0 0 h l) (st h 0 h l) (high p) hi 0 h
    (by cases p <;> rfl) rfl (by cases p <;> dsimp [st] <;> store_scaled)
  have L := Inv32Temps.copy (n+1) t c (st h 0 h l) (st h l h l) (low p) lo 0 l
    (by cases p <;> rfl) rfl (by cases p <;> dsimp [st] <;> store_scaled)
  refine (seqStep _ _ _ _ _ _ _ (zero _ _ _ _ _)).trans ?_
  refine (seqStep _ _ _ _ _ _ _ (zero _ _ _ _ _)).trans ?_
  refine (seqStep _ _ _ _ _ _ _ (Inv32Temps.temp _ _ _ _ _ _ _ hx xv)).trans ?_
  refine (seqStep _ _ _ _ _ _ _ (Inv32Temps.temp _ _ _ _ _ _ _ hy yv)).trans ?_
  refine (seqStep _ _ _ _ _ _ _ (zero _ _ _ _ _)).trans ?_
  refine (seqStep _ _ _ _ _ _ _ (zero _ _ _ _ _)).trans ?_
  refine (seqStep _ _ _ _ _ _ _ cap).trans ?_
  refine (seqStep _ _ _ _ _ _ _ H).trans ?_
  exact seqStep _ _ _ _ _ _ _ L

def P (a b f t h l : Nat) : Frame :=
  [("a",.word a),("b",.word b),("factor",.word f),("top",.word t),("high",.word h),("low",.word l)]
def lower (r : Runtime) (a b f t h l : Nat) := (r.withFrame (P a b f t h l)).pushScope
def mid (r : Runtime) (a b f t h : Nat) :=
  (lower r a b f t h 0).withFrame (products .low (a*b%R) f ++ products .prod a b)
def inner (r : Runtime) (a b f t h : Nat) (th tl : Nat) :=
  (mid r a b f t h).withFrame [(lo,.word tl),(hi,.word th),(bv',.word f),(av,.word (a*b/R))]
macro "store_mid" : tactic => `(tactic|
  simp [inner,mid,lower,P,products,slots,high,low,hi,lo,av,bv',Runtime.withFrame,Runtime.pushScope,Runtime.assignNamedValuesRef?,
    Runtime.assignLocalRefAware?,Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.declareLocal,LocalEnv.declare,
    LocalEnv.lookup?,LocalEnv.assign?,Frame.lookup?,Frame.assign?,Value.coerceLike?])
theorem lastExec (n : Nat) (c : Context) (r : Runtime) (a b f : Nat) (ha : a<R) (hb : b<R) (hf : f<R) (enough : 6≤n) :
    Stmt.eval (n+3) Inv32Dispatch.model.core.table c (mid r a b f 0 0) (.block last) =
      pure (.normal (mid r a b f (a*b/R*f/R) (a*b/R*f%R))) := by
  let t := Inv32Dispatch.model.core.table
  let ph := a*b/R
  have hph : ph < R := (Nat.div_lt_iff_lt_mul (Nat.two_pow_pos 256)).mpr
    (Nat.lt_of_le_of_lt (Nat.mul_le_mul_right _ (Nat.le_of_lt ha)) (Nat.mul_lt_mul_of_pos_left hb (by decide)))
  let s0 := (mid r a b f 0 0).pushScope
  let s1 := s0.declareLocal av (.word ph)
  let s2 := s1.declareLocal bv' (.word f)
  let s3 := s2.declareLocal hi (.word 0)
  let s4 := s3.declareLocal lo (.word 0)
  let th := ph*f/R
  let tl := ph*f%R
  have X : s0.lookupLocal? "productHigh" = some (.word ph) := by dsimp [s0,ph]; store_mid
  have Y : s1.lookupLocal? "factor" = some (.word f) := by dsimp [s1,s0]; store_mid
  have cap := Inv32Temps.captured n c s4 (inner r a b f 0 0 th tl) av bv' hi lo ph f hph hf rfl rfl
    (by dsimp [s4,s3,s2,s1,s0,th,tl,ph]; store_mid) enough
  have T := Inv32Temps.copy (n+1) t c (inner r a b f 0 0 th tl) (inner r a b f th 0 th tl) "top" hi 0 th
    (by store_mid) (by store_mid) (by store_mid)
  have H := Inv32Temps.copy (n+1) t c (inner r a b f th 0 th tl) (inner r a b f th tl th tl) "high" lo 0 tl
    (by store_mid) (by store_mid) (by store_mid)
  have run : Stmt.evalList (n+2) t c s0 last = pure (.normal (inner r a b f th tl th tl)) := by
    refine (seqStep _ _ _ _ _ _ _ (Inv32Temps.temp _ _ _ _ _ _ _ hph X)).trans ?_
    refine (seqStep _ _ _ _ _ _ _ (Inv32Temps.temp _ _ _ _ _ _ _ hf Y)).trans ?_
    refine (seqStep _ _ _ _ _ _ _ (zero _ _ _ _ _)).trans ?_
    refine (seqStep _ _ _ _ _ _ _ (zero _ _ _ _ _)).trans ?_
    refine (seqStep _ _ _ _ _ _ _ cap).trans ?_
    refine (seqStep _ _ _ _ _ _ _ T).trans ?_
    refine (seqStep _ _ _ _ _ _ _ H).trans ?_
    rw [Stmt.evalList]
  rw [Inv32Hoist.block _ _ _ _ _ _ run]
  rfl

private theorem pb {α β : Type} (v : α) (k : α → SolI β) : pure v >>= k = k v := rfl
theorem bumpExec (n : Nat) (t : FunctionTable) (c : Context) (r next : Runtime) (v : Nat) (hv : v<R)
    (C : c.checked = false) (look : r.lookupLocal? "top" = some (.word v))
    (up : r.assignLocal? "top" (.word ((v+1)%R)) = some next) :
    Stmt.eval (n+1) t c r bump = pure (.normal next) := by
  have noRef : r.lookupStorageBase? "top" = none := by simp [Runtime.lookupStorageBase?,look]
  have sum := addWord v 1 hv (by decide)
  have clean : ValueCleanup.apply false (.uint 256) (.word ((v+1)%R)) = .ok (.word ((v+1)%R)) :=
    Inv32Guards.cleanupWord false _ (Nat.mod_lt _ (Nat.two_pow_pos 256))
  have ev : Expr.eval c r (.incDec .add true (some (.uint 256)) (.var "top")) = pure (.word v,next) := by
    unfold Expr.eval
    simp only [Expr.orderFuel]
    rw [Expr.evalFuel]
    simp only [Expr.resolveLValueFuel,noRef,look,pb]
    simp [ResolvedLValue.applyIncDecCleanup,ResolvedLValue.read,ResolvedLValue.readRaw,look,
      Runtime.derefMemoryValue,Value.oneLike?,C,sum,clean,ResolvedLValue.write,up,Bind.bind,Except.bind]
    rfl
  unfold bump; rw [Stmt.eval]; dsimp only; rw [ev]; rfl

theorem ret3 (n : Nat) (t : FunctionTable) (c : Context) (r : Runtime) (x y z : String) (u v s : Nat)
    (hu : u<R) (hv : v<R) (hs : s<R) (U : locals r x = some u) (V : locals r y = some v) (Z : locals r z = some s) :
    Stmt.eval (n+1) t c r (.returnValues [(w x).core,(w y).core,(w z).core]) =
      pure (.returned r [.word u,.word v,.word s]) := by
  have A : Expr.evalReturnValue c r (w x).core = pure (.word u,r) :=
    evalFormula (w x) c r u (by change 2 ≤ 3; decide) (Inv32ProductValues.cleanup (localWord x) _ _ _ hu U)
  have B : Expr.evalReturnValue c r (w y).core = pure (.word v,r) :=
    evalFormula (w y) c r v (by change 2 ≤ 3; decide) (Inv32ProductValues.cleanup (localWord y) _ _ _ hv V)
  have C : Expr.evalReturnValue c r (w z).core = pure (.word s,r) :=
    evalFormula (w z) c r s (by change 2 ≤ 3; decide) (Inv32ProductValues.cleanup (localWord z) _ _ _ hs Z)
  have vs : Expr.evalReturnList c r [(w x).core,(w y).core,(w z).core] = pure ([.word u,.word v,.word s],r) := by
    change Expr.evalReturnListFuel (_+1+1+1+1) c r _ = _
    simp only [Expr.evalReturnListFuel,A,B,C,pb]
  rw [Stmt.eval]; dsimp only; rw [vs]; rfl

macro "read_mid" : tactic => `(tactic|
  simp [Inv32Actions.locals,inner,mid,lower,P,products,slots,high,low,xName,yName,hi,lo,av,bv',Runtime.withFrame,Runtime.pushScope,
    Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.declareLocal,LocalEnv.declare,
    LocalEnv.lookup?,LocalEnv.assign?,Frame.lookup?,Frame.assign?,Value.coerceLike?])
theorem finalExec (n : Nat) (c : Context) (r : Runtime) (a b f : Nat) (ha : a<R) (hb : b<R) (hf : f<R) :
    ∃ next, (∀ ls : LocalEnv, {next with locals := ls} = {r with locals := ls}) ∧
      Stmt.eval (n+4) Inv32Dispatch.model.core.table c (mid r a b f (a*b/R*f/R) (a*b/R*f%R))
        (.unchecked (.block [sumDecl,wrap,ret])) =
      pure (.returned next [.word (Inv32MainArith.scaled R a b f).1,.word (Inv32MainArith.scaled R a b f).2.1,
        .word (Inv32MainArith.scaled R a b f).2.2]) := by
  let t := Inv32Dispatch.model.core.table
  let uc : Context := {c with checked := false}
  have W : 0 < R := Nat.two_pow_pos 256
  let ph := a*b/R
  let pl := a*b%R
  let th := ph*f/R
  let tl := ph*f%R
  let carry := pl*f/R
  let bottom := pl*f%R
  let sumV := (tl+carry)%R
  have hph : ph < R := (Nat.div_lt_iff_lt_mul W).mpr
    (Nat.lt_of_le_of_lt (Nat.mul_le_mul_right _ (Nat.le_of_lt ha)) (Nat.mul_lt_mul_of_pos_left hb (by decide)))
  have hpl : pl < R := Nat.mod_lt _ W
  have hth : th < R := (Nat.div_lt_iff_lt_mul W).mpr (Nat.mul_lt_mul'' hph hf)
  have htl : tl < R := Nat.mod_lt _ W
  have hcarry : carry < R := (Nat.div_lt_iff_lt_mul W).mpr (Nat.mul_lt_mul'' hpl hf)
  have hbottom : bottom < R := Nat.mod_lt _ W
  have hsum : sumV < R := Nat.mod_lt _ W
  let M := mid r a b f th tl
  let U1 := M.pushScope.declareLocal "sum" (.word sumV)
  have D : Stmt.eval (n+2) t uc M.pushScope sumDecl = pure (.normal U1) := Inv32CompareBody.declAdd (n+1) t uc M.pushScope "sum" "high" "carry" tl carry htl hcarry rfl
    (by dsimp [M,tl]; read_mid) (by dsimp [M,carry,pl]; read_mid)
  have test := evalFormula (smaller "sum" "high") uc U1 _ (by decide)
    (less _ _ _ _ _ _ hsum htl (by dsimp [U1,M]; read_mid) (by dsimp [U1,M,tl]; read_mid))
  have B := Inv32Blocks.branch (n+1) t uc U1 _ bump .skip _ test
  have value : Inv32MainArith.scaled R a b f =
      ((if sumV < tl then (th+1)%R else th), sumV, bottom) := rfl
  rw [value]
  have finish (top : Nat) (htop : top < R) (last : Runtime)
      (run : Stmt.eval (n+2) t uc U1 wrap = pure (.normal last))
      (T : locals last "top" = some top) (S : locals last "sum" = some sumV)
      (Bt : locals last "bottom" = some bottom)
      (eff : ∀ ls : LocalEnv, {last with locals := ls} = {r with locals := ls}) :
      ∃ next, (∀ ls : LocalEnv, {next with locals := ls} = {r with locals := ls}) ∧
        Stmt.eval (n+4) t c M (.unchecked (.block [sumDecl,wrap,ret])) =
        pure (.returned next [.word top,.word sumV,.word bottom]) := by
    refine ⟨last.popScope,fun ls => eff ls,?_⟩
    rw [Stmt.eval]
    apply blockReturned
    rw [seqStep _ _ _ _ _ _ _ D,seqStep _ _ _ _ _ _ _ run]
    exact stop _ _ _ _ _ _ [] _ (ret3 (n+1) t uc last "top" "sum" "bottom" _ _ _ htop hsum hbottom T S Bt)
  by_cases lt : sumV < tl
  · rw [ite_eq_left lt]
    let last := (mid r a b f ((th+1)%R) tl).pushScope.declareLocal "sum" (.word sumV)
    have up := bumpExec n t uc U1 last th hth rfl (by dsimp [U1,M,th]; read_mid) (by dsimp [U1,M,last]; read_mid)
    have run : Stmt.eval (n+2) t uc U1 wrap = pure (.normal last) := by
      unfold wrap; rw [B]; simp only [lt,decide_true,ite_true]; exact up
    exact finish _ (Nat.mod_lt _ W) last run (by dsimp [last]; read_mid) (by dsimp [last]; read_mid)
      (by dsimp [last,bottom,pl]; read_mid) (fun _ => rfl)
  · rw [ite_eq_right lt]
    have run : Stmt.eval (n+2) t uc U1 wrap = pure (.normal U1) := by
      unfold wrap; rw [B]; simp only [lt,decide_false,Bool.false_eq_true,ite_false]; rw [Stmt.eval]
    exact finish _ hth U1 run (by dsimp [U1,M,th]; read_mid) (by dsimp [U1]; read_mid)
      (by dsimp [U1,M,bottom,pl]; read_mid) (fun _ => rfl)

def scaledWords (a b f : Nat) : List Value :=
  [.word (Inv32MainArith.scaled R a b f).1,.word (Inv32MainArith.scaled R a b f).2.1,
    .word (Inv32MainArith.scaled R a b f).2.2]
theorem execute (k : Nat) (c : Context) (r : Runtime) (a b f : Nat) (ha : a<R) (hb : b<R) (hf : f<R) :
    ∃ next, (∀ ls : LocalEnv, {next with locals := ls} = {r with locals := ls}) ∧
      Stmt.eval (k+12) Inv32Dispatch.model.core.table c (r.withFrame (P a b f 0 0 0)) Inv32MainBodies.Scaled.body =
        pure (.returned next (scaledWords a b f)) := by
  let t := Inv32Dispatch.model.core.table
  have W : 0 < R := Nat.two_pow_pos 256
  have hpl : a*b%R < R := Nat.mod_lt _ W
  obtain ⟨fin,eff,F⟩ := finalExec (k+6) c r a b f ha hb hf
  have Lst := lastExec (k+7) c r a b f ha hb hf (by omega)
  have prod := pair (k+8) c (lower r a b f 0 0 0) [] .prod a b ha hb (by read_mid) (by read_mid)
    (steps .low ++ [.block last,.unchecked (.block [sumDecl,wrap,ret])]) (by omega)
  have low' := pair (k+8) c (lower r a b f 0 0 0) (products .prod a b) .low (a*b%R) f hpl hf (by read_mid)
    (by read_mid) [.block last,.unchecked (.block [sumDecl,wrap,ret])] (by omega)
  have inner : Stmt.evalList (k+10) t c (lower r a b f 0 0 0).pushScope ss = pure (.returned fin (scaledWords a b f)) := by
    rw [shape,List.append_assoc]
    change Stmt.evalList (k+8+2) t c ((lower r a b f 0 0 0).withFrame []) _ = _
    rw [prod,List.append_nil,low']
    change Stmt.evalList (k+7+3) t c (mid r a b f 0 0) _ = _
    rw [seqStep _ _ _ _ _ _ _ Lst]
    exact stop _ _ _ _ _ _ [] _ F
  have blk := blockReturned _ t c (lower r a b f 0 0 0) fin ss _ inner
  let R0 := r.withFrame (P a b f 0 0 0)
  have cA := cleanParamExec (k+10) t c R0.pushScope "a" a ha (by dsimp [R0]; read_mid) (by dsimp [R0]; read_mid)
  have cB := cleanParamExec (k+10) t c R0.pushScope "b" b hb (by dsimp [R0]; read_mid) (by dsimp [R0]; read_mid)
  have cF := cleanParamExec (k+10) t c R0.pushScope "factor" f hf (by dsimp [R0]; read_mid) (by dsimp [R0]; read_mid)
  have sk : Stmt.eval (k+11) t c R0.pushScope .skip = pure (.normal R0.pushScope) := by rw [Stmt.eval]
  refine ⟨fin.popScope.popScope,fun ls => eff ls,?_⟩
  rw [outer]
  apply blockReturned
  rw [seqStep _ _ _ _ _ _ _ cA,seqStep _ _ _ _ _ _ _ cB,seqStep _ _ _ _ _ _ _ cF,seqStep _ _ _ _ _ _ _ sk,
    seqStep _ _ _ _ _ _ _ sk,seqStep _ _ _ _ _ _ _ sk]
  exact stop _ _ _ _ _ _ [] _ blk

theorem link : Inv32Library.Link Inv32MainBodies.Scaled.key [.word "a",.word "b",.word "factor"]
    [.word "top",.word "high",.word "low"] Inv32MainBodies.Scaled.body :=
  Inv32Library.link _ _ _ _ (by native_decide) Inv32MainBodies.Scaled.checkedBody
theorem call (n : Nat) (c : Context) (r : Runtime) (p0 p1 p2 : String) (targets : List String)
    (a b f : Nat) (ha : a<R) (hb : b<R) (hf : f<R)
    (A : r.lookupLocal? p0 = some (.word a)) (B : r.lookupLocal? p1 = some (.word b))
    (F : r.lookupLocal? p2 = some (.word f)) :
    Stmt.eval (n+13) Inv32Dispatch.model.core.table c r
      (.internalCall targets Inv32MainBodies.Scaled.key [.var p0,.var p1,.var p2]) =
      internalCallAssign r targets (scaledWords a b f) := by
  obtain ⟨fn,found,ps,rs,bd⟩ := link
  let empty := {r with locals := []}
  let src := empty.withFrame (P a b f 0 0 0)
  have enter : internalCallEnter? fn [.word a,.word b,.word f] r = some (src,r.locals) := by
    unfold internalCallEnter? InternalFunction.initialFrame? InternalFunction.returnDefaultBindings
    rw [ps,rs]; simp [Inv32Library.decl,BindingDecl.bindArgsRef?,BindingDecl.bindArgRef?,BindingDecl.bindArg?,
      BindingDecl.defaultBinding,Ty.coerceValue?,Ty.defaultValue,P,src,empty,Runtime.withFrame]
  have args : Expr.evalRefArgList c r [.var p0,.var p1,.var p2] = pure ([.word a,.word b,.word f],r) := by
    change Expr.evalRefArgListFuel (_+1) c r _ = _
    simp only [Expr.orderFuel,Expr.listEvalFuel,Nat.reduceAdd,Expr.evalRefArgListFuel,Inv32ProductCall.wordArg _ _ _ _ A,
      Inv32ProductCall.wordArg _ _ _ _ B,Inv32ProductCall.wordArg _ _ _ _ F,pb]
  obtain ⟨next,eff,ev⟩ := execute n {c with checked := true} empty a b f ha hb hf
  rw [← bd] at ev
  rw [Inv32Internal.call _ _ _ _ _ _ _ _ _ _ _ _ _ args found enter ev]
  have restore : {next with locals := r.locals} = r := eff _
  have ret : coerceReturnBindingsRef fn.returns next (scaledWords a b f) = .ok (scaledWords a b f) := by
    rw [rs]; simp [coerceReturnBindingsRef,coerceReturnBindingsRef.coerce,Inv32Library.decl,Runtime.derefMemoryValueDeep,
      Runtime.derefMemoryValueWithFuel,Ty.coerceValue?,scaledWords,Bind.bind,Except.bind]
  simp only [internalCallFinish,scaledWords,List.isEmpty_cons,Bool.false_eq_true,ite_false]
  simp only [scaledWords] at ret
  simp only [ret,restore]

end Inv32ScaledExec
