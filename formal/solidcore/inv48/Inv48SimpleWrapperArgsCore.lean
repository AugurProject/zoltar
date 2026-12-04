import Inv48RequestGuardsRegistered
import Inv48WrapperArgsPublic
open SolidCore.Solidity.Source EvmCompiler.Simulation Inv32Shapes
namespace Inv48.SimpleWrapperArgs
set_option maxRecDepth 65536
set_option maxHeartbeats 20000000

/-- Function-table key of the internal settlement-callback gas-limit getter. -/
def getterKey := "__internal_getSettlementCallbackGasLimit()#[]"
/-- Return temporary the compiler assigns for the getter call. -/
def ret := "_ret_getSettlementCallbackGasLimit_0"
/-- Hoist temporary that carries the getter result into the request call. -/
def hoist := "_sol_hoist_0"
/-- Compiler-generated local holding the narrowed getter result. -/
def viewName := "#view47617"
/-- Internal call to the gas-limit getter, capturing its return into `ret`. -/
def getterCall : Stmt := .captureReturn [ret] (.internalCall [ret] getterKey [])
/-- Getter block: declare `ret`, call the getter and copy the result into `hoist`. -/
def getterBlock : Stmt := .block [ .varDecl .uint256 ret none, getterCall,
  .assign (.var hoist) (.var ret)]
/-- Initialized local declaration `ty name := expr`. -/
def temp (ty : Ty) (name : String) (expr : Expr) : Stmt := .varDecl ty name (some expr)
/-- Argument temporaries the wrapper declares before calling `_requestPrice`. -/
def requestPrefix : List Stmt := [temp .address "_ic_arg_0" .caller,
  temp .uint256 "_ic_arg_1" (.castOp .uintCleanup 256 (.var "proposedRepPerEthPrice")),
  temp .uint256 "_ic_arg_2" (.castOp .uintCleanup 256 (.var "requestedInitialAttoWeth")),
  temp .uint256 "_ic_arg_3" (.castOp .uintCleanup 256 (.var "bountyAttoEth")),
  temp .uint256 "_ic_arg_4" (.castOp .uintCleanup 32 (.var viewName)),
  .varDecl .uint256 "_ret__requestPrice_0" none]
/-- Statements before the request block: the getter hoist, its narrowing and a fresh `hoist`. -/
def beforeRequest : List Stmt := [.varDecl .uint256 hoist none,getterBlock,
  temp .uint256 viewName (.castOp .uintCleanup 32 (.var hoist)),
  .varDecl .uint256 hoist none]
/-- Internal call from the wrapper to `_requestPrice` with the five argument temporaries. -/
def call : Stmt := .internalCall ["_ret__requestPrice_0"] Inv48.RequestQuote.requestKey
  Inv48.WrapperArgs.callArgs

/-- Runtime at the request call: the argument frame and the getter-hoist frame pushed over `r`. -/
def prepared (c : Context) (r : Runtime) (p a b : Nat) : Runtime :=
  {r with locals :=
    [("_ret__requestPrice_0",.word 0),("_ic_arg_4",.word 4000000),
     ("_ic_arg_3",.word b),("_ic_arg_2",.word a),("_ic_arg_1",.word p),
     ("_ic_arg_0",.word (SolidCore.Solidity.Shared.norm c.sender))] ::
    [(hoist,.word 0),(viewName,.word 4000000),(hoist,.word 4000000)] :: r.locals}

theorem preparedValues (c : Context) (r : Runtime) (p a b : Nat) :
    Inv48.WrapperArgs.TempValues (prepared c r p a b)
      (SolidCore.Solidity.Shared.norm c.sender) p a b 4000000 := by
  simp [Inv48.WrapperArgs.TempValues,prepared,Runtime.lookupLocal?,LocalEnv.lookup?,Frame.lookup?]

/-- Pattern for the getter body: return the constant gas limit 4000000 as `uint32`. -/
def getterBodyP := Stmt_block (seq [Stmt_skip,Stmt_block (seq [Stmt_returnValues
  (seq [Expr_castOp CastKind_uintCast (lit 32)
    (Expr_ternary (Expr_word (lit 1)) (Expr_word (lit 4000000)) (Expr_word (lit 4000000)))])])])
/-- Pattern for the getter's single `uint256` return binding `_ret0`. -/
def getterReturnsP := seq [Inv48.EscrowTrace.bindingPattern (lit "_ret0") Ty_uint256 (lit false)]
/-- Executable check that the generated table holds the getter matching these patterns. -/
def getterCheck : Bool := (Inv48.Source.model.core.table.lookup? getterKey).any fun fn =>
  fn.params.isEmpty && getterReturnsP.test fn.returns && getterBodyP.test fn.body

theorem checkedGetter : getterCheck = true := by native_decide

theorem getterMetadata : ∃ fn,
    Inv48.Source.model.core.table.lookup? getterKey = some fn ∧ fn.params = [] ∧
    fn.returns = [⟨"_ret0",.uint256,false⟩] ∧ fn.body = getterBodyP.value := by
  have h := checkedGetter
  cases found : Inv48.Source.model.core.table.lookup? getterKey with
  | none => simp [getterCheck,found] at h
  | some fn =>
    simp only [getterCheck,found,Option.any_some,Bool.and_eq_true] at h
    have empty : fn.params = [] := by simpa using h.1.1
    exact ⟨fn,rfl,empty,getterReturnsP.sound _ h.1.2,
      getterBodyP.sound _ h.2⟩

end Inv48.SimpleWrapperArgs
