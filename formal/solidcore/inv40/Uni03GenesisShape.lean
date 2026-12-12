import Uni03ForkAccountingCurrent
open SolidCore.Solidity.Source Inv32Shapes Inv03.Bodies
namespace Uni03.Genesis
abbrev model := Uni03.model
abbrev burnKey := "__internal__burnRep(address,address,uint256)#[SolidCore.Solidity.Ty.user { segments := [\"ReputationToken\"] },\n SolidCore.Solidity.Ty.address false,\n SolidCore.Solidity.Ty.uint 256]"
abbrev transferKey := "__internal___library_SafeERC20Ops_safeTransferFrom(address,address,address,uint256)#[SolidCore.Solidity.Ty.user { segments := [\"IERC20\"] },\n SolidCore.Solidity.Ty.address false,\n SolidCore.Solidity.Ty.address false,\n SolidCore.Solidity.Ty.uint 256]"
def burn? := model.core.findFunctionByName? burnKey
theorem burnPresent : burn?.isSome := by native_decide
def burn := burn?.get burnPresent
private def afterTransfer? : Stmt → Option Stmt
  | .block [_,_,_,.block [.ifElse (.binary .eq (.var "reputationToken") (.immutable "genesisReputationToken"))
      (.block [.block [_,_,_,_,.captureReturn [] (.internalCall [] key
        [.var "_ic_arg_0",.var "_ic_arg_1",.var "_ic_arg_2",.var "_ic_arg_3"])],after]) _]] =>
      if key=transferKey then some after else none
  | _ => none
def after? := afterTransfer? burn.body
theorem afterPresent : after?.isSome := by native_decide
def after := after?.get afterPresent

def forkTime : Pattern Expr where
  value := .index (.storageIndex "universes" (.word 0)) (.word 0)
  test | .index (.storageRead .element "universes" [.word 0]) (.word 0) => true | _ => false
  sound s h := by split at h <;> first | rfl | contradiction

def scalar (name : String) : Pattern Expr where
  value := .storage name
  test | .storageRead .header field [] => field==name | _ => false
  sound s h := by split at h <;> simp_all [Expr.storage]
def update (op : Pattern BinaryOp) (name : String) :=
  Stmt_exprStmt (Expr_assignment (Option_some op) (Option_some (ValueCleanup_uint (lit 256)))
    (scalar name) (varP "amountAttoRep"))
def ne : Pattern BinaryOp where
  value := .ne
  test | .ne => true | _ => false
  sound s h := by split at h <;> first | rfl | contradiction

def program := block [decl "#read3485" (Option_some (clean forkTime)),
  Stmt_ifElse (Expr_binary ne (wvar "#read3485") (Expr_word (lit 0)))
    (update BinaryOp_sub "frozenGenesisTheoreticalSupply") (update BinaryOp_add "burnedGenesisAttoRep")]
theorem source : after=program.value := program.sound _ (by native_decide)
#print axioms source
end Uni03.Genesis
