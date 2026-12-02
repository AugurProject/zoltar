import Inv43.Prefix
import Inv43.StoreShape
import Inv43.GeneratedStore
import Inv43.CheckedChunkInput

open SolidCore.Solidity.Source
open SolidCore.Solidity.TypeCheck
open Inv43StoreSuffix (outputs suffix)

namespace Inv43StoreLoad

def storeName : String := "__internal_store(bytes)#[SolidCore.Solidity.Ty.bytes]"

def storeContract? : Option CheckedContract := do
  let p ← CheckedInput.program? Inv43MergedStore.importedSourceUnit
  p.contract? "CreationCodeStorage"

def selectedStore? : Option FunctionDef :=
  storeContract?.bind (fun c => c.coreFunction? storeName)

def storePrefix : List Stmt := Inv43Prefix.storeBody.take 5

def body : Stmt :=
  .block [.memoryLocalize .bytesCalldata "creationCode",
    .skip,
    .skip,
    .block (storePrefix ++ suffix)]

def store : FunctionDef :=
  { name := storeName, selector? := none
    params := [{ name := "creationCode", ty := .bytesCalldata }]
    paramAbiCleanups := [.memoryEager .none]
    returns := outputs, body }

private def certify (s : Option FunctionDef) : Option (PLift (s = some store)) :=
  match s with
  | some ⟨"__internal_store(bytes)#[SolidCore.Solidity.Ty.bytes]", none, false,
      [⟨"creationCode", .bytesCalldata, false⟩], [.memoryEager .none],
      [⟨"firstChunk", .address, false⟩, ⟨"secondChunk", .address, false⟩],
      SolidCore.Solidity.Source.Stmt.block
            [SolidCore.Solidity.Source.Stmt.memoryLocalize (SolidCore.Solidity.Source.Ty.bytesCalldata) "creationCode",
             .skip,
             .skip,
             SolidCore.Solidity.Source.Stmt.block
               [SolidCore.Solidity.Source.Stmt.requireStmt
                  (SolidCore.Solidity.Source.Expr.binary
                    (SolidCore.Solidity.Source.BinaryOp.boolAnd)
                    (SolidCore.Solidity.Source.Expr.binary
                      (SolidCore.Solidity.Source.BinaryOp.ne)
                      (SolidCore.Solidity.Source.Expr.castOp
                        (SolidCore.Solidity.Source.CastKind.uintCleanup)
                        256
                        (SolidCore.Solidity.Source.Expr.length (SolidCore.Solidity.Source.Expr.var "creationCode")))
                      (SolidCore.Solidity.Source.Expr.word 0))
                    (SolidCore.Solidity.Source.Expr.binary
                      (SolidCore.Solidity.Source.BinaryOp.le)
                      (SolidCore.Solidity.Source.Expr.castOp
                        (SolidCore.Solidity.Source.CastKind.uintCleanup)
                        256
                        (SolidCore.Solidity.Source.Expr.length (SolidCore.Solidity.Source.Expr.var "creationCode")))
                      (SolidCore.Solidity.Source.Expr.word 49150)))
                  (some "Invalid creation code length"),
                SolidCore.Solidity.Source.Stmt.varDecl
                  (SolidCore.Solidity.Source.Ty.uint256)
                  "firstLength"
                  (some (SolidCore.Solidity.Source.Expr.castOp
                     (SolidCore.Solidity.Source.CastKind.uintCleanup)
                     256
                     (SolidCore.Solidity.Source.Expr.castOp
                       (SolidCore.Solidity.Source.CastKind.uintCleanup)
                       256
                       (SolidCore.Solidity.Source.Expr.binary
                         (SolidCore.Solidity.Source.BinaryOp.div)
                         (SolidCore.Solidity.Source.Expr.castOp
                           (SolidCore.Solidity.Source.CastKind.uintCleanup)
                           256
                           (SolidCore.Solidity.Source.Expr.length (SolidCore.Solidity.Source.Expr.var "creationCode")))
                         (SolidCore.Solidity.Source.Expr.word 2))))),
                SolidCore.Solidity.Source.Stmt.memoryVarDecl
                  (SolidCore.Solidity.Source.Ty.bytesCalldata)
                  "first"
                  (some (SolidCore.Solidity.Source.Expr.newBytes (SolidCore.Solidity.Source.Expr.var "firstLength"))),
                SolidCore.Solidity.Source.Stmt.memoryVarDecl
                  (SolidCore.Solidity.Source.Ty.bytesCalldata)
                  "second"
                  (some (SolidCore.Solidity.Source.Expr.newBytes
                     (SolidCore.Solidity.Source.Expr.castOp
                       (SolidCore.Solidity.Source.CastKind.uintCleanup)
                       256
                       (SolidCore.Solidity.Source.Expr.castOp
                         (SolidCore.Solidity.Source.CastKind.uintCleanup)
                         256
                         (SolidCore.Solidity.Source.Expr.castOp
                           (SolidCore.Solidity.Source.CastKind.uintCleanup)
                           256
                           (SolidCore.Solidity.Source.Expr.castOp
                             (SolidCore.Solidity.Source.CastKind.uintCleanup)
                             256
                             (SolidCore.Solidity.Source.Expr.binary
                               (SolidCore.Solidity.Source.BinaryOp.sub)
                               (SolidCore.Solidity.Source.Expr.castOp
                                 (SolidCore.Solidity.Source.CastKind.uintCleanup)
                                 256
                                 (SolidCore.Solidity.Source.Expr.length
                                   (SolidCore.Solidity.Source.Expr.var "creationCode")))
                               (SolidCore.Solidity.Source.Expr.castOp
                                 (SolidCore.Solidity.Source.CastKind.uintCleanup)
                                 256
                                 (SolidCore.Solidity.Source.Expr.var "firstLength"))))))))),
                SolidCore.Solidity.Source.Stmt.block
                  [SolidCore.Solidity.Source.Stmt.block
                     [SolidCore.Solidity.Source.Stmt.varDecl
                        (SolidCore.Solidity.Source.Ty.uint256)
                        "#copy_index"
                        (some (SolidCore.Solidity.Source.Expr.word 0)),
                      SolidCore.Solidity.Source.Stmt.whileLoop
                        (SolidCore.Solidity.Source.Expr.binary
                          (SolidCore.Solidity.Source.BinaryOp.lt)
                          (SolidCore.Solidity.Source.Expr.castOp
                            (SolidCore.Solidity.Source.CastKind.uintCleanup)
                            256
                            (SolidCore.Solidity.Source.Expr.var "#copy_index"))
                          (SolidCore.Solidity.Source.Expr.castOp
                            (SolidCore.Solidity.Source.CastKind.uintCleanup)
                            256
                            (SolidCore.Solidity.Source.Expr.length (SolidCore.Solidity.Source.Expr.var "first"))))
                        (SolidCore.Solidity.Source.Stmt.block
                          [SolidCore.Solidity.Source.Stmt.assign
                             (SolidCore.Solidity.Source.LValue.index
                               (SolidCore.Solidity.Source.LValue.var "first")
                               (SolidCore.Solidity.Source.Expr.var "#copy_index"))
                             (SolidCore.Solidity.Source.Expr.index
                               (SolidCore.Solidity.Source.Expr.var "creationCode")
                               (SolidCore.Solidity.Source.Expr.var "#copy_index")),
                           SolidCore.Solidity.Source.Stmt.assign
                             (SolidCore.Solidity.Source.LValue.var "#copy_index")
                             (SolidCore.Solidity.Source.Expr.castOp
                               (SolidCore.Solidity.Source.CastKind.uintCleanup)
                               256
                               (SolidCore.Solidity.Source.Expr.castOp
                                 (SolidCore.Solidity.Source.CastKind.uintCleanup)
                                 256
                                 (SolidCore.Solidity.Source.Expr.binary
                                   (SolidCore.Solidity.Source.BinaryOp.add)
                                   (SolidCore.Solidity.Source.Expr.castOp
                                     (SolidCore.Solidity.Source.CastKind.uintCleanup)
                                     256
                                     (SolidCore.Solidity.Source.Expr.var "#copy_index"))
                                   (SolidCore.Solidity.Source.Expr.word 1))))])],
                   SolidCore.Solidity.Source.Stmt.block
                     [SolidCore.Solidity.Source.Stmt.varDecl
                        (SolidCore.Solidity.Source.Ty.uint256)
                        "#copy_index"
                        (some (SolidCore.Solidity.Source.Expr.word 0)),
                      SolidCore.Solidity.Source.Stmt.whileLoop
                        (SolidCore.Solidity.Source.Expr.binary
                          (SolidCore.Solidity.Source.BinaryOp.lt)
                          (SolidCore.Solidity.Source.Expr.castOp
                            (SolidCore.Solidity.Source.CastKind.uintCleanup)
                            256
                            (SolidCore.Solidity.Source.Expr.var "#copy_index"))
                          (SolidCore.Solidity.Source.Expr.castOp
                            (SolidCore.Solidity.Source.CastKind.uintCleanup)
                            256
                            (SolidCore.Solidity.Source.Expr.length (SolidCore.Solidity.Source.Expr.var "second"))))
                        (SolidCore.Solidity.Source.Stmt.block
                          [SolidCore.Solidity.Source.Stmt.assign
                             (SolidCore.Solidity.Source.LValue.index
                               (SolidCore.Solidity.Source.LValue.var "second")
                               (SolidCore.Solidity.Source.Expr.var "#copy_index"))
                             (SolidCore.Solidity.Source.Expr.index
                               (SolidCore.Solidity.Source.Expr.var "creationCode")
                               (SolidCore.Solidity.Source.Expr.castOp
                                 (SolidCore.Solidity.Source.CastKind.uintCleanup)
                                 256
                                 (SolidCore.Solidity.Source.Expr.castOp
                                   (SolidCore.Solidity.Source.CastKind.uintCleanup)
                                   256
                                   (SolidCore.Solidity.Source.Expr.binary
                                     (SolidCore.Solidity.Source.BinaryOp.add)
                                     (SolidCore.Solidity.Source.Expr.castOp
                                       (SolidCore.Solidity.Source.CastKind.uintCleanup)
                                       256
                                       (SolidCore.Solidity.Source.Expr.var "firstLength"))
                                     (SolidCore.Solidity.Source.Expr.castOp
                                       (SolidCore.Solidity.Source.CastKind.uintCleanup)
                                       256
                                       (SolidCore.Solidity.Source.Expr.var "#copy_index")))))),
                           SolidCore.Solidity.Source.Stmt.assign
                             (SolidCore.Solidity.Source.LValue.var "#copy_index")
                             (SolidCore.Solidity.Source.Expr.castOp
                               (SolidCore.Solidity.Source.CastKind.uintCleanup)
                               256
                               (SolidCore.Solidity.Source.Expr.castOp
                                 (SolidCore.Solidity.Source.CastKind.uintCleanup)
                                 256
                                 (SolidCore.Solidity.Source.Expr.binary
                                   (SolidCore.Solidity.Source.BinaryOp.add)
                                   (SolidCore.Solidity.Source.Expr.castOp
                                     (SolidCore.Solidity.Source.CastKind.uintCleanup)
                                     256
                                     (SolidCore.Solidity.Source.Expr.var "#copy_index"))
                                   (SolidCore.Solidity.Source.Expr.word 1))))])]],
                .assign (.var "firstChunk") (.contractCreate "CreationCodeChunk"
                  (.encode .plain none [] [.bytesCalldata] [.var "first"]) (.word 0) none true),
                .assign (.var "secondChunk") (.contractCreate "CreationCodeChunk"
                  (.encode .plain none [] [.bytesCalldata] [.var "second"]) (.word 0) none true)]],
                none⟩ => some ⟨rfl⟩
  | _ => none

set_option maxRecDepth 8192 in
theorem selectedStore : selectedStore? = some store :=
  ((certify selectedStore?).get (by native_decide)).down

def carrierContract? : Option CheckedContract := do
  let p ← CheckedInput.program? Inv43MergedStore.importedSourceUnit
  p.contract? "CreationCodeChunk"

open Inv43Creation.CheckedEntry in
set_option maxRecDepth 8192 in
theorem selectedCarrier :
    (carrierContract?.bind fun c => c.program.constructorFunctionFor? c.decl) = some constructor := by
  apply matchesConstructor_sound
  native_decide

end Inv43StoreLoad
