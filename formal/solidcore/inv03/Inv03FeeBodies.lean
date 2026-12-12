import Inv03SettlementMath
import Inv03Bodies

open SolidCore.Solidity SolidCore.Solidity.Source Inv32Shapes
namespace Inv03.Bodies

def feeKey := "__internal___library_SecurityPoolSettlementMath_feeBudget(uint256,uint256,uint256,uint256,uint256)#[SolidCore.Solidity.Ty.uint 256,\n SolidCore.Solidity.Ty.uint 256,\n SolidCore.Solidity.Ty.uint 256,\n SolidCore.Solidity.Ty.uint 256,\n SolidCore.Solidity.Ty.uint 256]"

abbrev feeRet := "_ret___library_SecurityPoolSettlementMath_feeBudget_0"

def difference := clean (clean (Expr_binary BinaryOp_sub (wvar "questionUnits") (wvar "reservedUnits")))

/-- Lowered body pattern of `feeBudget`: reserve cash at the minimum rate, return zero when the
question cannot cover it and otherwise return the units above the reserve. -/
def feeBody := block [param "questionUnits",param "supply",param "minimumRate",param "net",param "totalUnits",
  Stmt_skip,block [Stmt_ifElse (zeros "net" "totalUnits") (ret (num 0)) Stmt_skip,
    decl tmp Option_none,mulDiv (wvar "supply") (wvar "minimumRate") (num (10^18)) (enumWord 1),
    decl "reservedCash" (Option_some copied),rawCheck,
    decl tmp Option_none,mulDiv (wvar "reservedCash") (scaledUnits "totalUnits") (wvar "net") (enumWord 1),
    decl "reservedUnits" (Option_some copied),
    Stmt_ifElse (Expr_binary BinaryOp_gt (wvar "questionUnits") (wvar "reservedUnits"))
      (ret difference) (ret (num 0))]]

theorem feeSignature : Inv32Library.LinkAt model.core.table feeKey
    [.word "questionUnits",.word "supply",.word "minimumRate",.word "net",.word "totalUnits"]
    [.word "_ret0"] feeBody.value :=
  Inv32Library.linkAt _ _ _ _ _ (by native_decide) ((Option_some feeBody).sound _ (by native_decide))

end Inv03.Bodies
