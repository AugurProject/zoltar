import Uni04Selector
open SolidCore.Solidity SolidCore.Solidity.Source
namespace Uni04
private inductive Observation where
  | id : Nat → Nat → Nat → Observation
  | panic : Nat → Nat → Nat → Observation
  | empty : Nat → Nat → Observation
  deriving DecidableEq
private def fixtureState := (State.empty.storeSlot 7 123).storeSlot 42 456
private def observe (tree : Option (SolI CallResult)) : Option Observation := do
  let some tree := tree | none
  match SolI.runWith [] tree with
  | .ok (.returned state [.word value]) => return .id value (state.loadSlot 7) (state.loadSlot 42)
  | .ok (.reverted state (.panic code)) => return .panic code (state.loadSlot 7) (state.loadSlot 42)
  | .ok (.reverted state .empty) => return .empty (state.loadSlot 7) (state.loadSlot 42)
  | _ => none
private def sampleWith (sender sent timestamp parent outcome : Nat) :=
  let c := {model.core.context with sender := sender, value := sent, blockEnv := {model.core.context.blockEnv with timestamp := timestamp}}
  observe (model.callTargetWithContextTree 5000 (.selector selector) c fixtureState [.word parent,.word outcome])
private def sample := sampleWith 1 0 0

/-- Independent fixed ABI/Keccak values, context independence, dirty-parent panic and nonpayable rollback.
    Raw-value adapter fixtures do not assert calldata decoder behavior. -/
theorem boundaries :
    sample 0 0=some (.id 88623342331884936115652012281470192627306686999774871302273727543161544629 123 456) ∧
    sample 1 0=some (.id 291537992139825780244822693439958879401619554998703744156747546420545166973 123 456) ∧
    sample 1 1=some (.id 186460163502252061645808448354746827593118264769107673027056673929994729775 123 456) ∧
    sample 1 2=some (.id 20289805524454746938756130017610754263048464848390632679846014989158040288 123 456) ∧
    sample 452312848583266388373324160190187140051835877600158453279131187530910662655 115792089237316195423570985008687907853269984665640564039457584007913129639935=some (.id 252657875178480087783581209052652935344340373214760431159990918146595702783 123 456) ∧
    sampleWith 9 0 123456 1 0=some (.id 291537992139825780244822693439958879401619554998703744156747546420545166973 123 456) ∧
    sample (2^248) 0=some (.panic 17 123 456) ∧
    sampleWith 9 1 123456 1 0=some (.empty 123 456) := by native_decide

end Uni04
