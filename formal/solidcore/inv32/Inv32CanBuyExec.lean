import Inv32ScaledExec
/-! Execution of main's `_canBuy(x, y, a, q, factor)` body in the generated model: for `q ≤ y` it
returns `Inv32MainArith.canBuy`, which `Inv32MainArith.canBuy_iff` reads as
`x*q*10000 ≤ a*(y-q)*factor`. -/
open SolidCore.Solidity.Source Inv32Division Inv32FloorStart Inv32Actions Inv32Scalar
  Inv32QuoteExpr Inv32CompareValues Inv32FloorFastPath
namespace Inv32CanBuyExec

def cb := match Inv32MainBodies.CanBuy.body with | .block [_,_,_,_,_,_,.block s] => s | _ => []

abbrev a0 := "_ic_arg_0"
abbrev a1 := "_ic_arg_1"
abbrev a2 := "_ic_arg_2"
abbrev r0 := "_ret___library_TwoWayConstantProductMath__scaledProduct_0"
abbrev r1 := "_ret___library_TwoWayConstantProductMath__scaledProduct_1"
abbrev r2 := "_ret___library_TwoWayConstantProductMath__scaledProduct_2"

inductive Side | left | right
def T : Side → String | .left => "leftTop" | .right => "rightTop"
def H : Side → String | .left => "leftHigh" | .right => "rightHigh"
def L : Side → String | .left => "leftLow" | .right => "rightLow"
def e0 : Side → Formula | .left => w "x" | .right => w "a"
def e1 : Side → Formula | .left => w "q" | .right => nonnegativeSub (w "y") (w "q")
def e2 : Side → Formula | .left => bps | .right => w "factor"
def steps (s : Side) : List Stmt := [.varDecl .uint256 (T s) none,.varDecl .uint256 (H s) none,
  .varDecl .uint256 (L s) none,.varDecl .uint256 a0 (some (e0 s).core),.varDecl .uint256 a1 (some (e1 s).core),
  .varDecl .uint256 a2 (some (e2 s).core),.varDecl .uint256 r0 none,.varDecl .uint256 r1 none,
  .varDecl .uint256 r2 none,
  .captureReturn [r0,r1,r2] (.internalCall [r0,r1,r2] Inv32MainBodies.Scaled.key [.var a0,.var a1,.var a2]),
  .assign (.var (T s)) (.var r0),.assign (.var (H s)) (.var r1),.assign (.var (L s)) (.var r2)]
def neF (x y : String) := Inv32Scalar.binary .ne (by intro h; cases h) (by intro h; cases h) (w x) (w y)
def cmp (x y : String) := Stmt.ifElse (neF x y).core (.returnValues [(smaller x y).core]) .skip
def final := Stmt.returnValues [(Inv32WideGuards.leF (w "leftLow") (w "rightLow")).core]
theorem shape : cb = steps .left ++ steps .right ++ [cmp "leftTop" "rightTop",cmp "leftHigh" "rightHigh",final] := by
  rfl
theorem outer : Inv32MainBodies.CanBuy.body = .block [cleanParam "x",cleanParam "y",cleanParam "a",cleanParam "q",
    cleanParam "factor",.skip,.block cb] := by rfl

def decls (s : Side) : Frame := [(L s,.word 0),(H s,.word 0),(T s,.word 0)]
def sideFrame (s : Side) (v0 v1 v2 : Nat) : Frame :=
  let p := Inv32MainArith.scaled R v0 v1 v2
  [(r2,.word p.2.2),(r1,.word p.2.1),(r0,.word p.1),(a2,.word v2),(a1,.word v1),(a0,.word v0),
    (L s,.word p.2.2),(H s,.word p.2.1),(T s,.word p.1)]

