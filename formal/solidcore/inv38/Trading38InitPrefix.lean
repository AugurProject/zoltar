import Trading38InitGuardShape
open SolidCore.Solidity.Source
namespace Trading38.Initializer
def initializer? := pairModel.core.findFunctionByName? "initialize"
private theorem present : initializer?.isSome := by native_decide
def initializer := initializer?.get present
/-- The suffix is left untouched, including all lifecycle and foreign calls. -/
def fullProgram (rest : List Stmt) : Stmt :=
 .block [.assign (.var "yesAmount") (.castOp .uintCleanup 256 (.var "yesAmount")),.assign (.var "noAmount") (.castOp .uintCleanup 256 (.var "noAmount")),.assign (.var "minLiquidity") (.castOp .uintCleanup 256 (.var "minLiquidity")),.skip,
    .assign (.var "deadline") (.castOp .uintCleanup 256 (.var "deadline")),.skip,
    .block [.block [
      .requireStmt (.unary .logicalNot (.storageRead .ref "entered" [])) (some "Reentrant call"),
      .assign (.storage "entered") (.word 1),
      .captureReturn ["liquidity"] (.block [
        .varDecl .uint256 "_sol_mod_arg0" (some (.castOp .uintCleanup 256 (.var "deadline"))),
        .varDecl .uint256 "_sol_mod_param0" (some (.castOp .uintCleanup 256 (.var "_sol_mod_arg0"))),
        .block [.requireStmt (.binary .le
            (.castOp .uintCleanup 256 (.env .blockTimestamp)) (.castOp .uintCleanup 256 (.var "_sol_mod_param0")))
            (some "Deadline expired"),
          .captureReturn ["liquidity"] (.block ( .block [
          .varDecl .uint256 "_sol_hoist_0" none,
          .block [.varDecl .uint256 "_ret_totalSupply_0" none,
            .captureReturn ["_ret_totalSupply_0"]
              (.internalCall ["_ret_totalSupply_0"] "__internal_totalSupply()#[]" []),
            .assign (.var "_sol_hoist_0") (.var "_ret_totalSupply_0")],
          .varDecl .uint256 "#view45973" (some (.castOp .uintCleanup 256 (.var "_sol_hoist_0"))),
          .requireStmt (.binary .eq (.castOp .uintCleanup 256 (.var "#view45973")) (.word 0))
            (some "Already initialized")] :: rest))]]),
      .assign (.storage "entered") (.word 0)]]]
private def suffix? : Stmt → Option (List Stmt)
  | .block [.assign (.var "yesAmount") (.castOp .uintCleanup 256 (.var "yesAmount")),.assign (.var "noAmount") (.castOp .uintCleanup 256 (.var "noAmount")),.assign (.var "minLiquidity") (.castOp .uintCleanup 256 (.var "minLiquidity")),.skip,
    .assign (.var "deadline") (.castOp .uintCleanup 256 (.var "deadline")),.skip,
    .block [.block [
      .requireStmt (.unary .logicalNot (.storageRead .ref "entered" [])) (some "Reentrant call"),
      .assign (.storage "entered") (.word 1),
      .captureReturn ["liquidity"] (.block [
        .varDecl .uint256 "_sol_mod_arg0" (some (.castOp .uintCleanup 256 (.var "deadline"))),
        .varDecl .uint256 "_sol_mod_param0" (some (.castOp .uintCleanup 256 (.var "_sol_mod_arg0"))),
        .block [.requireStmt (.binary .le
            (.castOp .uintCleanup 256 (.env .blockTimestamp)) (.castOp .uintCleanup 256 (.var "_sol_mod_param0")))
            (some "Deadline expired"),
          .captureReturn ["liquidity"] (.block ( .block [
          .varDecl .uint256 "_sol_hoist_0" none,
          .block [.varDecl .uint256 "_ret_totalSupply_0" none,
            .captureReturn ["_ret_totalSupply_0"]
              (.internalCall ["_ret_totalSupply_0"] "__internal_totalSupply()#[]" []),
            .assign (.var "_sol_hoist_0") (.var "_ret_totalSupply_0")],
          .varDecl .uint256 "#view45973" (some (.castOp .uintCleanup 256 (.var "_sol_hoist_0"))),
          .requireStmt (.binary .eq (.castOp .uintCleanup 256 (.var "#view45973")) (.word 0))
            (some "Already initialized")] :: rest))]]),
      .assign (.storage "entered") (.word 0)]]] => some rest
  | _ => none
private theorem suffixSound (body : Stmt) : (suffix? body).isSome → ∃ rest,body=fullProgram rest := by
  fun_cases suffix? body
  · intro _;exact ⟨_,rfl⟩
  · intro impossible;contradiction
/-- Exact current initializer prefix through the supply guard; no assertion about the suffix. -/
theorem sourcePrefix : ∃ rest,initializer.body=fullProgram rest :=
  suffixSound _ (by native_decide)
end Trading38.Initializer
