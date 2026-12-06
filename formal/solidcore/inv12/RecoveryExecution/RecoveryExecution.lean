import RecoveryLowered
import CommittedAllocation

namespace Inv12.RecoveryExecution

set_option autoImplicit false

def flagByte (bits : Word) : Word := (bits >>> 8) &&& 255

def packedWrite (bits : Word) : Word := (bits &&& ~~~(65280 : Word)) ||| 256

def expectedWithdrawal (source settlement amount : Word) : Option Withdrawal :=
  if amount = 0 then none else
    some ⟨settlement &&& 0xffffffffffffffffffffffffffffffffffffffff, 0,
      0xd20e92db, sourceKey source, amount⟩

private theorem update_flag (bits : Word) :
    flagByte (packedWrite bits) = 1 ∧
      (packedWrite bits &&& ~~~(65280 : Word)) = bits &&& ~~~(65280 : Word) := by
  unfold flagByte packedWrite
  constructor
  · rw [BitVec.ushiftRight_or_distrib, BitVec.ushiftRight_and_distrib,
      BitVec.and_or_distrib_right, BitVec.and_assoc]
    have mask : ((~~~(65280 : Word)) >>> 8) &&& 255 = 0 := by decide
    rw [mask]
    simp
  · rw [BitVec.and_or_distrib_right, BitVec.and_assoc]
    have mask : (256 : Word) &&& ~~~(65280 : Word) = 0 := by decide
    rw [mask, BitVec.and_self]
    simp

private theorem fullWrite (old new : Word) :
    (old &&& ~~~(0xffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff : Word)) |||
      ((new <<< 0) &&& 0xffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff) = new := by
  change (old &&& ~~~(BitVec.allOnes 256)) ||| ((new <<< (0 : Nat)) &&& BitVec.allOnes 256) = new
  rw [BitVec.not_allOnes, BitVec.and_zero, BitVec.zero_or, BitVec.shiftLeft_zero, BitVec.and_allOnes]

private theorem targetMask (target : Word) :
    (target &&& 0xffffffffffffffffffffffffffffffffffffffff) &&&
      0xffffffffffffffffffffffffffffffffffffffff =
    target &&& 0xffffffffffffffffffffffffffffffffffffffff := by
  rw [BitVec.and_assoc, BitVec.and_self]

private theorem sameSource (source : Word) : abiSource source = sourceKey source := by
  unfold abiSource sourceKey
  rw [BitVec.and_assoc, BitVec.and_self]

private theorem slot27 (row : Word) : row + 2 ≠ row + 7 := by
  intro h
  have := congrArg (· - row) h
  simp at this

private theorem slot47 (row : Word) : row + 4 ≠ row + 7 := by
  intro h
  have := congrArg (· - row) h
  simp at this

private theorem slot75 (row : Word) : row + 7 ≠ row + 5 := by
  intro h
  have := congrArg (· - row) h
  simp at this

theorem skipFunded (s : Storage) (row source settlement : Word)
    (funded : flagByte (s (row + 7)) ≠ 0) :
    executeAt s row source settlement = .next s none := by
  simp only [flagByte] at funded
  simp only [executeAt, ite_eq_right funded, ite_true, ite_eq_right (by decide : (1 : Word) ≠ 0)]

theorem checkedUnderflow (s : Storage) (row source settlement : Word)
    (cold : flagByte (s (row + 7)) = 0)
    (underflow : s (row + 2) < s (row + 4)) :
    executeAt s row source settlement = .panic := by
  have wraps : s (row + 2) < s (row + 2) - s (row + 4) := by
    rw [BitVec.lt_def, BitVec.toNat_sub_of_lt underflow]
    have assignedFits := (s (row + 4)).isLt
    rw [BitVec.lt_def] at underflow
    omega
  unfold flagByte at cold
  simp only [executeAt, cold, ite_eq_left, ite_eq_right (by decide : (1 : Word) ≠ 0),
    BitVec.ushiftRight_zero, store, ite_eq_right (slot27 row), ite_eq_right (slot47 row), wraps]