set_option maxRecDepth 12000
macro "read_cb" : tactic => `(tactic|
  simp [Inv32Actions.locals,decls,sideFrame,T,H,L,a0,a1,a2,r0,r1,r2,Runtime.withFrame,Runtime.pushScope,
    Runtime.assignNamedValuesRef?,Runtime.assignLocalRefAware?,Runtime.assignLocal?,Runtime.lookupLocal?,
    Runtime.declareLocal,LocalEnv.declare,LocalEnv.lookup?,LocalEnv.assign?,Frame.lookup?,Frame.assign?,
    Value.coerceLike?])

theorem side (n : Nat) (c : Context) (r : Runtime) (frame : Frame) (s : Side) (v0 v1 v2 : Nat)
    (h0 : v0<R) (h1 : v1<R) (h2 : v2<R) (hc : c.checked = true)
    (E0 : (e0 s).run true (locals (r.withFrame (decls s ++ frame))) = some v0)
    (E1 : (e1 s).run true (locals (r.withFrame ((a0,.word v0) :: decls s ++ frame))) = some v1)
    (E2 : (e2 s).run true (locals (r.withFrame ((a1,.word v1) :: (a0,.word v0) :: decls s ++ frame))) = some v2)
    (tail : List Stmt) :
    Stmt.evalList (n+14) Inv32Dispatch.model.core.table c (r.withFrame frame) (steps s ++ tail) =
    Stmt.evalList (n+14) Inv32Dispatch.model.core.table c (r.withFrame (sideFrame s v0 v1 v2 ++ frame)) tail := by
  let t := Inv32Dispatch.model.core.table
  let p := Inv32MainArith.scaled R v0 v1 v2
  let base := (a2,Value.word v2) :: (a1,.word v1) :: (a0,.word v0) :: decls s ++ frame
  let st := fun (x y z : Nat) => r.withFrame ((r2,.word z) :: (r1,.word y) :: (r0,.word x) :: base)
  let fin := fun (x y z : Nat) => r.withFrame ((r2,.word p.2.2) :: (r1,.word p.2.1) :: (r0,.word p.1) ::
    (a2,Value.word v2) :: (a1,.word v1) :: (a0,.word v0) :: (L s,.word z) :: (H s,.word y) :: (T s,.word x) :: frame)
  have D0 := Inv32Hoist.declEval (n+13) t c (r.withFrame (decls s ++ frame)) a0 .uint256 (e0 s).core v0
    (evalFormula _ c _ v0 (by cases s <;> decide) (hc ▸ E0)) rfl
  have D1 := Inv32Hoist.declEval (n+13) t c (r.withFrame ((a0,.word v0) :: decls s ++ frame)) a1 .uint256 (e1 s).core v1
    (evalFormula _ c _ v1 (by cases s <;> decide) (hc ▸ E1)) rfl
  have D2 := Inv32Hoist.declEval (n+13) t c (r.withFrame ((a1,.word v1) :: (a0,.word v0) :: decls s ++ frame)) a2
    .uint256 (e2 s).core v2 (evalFormula _ c _ v2 (by cases s <;> decide) (hc ▸ E2)) rfl
  have call := Inv32ScaledExec.call n c (st 0 0 0) a0 a1 a2 [r0,r1,r2] v0 v1 v2 h0 h1 h2
    (by dsimp [st,base]; read_cb) (by dsimp [st,base]; read_cb) (by dsimp [st,base]; read_cb)
  have cap : Stmt.eval (n+14) t c (st 0 0 0) (.captureReturn [r0,r1,r2]
      (.internalCall [r0,r1,r2] Inv32MainBodies.Scaled.key [.var a0,.var a1,.var a2])) =
      pure (.normal (st p.1 p.2.1 p.2.2)) := by
    apply Inv32Internal.capture
    rw [call]
    simp [internalCallAssign,Inv32ScaledExec.scaledWords,st,base,p]
    read_cb
  have CT := Inv32Temps.copy (n+13) t c (st p.1 p.2.1 p.2.2) (fin p.1 0 0) (T s) r0 0 p.1
    (by cases s <;> dsimp [st,base] <;> read_cb) (by dsimp [st]; read_cb) (by cases s <;> dsimp [st,base,fin] <;> read_cb)
  have CH := Inv32Temps.copy (n+13) t c (fin p.1 0 0) (fin p.1 p.2.1 0) (H s) r1 0 p.2.1
    (by cases s <;> dsimp [fin] <;> read_cb) (by dsimp [fin]; read_cb) (by cases s <;> dsimp [fin] <;> read_cb)
  have CL := Inv32Temps.copy (n+13) t c (fin p.1 p.2.1 0) (fin p.1 p.2.1 p.2.2) (L s) r2 0 p.2.2
    (by cases s <;> dsimp [fin] <;> read_cb) (by dsimp [fin]; read_cb) (by cases s <;> dsimp [fin] <;> read_cb)
  refine (seqStep _ _ _ _ _ _ _ (zero _ _ _ _ _)).trans ?_
  refine (seqStep _ _ _ _ _ _ _ (zero _ _ _ _ _)).trans ?_
  refine (seqStep _ _ _ _ _ _ _ (zero _ _ _ _ _)).trans ?_
  refine (seqStep _ _ _ _ _ _ _ D0).trans ?_
  refine (seqStep _ _ _ _ _ _ _ D1).trans ?_
  refine (seqStep _ _ _ _ _ _ _ D2).trans ?_
  refine (seqStep _ _ _ _ _ _ _ (zero _ _ _ _ _)).trans ?_
  refine (seqStep _ _ _ _ _ _ _ (zero _ _ _ _ _)).trans ?_
  refine (seqStep _ _ _ _ _ _ _ (zero _ _ _ _ _)).trans ?_
  refine (seqStep _ _ _ _ _ _ _ cap).trans ?_
  refine (seqStep _ _ _ _ _ _ _ CT).trans ?_
  refine (seqStep _ _ _ _ _ _ _ CH).trans ?_
  exact seqStep _ _ _ _ _ _ _ CL

private theorem pb {α β : Type} (v : α) (k : α → SolI β) : pure v >>= k = k v := rfl
theorem neWord (c : Bool) (a b : Nat) (ha : a<R) (hb : b<R) :
    BinaryOp.apply c .ne (.word a) (.word b) = .ok (.word (boolWord (decide (a ≠ b)))) := by
  change .ok (.word (boolWord (!wordEq a b))) = (_ : Except RevertData Value)
  have A : SolidCore.Solidity.Shared.norm a = a := Nat.mod_eq_of_lt ha
  have B : SolidCore.Solidity.Shared.norm b = b := Nat.mod_eq_of_lt hb
  by_cases h : a=b <;> simp [wordEq,boolWord,A,B,h]
theorem neValue (c : Bool) (env : Env) (x y : String) (u v : Nat) (hu : u<R) (hv : v<R)
    (U : env x = some u) (V : env y = some v) : (neF x y).run c env = some (boolWord (decide (u ≠ v))) := by
  have A := Inv32ProductValues.cleanup (localWord x) c env _ hu U
  have B := Inv32ProductValues.cleanup (localWord y) c env _ hv V
  simp only [neF,binary,w] at A B ⊢
  simp [A,B,neWord _ _ _ hu hv,projectWord]
theorem leValue (env : Env) (x y : String) (u v : Nat) (hu : u<R) (hv : v<R)
    (U : env x = some u) (V : env y = some v) :
    (Inv32WideGuards.leF (w x) (w y)).run true env = some (boolWord (decide (u ≤ v))) := by
  have A := Inv32ProductValues.cleanup (localWord x) true env _ hu U
  have B := Inv32ProductValues.cleanup (localWord y) true env _ hv V
  have same : BinaryOp.apply true .le (.word u) (.word v) = BinaryOp.apply false .le (.word u) (.word v) := by
    unfold BinaryOp.apply; rfl
  simp only [Inv32WideGuards.leF,binary,w] at A B ⊢
  simp [A,B,same,Inv32WideGuards.leWord _ _ hu hv,projectWord,boolWord]
theorem cmpExec (n : Nat) (t : FunctionTable) (c : Context) (r : Runtime) (x y : String) (u v : Nat)
    (hu : u<R) (hv : v<R) (U : locals r x = some u) (V : locals r y = some v) :
    Stmt.eval (n+2) t c r (cmp x y) =
      if u ≠ v then pure (.returned r [.word (boolWord (decide (u<v)))]) else pure (.normal r) := by
  have test := evalFormula (neF x y) c r _ (by simp [neF,binary,w,Inv32Product.clean,Inv32Scalar.cast,localWord,Expr.orderFuel]) (neValue _ _ _ _ _ _ hu hv U V)
  unfold cmp; rw [Inv32Blocks.branch _ _ _ _ _ _ _ _ test]
  by_cases h : u ≠ v
  · simp only [h,decide_true,ite_true,ne_eq,not_false_eq_true]
    exact retOne n t c r _ _ (evalFormula (smaller x y) c r _ (by simp [smaller,Inv32Product.ltF,binary,w,Inv32Product.clean,Inv32Scalar.cast,localWord,Expr.orderFuel]) (less _ _ _ _ _ _ hu hv U V))
  · simp only [h,decide_false,Bool.false_eq_true,ite_false]; rw [Stmt.eval]
theorem finalExec (n : Nat) (t : FunctionTable) (c : Context) (r : Runtime) (u v : Nat) (hc : c.checked = true)
    (hu : u<R) (hv : v<R) (U : locals r "leftLow" = some u) (V : locals r "rightLow" = some v) :
    Stmt.eval (n+1) t c r final = pure (.returned r [.word (boolWord (decide (u ≤ v)))]) :=
  retOne n t c r _ _ (evalFormula _ c r _ (by simp [Inv32WideGuards.leF,binary,w,Inv32Product.clean,Inv32Scalar.cast,localWord,Expr.orderFuel]) (hc ▸ leValue _ _ _ _ _ hu hv U V))

def PC (x y a q f : Nat) : Frame :=
  [("x",.word x),("y",.word y),("a",.word a),("q",.word q),("factor",.word f),("_ret0",.word 0)]
macro "read_pc" : tactic => `(tactic|
  simp [PC,localWord,Inv32Actions.locals,decls,sideFrame,T,H,L,a0,a1,a2,r0,r1,r2,Runtime.withFrame,Runtime.pushScope,
    Runtime.assignLocal?,Runtime.lookupLocal?,LocalEnv.lookup?,LocalEnv.assign?,Frame.lookup?,Frame.assign?,
    Value.coerceLike?])
