import Inv08CursorExecution
import Inv08SearchGuards
open SolidCore.Solidity.Source Inv32Shapes Inv03.Bodies
namespace Inv08.Authority
/-- Function-table key of the inlined `SecurityPoolBoundClones.boundAddress()`. -/
def boundKey := "__internal___library_SecurityPoolBoundClones_boundAddress()#[]"
/-- Function-table key of the generated `capitalLedger()`. -/
def ledgerKey := "__internal_capitalLedger()#[]"
/-- Return variable of the inlined `boundAddress()` call. -/
abbrev bindingRet := "_ret___library_SecurityPoolBoundClones_boundAddress_0"
/-- Return variable of the `capitalLedger()` call. -/
abbrev ledgerRet := "_ret_capitalLedger_0"
/-- Pattern of the `address` type. -/
def addressTy : Pattern Ty := ⟨.address,fun | .address=>true | _=>false,by intro v h; dsimp only at h; split at h <;> simp_all⟩
/-- Pattern of the contract's own code bytes. -/
def selfCode : Pattern Expr := ⟨.envBytesLookup .accountCode .self,fun | .envBytesLookup .accountCode .self=>true | _=>false,
  by intro v h; dsimp only at h; split at h <;> simp_all⟩
/-- Pattern of `msg.sender`. -/
def caller : Pattern Expr := ⟨.caller,fun | .caller=>true | _=>false,by intro v h; dsimp only at h; split at h <;> simp_all⟩
/-- Pattern of the length of a byte expression. -/
def length (p : Pattern Expr) : Pattern Expr where
  value := .length p.value
  test | .length v => p.test v | _ => false
  sound v h := by
    split at h
    next e => rw [p.sound _ h]
    next => contradiction
/-- Pattern of the declaration binding `#extcode` to the contract's own code. -/
def memoryDecl : Pattern Stmt where
  value := .memoryVarDecl .bytesCalldata "#extcode" (some selfCode.value)
  test | .memoryVarDecl .bytesCalldata "#extcode" (some e) => selfCode.test e | _ => false
  sound v h := by
    split at h
    next e => rw [selfCode.sound _ h]
    next => contradiction
/-- Pattern of `x && y`. -/
def both (x y : Pattern Expr) := Expr_binary BinaryOp_boolAnd x y
/-- Binary expression pattern with operator `op`. -/
def bin (op : Pattern BinaryOp) := Expr_binary op
/-- Expression pattern under two 256-bit cleanups. -/
def dclean (e : Pattern Expr) := clean (clean e)
/-- Pattern of the clone check that the code length equals `offset + 20`. -/
def lengthTest := bin BinaryOp_eq (clean (length selfCode)) (dclean (bin BinaryOp_add (wvar "offset") (num 20)))
/-- Pattern of an `address` local declaration. -/
def addressDecl (name : String) := Stmt_varDecl addressTy (lit name)
/-- Pattern of `require(e, reason)`. -/
def guard (e : Pattern Expr) (reason : String) := Stmt_requireStmt e (Option_some (lit reason))
/-- Pattern of the cleaned length of `#extcode`. -/
def codeSize := clean (length (varP "#extcode"))
/-- Pattern of the bounds check for the code byte at `offset + #extindex`. -/
def indexOK := both (bin BinaryOp_lt (wvar "offset") codeSize)
  (bin BinaryOp_lt (wvar "#extindex") (dclean (bin BinaryOp_sub codeSize (wvar "offset"))))
/-- Pattern of the code index `offset + #extindex`. -/
def idx := bin BinaryOp_add (varP "offset") (varP "#extindex")
/-- Pattern of the code byte at `offset + #extindex`. -/
def codeByte : Pattern Expr where
  value := .index (.var "#extcode") idx.value
  test | .index (.var "#extcode") i => idx.test i | _ => false
  sound v h := by
    split at h
    next i => rw [idx.sound _ h]
    next => contradiction
