import GrossBinding
import ChoiceWrites
import Std.Data.HashMap.Lemmas

namespace Inv11.GrossExecution

open SolidCore.Solidity.Source Inv32Division
open Inv32FloorStart (seqStep)
open Inv32FloorHoist (Inputs start st1 st2 a0 a1 a2)
open Inv32OneArg (store)

set_option autoImplicit false
set_option maxRecDepth 16000
set_option maxHeartbeats 4000000

def fullWord : StorageLayout := .packedScalar 0 32 false .uint256

def forkLayout : StorageLayout :=
  .struct (List.replicate 7 fullWord ++
    [.packedScalar 0 1 false .bool, .packedScalar 1 1 false .bool, .packedScalar 2 1 false .bool])

def branchLayout : StorageLayout :=
  .struct (.packedScalar 0 31 false .uint256 :: List.replicate 4 fullWord)

def fieldSlot (base offset : Nat) : Nat := normWord (SolidCore.Solidity.Shared.norm base + offset)

def forkBase (source : Nat) := mappingStorageSlot 2 (SolidCore.Solidity.Shared.norm source)
def branchBase (child : Nat) := mappingStorageSlot 3 (SolidCore.Solidity.Shared.norm child)

def wordAt (r : Runtime) (base offset : Nat) : Nat :=
  SolidCore.Solidity.Shared.norm (r.state.loadSlot (fieldSlot base offset))

def writeWord (r : Runtime) (base offset value : Nat) : Runtime :=
  { r with state := r.state.storeSlot (fieldSlot base offset) value }

def Aliases (r : Runtime) (source child : Nat) : Prop :=
  r.lookupLocal? "fork" = some (.storageSlotRef (forkBase source) forkLayout) ∧
  r.lookupLocal? "branch" = some (.storageSlotRef (branchBase child) branchLayout)

private theorem pure_bind {α β : Type} (x : α) (f : α → SolI β) :
    (pure x >>= f) = f x := rfl

private theorem lift_ok {α : Type} (x : α) :
    (liftM (.ok x : Except RevertData α) : SolI α) = pure x := rfl

private theorem resolveField (n : Nat) (c : Context) (r : Runtime)
    (name : String) (base offset : Nat) (layout : StorageLayout)
    (aliases : r.lookupLocal? name = some (.storageSlotRef base layout)) :
    Expr.resolveLValueFuel (n+2) c r (.index (.var name) (.word offset)) =
      pure (.storageSlotPath base layout [.word (normWord offset)], r) := by
  have ref : r.lookupStorageBase? name = some (.slot base layout) := by
    simp [Runtime.lookupStorageBase?, aliases]
  rw [Expr.resolveLValueFuel, Expr.resolveLValueFuel, ref, pure_bind]
  rfl

private theorem readPlace (c : Context) (r : Runtime) (base offset : Nat)
    (layout : StorageLayout)
    (path : r.resolveStorageBasePath c (.slot base layout) [.word (normWord offset)] =
      .ok (fieldSlot base offset, fullWord)) :
    (ResolvedLValue.storageSlotPath base layout [.word (normWord offset)]).read c r =
      .ok (.word (wordAt r base offset)) := by
  unfold ResolvedLValue.read
  simp only [ResolvedLValue.readRaw, Runtime.loadStorageBasePath, Bind.bind, Except.bind, path]
  simp [State.loadStorageLayoutAt, State.loadStorageLayoutAtFuel, fullWord,
    packedStorageValueFromWord?, Ty.storageValueFromWord?, Runtime.derefMemoryValue,
    wordAt, wordBitRange, SolidCore.Solidity.Shared.norm, SolidCore.Solidity.Shared.wordModulus,
    EvmYul.UInt256.size]

