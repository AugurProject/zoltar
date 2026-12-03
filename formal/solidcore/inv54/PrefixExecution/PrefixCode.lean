import PrefixStorage

set_option autoImplicit false

namespace Inv54.PrefixExecution

open SolidCore.Solidity.Source hiding Word

def prefixKey : String := "__internal__bidPrefix(uint256)#[SolidCore.Solidity.Ty.uint 256]"

def beforeKey : String :=
  "__internal__before(uint256,uint256)#[SolidCore.Solidity.Ty.uint 256, SolidCore.Solidity.Ty.uint 256]"

def memberRead (name : String) (key : Expr) (index : Nat) : Expr :=
  .index (.storageRead .element name [key]) (.word index)

def boundMember (index : Nat) : Expr := .index (.var "node") (.word index)

def cleanVar (name : String) : Stmt := .assign (.var name) (clean (.var name))

def bidMinimum (parameter : String) : Expr :=
  clean (memberRead "bids" (.var parameter) 4)

def beforeCompare : Expr :=
  .binary .boolOr
    (.binary .lt (clean (.var "first")) (clean (.var "second")))
    (.binary .boolAnd
      (.binary .eq (clean (.var "first")) (clean (.var "second")))
      (.binary .lt (clean (.var "a")) (clean (.var "b"))))

def beforeBody : Stmt := .block [
  cleanVar "a", cleanVar "b", .skip,
  .block [
    .varDecl .uint256 "first" (some (bidMinimum "a")),
    .varDecl .uint256 "second" (some (bidMinimum "b")),
    .returnValues [beforeCompare]]]

def prefixIteration : Stmt := .block [
  .storageAliasPath "node" "nodes" [.var "id"],
  .block [
    .varDecl .bool "_sol_hoist_0" none,
    .block [
      .varDecl .uint256 "_ic_arg_0" (some (clean (.var "target"))),
      .varDecl .uint256 "_ic_arg_1" (some (clean (.var "id"))),
      .varDecl .bool "_ret__before_0" none,
      .captureReturn ["_ret__before_0"]
        (.internalCall ["_ret__before_0"] beforeKey [.var "_ic_arg_0", .var "_ic_arg_1"]),
      .assign (.var "_sol_hoist_0") (.var "_ret__before_0")],
    .varDecl .bool "#view5744" (some (.var "_sol_hoist_0")),
    .ifElse (.var "#view5744")
      (.assign (.var "id") (clean (boundMember 0)))
      (.block [
        .exprStmt (.assignment (some .add) (some (.uint 256)) (.var "lots")
          (clean (clean (.binary .add
            (clean (memberRead "nodes" (boundMember 0) 3))
            (clean (memberRead "bids" (.var "id") 3)))))),
        .assign (.var "id") (clean (boundMember 1))])]]

def prefixReturn : Stmt := .returnValues [
  clean (clean (.binary .add (clean (.var "lots"))
    (clean (memberRead "nodes" (memberRead "nodes" (.var "id") 0) 3))))]

def prefixBody : Stmt := .block [
  cleanVar "target", .skip,
  .block [
    .varDecl .uint256 "id" (some (clean (.storageRead .ref "root" []))),
    .whileLoop cursorTest prefixIteration,
    prefixReturn]]

def prefixFunction : InternalFunction :=
  ⟨prefixKey, [⟨"target", .uint256, false⟩], [⟨"lots", .uint256, false⟩], prefixBody, none⟩

def beforeFunction : InternalFunction :=
  ⟨beforeKey, [⟨"a", .uint256, false⟩, ⟨"b", .uint256, false⟩],
    [⟨"_ret0", .bool, false⟩], beforeBody, none⟩

def loopCode (table : FunctionTable) (context : Context) : LoopCode :=
  ⟨table, { context with checked := true }, cursorTest, prefixIteration⟩

end Inv54.PrefixExecution
