import Inv32QuoteInCall
import Inv32ObservedContext
/-! The public harness quotes on main return one word. `publicQuote` turns a terminating entry-point
body into the observed `Inv32Source.quote` outcome. -/
open SolidCore.Solidity.Source Inv32Division Inv32Dispatch Inv32Exit Inv32Observed
namespace Inv32MainObserved

def input : Direction → String | .forward => "amountIn" | .inverse => "amountOut"
def output : Direction → String | .forward => "amountOut" | .inverse => "amountIn"
def frame (d : Direction) (x y a f : Nat) : Frame :=
  [("reserveIn",.word x),("reserveOut",.word y),(input d,.word a),("feeBps",.word f),(output d,.word 0)]

theorem accepts (d : Direction) : (selected d).acceptsValue ctx.value = true := by cases d <;> native_decide
theorem params (d : Direction) :
    (selected d).params = Inv32Internal.wordBindings ["reserveIn","reserveOut",input d,"feeBps"] :=
  Inv32Internal.wordBindingsOf _ _ (by cases d <;> native_decide)
theorem returns (d : Direction) : (selected d).returns = Inv32Internal.wordBindings [output d] :=
  Inv32Internal.wordBindingsOf _ _ (by cases d <;> native_decide)
theorem frameOk (d : Direction) (x y a f : Nat) :
    (selected d).initialFrame? (args x y a f) = some (frame d x y a f) := by
  unfold FunctionDef.initialFrame? FunctionDef.returnDefaultBindings
  rw [params,returns]
  simp [args,Inv32Internal.wordBindings,BindingDecl.bindArgs?,BindingDecl.bindArg?,BindingDecl.defaultBinding,
    Ty.coerceValue?,Ty.defaultValue,frame]
theorem bodyResult (d : Direction) (r : Runtime) (q : Nat) :
    (selected d).callBodyResult State.empty (.returned r [.word q]) =
      .returned {r.state with constructorOutput? := none, rawReturnData? := none} [.word q] := by
  simp [FunctionDef.callBodyResult,FunctionDef.coerceReturnValues,returns,Inv32Internal.wordBindings,
    coerceReturnBindings,coerceReturnBindings.coerce,Ty.coerceValue?,Runtime.derefMemoryValueDeep,
    Runtime.derefMemoryValueWithFuel,Bind.bind,Except.bind,Value.untagFixedBytes]

def observation : Option Nat → Inv32Source.Outcome
  | none => .reverted
  | some q => .returned q

theorem publicQuote (d : Direction) (x y a f : Nat) (o : Option Nat)
    (run : Terminates initial (words o)
      (Stmt.eval 50000 model.core.table ctx (initial.withFrame (frame d x y a f)) (selected d).body)) :
    Inv32Source.quote (method d) x y a f = observation o := by
  rw [quoteExecutesSelectedBody]
  change observe ((selected d).call? 50000 model.core.table ctx State.empty (args x y a f)) = _
  have entry : (selected d).evalBodyEntry 50000 model.core.table ctx State.empty (args x y a f) =
      some (Stmt.eval 50000 model.core.table ctx (initial.withFrame (frame d x y a f)) (selected d).body) := by
    unfold FunctionDef.evalBodyEntry
    rw [ite_eq_left (accepts d),frameOk]; rfl
  unfold FunctionDef.call? FunctionDef.call
  rw [entry]
  cases o with
  | none =>
    obtain ⟨nr,e,ev⟩ := run
    rw [ev]; rfl
  | some q =>
    obtain ⟨nr,_,ev⟩ := run
    change Stmt.eval 50000 _ _ _ _ = pure (Result.returned nr [.word q]) at ev
    rw [ev]
    change observe (some ((selected d).callBodyResult State.empty (.returned nr [.word q]))) = _
    rw [bodyResult]; rfl

theorem forwardExecution (x y g f : Nat) (hx : x<R) (hy : y<R) (hg : g<R) (hf : f<R) :
    Inv32Source.quote "quoteExactInput" x y g f = observation (Inv32.quoteExactInput x y g f) := by
  apply publicQuote .forward
  rw [Inv32MainBodies.WrapIn.checkedBody]
  exact Inv32QuoteInCall.wrapper 49693 ctx initial x y g f hx hy hg hf

theorem forwardRefines : Inv32Source.ForwardRefines := by
  intro x y g f out hx hy hg hf
  unfold Inv32Source.returnsAmount
  rw [forwardExecution x y g f hx hy hg hf]
  cases Inv32.quoteExactInput x y g f <;> simp [observation]

end Inv32MainObserved