theorem firstFunding (s : Storage) (row source settlement : Word)
    (cold : flagByte (s (row + 7)) = 0)
    (bound : s (row + 4) ≤ s (row + 2)) :
    let amount := s (row + 2) - s (row + 4)
    let staged := store (store s (row + 7) (packedWrite (s (row + 7)))) (row + 5) amount
    executeAt s row source settlement = .next staged (expectedWithdrawal source settlement amount) ∧
    flagByte (staged (row + 7)) = 1 ∧
    staged (row + 7) &&& ~~~(65280 : Word) = s (row + 7) &&& ~~~(65280 : Word) ∧
    (staged (row + 5)).toNat = (s (row + 2)).toNat - (s (row + 4)).toNat ∧
    (∀ slot, slot ≠ row + 7 → slot ≠ row + 5 → staged slot = s slot) := by
  have noPanic : ¬ s (row + 2) < s (row + 2) - s (row + 4) := by
    rw [BitVec.lt_def, BitVec.toNat_sub_of_le bound]
    omega
  have guard := cold
  unfold flagByte at guard
  dsimp only
  refine ⟨?_, ?_, ?_, ?_, ?_⟩
  · simp only [executeAt, guard, ite_eq_left, ite_eq_right (by decide : (1 : Word) ≠ 0),
      BitVec.ushiftRight_zero, fullWrite, targetMask, sameSource]
    simp only [store, ite_eq_right (slot27 row), ite_eq_right (slot47 row), noPanic, ite_false, ite_true]
    simp only [packedWrite, expectedWithdrawal]
    split <;> simp_all
  · simpa only [store, ite_eq_right (slot75 row), ite_eq_left rfl] using (update_flag (s (row + 7))).1
  · simpa only [store, ite_eq_right (slot75 row), ite_eq_left rfl] using (update_flag (s (row + 7))).2
  · simpa only [store, ite_eq_left rfl] using BitVec.toNat_sub_of_le bound
  · intro slot flags neutral
    simp only [store, ite_eq_right flags, ite_eq_right neutral]


open CommittedAllocation (Cut State CommittedRun RecoveryHistory sourceState)
open Journal (Entry)
open Inv11.JournalKeys (Occurrence)

def execute (s : Storage) (source settlement : Word) : Result :=
  executeAt s (forkSlot source) source settlement

theorem decodedSource (source : Nat) (bound : source < 2 ^ 248) :
    (sourceKey (BitVec.ofNat 256 source)).toNat = source := by
  have fits : source < 2 ^ 256 := by omega
  unfold sourceKey
  simp only [BitVec.toNat_and, BitVec.toNat_ofNat, Nat.mod_eq_of_lt fits]
  change (source &&& (2^248 - 1)) &&& (2^248 - 1) = source
  rw [Nat.and_two_pow_sub_one_of_lt_two_pow bound, Nat.and_two_pow_sub_one_of_lt_two_pow bound]

/-- Endpoints of the same committed invocation. The start heaps are sampled
after inline freeze and settlement-address decoding. Separate observations
mark the private function return and the outer commit. -/
structure Invocation {c : Cut} {prior : List Occurrence} {entries : List Entry}
    {r : FirstFunding.Recovery} (history : RecoveryHistory (c.trace prior entries r) r) where
  input : Storage
  questionReturn : Storage
  committed : Storage
  settlement : Word
  withdrawal : Option Withdrawal
  sourceBound : c.source < 2 ^ 248

/-- Physical framing across an observed continuation. For the private
return the continuation includes the exact optional withdrawal and the
ledger lookups. The public continuation includes share consumption,
recording, payout, lock exit and ancestor commit. -/
structure TailFrame (row : Word) (staged committed : Storage) : Prop where
  flags : committed (row + 7) = staged (row + 7)
  neutral : committed (row + 5) = staged (row + 5)

