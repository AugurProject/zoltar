import PrefixCode
import Lean.Elab.Term

set_option autoImplicit false

namespace Inv54.PrefixExecution
open Lean hiding Expr
open SolidCore.Solidity.Source
structure Shape (α : Type) where
  value : α
  test : α → Bool
  sound : ∀ x, test x = true → x = value

macro "shape_ctor " name:ident " for " ctor:ident " : " result:term
    " with " params:bracketedBinder* whole:(" total")? : command => do
  let mut binders := #[]
  let mut values := #[]
  let mut fields := #[]
  let mut checks := #[]
  let mut eqs := #[]
  let mut proofs := #[]
  for param in params do
    let `(bracketedBinder| ($id:ident : $ty:term)) := param |
      Macro.throwErrorAt param "expected a named field and type"
    let x := mkIdent (id.getId.appendAfter "Value")
    let eq := mkIdent (id.getId.appendAfter "Eq")
    let h := mkIdent (id.getId.appendAfter "Test")
    binders := binders.push (← `(bracketedBinder| ($id : Shape $ty)))
    values := values.push (← `(($id).value))
    fields := fields.push x
    checks := checks.push (← `(($id).test $x))
    eqs := eqs.push (← `(Lean.Parser.Tactic.simpLemma| $eq:term))
    proofs := proofs.push (← `(tactic| have $eq := ($id).sound _ $h))
  let mut test ← `(true)
  let mut conjunction ← `(rcasesPat| _)
  for param in params.reverse, check in checks.reverse do
    let `(bracketedBinder| ($id:ident : $_:term)) := param |
      Macro.throwErrorAt param "expected a named field and type"
    let h := mkIdent (id.getId.appendAfter "Test")
    test ← `($check && $test)
    conjunction ← `(rcasesPat| ⟨$h:ident, $conjunction⟩)
  let finish ← `(tactic| simp only [$eqs,*])
  let names : TSyntaxArray `Lean.binderIdent := fields.map (fun x => ⟨x.raw⟩)
  if params.isEmpty then
    `(def $name : Shape $result where
      value := $ctor
      test | $ctor => true | _ => false
      sound v h := by
        split at h
        · rfl
        · contradiction)
  else if whole.isSome then
    `(def $name $binders* : Shape $result where
      value := $ctor $values*
      test | $ctor $fields* => $test
      sound v h := by
        cases v with
        | mk $fields* =>
          change $test = true at h
          simp only [Bool.and_eq_true] at h
          rcases h with $conjunction
          $proofs:tactic*
          $finish:tactic)
  else
    `(def $name $binders* : Shape $result where
      value := $ctor $values*
      test
        | $ctor $fields* => $test
        | _ => false
      sound v h := by
        split at h
        next $names* =>
          simp only [Bool.and_eq_true] at h
          rcases h with $conjunction
          $proofs:tactic*
          $finish:tactic
        · contradiction)

private def literal {α : Type} [DecidableEq α] (value : α) : Shape α :=
  ⟨value, fun x => decide (x = value), fun _ h => of_decide_eq_true h⟩

private def shapeListNil {α : Type} : Shape (List α) where
  value := []
  test | [] => true | _ => false
  sound _ h := by split at h <;> first | rfl | contradiction

private def shapeListCons {α : Type} (head : Shape α) (tail : Shape (List α)) : Shape (List α) where
  value := head.value :: tail.value
  test | x :: xs => head.test x && tail.test xs | _ => false
  sound _ h := by
    split at h
    next x xs =>
      simp only [Bool.and_eq_true] at h
      rw [head.sound x h.1, tail.sound xs h.2]
    · contradiction

private def shapeOptionNone {α : Type} : Shape (Option α) where
  value := none
  test | none => true | _ => false
  sound _ h := by split at h <;> first | rfl | contradiction

private def shapeOptionSome {α : Type} (shape : Shape α) : Shape (Option α) where
  value := some shape.value
  test | some x => shape.test x | _ => false
  sound _ h := by
    split at h
    next x => rw [shape.sound x h]
    · contradiction

shape_ctor shape_Expr_var for Expr.var : Expr with (name : String)
shape_ctor shape_Expr_word for Expr.word : Expr with (word : Nat)
shape_ctor shape_Expr_index for Expr.index : Expr with (base : Expr) (index : Expr)
shape_ctor shape_Expr_binary for Expr.binary : Expr with (op : BinaryOp) (lhs : Expr) (rhs : Expr)
shape_ctor shape_Expr_castOp for Expr.castOp : Expr with (kind : CastKind) (bits : Nat) (expr : Expr)
shape_ctor shape_Expr_storageRead for Expr.storageRead : Expr with (mode : StorageReadMode) (name : String) (indices : List Expr)
shape_ctor shape_Expr_assignment for Expr.assignment : Expr with (op : Option BinaryOp)
  (cleanup : Option ValueCleanup) (target : Expr) (rhs : Expr)

