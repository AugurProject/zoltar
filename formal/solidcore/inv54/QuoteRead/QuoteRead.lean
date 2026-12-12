import QuoteReadModel
import Inv54QuoteCut

set_option autoImplicit false
set_option maxHeartbeats 1000000

namespace Inv54.QuoteRead

open Inv51.Storage Inv18.PublicHistory Inv18.PublicView Inv54.BidPrefix
open SolidCore.Solidity hiding Word
open SolidCore.Solidity.Source (State checkedDiv checkedMul)

def mappingBase : MappingBase := fun key slot =>
  BitVec.ofNat 256 (SolidCore.Solidity.Source.mappingStorageSlot slot.toNat key.toNat)

def stateMemory (state : State) : Memory := fun slot =>
  BitVec.ofNat 256 (state.loadSlot slot.toNat)

theorem mapping_key_exact (slot key : Word) :
    (SolidCore.Solidity.Source.mappingStorageSlotForKey slot.toNat .uint256 (.word key.toNat)).map
        (BitVec.ofNat 256) = .ok (mappingBase key slot) := by
  change (Except.ok (SolidCore.Solidity.Source.mappingStorageSlot slot.toNat
    (Shared.norm key.toNat))).map (BitVec.ofNat 256) = _
  rw [show Shared.norm key.toNat = key.toNat from Nat.mod_eq_of_lt key.isLt]
  rfl

theorem packed_field_exact (state : State) (slot : Word) (field : Field)
    (positive : 0 < field.width) (width : field.width ≤ 256) :
    SolidCore.Solidity.Source.wordBitRange field.offset field.width (state.loadSlot slot.toNat) =
      (readField field (stateMemory state slot)).toNat := by
  have fits :
      (Shared.norm (state.loadSlot slot.toNat) / 2^field.offset) % 2^field.width < 2^256 :=
    Nat.lt_of_lt_of_le (Nat.mod_lt _ (Nat.two_pow_pos _)) (Nat.pow_le_pow_right (by decide) width)
  simp only [SolidCore.Solidity.Source.wordBitRange, beq_iff_eq,
    Nat.ne_of_gt positive, ite_false]
  change ((Shared.norm (state.loadSlot slot.toNat) / 2^field.offset) % 2^field.width) %
      2^256 = ((state.loadSlot slot.toNat % 2^256) >>> field.offset) % 2^field.width
  rw [Nat.mod_eq_of_lt fits, Nat.shiftRight_eq_div_pow]
  rfl

def bidWord (memory : Memory) (key : Word) (offset : Nat) : Word :=
  memory (mappingBase key (BitVec.ofNat 256 bidsSlot) + BitVec.ofNat 256 offset)

def owner (memory : Memory) (key : Word) :=
  QuoteCut.fullOwner mappingBase memory key

def settled (memory : Memory) (key : Word) : Bool :=
  readField settledField (bidWord memory key 0) != 0

def blocked (memory : Memory) (key : Word) : Bool :=
  (readScalars memory).finalized || owner memory key == 0 || settled memory key

/-- The uint256 expression in Math.ternary used by Math.min.
    The condition is converted to the word zero or one by SafeCast. -/
def mathMin (a b : Word) : Word :=
  b ^^^ ((a ^^^ b) * (if a.toNat < b.toNat then 1 else 0))

theorem mathMin_exact (a b : Word) : (mathMin a b).toNat = min a.toNat b.toNat := by
  by_cases smaller : a.toNat < b.toNat
  · have xorCancel : b ^^^ (a ^^^ b) = a := by
      rw [BitVec.xor_comm a b, ← BitVec.xor_assoc]
      simp
    rw [mathMin, ite_eq_left smaller]
    have one : (a ^^^ b) * (1 : Word) = a ^^^ b := BitVec.mul_one _
    rw [one, xorCancel, Nat.min_eq_left (Nat.le_of_lt smaller)]
  · simp [mathMin, smaller, Nat.min_eq_right (Nat.le_of_not_gt smaller)]

/-- Frame of the quote after decoding the full uint256 argument. The only
    callback is the prefix result at that same full key. -/
def execute (memory : Memory) (key : Word) (prefixRead : Word → Option Nat) : Option Nat := do
  if blocked memory key then return 0
  let view := readScalars memory
  let quotient ← (checkedDiv true view.inventoryAttoRep.toNat (bidWord memory key 2).toNat).toOption
  let capacity := (mathMin view.targetLots (BitVec.ofNat 256 quotient)).toNat
  let ahead ← prefixRead key
  if ahead < capacity then return 0
  (checkedMul true (bidWord memory key 1).toNat view.lotAttoEth.toNat).toOption

