import Inv52
import Inv52Input

namespace Inv52.Source
open SolidCore.Solidity

private def word (n : String) : Expr := .literal (.number n)
private def ident (n : String) : Expr := .ident n
private def nodeAt (i : Expr) : Expr := .index (.member (ident "self") "nodes") i
private def field (name fieldName : String) : Expr := .member (ident name) fieldName
private def userTy (name : String) : Ty := .user ⟨[name]⟩
private def assign (lhs rhs : Expr) : Stmt := .expr (.assign lhs .assign rhs)
private def set (name : String) (rhs : Expr) : Stmt := assign (ident name) rhs
private def localVar (name : String) (ty : Ty) (init : Option Expr) : Stmt :=
  .varDecl [{ name := some name, ty := some ty }] init
private def nodeRef (name : String) (index : Expr) : Stmt :=
  .varDecl [{ name := some name, ty := some (userTy "Node"), location := some .storage }]
    (some (nodeAt index))
private def require (condition : Expr) (reason : String) : Stmt :=
  .expr (.call (ident "require") [.positional condition, .positional (.literal (.string reason))])
private def nonzero (e : Expr) : Expr := .binary .ne e (word "0")
private def iszero (e : Expr) : Expr := .binary .eq e (word "0")
private def ret (e : Expr) : Stmt := .returnValues (some e)
private def checkpointFields : List (String × Nat) :=
  [("timestamp", 48), ("size", 48), ("left", 64), ("right", 64), ("next", 64), ("value", 256)]

/-- Complete source statement sequence for the allocation semantics. -/
def appendBody : Stmt := .block [
  require (nonzero (ident "value")) "Empty frozen checkpoint",
  nodeRef "first" (ident "head"),
  require (.binary .boolOr (iszero (ident "head"))
    (.binary .gt (ident "timestamp") (field "first" "timestamp"))) "Frozen checkpoints must advance",
  localVar "left" (.uint 64) none,
  localVar "right" (.uint 64) none,
  localVar "next" (.uint 64) (some (ident "head")),
  localVar "size" (.uint 48) (some (word "1")),
  .ifElse (nonzero (field "first" "next")) (.block [
    nodeRef "second" (field "first" "next"),
    .ifElse (.binary .eq (field "first" "size") (field "second" "size")) (.block [
      set "left" (ident "head"),
      set "right" (field "first" "next"),
      set "next" (field "second" "next"),
      .expr (.assign (ident "size") .addAssign
        (.binary .add (field "first" "size") (field "second" "size")))]) none]) none,
  set "id" (.unary .preIncrement (field "self" "lastId")),
  assign (nodeAt (ident "id")) (.call (.typeName (userTy "Node"))
    (checkpointFields.map fun (name, _) => .named name (ident name)))]

private def qualifies (index : Expr) : Expr :=
  .binary .boolAnd (nonzero index)
    (.binary .ge (.member (nodeAt index) "timestamp") (ident "timestamp"))

/-- Complete source statement sequence for the lookup semantics. -/
def ceilingBody : Stmt :=
  let next := Expr.member (nodeAt (ident "head")) "next"
  let right := field "node" "right"
  let left := field "node" "left"
  .block [
    .ifElse (.binary .boolOr (iszero (ident "head"))
      (.binary .lt (.member (nodeAt (ident "head")) "timestamp") (ident "timestamp")))
      (ret (word "0")) none,
    .whileLoop (qualifies next) (set "head" next),
    .whileLoop (.literal (.bool true)) (.block [
      nodeRef "node" (ident "head"),
      .ifElse (qualifies right) (set "head" right)
        (some (.ifElse (qualifies left) (set "head" left) (some (ret (field "node" "value")))))])]

private def params (isAppend : Bool) : List Parameter :=
  [{ name := some "self", ty := userTy "Store", location := some .storage },
    { name := some "head", ty := .uint 64 }, { name := some "timestamp", ty := .uint 48 }] ++
    if isAppend then [{ name := some "value", ty := .uint 256 }] else []

def libraryDecl : ContractDecl :=
  { name := "SecurityPoolFrozenHistory", kind := .library, items := [
    .structDecl { name := "Node", fields := checkpointFields.map fun (name, width) =>
      { name, ty := .uint width } },
    .structDecl { name := "Store", fields := [
      { name := "lastId", ty := .uint 64 },
      { name := "nodes", ty := .mapping (.uint 64) (userTy "Node") }] },
    .function {
      name := some "append", visibility := some .internal_,
      mutability := .nonpayable, params := params true,
      returns := [{ name := some "id", ty := .uint 64 }], body := some appendBody },
    .function {
      name := some "ceiling", visibility := some .internal_,
      mutability := .view, params := params false,
      returns := [{ name := some "value", ty := .uint 256 }], body := some ceilingBody }] }

-- Each replay reaches exactly one alternative; the other is skipped by `first`.
set_option linter.unusedTactic false in
/-- Reject any difference in the imported types, storage references or statements.
    No unchecked block, extra write, external call or additional function is admitted.
    Historical sources declare solc 0.8.35. Current sources declare 0.8.39 and are checked
    under that compiler profile; the library declaration is the same in both. -/
theorem pinned_source : Inv52Input.importedSourceUnit =
      { items := [.pragma "solidity" "0.8.35", .contract libraryDecl] } ∨
    Inv52Input.importedSourceUnit =
      { items := [.pragma "solidity" "0.8.39", .contract libraryDecl], analyzedSolc039 := true } := by
  first
  | exact .inl rfl
  | exact .inr rfl

private def checkSource : IO Unit := do
  unless Inv52Input.importedContractAccepted do
    throw (IO.userError "SolidCore rejected the imported library")
#eval checkSource

#print axioms pinned_source

end Inv52.Source
