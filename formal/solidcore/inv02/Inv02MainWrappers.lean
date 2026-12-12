import Inv02MainHoist

open SolidCore.Solidity.Source Inv32Division Inv32Scalar Inv32QuoteExpr Inv32Actions
open Inv32FloorStart Inv32FloorFastPath

namespace Inv02.Main

abbrev backedKey := "__internal_repBackedAmount(uint256,uint256,uint256)#[SolidCore.Solidity.Ty.uint 256, SolidCore.Solidity.Ty.uint 256, SolidCore.Solidity.Ty.uint 256]"
abbrev inverseKey := "__internal_maximumHealthyPriceOf(uint256,uint256,uint256)#[SolidCore.Solidity.Ty.uint 256, SolidCore.Solidity.Ty.uint 256, SolidCore.Solidity.Ty.uint 256]"
abbrev backedRet := "_ret_repBackedAmount_0"
abbrev inverseRet := "_ret_maximumHealthyPriceOf_0"

def wrapperBody (guarded : Bool) (ret key : String) (ex ey ez : Expr) : Stmt :=
  .block [cleanParam "rep", cleanParam "commitment", cleanParam "multiplier", .skip,
    .block ((if guarded then [.ifElse Getter.zeroCondition.core Getter.zeroReturn .skip] else []) ++
      [.varDecl .uint256 firstTmp none, hoist3 firstTmp ret key ex ey ez,
       .returnValues [(w firstTmp).core]])]

def inverseBody := wrapperBody true backedRet backedKey (w "rep").core
  (w "multiplier").core (w "commitment").core

def harnessBody := wrapperBody false inverseRet inverseKey (w "rep").core
  (w "commitment").core (w "multiplier").core

def wrapperPre (r : Runtime) (rep k m : Nat) := (Getter.frame r rep k m).pushScope.pushScope

local macro "writeInput" : tactic => `(tactic|
  simp [Getter.frame, Runtime.withFrame, Runtime.pushScope, Runtime.assignLocal?, Runtime.lookupLocal?,
    LocalEnv.lookup?, LocalEnv.assign?, Frame.lookup?, Frame.assign?, Value.coerceLike?])

/-- The wrapper's cleanup, optional zero-commitment branch and three-word helper call. -/
theorem wrapper_run (n : Nat) (t : FunctionTable) (c : Context) (r : Runtime)
    (rep k m out : Nat) (hr : rep < R) (hk : k < R) (hm : m < R) (kp : 0 < k) (fits : out < R)
    (guarded : Bool) (ret key : String) (ex ey ez : Expr) (x y z : Nat)
    (different : ret ≠ firstTmp)
    (inputs : HoistInputs c (wrapperPre r rep k m) firstTmp ex ey ez x y z)
    (call : Stmt.eval (n+1) t c (temps (wrapperPre r rep k m) firstTmp ret 0 x y z 0)
      (.internalCall [ret] key argv) =
        internalCallAssign (temps (wrapperPre r rep k m) firstTmp ret 0 x y z 0) [ret] [.word out]) :
    Stmt.eval (n+5) t c (Getter.frame r rep k m) (wrapperBody guarded ret key ex ey ez) =
      pure (.returned (Getter.frame r rep k m) [.word out]) := by
  let outer := (Getter.frame r rep k m).pushScope
  let pre := wrapperPre r rep k m
  let last := Inv32OneArg.store pre firstTmp out
  have invoke := hoist3_run n t c pre firstTmp ret key ex ey ez x y z out inputs
    (by decide) (by decide) (by decide) different call
  have result := Inv32CompareValues.retOne (n+2) t c last (w firstTmp).core out
    (Inv32Guards.clean _ _ _ _ _ fits (Inv32Guards.readWord _ _ _ _ _ rfl))
  have rest : Stmt.evalList (n+3) t c pre
      [.varDecl .uint256 firstTmp none, hoist3 firstTmp ret key ex ey ez,
       .returnValues [(w firstTmp).core]] = pure (.returned last [.word out]) :=
    (seqStep _ _ _ _ _ _ _ (zero (n+2) t c pre firstTmp)).trans
      ((seqStep _ _ _ _ _ _ _ invoke).trans (stop _ _ _ _ _ _ [] _ result))
  have computation : Stmt.eval (n+4) t c outer
      (.block ((if guarded then [.ifElse Getter.zeroCondition.core Getter.zeroReturn .skip] else []) ++
        [.varDecl .uint256 firstTmp none, hoist3 firstTmp ret key ex ey ez,
         .returnValues [(w firstTmp).core]])) = pure (.returned outer [.word out]) := by
    apply blockReturned _ _ _ _ last
    cases guarded with
    | false => exact rest
    | true =>
      have guard := Inv32WideGuards.zeroValue c.checked (locals pre) "commitment" k hk rfl
      rw [ite_eq_right (Nat.ne_of_gt kp)] at guard
      have choose := Inv32Blocks.branch (n+2) t c pre Getter.zeroCondition.core Getter.zeroReturn .skip false
        (evalFormula Getter.zeroCondition _ _ _ (by decide) guard)
      have skip : Stmt.eval (n+2) t c pre .skip = pure (.normal pre) := by rw [Stmt.eval]
      exact (seqStep _ _ _ _ _ _ _ (choose.trans skip)).trans rest
  apply blockReturned _ _ _ _ outer
  have cleanR := cleanParamExec (n+3) t c outer "rep" rep hr rfl (by dsimp [outer]; writeInput)
  have cleanK := cleanParamExec (n+3) t c outer "commitment" k hk rfl (by dsimp [outer]; writeInput)
  have cleanM := cleanParamExec (n+3) t c outer "multiplier" m hm rfl (by dsimp [outer]; writeInput)
  have skip : Stmt.eval (n+4) t c outer .skip = pure (.normal outer) := by rw [Stmt.eval]
  exact (seqStep _ _ _ _ _ _ _ cleanR).trans ((seqStep _ _ _ _ _ _ _ cleanK).trans
    ((seqStep _ _ _ _ _ _ _ cleanM).trans
    ((seqStep _ _ _ _ _ _ _ skip).trans (stop _ _ _ _ _ _ [] _ computation))))

def BackedLinked (t : FunctionTable) : Prop :=
  ∃ fn, t.lookup? backedKey = some fn ∧
    fn.params = Inv32Internal.wordBindings ["rep", "multiplier", "divisor"] ∧
    fn.returns = Inv32Internal.wordBindings ["_ret0"] ∧ fn.body = backedBody

def InverseLinked (t : FunctionTable) : Prop :=
  ∃ fn, t.lookup? inverseKey = some fn ∧
    fn.params = Inv32Internal.wordBindings ["rep", "commitment", "multiplier"] ∧
    fn.returns = Inv32Internal.wordBindings ["_ret0"] ∧ fn.body = inverseBody

end Inv02.Main