shape_ctor shape_LValue_var for LValue.var : LValue with (name : String)
shape_ctor shape_Stmt_block for Stmt.block : Stmt with (body : List Stmt)
shape_ctor shape_Stmt_skip for Stmt.skip : Stmt with
shape_ctor shape_Stmt_assign for Stmt.assign : Stmt with (target : LValue) (rhs : Expr)
shape_ctor shape_Stmt_varDecl for Stmt.varDecl : Stmt with (ty : Ty) (name : String) (initial : Option Expr)
shape_ctor shape_Stmt_whileLoop for Stmt.whileLoop : Stmt with (test : Expr) (body : Stmt)
shape_ctor shape_Stmt_returnValues for Stmt.returnValues : Stmt with (values : List Expr)
shape_ctor shape_Stmt_storageAliasPath for Stmt.storageAliasPath : Stmt with (aliasName : String)
  (target : String) (indices : List Expr)
shape_ctor shape_Stmt_captureReturn for Stmt.captureReturn : Stmt with (names : List String) (body : Stmt)
shape_ctor shape_Stmt_internalCall for Stmt.internalCall : Stmt with (names : List String)
  (key : String) (args : List Expr)
shape_ctor shape_Stmt_ifElse for Stmt.ifElse : Stmt with (test : Expr) (yes : Stmt) (no : Stmt)
shape_ctor shape_Stmt_exprStmt for Stmt.exprStmt : Stmt with (expr : Expr)

shape_ctor shape_Ty_uint256 for Ty.uint256 : Ty with
shape_ctor shape_Ty_bool for Ty.bool : Ty with
shape_ctor shape_Ty_address for Ty.address : Ty with
shape_ctor shape_BinaryOp_add for BinaryOp.add : BinaryOp with
shape_ctor shape_BinaryOp_ne for BinaryOp.ne : BinaryOp with
shape_ctor shape_BinaryOp_lt for BinaryOp.lt : BinaryOp with
shape_ctor shape_BinaryOp_eq for BinaryOp.eq : BinaryOp with
shape_ctor shape_BinaryOp_boolOr for BinaryOp.boolOr : BinaryOp with
shape_ctor shape_BinaryOp_boolAnd for BinaryOp.boolAnd : BinaryOp with
shape_ctor shape_CastKind_uintCleanup for CastKind.uintCleanup : CastKind with
shape_ctor shape_StorageReadMode_ref for StorageReadMode.ref : StorageReadMode with
shape_ctor shape_StorageReadMode_element for StorageReadMode.element : StorageReadMode with
shape_ctor shape_ValueCleanup_uint for ValueCleanup.uint : ValueCleanup with (bits : Nat)

shape_ctor shape_StorageLayout_scalar for StorageLayout.scalar : StorageLayout with (ty : Ty)
shape_ctor shape_StorageLayout_mapping for StorageLayout.mapping : StorageLayout with (keyTy : Ty) (item : StorageLayout)
shape_ctor shape_StorageLayout_struct for StorageLayout.struct : StorageLayout with (items : List StorageLayout)
shape_ctor shape_StorageLayout_packedScalar for StorageLayout.packedScalar : StorageLayout with
  (offset : Nat) (bytes : Nat) (signed : Bool) (ty : Ty)
shape_ctor shape_StorageField_mk for StorageField.mk : StorageField with (name : String) (slot : Nat)
  (ty : Option Ty) (layout : Option StorageLayout) (transient : Bool) (offset : Nat) (bytes : Nat) (signed : Bool) total
shape_ctor shape_InternalFunction_mk for InternalFunction.mk : InternalFunction with (name : String)
  (params : List BindingDecl) (returns : List BindingDecl) (body : Stmt) (id : Option Nat) total
shape_ctor shape_BindingDecl_mk for BindingDecl.mk : BindingDecl with (name : String) (ty : Ty) (ref : Bool) total

open Lean.Meta Lean.Elab.Term in
private partial def shapeOf (value : Lean.Expr) : TermElabM Lean.Expr := do
  let ty ← withReducible (whnf (← inferType value))
  if ty.isConstOf ``Nat || ty.isConstOf ``String || ty.isConstOf ``Bool then
    return ← mkAppM ``literal #[value]
  let constructor ← withTransparency .all (whnf value)
  let .const name _ := constructor.getAppFn |
    throwError "expected a constructor in checked shape, got {constructor}"
  let .ctorInfo info ← getConstInfo name |
    throwError "expected a constructor in checked shape, got {name}"
  let fields := constructor.getAppArgs.extract info.numParams
  match name with
  | ``List.nil => mkAppOptM ``shapeListNil #[some ty.getAppArgs[0]!]
  | ``List.cons => mkAppM ``shapeListCons (← fields.mapM shapeOf)
  | ``Option.none => mkAppOptM ``shapeOptionNone #[some ty.getAppArgs[0]!]
  | ``Option.some => mkAppM ``shapeOptionSome (← fields.mapM shapeOf)
  | _ =>
    let matcher := Name.mkSimple s!"shape_{name.getPrefix.getString!}_{name.getString!}"
    mkAppM ((`Inv54.PrefixExecution).append matcher) (← fields.mapM shapeOf)

/-- Build a structural recognizer from the existing proof term. Each constructor
recognizer proves that a successful test identifies its entire value. -/
elab "checked_shape% " term:term : term => do
  let value ← Lean.Elab.Term.elabTermAndSynthesize term none
  shapeOf value

end Inv54.PrefixExecution