/-- Pattern of the left-shift operator. -/
def shiftOp : Pattern BinaryOp := ⟨.shl,fun | .shl => true | _ => false,by intro v h; dsimp only at h; split at h <;> simp_all⟩
/-- Unsigned cast to `bits` bits. -/
def convert (bits : Nat) := Expr_castOp CastKind_uintCast (lit bits)
/-- Pattern of the accumulated address word shifted left by 8 bits. -/
def shifted := convert 256 (bin shiftOp (varP "#extword") (num 8))
/-- Pattern of the next code byte, or zero when it is out of bounds. -/
def selectedByte := Expr_ternary indexOK (dclean (convert 8 codeByte)) (num 0)
/-- Pattern of the accumulator after appending the next code byte. -/
def nextWord := clean (bin BinaryOp_bitOr shifted selectedByte)
/-- Pattern of `#extindex + 1`. -/
def nextIndex := dclean (bin BinaryOp_add (wvar "#extindex") (num 1))
/-- Pattern of the loop test `#extindex < 20`. -/
def more := bin BinaryOp_lt (wvar "#extindex") (num 20)
/-- Pattern of one loop iteration: append one byte and advance the index. -/
def iteration := block [assign "#extword" nextWord,assign "#extindex" nextIndex]
/-- Pattern of `offset = 45`, the immutable address position in the clone code. -/
def initOffset := assign "offset" (num 45)
/-- Pattern of the code-read block that decodes 20 bytes into `binding`. -/
def codeBlock := block [memoryDecl,decl "#extindex" (Option_some (num 0)),decl "#extword" (Option_some (num 0)),
  assign "#extword" (num 0),Stmt_whileLoop more iteration,assign "binding" (convert 160 (varP "#extword"))]
/-- Pattern of the generated `boundAddress()` body. -/
def boundBody := block [Stmt_skip,block [decl "offset" Option_none,Stmt_ifElse (num 1) initOffset initOffset,
  guard lengthTest "Capital module requires a clone",codeBlock]]
/-- Pattern of a call to internal function `key` whose address result is staged in `slot` and copied to the temporary. -/
def via (slot key : String) := block [addressDecl slot Option_none,Stmt_captureReturn (seq [lit slot])
  (Stmt_internalCall (seq [lit slot]) (lit key) (seq [])),assign tmp (varP slot)]
/-- Pattern of the generated `capitalLedger()` body. -/
def ledgerBody := block [Stmt_skip,block [addressDecl tmp Option_none,via bindingRet boundKey,ret (varP tmp)]]
/-- Pattern of `require(msg.sender == capitalLedger(), "Only capital ledger")`. -/
def callerGuard := block [addressDecl tmp Option_none,via ledgerRet ledgerKey,addressDecl "#view274" (Option_some (varP tmp)),
  guard (bin BinaryOp_eq caller (varP "#view274")) "Only capital ledger"]
/-- Pattern of the `rewardDuration` storage read. -/
def duration : Pattern Expr := ⟨.storageRead .ref "rewardDuration" [],fun | .storageRead .ref "rewardDuration" []=>true | _=>false,
  by intro v h; dsimp only at h; split at h <;> simp_all⟩
/-- Pattern of the `!=` operator. -/
def neOp : Pattern BinaryOp := ⟨.ne,fun | .ne => true | _ => false,by intro v h; dsimp only at h; split at h <;> simp_all⟩
/-- Pattern of `require(rewardDuration != 0, "Fee streams not initialized")`. -/
def initializedGuard := guard (bin neOp (Expr_castOp CastKind_uintCleanup (lit 48) duration) (convert 48 (num 0))) "Fee streams not initialized"

theorem boundCode : (model.core.table.lookup? boundKey).map InternalFunction.body = some boundBody.value :=
  (Option_some boundBody).sound _ (by native_decide)
theorem ledgerCode : (model.core.table.lookup? ledgerKey).map InternalFunction.body = some ledgerBody.value :=
  (Option_some ledgerBody).sound _ (by native_decide)
end Inv08.Authority