theorem execute (n : Nat) (c : Context) (r : Runtime) (x y a q f : Nat) (hx : x<R) (hy : y<R) (ha : a<R)
    (hq : q ≤ y) (hf : f<R) (hc : c.checked = true) :
    ∃ next, (∀ ls : LocalEnv, {next with locals := ls} = {r with locals := ls}) ∧
      Stmt.eval (n+16) Inv32Dispatch.model.core.table c (r.withFrame (PC x y a q f)) Inv32MainBodies.CanBuy.body =
        pure (.returned next [.word (boolWord (Inv32MainArith.canBuy R x y a q f))]) := by
  let t := Inv32Dispatch.model.core.table
  have W : 0 < R := Nat.two_pow_pos 256
  have hqR : q < R := by omega
  have hyq : y-q < R := by omega
  let R0 := r.withFrame (PC x y a q f)
  let sL := Inv32MainArith.scaled R x q 10000
  let sR := Inv32MainArith.scaled R a (y-q) f
  have bL := Inv32MainArith.scaled_value R x q 10000 (by decide) hx hqR (by decide)
  have bR := Inv32MainArith.scaled_value R a (y-q) f (by decide) ha hyq hf
  have left := side (n) c R0.pushScope [] .left x q 10000 hx hqR (by decide) hc
    (Inv32ProductValues.cleanup (localWord "x") true _ _ hx (by dsimp [R0]; read_pc))
    (Inv32ProductValues.cleanup (localWord "q") true _ _ hqR (by dsimp [R0]; read_pc))
    (bpsValue _ _) (steps .right ++ [cmp "leftTop" "rightTop",cmp "leftHigh" "rightHigh",final])
  have right := side (n) c R0.pushScope (sideFrame .left x q 10000 ++ []) .right a (y-q) f ha hyq hf hc
    (Inv32ProductValues.cleanup (localWord "a") true _ _ ha (by dsimp [R0]; read_pc))
    (subValue true _ _ _ y q hy hqR hq (Inv32ProductValues.cleanup (localWord "y") true _ _ hy (by dsimp [R0]; read_pc))
      (Inv32ProductValues.cleanup (localWord "q") true _ _ hqR (by dsimp [R0]; read_pc)))
    (Inv32ProductValues.cleanup (localWord "factor") true _ _ hf (by dsimp [R0]; read_pc))
    [cmp "leftTop" "rightTop",cmp "leftHigh" "rightHigh",final]
  let M := R0.pushScope.withFrame (sideFrame .right a (y-q) f ++ (sideFrame .left x q 10000 ++ []))
  have lt1 : locals M "leftTop" = some sL.1 := by dsimp [M,sL,sR]; read_pc
  have rt1 : locals M "rightTop" = some sR.1 := by dsimp [M,sL,sR]; read_pc
  have lh : locals M "leftHigh" = some sL.2.1 := by dsimp [M,sL,sR]; read_pc
  have rh : locals M "rightHigh" = some sR.2.1 := by dsimp [M,sL,sR]; read_pc
  have ll : locals M "leftLow" = some sL.2.2 := by dsimp [M,sL,sR]; read_pc
  have rl : locals M "rightLow" = some sR.2.2 := by dsimp [M,sL,sR]; read_pc
  have C1 := cmpExec (n+12) t c M "leftTop" "rightTop" _ _ bL.2.1 bR.2.1 lt1 rt1
  have C2 := cmpExec (n+12) t c M "leftHigh" "rightHigh" _ _ bL.2.2.1 bR.2.2.1 lh rh
  have F := finalExec (n+13) t c M _ _ hc bL.2.2.2 bR.2.2.2 ll rl
  have value : Inv32MainArith.canBuy R x y a q f = Inv32MainArith.lexLe sL sR := rfl
  have tail : Stmt.evalList (n+14) t c M [cmp "leftTop" "rightTop",cmp "leftHigh" "rightHigh",final] =
      pure (.returned M [.word (boolWord (Inv32MainArith.canBuy R x y a q f))]) := by
    rw [value]; unfold Inv32MainArith.lexLe
    by_cases e1 : sL.1 ≠ sR.1
    · rw [ite_eq_left e1] at C1; rw [ite_eq_left e1]; exact stop _ _ _ _ _ _ _ _ C1
    · rw [ite_eq_right e1] at C1; rw [ite_eq_right e1, seqStep _ _ _ _ _ _ _ C1]
      by_cases e2 : sL.2.1 ≠ sR.2.1
      · rw [ite_eq_left e2] at C2; rw [ite_eq_left e2]; exact stop _ _ _ _ _ _ _ _ C2
      · rw [ite_eq_right e2] at C2; rw [ite_eq_right e2, seqStep _ _ _ _ _ _ _ C2]
        exact stop _ _ _ _ _ _ _ _ F
  have inner : Stmt.evalList (n+14) t c R0.pushScope.pushScope cb =
      pure (.returned M [.word (boolWord (Inv32MainArith.canBuy R x y a q f))]) := by
    rw [shape,List.append_assoc]
    change Stmt.evalList (n+14) t c (R0.pushScope.withFrame []) _ = _
    rw [left,right]
    exact tail
  have blk := blockReturned _ t c R0.pushScope M cb _ inner
  have cx := cleanParamExec (n+14) t c R0.pushScope "x" x hx (by dsimp [R0]; read_pc) (by dsimp [R0]; read_pc)
  have cy := cleanParamExec (n+14) t c R0.pushScope "y" y hy (by dsimp [R0]; read_pc) (by dsimp [R0]; read_pc)
  have ca := cleanParamExec (n+14) t c R0.pushScope "a" a ha (by dsimp [R0]; read_pc) (by dsimp [R0]; read_pc)
  have cq := cleanParamExec (n+14) t c R0.pushScope "q" q hqR (by dsimp [R0]; read_pc) (by dsimp [R0]; read_pc)
  have cf := cleanParamExec (n+14) t c R0.pushScope "factor" f hf (by dsimp [R0]; read_pc) (by dsimp [R0]; read_pc)
  have sk : Stmt.eval (n+15) t c R0.pushScope .skip = pure (.normal R0.pushScope) := by rw [Stmt.eval]
  refine ⟨M.popScope.popScope,fun _ => rfl,?_⟩
  rw [outer]
  apply blockReturned
  rw [seqStep _ _ _ _ _ _ _ cx,seqStep _ _ _ _ _ _ _ cy,seqStep _ _ _ _ _ _ _ ca,seqStep _ _ _ _ _ _ _ cq,
    seqStep _ _ _ _ _ _ _ cf,seqStep _ _ _ _ _ _ _ sk]
  exact stop _ _ _ _ _ _ [] _ blk