private theorem readField (n : Nat) (c : Context) (r : Runtime)
    (name : String) (base offset : Nat) (layout : StorageLayout)
    (aliases : r.lookupLocal? name = some (.storageSlotRef base layout))
    (path : r.resolveStorageBasePath c (.slot base layout) [.word (normWord offset)] =
      .ok (fieldSlot base offset, fullWord)) :
    Expr.evalFuel (n+3) c r (.index (.var name) (.word offset)) =
      pure (.word (wordAt r base offset), r) := by
  have ref : r.lookupStorageBase? name = some (.slot base layout) := by
    simp [Runtime.lookupStorageBase?, aliases]
  have rd := readPlace c r base offset layout path
  rw [Expr.evalFuel]
  simp only [Expr.hasStorageRoot, Expr.hasStorageRefRoot, ref, Option.isSome_some,
    if_true, Bool.false_eq_true, if_false, resolveField _ _ _ _ _ _ _ aliases, pure_bind, rd, lift_ok]

private theorem readClean (n : Nat) (c : Context) (r : Runtime)
    (name : String) (base offset : Nat) (layout : StorageLayout)
    (aliases : r.lookupLocal? name = some (.storageSlotRef base layout))
    (path : r.resolveStorageBasePath c (.slot base layout) [.word (normWord offset)] =
      .ok (fieldSlot base offset, fullWord)) :
    Expr.evalFuel (n+4) c r (.castOp .uintCleanup 256 (.index (.var name) (.word offset))) =
      pure (.word (wordAt r base offset), r) := by
  apply Inv32Guards.clean
  · exact Nat.mod_lt _ (Nat.two_pow_pos 256)
  · exact readField _ _ _ _ _ _ _ aliases path

private theorem storeField (c : Context) (r : Runtime) (base offset value : Nat)
    (layout : StorageLayout) (fits : value < R)
    (path : r.resolveStorageBasePath c (.slot base layout) [.word (normWord offset)] =
      .ok (fieldSlot base offset, fullWord)) :
    (ResolvedLValue.storageSlotPath base layout [.word (normWord offset)]).write c r (.word value) =
      .ok (writeWord r base offset value) := by
  have clean : SolidCore.Solidity.Shared.norm value = value := Nat.mod_eq_of_lt fits
  have coerce : coerceStorageWordAs .uint256 (.word value) = .ok value := by
    simp [coerceStorageWordAs, Value.forceAbiLazy, Ty.coerceValue?, Value.asStorageWord?,
      clean, Bind.bind, Except.bind]
  have material : r.storageMaterializedValue (.word value) = .ok (.word value) := by
    simp [Runtime.storageMaterializedValue, Runtime.derefMemoryValueDeep, Runtime.derefMemoryValueWithFuel]
  change r.storeStorageBasePathWithDeepClear c (.slot base layout) _ _ = _
  unfold Runtime.storeStorageBasePathWithDeepClear
  simp only [Bind.bind, Except.bind, material, path]
  change Except.map (fun s => {r with state := s})
    (r.state.storeStorageLayoutAt (fieldSlot base offset) fullWord (.word value)) = _
  have full : wordReplaceBitRange 0 256 (r.state.loadSlot (fieldSlot base offset)) value = value := by
    have idem (w : Nat) : SolidCore.Solidity.Shared.norm w % 2^256 =
        SolidCore.Solidity.Shared.norm w := SolidCore.Solidity.Shared.norm_norm w
    have norm : SolidCore.Solidity.Shared.norm value = value := Nat.mod_eq_of_lt fits
    simp only [wordReplaceBitRange, show (256 == 0) = false by decide, Bool.false_eq_true,
      if_false, Nat.pow_zero, Nat.div_one, Nat.mul_one]
    rw [idem, norm, Nat.sub_self, Nat.zero_add, Nat.mod_eq_of_lt fits, norm]
  simp [State.storeStorageLayoutAt, Bind.bind, Except.bind, coerce, writeWord, fullWord,
    Except.map, full]