theorem committedFullChoice {scope : PendingHistory.Scope} {c : Cut}
    {clearing : PendingHistory.Clearing scope} {s last : State scope} {prior : List Occurrence}
    {entries : List Entry} {r : FirstFunding.Recovery}
    (run : CommittedRun c clearing prior entries s last r)
    (history : RecoveryHistory (c.trace prior entries r) r)
    (keys : Inv11.JournalKeys.check Inv11.ChildSlots.nativeKey (prior ++ CommittedAllocation.slots c entries) = true)
    (call : Invocation history)
    (flagRead : let row := forkSlot (BitVec.ofNat 256 c.source)
      flagByte (call.input (row + 7)) =
        BitVec.ofNat 256 (FirstFunding.freeze (c.trace prior entries r) r.time history.before).funded.toNat)
    (cashRead : let row := forkSlot (BitVec.ofNat 256 c.source)
      (call.input (row + 2)).toNat =
        (FirstFunding.freeze (c.trace prior entries r) r.time history.before).cash)
    (assignedRead : let row := forkSlot (BitVec.ofNat 256 c.source)
      (call.input (row + 4)).toNat = last.coordinator.assignedCash c.source)
    (questionTail : ∀ staged request,
      execute call.input (BitVec.ofNat 256 c.source) call.settlement = .next staged request →
      call.withdrawal = request ∧
        TailFrame (forkSlot (BitVec.ofNat 256 c.source)) staged call.questionReturn)
    (publicTail : TailFrame (forkSlot (BitVec.ofNat 256 c.source)) call.questionReturn call.committed)
    (covers : FullAllocation.Covers c.inventory.inventory.pieces (Journal.records entries))
    (nonempty : 0 < (sourceState c entries).children.length) :
    let row := forkSlot (BitVec.ofNat 256 c.source)
    let basket := (call.committed (row + 5)).toNat
    flagByte (call.committed (row + 7)) = 1 ∧
    call.committed (row + 7) &&& ~~~(65280 : Word) = call.input (row + 7) &&& ~~~(65280 : Word) ∧
    (call.questionReturn (row + 5)).toNat = history.after.neutral ∧
    basket = history.after.neutral ∧
    basket ≤ (sourceState c entries).children.length - 1 ∧
    (if basket = 0 then call.withdrawal = none else
      ∃ sent, call.withdrawal = some sent ∧ sent.target = call.settlement &&& 0xffffffffffffffffffffffffffffffffffffffff ∧
        sent.value = 0 ∧ sent.selector = 0xd20e92db ∧ sent.source.toNat = c.source ∧ sent.amount.toNat = basket) := by
  obtain ⟨cold, _, cash, _, _, _, _, _, _, _, _, _, bound, modeledNeutral, _, covered, dust⟩ :=
    CommittedAllocation.firstRecovery run history keys
  let source := BitVec.ofNat 256 c.source
  let row := forkSlot source
  have guard : flagByte (call.input (row + 7)) = 0 := by
    simpa only [row, source, cold] using flagRead
  have cashEq : (call.input (row + 2)).toNat = c.reads.coordinatorCash := cashRead.trans cash
  have fits : call.input (row + 4) ≤ call.input (row + 2) := by
    rw [BitVec.le_def, assignedRead, cashEq]
    exact bound
  obtain ⟨execution, flag, neighbors, stored, _⟩ := firstFunding call.input row source call.settlement guard fits
  obtain ⟨observed, returned⟩ := questionTail _ _ execution
  have frame := TailFrame.mk (publicTail.flags.trans returned.flags)
    (publicTail.neutral.trans returned.neutral)
  have returnEq : (call.questionReturn (row + 5)).toNat = history.after.neutral := by
    rw [returned.neutral, stored, cashEq, assignedRead, modeledNeutral]
  have basketEq : (call.committed (row + 5)).toNat = history.after.neutral := by
    rw [frame.neutral, stored, cashEq, assignedRead, modeledNeutral]
  dsimp only
  refine ⟨frame.flags ▸ flag, frame.flags ▸ neighbors, returnEq, basketEq, ?_, ?_⟩
  · rw [basketEq]
    exact dust (covered covers) nonempty
  · let amount := call.input (row + 2) - call.input (row + 4)
    have amountEq : amount.toNat = (call.committed (row + 5)).toNat := by
      rw [frame.neutral, stored]
      exact BitVec.toNat_sub_of_le fits
    rw [observed, ← amountEq]
    unfold expectedWithdrawal
    by_cases zero : amount = 0
    · have zeroWord : call.input (row + 2) - call.input (row + 4) = 0 := zero
      rw [zero, zeroWord]
      rfl
    · have positive : amount.toNat ≠ 0 := fun h => zero (BitVec.eq_of_toNat_eq h)
      change (if amount.toNat = 0 then _ else _)
      rw [ite_eq_right positive, ite_eq_right zero]
      exact ⟨_, rfl, rfl, rfl, rfl, decodedSource c.source call.sourceBound, rfl⟩

#print axioms skipFunded
#print axioms checkedUnderflow
#print axioms firstFunding
#print axioms decodedSource
#print axioms committedFullChoice

end Inv12.RecoveryExecution
