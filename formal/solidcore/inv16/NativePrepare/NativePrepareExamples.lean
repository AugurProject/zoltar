import Inv16NativePrepare

set_option warningAsError true
set_option maxRecDepth 8192
set_option maxHeartbeats 12000000

namespace Inv16FreshRoot.NativePrepare.Examples

open Getter PrepareHistory SetupWrites SetterStorage QuestionMap
open CoordinatorStorage (childKey publicRead rootSlot)
open Inv11.JournalKeys (Installation)
open Inv16Coordinator (raw)

private def yes : Lineage.Outcome := ⟨1, by decide⟩
private def left : Invocation := ⟨0, raw Lineage.invalid, childKey 0 0, rfl⟩
private def right : Invocation := ⟨0, raw yes, childKey 0 1, rfl⟩
private def prepares := [operands left, operands right, operands right]
private def leftCall : CallSite := ⟨1, 2, 3, 5, 9⟩
private def rightCall : CallSite := ⟨1, 2, 3, 6, 20⟩
private def leftReceipt : Installation := ⟨3, 10, operands left, left.childReply.toNat, 81⟩
private def rightReceipt : Installation := ⟨3, 2, operands right, right.childReply.toNat, 82⟩
private def older : List Step := [.deploy rightReceipt 42]
private def newest : List Step := [.deploy leftReceipt 42]
private def clock : Word := (1 <<< 96) + (100 <<< 48) + 20
private def coordinator : Storage := writeWord zeroStore (clockSlot 0, clock)
private def initial (entry : Storage) : World := fun account =>
  if account = 1 then entry
  else if account = 3 then
    [(universeSlot 0, 105), (universeSlot 0 + 1, 42), (universeSlot 0 + 3, 80)].foldl
      writeWord zeroStore
  else zeroStore

private def projected (entry : Storage) (prior : List Step) : World :=
  poolEffects (initial entry) (journal (initial entry) prior)

private def leftWorld := projected coordinator older
private def leftWrites := journal leftWorld newest

private def leftTrace : Trace leftWorld leftCall left leftWrites where
  initial := initial coordinator
  prior := older
  pool := newest
  prepares := prepares
  read := ⟨10, operands left, 0, 81⟩
  atEntry := rfl
  effects := rfl
  operandsMatch := rfl
  inHistory := by simp [prepares]
  priorOrder := by simp [receipts, older, Step.receipt, rightReceipt]
  poolOrder := by simp [receipts, newest, Step.receipt, leftReceipt]
  cutAfterEntry := by decide
  tokenWidth := by decide
  provenance := by decide +kernel
  identity := by decide +kernel
  retained := by decide +kernel

private def rightWorld (entry : Storage) := projected entry (older ++ newest)

private def rightTrace (entry : Storage) : Trace (rightWorld entry) rightCall right [] where
  initial := initial entry
  prior := older ++ newest
  pool := []
  prepares := prepares
  read := ⟨21, operands right, 82, 82⟩
  atEntry := rfl
  effects := rfl
  operandsMatch := rfl
  inHistory := by simp [prepares]
  priorOrder := by
    intro receipt mem
    simp [receipts, older, newest, Step.receipt] at mem
    rcases mem with rfl | rfl <;> decide
  poolOrder := by simp [receipts]
  cutAfterEntry := by decide
  tokenWidth := by decide
  provenance := by decide +kernel
  identity := leftTrace.identity
  retained := by
    change retention 3 right.childReply _ (initial coordinator) (older ++ newest) = true
    decide +kernel

theorem real_siblings_admissible :
    left.childReply ≠ right.childReply ∧ left.childReply ≠ 0 ∧ right.childReply ≠ 0 ∧
    left.outcome.toNat ≤ 2 ∧ right.outcome.toNat ≤ 2 ∧
    universeForkTime (initial coordinator 3) 0 = 105 ∧
    universeQuestion (initial coordinator 3) 0 = 42 := by decide +kernel

theorem creates_and_reuses (entry : Storage) :
    (∃ r, TokenPath leftTrace r) ∧ (∃ r, TokenPath (rightTrace entry) r) ∧
    universeParent (poolEffects leftWorld leftWrites 3) left.childReply = 0 ∧
    universeOutcome (poolEffects leftWorld leftWrites 3) left.childReply = 0 ∧
    universeToken (poolEffects leftWorld leftWrites 3) left.childReply = 81 ∧
    universeParent (rightWorld entry 3) right.childReply = 0 ∧
    universeOutcome (rightWorld entry 3) right.childReply = 1 ∧
    universeToken (rightWorld entry 3) right.childReply = 82 := by
  obtain ⟨l, _, created, lp, lo, lt, _⟩ := resolve leftTrace
  obtain ⟨r, _, reused, rp, ro, rt, _⟩ := resolve (rightTrace entry)
  exact ⟨⟨l, created⟩, ⟨r, reused⟩, lp, lo, lt, rp, ro, rt⟩

private def siblingReadback : Bool := Id.run do
  let some cut := runSetup leftWorld leftCall left 0 105 120 leftWrites
    | return false
  let some (s, first) := runTail cut State.empty 0 42 Lineage.invalid
    | return false
  let entry := rightWorld first
  let some cut := runSetup entry rightCall right 0 105 120 []
    | return false
  let some (_, final) := runTail cut s 0 42 yes
    | return false
  let returning := rightWorld final
  let (child, some returned) := enter returning rightCall right
    | return false
  return universeToken (leftWorld 3) left.childReply == 0 &&
    universeToken (entry 3) right.childReply == 82 &&
    child == right.childReply &&
    universeParent (returned 3) left.childReply == 0 &&
    universeOutcome (returned 3) left.childReply == 0 &&
    universeToken (returned 3) left.childReply == 81 &&
    universeParent (returned 3) right.childReply == 0 &&
    universeOutcome (returned 3) right.childReply == 1 &&
    universeToken (returned 3) right.childReply == 82 &&
    publicRead (returned 1) left.childReply 42 == some (true, 0) &&
    publicRead (returned 1) right.childReply 42 == some (true, 1) &&
    (runSetup returning rightCall right 0 105 120 []).isNone

#guard siblingReadback

#print axioms real_siblings_admissible
#print axioms creates_and_reuses

end Inv16FreshRoot.NativePrepare.Examples
