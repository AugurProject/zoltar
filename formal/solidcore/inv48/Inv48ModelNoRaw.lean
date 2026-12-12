import Inv48Model
import Inv48NoRawReturn
open SolidCore.Solidity.Source EvmCompiler.Simulation
namespace Inv48.ModelNoRaw
open Inv48.NoRawReturn

/-- The authenticated historical model contains no native inline Yul, so no
evaluation in its function table can end in a raw-byte return. -/
theorem tableFree : TableFree Inv48.Source.model.core.table := tableFreeOf (by native_decide)

theorem functionsFree :
    Inv48.Source.model.core.functions.all (fun f => yulFree f.body) = true := by native_decide

theorem selectedMem {selector : Nat} {fn : FunctionDef}
    (selected : Inv48.Source.model.core.findFunctionBySelector? selector = some fn) :
    fn ∈ Inv48.Source.model.core.functions :=
  List.mem_of_find?_eq_some selected

theorem namedMem {name : String} {fn : FunctionDef}
    (found : Inv48.Source.model.core.findFunctionByName? name = some fn) :
    fn ∈ Inv48.Source.model.core.functions :=
  List.mem_of_find?_eq_some found

/-- A completed evaluation of any model function body never ends in a raw-byte return. -/
theorem body (fuel : Nat) (c : Context) (r : Runtime) (fn : FunctionDef)
    (trace : Interaction.Transcript) (res : Result)
    (mem : fn ∈ Inv48.Source.model.core.functions)
    (exec : Interaction.Executes (Stmt.eval fuel Inv48.Source.model.core.table c r fn.body)
      trace (.ok res)) : raw res = false :=
  eval _ tableFree fuel c r _ (List.all_eq_true.mp functionsFree _ mem) _ _ exec

/-- A completed external body entry of any model function never ends in a raw-byte return. -/
theorem entry (fuel : Nat) (c : Context) (fn : FunctionDef) (state : State) (args : List Value)
    (tree : SolI Result) (trace : Interaction.Transcript) (r : Result)
    (mem : fn ∈ Inv48.Source.model.core.functions)
    (built : fn.evalBodyEntry fuel Inv48.Source.model.core.table c state args = some tree)
    (exec : Interaction.Executes tree trace (.ok r)) : raw r = false := by
  unfold FunctionDef.evalBodyEntry at built
  split at built
  · split at built
    · cases built
      exact eval _ tableFree fuel _ _ _ (List.all_eq_true.mp functionsFree _ mem) _ _ exec
    · cases built
  · cases built
    cases exec
    rfl

end Inv48.ModelNoRaw