def packedPrefix (memory : Memory) (key : Word) : Option Nat :=
  let id := key.truncate 96
  if key = QuoteCut.fullId id then run mappingBase memory id 137 (rootId memory) 0 else none

private theorem full_truncate (id : Id) : (QuoteCut.fullId id).truncate 96 = id := by
  apply BitVec.toNat_inj.mp
  simp [QuoteCut.fullId]

theorem packedPrefix_full (memory : Memory) (id : Id) :
    packedPrefix memory (QuoteCut.fullId id) = run mappingBase memory id 137 (rootId memory) 0 := by
  simp [packedPrefix, full_truncate]

theorem packedPrefix_rank {memory : Memory} {book : Inv51.Auction} (reachable : Inv51.Reachable book)
    (represented : Represents mappingBase memory (rootId memory) book.root.erase)
    (bid : Inv51.Entry) (member : bid ∈ book.root.erase.entries) (id : Id) (key : id.toNat = bid.1) :
    packedPrefix memory (QuoteCut.fullId id) = some (rank bid book.root.erase.entries) := by
  rw [packedPrefix_full]
  exact represented_prefix reachable represented bid member id key 137 (Nat.le_refl _)

private theorem div_exact (a b : Word) :
    (checkedDiv true a.toNat b.toNat).toOption =
      if b.toNat = 0 then none else some (a.toNat / b.toNat) := by
  have clean (x : Word) : Shared.norm x.toNat = x.toNat := Nat.mod_eq_of_lt x.isLt
  have val (x : Word) : (Shared.toEvmWord x.toNat).val.val = x.toNat := by
    change (x.toNat % 2^256) % 2^256 = x.toNat
    simp [Nat.mod_eq_of_lt x.isLt]
  rw [checkedDiv, clean]
  split
  · rfl
  · change some (((Shared.toEvmWord a.toNat).val.val /
        (Shared.toEvmWord b.toNat).val.val) % 2^256) = _
    rw [val, val, Nat.mod_eq_of_lt (Nat.lt_of_le_of_lt (Nat.div_le_self _ _) a.isLt)]

private theorem mul_exact (a b : Word) :
    (checkedMul true a.toNat b.toNat).toOption = add256 0 (a.toNat * b.toNat) := by
  have clean (x : Word) : Shared.norm x.toNat = x.toNat := Nat.mod_eq_of_lt x.isLt
  have val (x : Word) : (Shared.toEvmWord x.toNat).val.val = x.toNat := by
    change (x.toNat % 2^256) % 2^256 = x.toNat
    simp [Nat.mod_eq_of_lt x.isLt]
  unfold checkedMul add256
  rw [clean, clean, Nat.zero_add]
  simp only [Bool.true_and, decide_eq_true_eq]
  change (if 2^256 ≤ a.toNat * b.toNat then Except.error .overflow
    else Except.ok (Shared.mulWord a.toNat b.toNat) :
    Except SolidCore.Solidity.Source.RevertData Nat).toOption = _
  by_cases fits : a.toNat * b.toNat < 2^256
  · rw [ite_eq_right (Nat.not_le.mpr fits), ite_eq_left fits]
    change some ((((Shared.toEvmWord a.toNat).val.val *
        (Shared.toEvmWord b.toNat).val.val) % 2^256) % 2^256) = _
    rw [val, val, Nat.mod_eq_of_lt fits, Nat.mod_eq_of_lt fits]
  · rw [ite_eq_left (Nat.le_of_not_gt fits), ite_eq_right fits]
    rfl

/-- Interpret the final binary operation once its two storage operands
    have been evaluated. The right operand is evaluated first. -/
