import Inv32Dispatch
import Inv32Division
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32Dispatch
namespace Inv32Observed
def ctx := {model.core.context with selfDispatch? := some (Source.ABI.selfDispatchHook 50000 model.core 0)}
def initial : Runtime :=
  let st := { State.empty with
    selfBalance := Shared.addWord (Shared.Account.balanceAt ctx.accountBalances ctx.self) ctx.value
    worldMutatedSinceAdoption := true }
  { state := st, locals := [] }
theorem checked : ctx.checked = true := by native_decide
end Inv32Observed
