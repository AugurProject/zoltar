import Inv03Bodies
import Inv08ReleaseQuote
import Inv08GenericReads
import Inv32Midpoint
open SolidCore.Solidity.Source Inv32Shapes Inv03.Bodies
namespace Inv08.MainClone
def wordKey := "__internal___library_SecurityPoolBoundClones_word(uint256,uint256)#[SolidCore.Solidity.Ty.uint 256, SolidCore.Solidity.Ty.uint 256]"
def ledgerKey := "__internal_capitalLedger()#[]"
abbrev ledgerRet := "_ret_capitalLedger_0"
def addressTy : Pattern Ty := ⟨.address,fun | .address=>true | _=>false,by intro v h; split at h <;> simp_all⟩
def selfCode : Pattern Expr := ⟨.envBytesLookup .accountCode .self,fun | .envBytesLookup .accountCode .self=>true | _=>false,
  by intro v h; split at h <;> simp_all⟩
def caller : Pattern Expr := ⟨.caller,fun | .caller=>true | _=>false,by intro v h; split at h <;> simp_all⟩
def length (p : Pattern Expr) : Pattern Expr where
  value := .length p.value
  test | .length v => p.test v | _ => false
  sound v h := by
    split at h
    next e => rw [p.sound _ h]
    next => contradiction
def memoryDecl : Pattern Stmt where
  value := .memoryVarDecl .bytesCalldata "#extcode" (some selfCode.value)
  test | .memoryVarDecl .bytesCalldata "#extcode" (some e) => selfCode.test e | _ => false
  sound v h := by
    split at h
    next e => rw [selfCode.sound _ h]
    next => contradiction
def both (x y : Pattern Expr) := Expr_binary BinaryOp_boolAnd x y
def bin (op : Pattern BinaryOp) := Expr_binary op
def dclean (e : Pattern Expr) := clean (clean e)
def lengthTest := bin BinaryOp_eq (clean (length selfCode))
  (dclean (bin BinaryOp_add (Expr_ternary (num 1) (num 45) (num 45))
    (dclean (bin BinaryOp_mul (wvar "count") (num 32)))))
def valid := both (bin BinaryOp_lt (wvar "index") (wvar "count")) lengthTest
def addressDecl (name : String) := Stmt_varDecl addressTy (lit name)
def guard (e : Pattern Expr) (reason : String) := Stmt_requireStmt e (Option_some (lit reason))
def codeSize := clean (length (varP "#extcode"))
def indexOK := both (bin BinaryOp_lt (wvar "#extoffset") codeSize)
  (bin BinaryOp_lt (wvar "#extindex") (dclean (bin BinaryOp_sub codeSize (wvar "#extoffset"))))
def idx := bin BinaryOp_add (varP "#extoffset") (varP "#extindex")
def codeByte : Pattern Expr where
  value := .index (.var "#extcode") idx.value
  test | .index (.var "#extcode") i => idx.test i | _ => false
  sound v h := by
    split at h
    next i => rw [idx.sound _ h]
    next => contradiction
def shiftOp : Pattern BinaryOp := ⟨.shl,fun | .shl => true | _ => false,by intro v h; split at h <;> simp_all⟩
def convert (bits : Nat) := Expr_castOp CastKind_uintCast (lit bits)
def shifted := convert 256 (bin shiftOp (varP "#extword") (num 8))
def selectedByte := Expr_ternary indexOK (dclean (convert 8 codeByte)) (num 0)
def nextWord := clean (bin BinaryOp_bitOr shifted selectedByte)
def nextIndex := dclean (bin BinaryOp_add (wvar "#extindex") (num 1))
def more := bin BinaryOp_lt (wvar "#extindex") (num 32)
def iteration := block [assign "#extword" nextWord,assign "#extindex" nextIndex]
def unchecked (p : Pattern Stmt) : Pattern Stmt where
  value := .unchecked p.value
  test | .unchecked v => p.test v | _ => false
  sound v h := by
    split at h
    next e => rw [p.sound _ h]
    next => contradiction

def offsetValue := dclean (bin BinaryOp_add (num 45) (dclean (bin BinaryOp_mul (wvar "index") (num 32))))
def codeBlock := block [memoryDecl,decl "#extoffset" (Option_some (num 0)),
  unchecked (block [assign "#extoffset" offsetValue]),
  decl "#extindex" (Option_some (num 0)),decl "#extword" (Option_some (num 0)),
  assign "#extword" (num 0),Stmt_whileLoop more iteration,
  assign "value" (clean (convert 256 (varP "#extword")))]
def body := block [assign "index" (wvar "index"),assign "count" (wvar "count"),Stmt_skip,
  block [guard valid "Module requires a clone",codeBlock]]
end Inv08.MainClone
