import Inv40Getter

set_option autoImplicit false

open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32FloorStart Inv32FloorFastPath Inv32Actions

namespace Inv40.Main

/-- The arithmetic now lives in one-word helpers, in Zoltar and SecurityPoolUtils. -/
def arithmeticBody (g : Getter) : Source.Stmt :=
  .block [Inv32FloorFastPath.cleanParam g.slot, .skip, .block [.returnValues [g.answer]]]

def arithmeticFrame (g : Getter) (r : Runtime) (v : Nat) :=
  r.withFrame [(g.slot, .word v), ("_ret0", .word 0)]

private theorem returnAnswer (g : Getter) (n : Nat) (t : FunctionTable) (c : Context)
    (r : Runtime) (v : Nat) (read : Reads c r g.answer v) :
    Stmt.eval (n+1) t c r (.returnValues [g.answer]) = pure (.returned r [.word v]) := by
  have ret : Source.Expr.evalReturnValue c r g.answer = pure (.word v, r) := by
    cases g <;> exact read _ (by decide)
  have vals : Source.Expr.evalReturnList c r [g.answer] = pure ([.word v], r) := by
    change Source.Expr.evalReturnListFuel (_+1+1) c r [g.answer] = _
    rw [Source.Expr.evalReturnListFuel, ret]
    rfl
  rw [Stmt.eval]
  dsimp only
  rw [vals]
  rfl

private theorem arithmetic_run (g : Getter) (n : Nat) (t : FunctionTable) (c : Context)
    (r : Runtime) (v out : Nat) (fits : v < R)
    (answer : Reads c (arithmeticFrame g r v).pushScope.pushScope g.answer out) :
    Stmt.eval (n+3) t c (arithmeticFrame g r v) (arithmeticBody g) =
      pure (.returned (arithmeticFrame g r v) [.word out]) := by
  let outer := (arithmeticFrame g r v).pushScope
  let inner := outer.pushScope
  have result := returnAnswer g n t c inner out answer
  have computation : Stmt.eval (n+2) t c outer (.block [.returnValues [g.answer]]) =
      pure (.returned outer [.word out]) := by
    apply blockReturned _ _ _ _ inner
    exact stop _ _ _ _ _ _ [] _ result
  have normalize := cleanParamExec (n+1) t c outer g.slot v fits
    (by cases g <;> rfl) (by
      cases g <;> simp [outer, arithmeticFrame, Getter.slot, Runtime.withFrame,
        Runtime.pushScope, Runtime.assignLocal?, Runtime.lookupLocal?, LocalEnv.lookup?,
        LocalEnv.assign?, Frame.lookup?, Frame.assign?, Value.coerceLike?])
  have skip : Stmt.eval (n+2) t c outer .skip = pure (.normal outer) := by rw [Stmt.eval]
  apply blockReturned _ _ _ _ outer
  exact (seqStep _ _ _ _ _ _ _ normalize).trans
    ((seqStep _ _ _ _ _ _ _ skip).trans (stop _ _ _ _ _ _ [] _ computation))

/-- Zoltar's private `_forkThresholdAttoRep` executes the checked ceil division. -/
theorem fork_helper_run (n : Nat) (t : FunctionTable) (c : Context) (r : Runtime)
    (s d : Nat) (hs : s < R) (hd : d < R) (positive : 0 < d)
    (divisor : r.loadImmutableField c "forkThresholdDivisor" = pure (.word d)) :
    Stmt.eval (n+3) t c (arithmeticFrame .forkThreshold r s) (arithmeticBody .forkThreshold) =
      pure (.returned (arithmeticFrame .forkThreshold r s) [.word (fork s d)]) :=
  arithmetic_run .forkThreshold n t c r s (fork s d) hs
    (forkRead _ _ _ _ hs hd positive rfl divisor)

/-- SecurityPoolUtils halves the fork threshold with a ceiling; it never doubles
    the immutable divisor in the word domain. -/
theorem half_helper_run (n : Nat) (t : FunctionTable) (c : Context) (r : Runtime)
    (s : Nat) (hs : s < R) :
    Stmt.eval (n+3) t c (arithmeticFrame .nonDecisionThreshold r s) (arithmeticBody .nonDecisionThreshold) =
      pure (.returned (arithmeticFrame .nonDecisionThreshold r s) [.word (s/2+s%2)]) :=
  arithmetic_run .nonDecisionThreshold n t c r s (s/2+s%2) hs (halfRead _ _ _ hs rfl)

end Inv40.Main
