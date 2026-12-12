import Inv02Getter

open SolidCore.Solidity.Source Inv32Division Inv32Scalar Inv32QuoteExpr Inv32Actions
open Inv32FloorStart Inv32FloorFastPath

namespace Inv02.Main

abbrev firstTmp := "_sol_hoist_0"
abbrev secondTmp := "_sol_hoist_1"

def backedCompute : Stmt := .block [
  .varDecl .uint256 firstTmp none,
  Inv32FloorHoist.code firstTmp (w "rep").core (Getter.constantArg 10000).core (w "multiplier").core,
  .varDecl .uint256 secondTmp none,
  Inv32FloorHoist.code secondTmp (castCopy firstTmp).core
    (Getter.constantArg (10^18)).core (w "divisor").core,
  .returnValues [(castCopy secondTmp).core]]

def backedBody : Stmt := .block [cleanParam "rep", cleanParam "multiplier",
  cleanParam "divisor", .skip, backedCompute]

def backedFrame (r : Runtime) (rep m k : Nat) :=
  r.withFrame [("rep", .word rep), ("multiplier", .word m), ("divisor", .word k), ("_ret0", .word 0)]

local macro "writeInput" : tactic => `(tactic|
  simp [backedFrame, Runtime.withFrame, Runtime.pushScope, Runtime.assignLocal?, Runtime.lookupLocal?,
    LocalEnv.lookup?, LocalEnv.assign?, Frame.lookup?, Frame.assign?, Value.coerceLike?])

/-- The current free helper `repBackedAmount`: preserve both floor divisions and
    their intermediate representability bound. -/
theorem backed_run (n : Nat) (t : FunctionTable) (prod : Inv32Internal.ProductLinked t)
    (floor : Inv32FloorCall.FloorLinked t) (c : Context) (r : Runtime) (rep m k : Nat)
    (hr : rep < R) (hm : m < R) (hk : k < R) (mp : 0 < m) (kp : 0 < k)
    (hb : rep * 10000 / m < R) (hp : price rep k m < R) :
    Stmt.eval (n+17) t c (backedFrame r rep m k) backedBody =
      pure (.returned (backedFrame r rep m k) [.word (price rep k m)]) := by
  let outer := (backedFrame r rep m k).pushScope
  let pre := outer.pushScope
  let base := rep * 10000 / m
  let first := Inv32OneArg.store pre firstTmp base
  let q := price rep k m
  let last := Inv32OneArg.store first secondTmp q
  have args1 : Inv32FloorHoist.Inputs c pre firstTmp (w "rep").core
      (Getter.constantArg 10000).core (w "multiplier").core rep 10000 m :=
    ⟨Inv32Guards.clean _ _ _ _ _ hr (Inv32Guards.readWord _ _ _ _ _ rfl),
      evalFormula (Getter.constantArg 10000) _ _ _ (by decide) rfl,
      Inv32Guards.clean _ _ _ _ _ hm (Inv32Guards.readWord _ _ _ _ _ rfl)⟩
  have args2 : Inv32FloorHoist.Inputs c first secondTmp (castCopy firstTmp).core
      (Getter.constantArg (10^18)).core (w "divisor").core base (10^18) k :=
    ⟨evalFormula _ _ _ _ (by decide) (castValue _ _ _ _ hb rfl),
      evalFormula (Getter.constantArg (10^18)) _ _ _ (by decide) rfl,
      Inv32Guards.clean _ _ _ _ _ hk (Inv32Guards.readWord _ _ _ _ _ rfl)⟩
  have a := Inv32FloorHoist.successAt t prod floor n c pre firstTmp _ _ _ _ _ _
    hr (by decide) hm mp hb args1 (by decide) (by decide) (by decide) (by decide)
  have b := Inv32FloorHoist.successAt t prod floor n c first secondTmp _ _ _ _ _ _
    hb (by decide) hk kp hp args2 (by decide) (by decide) (by decide) (by decide)
  have ret := Inv32CompareValues.retOne (n+14) t c last (castCopy secondTmp).core q
    (evalFormula (castCopy secondTmp) _ _ _ (by decide) (castValue _ _ _ _ hp rfl))
  have computation : Stmt.eval (n+16) t c outer backedCompute = pure (.returned outer [.word q]) := by
    apply blockReturned _ _ _ _ last
    exact (seqStep _ _ _ _ _ _ _ (zero (n+14) t c pre firstTmp)).trans
      ((seqStep _ _ _ _ _ _ _ a).trans
      ((seqStep _ _ _ _ _ _ _ (zero (n+14) t c first secondTmp)).trans
      ((seqStep _ _ _ _ _ _ _ b).trans (stop _ _ _ _ _ _ [] _ ret))))
  apply blockReturned _ _ _ _ outer
  have cleanR := cleanParamExec (n+15) t c outer "rep" rep hr rfl (by dsimp [outer]; writeInput)
  have cleanM := cleanParamExec (n+15) t c outer "multiplier" m hm rfl (by dsimp [outer]; writeInput)
  have cleanK := cleanParamExec (n+15) t c outer "divisor" k hk rfl (by dsimp [outer]; writeInput)
  have skip : Stmt.eval (n+16) t c outer .skip = pure (.normal outer) := by rw [Stmt.eval]
  exact (seqStep _ _ _ _ _ _ _ cleanR).trans ((seqStep _ _ _ _ _ _ _ cleanM).trans
    ((seqStep _ _ _ _ _ _ _ cleanK).trans
    ((seqStep _ _ _ _ _ _ _ skip).trans (stop _ _ _ _ _ _ [] _ computation))))

end Inv02.Main