theorem eval_final_product (fuel : Nat) (context : SolidCore.Solidity.Source.Context)
    (runtime : SolidCore.Solidity.Source.Runtime)
    (lotsExpr lotValueExpr : SolidCore.Solidity.Source.Expr) (lots lotValue : Word)
    (checked : context.checked = true)
    (left : SolidCore.Solidity.Source.Expr.evalFuel fuel context runtime lotsExpr =
      pure (.word lots.toNat, runtime))
    (right : SolidCore.Solidity.Source.Expr.evalFuel fuel context runtime lotValueExpr =
      pure (.word lotValue.toNat, runtime))
    (fits : lots.toNat * lotValue.toNat < 2^256) :
    SolidCore.Solidity.Source.Expr.evalFuel (fuel+1) context runtime (.binary .mul lotsExpr lotValueExpr) =
      pure (.word (lots.toNat * lotValue.toNat), runtime) := by
  have product := mul_exact lots lotValue
  simp only [add256, Nat.zero_add, ite_eq_left fits] at product
  have exactProduct : checkedMul true lots.toNat lotValue.toNat =
      .ok (lots.toNat * lotValue.toNat) := by
    cases outcome : checkedMul true lots.toNat lotValue.toNat with
    | error _ => simp [outcome, Except.toOption] at product
    | ok _ =>
      rw [outcome] at product
      exact congrArg Except.ok (Option.some.inj product)
  have operation : SolidCore.Solidity.Source.BinaryOp.apply context.checked .mul
      (.word lots.toNat) (.word lotValue.toNat) =
        .ok (.word (lots.toNat * lotValue.toNat)) := by
    simp [SolidCore.Solidity.Source.BinaryOp.apply, SolidCore.Solidity.Source.Value.forceAbiLazy,
      SolidCore.Solidity.Source.BinaryOp.applyWord, checked, exactProduct,
      SolidCore.Solidity.Source.BinaryOp.preservesFixedBytesWidth, Bind.bind, Except.bind]
  have bindPure {α β : Type} (value : α) (next : α → SolidCore.Solidity.Source.SolI β) :
      (pure value >>= next) = next value := rfl
  rw [SolidCore.Solidity.Source.Expr.evalFuel]
  simp only [left, right, bindPure, operation]
  rfl
  all_goals intro impossible; cases impossible

theorem blocked_returns_zero (memory : Memory) (key : Word) (prefixRead : Word → Option Nat)
    (guard : blocked memory key = true) : execute memory key prefixRead = some 0 := by
  simp [execute, guard]

theorem execute_quoteAt (memory : Memory) (id : Id) :
    execute memory (QuoteCut.fullId id) (packedPrefix memory) =
      CommittedHistory.quoteAt mappingBase memory id := by
  have flags : blocked memory (QuoteCut.fullId id) =
      ((readScalars memory).finalized || (readBid mappingBase memory id).owner == 0 ||
        (readBid mappingBase memory id).settled) := by
    simp [blocked, owner, settled, bidWord, readBid, bidField, bidCell, QuoteCut.fullId,
      QuoteCut.fullOwner, ownerField, settledField]
  have lots : (bidWord memory (QuoteCut.fullId id) 1).toNat =
      (readBid mappingBase memory id).lots := by
    simp [bidWord, QuoteCut.fullId, readBid, Inv51.Storage.bidWeight, bidCell,
      Inv51.Storage.bidLots, readField]
  have minimum : (bidWord memory (QuoteCut.fullId id) 2).toNat =
      (readBid mappingBase memory id).minimum := by
    simp [bidWord, QuoteCut.fullId, readBid, price, bidMinimumField, bidCell, readField]
  simp only [execute, CommittedHistory.quoteAt, flags, div_exact, ← minimum, ← lots,
    packedPrefix_full, mul_exact]
  split
  · rfl
  · split
    · rfl
    · simp only [mathMin_exact, BitVec.toNat_ofNat, Bind.bind, Option.bind]
      rw [Nat.mod_eq_of_lt (Nat.lt_of_le_of_lt (Nat.div_le_self _ _) (readScalars memory).inventoryAttoRep.isLt)]

/-- Outstanding wrapper simulation for successful runs. The prefix result
    is obtained by running the same checked internal function in isolation.
    This premise includes transport from the actual call-site runtime to
    that isolated frame, plus the wrapper's ABI and Math.min/ternary calls. -/
def InterpreterBridge (fuel prefixFuel : Nat) (state : State) (key : Word) : Prop :=
  ∀ output, observed fuel state key.toNat = some output →
    (execute (stateMemory state) key (fun arg => observedPrefix prefixFuel state arg.toNat)).map
      SolidCore.Solidity.Source.ABI.encodeWord = some output

/-- Outstanding interpreter correspondence for _bidPrefix and _before.
    It is only needed when the guard lets execution reach the quote path. -/
def PrefixBridge (prefixFuel : Nat) (state : State) (key : Word) : Prop :=
  blocked (stateMemory state) key = false →
    observedPrefix prefixFuel state key.toNat = packedPrefix (stateMemory state) key

theorem successful_blocked {fuel prefixFuel : Nat} {state : State} {key : Word}
    {output : List Nat} (bridge : InterpreterBridge fuel prefixFuel state key)
    (guard : blocked (stateMemory state) key = true)
    (success : observed fuel state key.toNat = some output) :
    output = SolidCore.Solidity.Source.ABI.encodeWord 0 := by
  have reduced := bridge output success
  rw [blocked_returns_zero _ _ _ guard] at reduced
  exact (Option.some.inj reduced).symm