macro "resolve_slot" : tactic => `(tactic|
  simp [Runtime.resolveStorageBasePath, Runtime.storageBaseAnchor, State.resolveStoragePathSlot,
    forkLayout, branchLayout, fullWord, structFieldStorageSlot?, StorageLayouts.fieldOffsetAndLayout?,
    StorageLayouts.fieldOffsetAndLayoutFrom?, StorageLayout.cursorStep, Value.expectWord,
    Bind.bind, Except.bind, fieldSlot, wordBytes, normWord, SolidCore.Solidity.Shared.norm,
    SolidCore.Solidity.Shared.wordModulus, EvmYul.UInt256.size])

private theorem parentWrite (n : Nat) (c : Context) (r : Runtime) (base value : Nat)
    (lookup : r.lookupLocal? "branch" = some (.storageSlotRef base branchLayout))
    (result : r.lookupLocal? dst = some (.word value)) (fits : value < R) :
    Stmt.eval (n+1) table c r cashWrite.value =
      pure (.normal (writeWord r base 4 value)) := by
  have cast : uintCast? 256 (.word value) = .ok (.word value) := by
    have norm : SolidCore.Solidity.Shared.norm value = value := Nat.mod_eq_of_lt fits
    change (match some (SolidCore.Solidity.Shared.norm value) with
      | some w => Except.ok (Value.word (SolidCore.Solidity.Shared.norm w % R))
      | none => Except.error RevertData.typeMismatch) = _
    simp [norm, Nat.mod_eq_of_lt fits]
  have rhs : Expr.eval c r cashRhs.value = pure (.word value, r) := by
    change Expr.evalFuel (2+2) c r (.castOp .uintCleanup 256
      (.castOp .uintCast 256 (.var dst))) = _
    apply Inv32Guards.clean _ _ _ _ _ fits
    rw [Expr.evalFuel, Inv32Guards.readWord _ _ _ _ _ result]
    simp only [pure_bind, cast, lift_ok]
  change Stmt.eval (n+1) table c r (.assign (.index (.var "branch") (.word 4))
    cashRhs.value) = _
  have ref : r.lookupStorageBase? "branch" = some (.slot base branchLayout) := by
    simp [Runtime.lookupStorageBase?, lookup]
  have noMem : (LValue.index (.var "branch") (.word 4)).wantsMemoryRefRhs r = false := by
    simp [LValue.wantsMemoryRefRhs, LValue.toExpr, Expr.hasStorageRoot, Expr.hasStorageRefRoot, ref]
  have resolve : (LValue.index (.var "branch") (.word 4)).resolveWithRuntime c r =
      pure (.storageSlotPath base branchLayout [.word 4], r) :=
    resolveField _ _ _ _ _ _ _ lookup
  have caught {α : Type} (x : α) : (pure x : SolI α).caught = pure (.ok x) := rfl
  rw [Stmt.eval]
  dsimp only
  simp only [noMem, Bool.false_eq_true, if_false, rhs, caught, pure_bind, resolve]
  change (match (ResolvedLValue.storageSlotPath base branchLayout [.word 4]).write c r (.word value) with
    | .ok updated => (pure (.normal updated) : SolI Result)
    | .error err => pure (.reverted r err)) = _
  exact congrArg (fun w => match w with
    | .ok updated => (pure (.normal updated) : SolI Result)
    | .error err => pure (.reverted r err)) (storeField c r base 4 value branchLayout fits (by resolve_slot))

private theorem wordBound (r : Runtime) (base offset : Nat) : wordAt r base offset < R :=
  Nat.mod_lt _ (Nat.two_pow_pos 256)

private theorem readAfterWrite (r : Runtime) (base offset value : Nat) (fits : value < R) :
    wordAt (writeWord r base offset value) base offset = value := by
  simp [wordAt, writeWord, State.loadSlot, State.storeSlot, StorageMap.lookup?,
    StorageMap.insertLoop, SolidCore.Solidity.Shared.norm_norm]
  exact Nat.mod_eq_of_lt fits

private theorem readFrame (r : Runtime) (base offset value other index : Nat)
    (apart : fieldSlot base offset ≠ fieldSlot other index) :
    wordAt (writeWord r base offset value) other index = wordAt r other index := by
  have diff : SolidCore.Solidity.Shared.norm (fieldSlot base offset) ≠
      SolidCore.Solidity.Shared.norm (fieldSlot other index) := by
    simpa only [fieldSlot, normWord, SolidCore.Solidity.Shared.norm_norm] using apart
  simp [wordAt, writeWord, State.loadSlot, State.storeSlot, StorageMap.lookup?,
    StorageMap.insertLoop, Std.HashMap.getElem?_insert, diff]

private theorem inputs (c : Context) (r : Runtime) (source child : Nat)
    (aliases : Aliases r source child) :
    Inputs c r dst cashRead.value aggregateRead.value frozenRead.value
      (wordAt r (forkBase source) 2) (wordAt r (branchBase child) 3)
      (wordAt r (forkBase source) 1) := by
  have preserve (name : String) (key : Value) (h : r.lookupLocal? name = some key)
      (names : name ≠ dst ∧ name ≠ a0 ∧ name ≠ a1) :
      (start r dst 0).lookupLocal? name = some key ∧
      (st1 r dst 0 (wordAt r (forkBase source) 2)).lookupLocal? name = some key ∧
      (st2 r dst 0 (wordAt r (forkBase source) 2) (wordAt r (branchBase child) 3)).lookupLocal? name =
        some key := by
    rcases names with ⟨nd, n0, n1⟩
    cases hs : r.locals <;>
      simp_all [start, st1, st2, store, Runtime.lookupLocal?, Runtime.declareLocal,
        Runtime.pushScope, LocalEnv.lookup?, LocalEnv.declare, Frame.lookup?,
        Ne.symm nd, Ne.symm n0, Ne.symm n1]
  have F := preserve "fork" _ aliases.1 (by decide)
  have B := preserve "branch" _ aliases.2 (by decide)
  exact ⟨readClean 1 c _ "fork" (forkBase source) 2 forkLayout F.1 (by resolve_slot),
    readClean 1 c _ "branch" (branchBase child) 3 branchLayout B.2.1 (by resolve_slot),
    readClean 1 c _ "fork" (forkBase source) 1 forkLayout F.2.2 (by resolve_slot)⟩

/-- Starting after the commitment write, execute the actual hoisted call and
write its returned word through the prepared branch storage reference. -/
theorem cashOccurrence (n : Nat) (c : Context) (r : Runtime) (source child : Nat)
    (aliases : Aliases r source child)
    (positive : 0 < wordAt r (forkBase source) 1)
    (fits : wordAt r (forkBase source) 2 * wordAt r (branchBase child) 3 /
      wordAt r (forkBase source) 1 < R) :
    let q := wordAt r (forkBase source) 2 * wordAt r (branchBase child) 3 /
      wordAt r (forkBase source) 1
    Stmt.evalList (n+15) table c r
      [(.varDecl .uint256 dst none), grossCode.value, cashWrite.value] =
      pure (.normal (writeWord (store r dst q) (branchBase child) 4 q)) := by
  dsimp only
  let q := wordAt r (forkBase source) 2 * wordAt r (branchBase child) 3 /
    wordAt r (forkBase source) 1
  have call := Inv32FloorHoist.successAt table productLink floorLink n c r dst
    cashRead.value aggregateRead.value frozenRead.value _ _ _
    (wordBound _ _ _) (wordBound _ _ _) (wordBound _ _ _) positive fits (inputs _ _ _ _ aliases)
    (by decide) (by decide) (by decide) (by decide)
  have B : (store r dst q).lookupLocal? "branch" =
      some (.storageSlotRef (branchBase child) branchLayout) := by
    have old := aliases.2
    cases hs : r.locals <;>
      simp_all [store, Runtime.lookupLocal?, Runtime.declareLocal, LocalEnv.lookup?,
        LocalEnv.declare, Frame.lookup?, dst]
  have D : (store r dst q).lookupLocal? dst = some (.word q) := by
    cases hs : r.locals <;>
      simp [store, Runtime.lookupLocal?, Runtime.declareLocal, hs, LocalEnv.lookup?,
        LocalEnv.declare, Frame.lookup?]
  exact (seqStep _ _ _ _ _ _ _ (Inv32FloorStart.zero _ _ _ _ _)).trans
    ((seqStep _ _ _ _ _ _ _ call).trans
      ((seqStep _ _ _ _ _ _ _ (parentWrite (n+14) c _ _ _ B D fits)).trans (by rw [Stmt.evalList])))

private theorem aggregateWrite (n : Nat) (c : Context) (r : Runtime) (base amount : Nat)
    (branch : r.lookupLocal? "branch" = some (.storageSlotRef base branchLayout))
    (commitment : r.lookupLocal? "commitment" = some (.word amount))
    (checkedContext : c.checked = true) (amountFits : amount < R)
    (fits : wordAt r base 3 + amount < R) :
    Stmt.eval (n+1) table c r commitmentUpdate.value =
      pure (.normal (writeWord r base 3 (wordAt r base 3 + amount))) := by
  let old := wordAt r base 3
  let place := ResolvedLValue.storageSlotPath base branchLayout [.word 3]
  have resolved : Expr.resolveLValueFuel 4 c r (.index (.var "branch") (.word 3)) =
      pure (place, r) := resolveField _ _ _ _ _ _ _ branch
  have read : place.read c r = .ok (.word old) :=
    readPlace c r base 3 branchLayout (by resolve_slot)
  have write : place.write c r (.word (old + amount)) =
      .ok (writeWord r base 3 (old + amount)) :=
    storeField c r base 3 _ branchLayout fits (by resolve_slot)
  have applied : BinaryOp.apply c.checked .add (.word old) (.word amount) =
      .ok (.word (old + amount)) := by
    have H := Inv32Rounding.addition old amount (wordBound _ _ _) amountFits
    rw [if_pos fits] at H
    cases A : BinaryOp.applyWord true .add old amount <;> simp [Except.toOption, A] at H
    rw [checkedContext]
    simp [BinaryOp.apply, Value.forceAbiLazy, BinaryOp.preservesFixedBytesWidth,
      Bind.bind, Except.bind, A, H]
  have rhs : Expr.evalFuel 4 c r (.var "commitment") = pure (.word amount, r) :=
    Inv32Guards.readWord _ _ _ _ _ commitment
  have ev : Expr.eval c r updateExpr.value =
      pure (.word (old + amount), writeWord r base 3 (old + amount)) := by
    change Expr.evalFuel 5 c r (.assignment (some .add) (some (.uint 256))
      (.index (.var "branch") (.word 3)) (.var "commitment")) = _
    rw [Expr.evalFuel, rhs]
    have clean := Inv32Guards.cleanupWord c.checked (old + amount) fits
    simp only [pure_bind, resolved, read, lift_ok, applied, ValueCleanup.apply, clean, write]
  change Stmt.eval (n+1) table c r (.exprStmt updateExpr.value) = _
  rw [Stmt.eval]
  dsimp only
  rw [ev]
  rfl

private theorem guardAt (n : Nat) (c : Context) (r : Runtime) (base : Nat)
    (fork : r.lookupLocal? "fork" = some (.storageSlotRef base forkLayout)) :
    Stmt.eval (n+1) table c r denominatorGuard.value =
      pure (if wordAt r base 1 = 0 then .reverted r (.error "Fork commitment missing")
        else .normal r) := by
  let d := wordAt r base 1
  have test : Expr.eval c r guardExpr.value =
      pure (.word (if d = 0 then 0 else 1), r) := by
    change Expr.evalFuel 6 c r (.binary .ne
      (.castOp .uintCleanup 256 (.index (.var "fork") (.word 1))) (.word 0)) = _
    apply Inv32Eval.binary _ _ _ _ (by intro h; cases h) (by intro h; cases h)
      _ _ (.word d) (.word 0)
    · exact readClean _ _ _ _ _ _ _ fork (by resolve_slot)
    · rw [Expr.evalFuel]
      rfl
    · change .ok (.word (boolWord (!(wordEq d 0)))) = (_ : Except RevertData Value)
      have norm : SolidCore.Solidity.Shared.norm d = d := Nat.mod_eq_of_lt (wordBound _ _ _)
      by_cases zero : d = 0 <;>
        simp [wordEq, norm, boolWord, zero, show SolidCore.Solidity.Shared.norm 0 = 0 by rfl]
  change Stmt.eval (n+1) table c r (.requireStmt guardExpr.value
    (some "Fork commitment missing")) = _
  rw [Stmt.eval]
  dsimp only
  rw [test]
  by_cases zero : wordAt r base 1 = 0 <;> simp only [d, zero, if_true, if_false] <;> rfl

def occurrence : List Stmt :=
  [commitmentUpdate.value, denominatorGuard.value, .varDecl .uint256 dst none,
    grossCode.value, cashWrite.value]

def selectedOccurrence : Option (List Stmt) := do
  let fn ← coordinator.core.findFunctionByName? "choose"
  let .block [_, _, _, .block body] := fn.body | none
  pure (body.drop 2)

theorem occurrenceBound : selectedOccurrence = some occurrence := by
  unfold selectedOccurrence
  cases h : coordinator.core.findFunctionByName? "choose" with
  | none =>
    have impossible := chooseBody
    simp [h] at impossible
  | some fn =>
    have body := Option.some.inj (show some fn.body = some chooseShape.value from
      by simpa only [h, Option.map_some] using chooseBody)
    change (match fn.body with
      | .block [_, _, _, .block body] => some (body.drop 2)
      | _ => none) = _
    rw [body]
    rfl

def SourceReads (r : Runtime) (i : ChoiceWrites.Input) (s : ChoiceWrites.Storage) : Prop :=
  wordAt r (forkBase i.source) 2 = i.forkCash ∧
  wordAt r (forkBase i.source) 1 = i.forkCommitment ∧
  wordAt r (branchBase i.child) 3 = (s.counters i.child).commitment

def Separate (source child : Nat) : Prop :=
  fieldSlot (branchBase child) 3 ≠ fieldSlot (forkBase source) 2 ∧
  fieldSlot (branchBase child) 3 ≠ fieldSlot (forkBase source) 1

/-- Compose the checked commitment update, nonzero guard, executed library call
and resulting write. The cut is after the source and child aliases are bound. -/
theorem occurrenceSuccess (n : Nat) (c : Context) (r : Runtime)
    (i : ChoiceWrites.Input) (s : ChoiceWrites.Storage)
    (aliases : Aliases r i.source i.child) (reads : SourceReads r i s)
    (separate : Separate i.source i.child)
    (checkedContext : c.checked = true)
    (positionRead : r.lookupLocal? "commitment" = some (.word i.position.commitment))
    (chosenFits : (s.counters i.child).commitment + i.position.commitment < R)
    (positive : 0 < i.forkCommitment)
    (quotientFits : i.forkCash * ((s.counters i.child).commitment + i.position.commitment) /
      i.forkCommitment < R) :
    let k := (s.counters i.child).commitment + i.position.commitment
    let q := i.forkCash * k / i.forkCommitment
    let post := writeWord (store (writeWord r (branchBase i.child) 3 k) dst q)
      (branchBase i.child) 4 q
    Stmt.evalList (n+15) table c r occurrence = pure (.normal post) ∧
      wordAt post (branchBase i.child) 4 = q := by
  dsimp only
  let k := (s.counters i.child).commitment + i.position.commitment
  let middle := writeWord r (branchBase i.child) 3 k
  have update := aggregateWrite (n+14) c r _ _ aliases.2 positionRead checkedContext
    (Nat.lt_of_le_of_lt (Nat.le_add_left _ _) chosenFits) (by rw [reads.2.2]; exact chosenFits)
  rw [reads.2.2] at update
  have nextAliases : Aliases middle i.source i.child := aliases
  have X : wordAt middle (forkBase i.source) 2 = i.forkCash :=
    (readFrame _ _ _ _ _ _ separate.1).trans reads.1
  have D : wordAt middle (forkBase i.source) 1 = i.forkCommitment :=
    (readFrame _ _ _ _ _ _ separate.2).trans reads.2.1
  have Y : wordAt middle (branchBase i.child) 3 = k := readAfterWrite _ _ _ _ chosenFits
  have guard := guardAt (n+14) c middle _ nextAliases.1
  rw [D, if_neg (Nat.ne_of_gt positive)] at guard
  have suffix := cashOccurrence n c middle i.source i.child nextAliases
    (by rw [D]; exact positive) (by rw [X, Y, D]; exact quotientFits)
  rw [X, Y, D] at suffix
  exact ⟨(seqStep _ _ _ _ _ _ _ update).trans ((seqStep _ _ _ _ _ _ _ guard).trans suffix),
    readAfterWrite _ _ _ _ quotientFits⟩

theorem zeroGuard (n : Nat) (c : Context) (r : Runtime) (source child : Nat)
    (aliases : Aliases r source child) (zero : wordAt r (forkBase source) 1 = 0) :
    Stmt.evalList (n+1) table c r
      [denominatorGuard.value, .varDecl .uint256 dst none, grossCode.value, cashWrite.value] =
      pure (.reverted r (.error "Fork commitment missing")) := by
  have guard := guardAt n c r _ aliases.1
  rw [zero, if_pos rfl] at guard
  exact Inv32Revert.stop _ _ _ _ _ _ _ _ guard

theorem highGuard (n : Nat) (c : Context) (r : Runtime) (source child : Nat)
    (aliases : Aliases r source child)
    (positive : 0 < wordAt r (forkBase source) 1)
    (over : wordAt r (forkBase source) 1 ≤
      wordAt r (forkBase source) 2 * wordAt r (branchBase child) 3 / R) :
    ∃ next err, Stmt.evalList (n+25) table c r
      [(.varDecl .uint256 dst none), grossCode.value, cashWrite.value] =
      pure (.reverted next err) := by
  let x := wordAt r (forkBase source) 2
  let y := wordAt r (branchBase child) 3
  let d := wordAt r (forkBase source) 1
  let initial := Inv32FloorHoist.state r dst 0 x y d 0
  have large : R ≤ x*y/d :=
    Nat.le_of_not_gt (fun fits => Nat.not_lt_of_ge over
      ((ChoiceWrites.quotient_fits_iff positive).mp fits))
  obtain ⟨next, err, call⟩ := Inv32FloorOverflow.callAt table rejectionLinks n c initial
    a0 a1 a2 [Inv32FloorHoist.ret] x y d
    (wordBound _ _ _) (wordBound _ _ _) (wordBound _ _ _) positive large rfl rfl rfl
  have cap := Inv32Revert.capture _ _ _ _ _ _ [Inv32FloorHoist.ret] _ call
  have hoist : Stmt.eval (n+25) table c (store r dst 0) grossCode.value =
      pure (.reverted next.popScope err) :=
    Inv32Revert.blockRevert _ _ _ _ _ _ _
      ((Inv32FloorHoist.bindArgs (n+23) _ _ _ _ _ _ _ _ _ _ _
        (inputs _ _ _ _ aliases)).trans (Inv32Revert.stop _ _ _ _ _ _ _ _ cap))
  exact ⟨next.popScope, err, (seqStep _ _ _ _ _ _ _ (Inv32FloorStart.zero _ _ _ _ _)).trans
    (Inv32Revert.stop _ _ _ _ _ _ _ _ hoist)⟩

private theorem writeTwice {α : Type} (f : Nat → α) (key : Nat) (a b : α) :
    ChildSlots.write (ChildSlots.write f key a) key b = ChildSlots.write f key b := by
  funext k
  by_cases same : k = key <;> simp [ChildSlots.write, same]

private theorem atKey {α : Type} (f : Nat → α) (key : Nat) (v : α) :
    ChildSlots.write f key v key = v := by
  simp [ChildSlots.write]

private theorem checkedBound {n value : Nat} (h : ChoiceWrites.checked n = some value) :
    n < R ∧ value = n := by
  unfold ChoiceWrites.checked at h
  split at h
  · exact ⟨by assumption, (Option.some.inj h).symm⟩
  · contradiction

private theorem choiceBounds {i : ChoiceWrites.Input} {s after : ChoiceWrites.Storage}
    {accept : ChoiceWrites.Import} (ran : ChoiceWrites.execute i accept s = some after) :
    let k := (s.counters i.child).commitment + i.position.commitment
    k < R ∧ i.forkCash * k / i.forkCommitment < R := by
  unfold ChoiceWrites.execute at ran
  simp only [ChoiceWrites.Storage.setBacking, ChoiceWrites.Storage.setCommitment, atKey,
    writeTwice] at ran
  obtain ⟨_, _, ran⟩ := Option.bind_eq_some_iff.mp ran
  obtain ⟨_, _, ran⟩ := Option.bind_eq_some_iff.mp ran
  obtain ⟨chosen, checkedChosen, ran⟩ := Option.bind_eq_some_iff.mp ran
  obtain ⟨_, _, ran⟩ := Option.bind_eq_some_iff.mp ran
  obtain ⟨_, cash, _⟩ := Option.bind_eq_some_iff.mp ran
  have ⟨bound, eq⟩ := checkedBound checkedChosen
  unfold ChoiceWrites.mulDiv at cash
  split at cash
  · contradiction
  · subst chosen
    exact ⟨bound, (checkedBound cash).1⟩

/-- Each successful ChoiceWrites occurrence has a matching checked library
execution and the same parentCash word at the immediate write and journal cut. -/
theorem committedChoice (n : Nat) (c : Context) (r : Runtime)
    {i : ChoiceWrites.Input} {s after : ChoiceWrites.Storage} {accept : ChoiceWrites.Import}
    (ran : ChoiceWrites.execute i accept s = some after)
    (aliases : Aliases r i.source i.child) (reads : SourceReads r i s)
    (separate : Separate i.source i.child) (checkedContext : c.checked = true)
    (positionRead : r.lookupLocal? "commitment" = some (.word i.position.commitment)) :
    ∃ post, (selectedOccurrence.map (Stmt.evalList (n+15) table c r)) =
      some (pure (.normal post)) ∧ wordAt post (branchBase i.child) 4 = (after.counters i.child).gross := by
  have result := ChoiceWrites.success ran
  obtain ⟨chosenFits, quotientFits⟩ := choiceBounds ran
  obtain ⟨execution, cash⟩ := occurrenceSuccess n c r i s aliases reads separate checkedContext
    positionRead chosenFits result.2.1 quotientFits
  refine ⟨_, by rw [occurrenceBound]; exact congrArg some execution, cash.trans ?_⟩
  rw [result.1]
  simp only [atKey]

#print axioms Inv32FloorSuccess.executionAt
#print axioms Inv32FloorCall.successAt
#print axioms Inv32FloorOverflow.callAt
#print axioms occurrenceBound
#print axioms cashOccurrence
#print axioms occurrenceSuccess
#print axioms zeroGuard
#print axioms highGuard
#print axioms committedChoice

end Inv11.GrossExecution