theorem link : Inv32Library.Link Inv32MainBodies.CanBuy.key [.word "x",.word "y",.word "a",.word "q",.word "factor"]
    [.flag "_ret0"] Inv32MainBodies.CanBuy.body :=
  Inv32Library.link _ _ _ _ (by native_decide) Inv32MainBodies.CanBuy.checkedBody
theorem call (n : Nat) (c : Context) (r : Runtime) (p0 p1 p2 p3 p4 : String) (targets : List String)
    (x y a q f : Nat) (hx : x<R) (hy : y<R) (ha : a<R) (hq : q ≤ y) (hf : f<R)
    (X : r.lookupLocal? p0 = some (.word x)) (Y : r.lookupLocal? p1 = some (.word y))
    (A : r.lookupLocal? p2 = some (.word a)) (Q : r.lookupLocal? p3 = some (.word q))
    (F : r.lookupLocal? p4 = some (.word f)) :
    Stmt.eval (n+17) Inv32Dispatch.model.core.table c r
      (.internalCall targets Inv32MainBodies.CanBuy.key [.var p0,.var p1,.var p2,.var p3,.var p4]) =
      internalCallAssign r targets [.word (boolWord (Inv32MainArith.canBuy R x y a q f))] := by
  obtain ⟨fn,found,ps,rs,bd⟩ := link
  let empty := {r with locals := []}
  let src := empty.withFrame (PC x y a q f)
  have enter : internalCallEnter? fn [.word x,.word y,.word a,.word q,.word f] r = some (src,r.locals) := by
    unfold internalCallEnter? InternalFunction.initialFrame? InternalFunction.returnDefaultBindings
    rw [ps,rs]; simp [Inv32Library.decl,BindingDecl.bindArgsRef?,BindingDecl.bindArgRef?,BindingDecl.bindArg?,
      BindingDecl.defaultBinding,Ty.coerceValue?,Ty.defaultValue,PC,src,empty,Runtime.withFrame]
  have args : Expr.evalRefArgList c r [.var p0,.var p1,.var p2,.var p3,.var p4] =
      pure ([.word x,.word y,.word a,.word q,.word f],r) := by
    change Expr.evalRefArgListFuel (_+1) c r _ = _
    simp only [Expr.orderFuel,Expr.listEvalFuel,Nat.reduceAdd,Expr.evalRefArgListFuel,Inv32ProductCall.wordArg _ _ _ _ X,
      Inv32ProductCall.wordArg _ _ _ _ Y,Inv32ProductCall.wordArg _ _ _ _ A,Inv32ProductCall.wordArg _ _ _ _ Q,
      Inv32ProductCall.wordArg _ _ _ _ F,pb]
  obtain ⟨next,eff,ev⟩ := execute n {c with checked := true} empty x y a q f hx hy ha hq hf rfl
  rw [← bd] at ev
  rw [Inv32Internal.call _ _ _ _ _ _ _ _ _ _ _ _ _ args found enter ev]
  have restore : {next with locals := r.locals} = r := eff _
  have ret : coerceReturnBindingsRef fn.returns next [.word (boolWord (Inv32MainArith.canBuy R x y a q f))] =
      .ok [.word (boolWord (Inv32MainArith.canBuy R x y a q f))] := by
    rw [rs]; simp [coerceReturnBindingsRef,coerceReturnBindingsRef.coerce,Inv32Library.decl,Runtime.derefMemoryValueDeep,
      Runtime.derefMemoryValueWithFuel,Inv32Hoist.boolCoerce,Bind.bind,Except.bind]
  simp only [internalCallFinish,List.isEmpty_cons,Bool.false_eq_true,ite_false,ret,restore]

end Inv32CanBuyExec
