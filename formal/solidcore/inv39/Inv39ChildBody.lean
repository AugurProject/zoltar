import Inv39MotionCall
import Inv39GetterBinding
import Inv39SupplyEvents
open SolidCore.Solidity.Source Inv32Shapes Inv03.Bodies
namespace Inv39.Child
/-- Supply-changing entry point: `mint` or `burn`. -/
abbrev Kind := SupplyEvents.Kind
/-- Public function name of each supply-changing entry point. -/
def entryName : Kind → String | .mint => "mint" | .burn => "burn"
/-- Balance motion performed by each supply-changing entry point. -/
def motion : Kind → Motion.Kind | .mint => .mint | .burn => .burn
/-- Pattern for the Zoltar-only caller requirement. -/
def authority : Pattern Stmt := ⟨.requireStmt (.binary .eq .caller (.immutable "zoltar")) (some "ReputationToken caller must be the Zoltar contract"),
  fun | .requireStmt (.binary .eq .caller (.immutable "zoltar")) (some "ReputationToken caller must be the Zoltar contract") => true | _ => false,
  by intro x h; dsimp only at h; split at h <;> simp_all⟩
/-- Pattern for the internal `_mint` or `_burn` call on `account` and `valueAttoRep`. -/
def go (k : Kind) := block [Stmt_varDecl Motion.addressTy (lit "_ic_arg_0") (Option_some (varP "account")),
  decl "_ic_arg_1" (Option_some (wvar "valueAttoRep")),
  Stmt_captureReturn List_nil (Stmt_internalCall List_nil (lit (Motion.key (motion k))) (seq [varP "_ic_arg_0",varP "_ic_arg_1"]))]
/-- Pattern for the `Mint` or `Burn` event emitted after the motion. -/
def logged (k : Kind) : Pattern Stmt := match k with
  | .mint => ⟨.emitEvent "Mint" [.var "account",.var "valueAttoRep"],
      fun | .emitEvent "Mint" [.var "account",.var "valueAttoRep"] => true | _ => false,
      by intro x h; dsimp only at h; split at h <;> simp_all⟩
  | .burn => ⟨.emitEvent "Burn" [.var "account",.var "valueAttoRep",.storageRead .load "totalTheoreticalSupplyAttoRep" []],
      fun | .emitEvent "Burn" [.var "account",.var "valueAttoRep",.storageRead .load "totalTheoreticalSupplyAttoRep" []] => true | _ => false,
      by intro x h; dsimp only at h; split at h <;> simp_all⟩
/-- Local capturing the return of internal `totalSupply()`. -/
abbrev supplyRet := "_ret_totalSupply_0"
/-- Hoisted temporary holding the current total supply. -/
abbrev tmp := "_sol_hoist_0"
/-- Pattern that reads `totalSupply()` into the hoisted temporary. -/
def fetch := block [decl supplyRet Option_none,
  Stmt_captureReturn (seq [lit supplyRet]) (Stmt_internalCall (seq [lit supplyRet]) (lit "__internal_totalSupply()#[]") List_nil),
  assign tmp (varP supplyRet)]
/-- Pattern requiring `totalSupply() + valueAttoRep <= totalTheoreticalSupplyAttoRep` before minting. -/
def mintGuard := block [decl tmp Option_none,fetch,decl "#view1586" (Option_some (wvar tmp)),
  decl "#operand1587" (Option_some (wvar "valueAttoRep")),
  decl "#operand1588" (Option_some (Inv03.Bodies.clean (Inv03.Bodies.clean (Expr_binary BinaryOp_add (wvar "#view1586") (wvar "#operand1587"))))),
  decl "#operand1589" (Option_some (Inv03.Bodies.clean (Getter.ref "totalTheoreticalSupplyAttoRep"))),
  Stmt_requireStmt (Expr_binary BinaryOp_le (wvar "#operand1588") (wvar "#operand1589")) (Option_some (lit "Mint exceeds theoretical supply"))]
/-- Pattern for `totalTheoreticalSupplyAttoRep -= valueAttoRep` after burning. -/
def cost := Stmt_exprStmt (supplyOp BinaryOp_sub theoretical.name "valueAttoRep")
/-- Body pattern of each entry after the authority check: cap check, motion and event for `mint`; motion, theoretical-supply reduction and event for `burn`. -/
def effects : Kind → Pattern Stmt
  | .mint => block [mintGuard,go .mint,logged .mint]
  | .burn => block [go .burn,cost,logged .burn]
/-- Expected lowered body of `mint` or `burn`. -/
def shape (k : Kind) := block [Stmt_skip,param "valueAttoRep",block [block [authority,Stmt_captureReturn List_nil (effects k)]]]
/-- Whether a function has parameters `account` and `valueAttoRep` and no returns. -/
def metaOk (f : FunctionDef) := match f.params,f.returns with
  | [⟨"account",.address,false⟩,⟨"valueAttoRep",.uint256,false⟩],[] => true | _,_ => false
/-- The model's public `mint` or `burn` function. -/
def func (k : Kind) := model.core.findFunctionByName? (entryName k)
private def test (k : Kind) := ((func k).map fun f => metaOk f && (shape k).test f.body) == some true
private theorem all : test .mint && test .burn := by native_decide
private theorem certify (k : Kind) (o : Option FunctionDef) (h : (o.map fun f => metaOk f && (shape k).test f.body)=some true) :
    ∃ f, o=some f ∧ f.params=[⟨"account",.address,false⟩,⟨"valueAttoRep",.uint256,false⟩] ∧ f.returns=[] ∧ f.body=(shape k).value := by
  cases o with
  | none => contradiction
  | some f =>
    simp only [Option.map_some,Option.some.injEq,Bool.and_eq_true] at h
    obtain ⟨m,b⟩ := h
    refine ⟨f,rfl,?_,?_,(shape k).sound _ b⟩ <;> unfold metaOk at m <;> split at m <;> simp_all
set_option maxHeartbeats 2000000 in
theorem linked (k : Kind) : ∃ f, func k=some f ∧ f.params=[⟨"account",.address,false⟩,⟨"valueAttoRep",.uint256,false⟩] ∧
    f.returns=[] ∧ f.body=(shape k).value := by
  apply certify
  have found := all
  simp only [test,Bool.and_eq_true,beq_iff_eq] at found
  cases k <;> first | exact found.1 | exact found.2
end Inv39.Child
