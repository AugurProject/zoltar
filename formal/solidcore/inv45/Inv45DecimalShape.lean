import Inv45Decimal
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Shapes Inv03.Bodies
namespace Inv45.Decimal
/-- Function-table key of the lowered `DecimalStrings.toString`. -/
abbrev key := "__internal___library_DecimalStrings_toString(uint256)#[SolidCore.Solidity.Ty.uint 256]"
/-- Name of the `toString` parameter. -/
abbrev number := "absoluteValue"
/-- Pattern for the byte-string literal `bs`. -/
def bytesLiteral (bs : List Nat) : Pattern Source.Expr where
  value:=.byteArray bs
  test | .byteArray v=> v==bs | _=>false
  sound v h := by split at h <;> simp_all
/-- Pattern for the test `name != 0`. -/
def notZero (name : String) := Expr_binary (⟨.ne,(fun | .ne=>true | _=>false),by intro v h;cases v <;> simp_all⟩) (wvar name) (num 0)
/-- Pattern for `name++` when `incr`, otherwise `name--`. -/
def adjust (incr : Bool) (name : String) : Pattern Source.Stmt where
  value:=.exprStmt (.incDec (if incr then .add else .sub) true (some (.uint 256)) (.var name))
  test
    | .exprStmt (.incDec .add true (some (.uint 256)) (.var s)) => incr && s==name
    | .exprStmt (.incDec .sub true (some (.uint 256)) (.var s)) => !incr && s==name
    | _=>false
  sound v h:= by split at h <;> cases incr <;> simp_all
/-- Pattern for `new bytes(name)`. -/
def allocBytes (name : String) : Pattern Source.Expr where
  value:=.newBytes (.var name)
  test | .newBytes (.var s)=> s==name | _=>false
  sound v h:= by split at h <;> simp_all
/-- Pattern declaring the memory bytes local `name` with initializer `e`. -/
def mem (name : String) (e : Pattern (Option Source.Expr)) : Pattern Source.Stmt where
  value:=.memoryVarDecl .bytesCalldata name e.value
  test | .memoryVarDecl .bytesCalldata s v=> s==name && e.test v | _=>false
  sound v h:= by
    split at h
    next s v => simp only [Bool.and_eq_true,beq_iff_eq] at h;rw [h.1,e.sound _ h.2]
    next => contradiction
/-- Pattern localizing the bytes return slot `_ret0` into memory. -/
def initRet : Pattern Source.Stmt where
  value:=.memoryLocalize .bytesCalldata "_ret0"
  test | .memoryLocalize .bytesCalldata "_ret0"=>true | _=>false
  sound v h:= by split at h <;> simp_all
/-- Pattern for the `bytes1` cast. -/
def digitCast := Expr_castOp (⟨.fixedBytes 1,(fun | .fixedBytes 1=>true | _=>false),by intro v h;dsimp only at h;split at h <;> simp_all⟩) (lit 1)
/-- Pattern for the `uint8` conversion cast. -/
def u8 := Expr_castOp CastKind_uintCast (lit 8)
/-- Pattern for the `uint8` cleanup cast. -/
def c8 := Expr_castOp CastKind_uintCleanup (lit 8)
/-- Pattern for the lowered `bytes1(uint8(48 + uint8(absoluteValue % 10)))`. -/
def encodedDigit :=
  let rem := MulDiv.twice (MulDiv.twice (Expr_binary BinaryOp_mod (wvar number) (num 10)))
  digitCast (u8 (c8 (c8 (Expr_binary BinaryOp_add (u8 (num 48)) (u8 rem)))))
/-- Pattern for `buffer[digits] = e`. -/
def writeByte (e : Pattern Source.Expr) : Pattern Source.Stmt where
  value:=.assign (.index (.var "buffer") (.var "digits")) e.value
  test | .assign (.index (.var "buffer") (.var "digits")) v=>e.test v | _=>false
  sound v h:= by
    split at h
    next e' => rw [e.sound _ h]
    next => contradiction
/-- Pattern for the compound assignment `name /= 10`. -/
def divide (name : String) := MulDiv.compound name BinaryOp_div (num 10)
/-- Pattern for the body of the digit-counting loop. -/
def countBody := block [adjust true "digits",divide "tempValue"]
/-- Pattern for the loop counting the digits of `tempValue`. -/
def countLoop := Stmt_whileLoop (notZero "tempValue") countBody
/-- Pattern for the body of the digit-writing loop. -/
def digitBody := block [adjust false "digits",writeByte encodedDigit,divide number]
/-- Pattern for the loop writing digits from least significant. -/
def digitLoop := Stmt_whileLoop (notZero number) digitBody
/-- Statement patterns of the `toString` body block. -/
def data := [Stmt_ifElse (MulDiv.equalZero (wvar number)) (ret (bytesLiteral [48])) Stmt_skip,
  Add.fromVar "tempValue" (wvar number),decl "digits" Option_none,countLoop,
  mem "buffer" (Option_some (allocBytes "digits")),digitLoop,ret (varP "buffer")]
/-- Pattern for the lowered body of `DecimalStrings.toString`. -/
def body := block [param number,initRet,block data]
/-- Lookup of `toString` in the checked model's function table. -/
def fn? := model.core.table.lookup? key
theorem present : fn?.isSome := by native_decide
/-- The lowered `toString` function, present by `present`. -/
def fn := fn?.get present
theorem source : fn.body=body.value := body.sound _ (by native_decide)
end Inv45.Decimal