theorem successful_quote {fuel prefixFuel : Nat} {state : State} {key : Word} {id : Id}
    {output : List Nat} (bridge : InterpreterBridge fuel prefixFuel state key)
    (prefixMatches : PrefixBridge prefixFuel state key) (sameKey : key = QuoteCut.fullId id)
    (success : observed fuel state key.toNat = some output) :
    ∃ amount, CommittedHistory.quoteAt mappingBase (stateMemory state) id = some amount ∧
      output = SolidCore.Solidity.Source.ABI.encodeWord amount := by
  have plugged :
      execute (stateMemory state) key (fun arg => observedPrefix prefixFuel state arg.toNat) =
        execute (stateMemory state) key (packedPrefix (stateMemory state)) := by
    cases guard : blocked (stateMemory state) key with
    | false => simp only [execute, guard, Bool.false_eq_true, ite_false, prefixMatches guard]
    | true => rw [blocked_returns_zero _ _ _ guard, blocked_returns_zero _ _ _ guard]
  have reduced := bridge output success
  rw [plugged, sameKey, execute_quoteAt] at reduced
  cases quote : CommittedHistory.quoteAt mappingBase (stateMemory state) id with
  | none => simp [quote] at reduced
  | some amount => exact ⟨amount, rfl, by simpa [quote] using reduced.symm⟩

/-- Use the same calldata and storage for the executed read and the QuoteCut
    eligibility result. The history supplies the admitted narrow identifier. -/
theorem successful_cut {ctx : QuoteCut.Context} {openingMemory : Memory}
    {atQuote later : QuoteCut.Cut} {fuel prefixFuel : Nat} {state : State} {key : Word}
    {output : List Nat}
    (base : ctx.base = mappingBase) (storage : atQuote.memory = stateMemory state)
    (opening : QuoteCut.Opening ctx.receipts ctx.auction ctx.base ctx.args openingMemory key)
    (prior : QuoteCut.Segment ctx key (QuoteCut.genesisCut openingMemory) atQuote)
    (read : ctx.receipts.readQuote ctx.auction atQuote.occurrence atQuote.memory key)
    (suffix : QuoteCut.Segment ctx key atQuote later)
    (existing : QuoteCut.fullOwner ctx.base atQuote.memory key ≠ 0)
    (unsettled : readField settledField
      (atQuote.memory (ctx.base key (BitVec.ofNat 256 bidsSlot))) = 0)
    (bridge : InterpreterBridge fuel prefixFuel state key)
    (prefixMatches : PrefixBridge prefixFuel state key)
    (success : observed fuel state key.toNat = some output) :
    ∃ id amount preview lots,
      key = QuoteCut.fullId id ∧ QuoteCut.ReturnedBefore ctx atQuote.occurrence key ∧
      output = SolidCore.Solidity.Source.ABI.encodeWord amount ∧
      previewFinalization ctx.base atQuote.memory (readScalars atQuote.memory).targetLots 0 138 =
        some preview ∧ CommittedHistory.fillAt ctx.base atQuote.memory id preview = some lots ∧
      (0 < amount ↔ lots = 0) := by
  obtain ⟨id, amount, preview, lots, _, _, sameKey, before, _, quote, previewRead, fill, eligible, _⟩ :=
    QuoteCut.catalogue opening prior read suffix existing unsettled
  obtain ⟨result, actualQuote, outputEq⟩ := successful_quote bridge prefixMatches sameKey success
  rw [base, storage, actualQuote] at quote
  have sameAmount := Option.some.inj quote
  subst amount
  exact ⟨id, result, preview, lots, sameKey, before, outputEq, previewRead, fill, eligible⟩

end Inv54.QuoteRead

#print axioms Inv54.QuoteRead.mathMin_exact
#print axioms Inv54.QuoteRead.mapping_key_exact
#print axioms Inv54.QuoteRead.packed_field_exact
#print axioms Inv54.QuoteRead.packedPrefix_rank
#print axioms Inv54.QuoteRead.eval_final_product
#print axioms Inv54.QuoteRead.blocked_returns_zero
#print axioms Inv54.QuoteRead.execute_quoteAt
#print axioms Inv54.QuoteRead.successful_blocked
#print axioms Inv54.QuoteRead.successful_quote
#print axioms Inv54.QuoteRead.successful_cut
