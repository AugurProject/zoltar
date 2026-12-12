import Inv02MainMath

open SolidCore.Solidity.Source Inv32Hoist Inv32FloorStart

namespace Inv02.Main

abbrev arg0 := "_ic_arg_0"
abbrev arg1 := "_ic_arg_1"
abbrev arg2 := "_ic_arg_2"

def argv : List Expr := [.var arg0, .var arg1, .var arg2]

def hoist3 (dst ret key : String) (x y z : Expr) : Stmt := .block [
  .varDecl .uint256 arg0 (some x), .varDecl .uint256 arg1 (some y),
  .varDecl .uint256 arg2 (some z), .varDecl .uint256 ret none,
  .captureReturn [ret] (.internalCall [ret] key argv), .assign (.var dst) (.var ret)]

def temps (r : Runtime) (dst ret : String) (out x y z value : Nat) :=
  let start := (Inv32OneArg.store r dst out).pushScope
  let a := start.declareLocal arg0 (.word x)
  let b := a.declareLocal arg1 (.word y)
  (b.declareLocal arg2 (.word z)).declareLocal ret (.word value)

def HoistInputs (c : Context) (r : Runtime) (dst : String) (ex ey ez : Expr) (x y z : Nat) :=
  let start := (Inv32OneArg.store r dst 0).pushScope
  ex.eval c start = pure (.word x, start) ∧
  ey.eval c (start.declareLocal arg0 (.word x)) =
    pure (.word y, start.declareLocal arg0 (.word x)) ∧
  ez.eval c ((start.declareLocal arg0 (.word x)).declareLocal arg1 (.word y)) =
    pure (.word z, (start.declareLocal arg0 (.word x)).declareLocal arg1 (.word y))

local macro "writeTemps" : tactic => `(tactic|
  simp [temps, Inv32OneArg.store, arg0, arg1, arg2, Runtime.declareLocal, Runtime.pushScope,
    Runtime.assignLocal?, Runtime.lookupLocal?, LocalEnv.declare, LocalEnv.lookup?, LocalEnv.assign?,
    Frame.lookup?, Frame.assign?, Value.coerceLike?, *])

/-- The compiler's three-word hoist, independently of the helper it calls. -/
theorem hoist3_run (n : Nat) (t : FunctionTable) (c : Context) (r : Runtime)
    (dst ret key : String) (ex ey ez : Expr) (x y z out : Nat)
    (inputs : HoistInputs c r dst ex ey ez x y z)
    (n0 : arg0 ≠ dst) (n1 : arg1 ≠ dst) (n2 : arg2 ≠ dst) (nr : ret ≠ dst)
    (call : Stmt.eval (n+1) t c (temps r dst ret 0 x y z 0)
      (.internalCall [ret] key argv) = internalCallAssign (temps r dst ret 0 x y z 0) [ret] [.word out]) :
    Stmt.eval (n+3) t c (Inv32OneArg.store r dst 0) (hoist3 dst ret key ex ey ez) =
      pure (.normal (Inv32OneArg.store r dst out)) := by
  let start := (Inv32OneArg.store r dst 0).pushScope
  let a := start.declareLocal arg0 (.word x)
  let b := a.declareLocal arg1 (.word y)
  let d := b.declareLocal arg2 (.word z)
  have X := declEval (n+1) t c start arg0 .uint256 ex x inputs.1 (by rw [Ty.coerceValue?])
  have Y := declEval (n+1) t c a arg1 .uint256 ey y inputs.2.1 (by rw [Ty.coerceValue?])
  have Z := declEval (n+1) t c b arg2 .uint256 ez z inputs.2.2 (by rw [Ty.coerceValue?])
  have init := zero (n+1) t c d ret
  have putRet : (temps r dst ret 0 x y z 0).assignLocal? ret (.word out) =
      some (temps r dst ret 0 x y z out) := by
    cases eqn : r.locals <;> writeTemps
  have taken := takeReturn _ _ _ _ _ _ _ _ _ call putRet
  have copy : Stmt.evalList (n+2) t c (temps r dst ret 0 x y z out)
      [.assign (.var dst) (.var ret)] = pure (.normal (temps r dst ret out x y z out)) := by
    apply lastCopy _ _ _ _ _ _ _ 0 out
    all_goals cases eqn : r.locals <;> writeTemps
  exact block _ _ _ _ _ _ ((seqStep _ _ _ _ _ _ _ X).trans
    ((seqStep _ _ _ _ _ _ _ Y).trans ((seqStep _ _ _ _ _ _ _ Z).trans
    ((seqStep _ _ _ _ _ _ _ init).trans ((seqStep _ _ _ _ _ _ _ taken).trans copy)))))

def wordFrame (r : Runtime) (p0 p1 p2 : String) (x y z : Nat) :=
  r.withFrame [(p0, .word x), (p1, .word y), (p2, .word z), ("_ret0", .word 0)]

/-- Invoke a linked pure helper and restore the caller's lexical frame. -/
theorem call3 (n : Nat) (t : FunctionTable) (c : Context) (r : Runtime)
    (key : String) (fn : InternalFunction) (ret p0 p1 p2 : String) (x y z out : Nat)
    (found : t.lookup? key = some fn)
    (params : fn.params = Inv32Internal.wordBindings [p0, p1, p2])
    (returns : fn.returns = Inv32Internal.wordBindings ["_ret0"])
    (X : r.lookupLocal? arg0 = some (.word x))
    (Y : r.lookupLocal? arg1 = some (.word y))
    (Z : r.lookupLocal? arg2 = some (.word z))
    (run : let inner := wordFrame {r with locals := []} p0 p1 p2 x y z
      Stmt.eval n t {c with checked := true} inner fn.body = pure (.returned inner [.word out])) :
    Stmt.eval (n+1) t c r (.internalCall [ret] key argv) = internalCallAssign r [ret] [.word out] := by
  let inner := wordFrame {r with locals := []} p0 p1 p2 x y z
  have enter : internalCallEnter? fn [.word x, .word y, .word z] r = some (inner, r.locals) := by
    unfold internalCallEnter? InternalFunction.initialFrame? InternalFunction.returnDefaultBindings
    rw [params, returns]
    simp [Inv32Internal.wordBindings, BindingDecl.bindArgsRef?, BindingDecl.bindArgRef?,
      BindingDecl.bindArg?, BindingDecl.defaultBinding, Ty.coerceValue?, Ty.defaultValue,
      inner, wordFrame, Runtime.withFrame]
  change Stmt.eval (n+1) t c r (.internalCall [ret] key [.var arg0, .var arg1, .var arg2]) = _
  rw [Inv32Internal.call _ _ _ _ _ _ _ _ _ _ _ _ _
    (Inv32FloorCall.args _ _ _ _ _ _ _ _ X Y Z) found enter run]
  change internalCallFinish fn [ret] r.locals (.returned inner [.word out]) = _
  have restore : {inner with locals := r.locals} = r := rfl
  have result : coerceReturnBindingsRef fn.returns inner [.word out] = .ok [.word out] := by
    rw [returns]
    simp [coerceReturnBindingsRef, coerceReturnBindingsRef.coerce, Inv32Internal.wordBindings,
      Runtime.derefMemoryValueDeep, Runtime.derefMemoryValueWithFuel, Ty.coerceValue?, Bind.bind, Except.bind]
  simp only [internalCallFinish, List.isEmpty_cons, Bool.false_eq_true, ite_false, result, restore]

end Inv02.Main
