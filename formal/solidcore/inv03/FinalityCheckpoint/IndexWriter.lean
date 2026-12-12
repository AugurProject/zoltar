import QuestionWriter
import Inv42

namespace Inv03.FinalityCheckpoint

open MaturityLeaf MaturityPrefix MaturityMismatch MaturityPath MaturityPersistence RetainedRebuild SameModel

private def entry (key : Key) (delta : Word) : Entry := ⟨key, ⟨delta, 0⟩⟩

def writerUpdates (oldKey newKey : Key) (oldUnits newUnits : Nat)
    (wasFrozen freeze : Bool) : List Entry :=
  let prior := BitVec.ofNat 256 oldUnits
  let fresh := BitVec.ofNat 256 newUnits
  if wasFrozen then []
  else if freeze then [entry oldKey (-prior)]
  else if oldKey = newKey then [entry newKey (fresh - prior)]
  else [entry oldKey (-prior), entry newKey fresh]

private theorem effect_units (e : Entry) (cut : Key) :
    (Inv42.contribution e.deadline e.amounts cut).units =
      contribution e.deadline.toNat e.amounts.units cut.toNat := by
  by_cases z : e.deadline = 0#48
  · simp [Inv42.contribution, contribution, z, zero]
  · have nz : e.deadline.toNat ≠ 0 := by
      intro h; apply z; exact BitVec.eq_of_toNat_eq h
    by_cases included : e.deadline ≤ cut
    · simp [Inv42.contribution, effect, contribution, z, nz, included, BitVec.le_def.mp included]
    · have h : ¬ e.deadline.toNat ≤ cut.toNat := fun le => included (BitVec.le_def.mpr le)
      simp [Inv42.contribution, effect, contribution, z, nz, included, h, zero]

private def applyEntries (es : List Entry) (r : PrefixRead) :=
  es.foldl (fun acc e => addDeadline acc e.deadline.toNat e.amounts.units) r

private theorem updates_apply (oldKey newKey : Key) (oldUnits newUnits : Nat)
    (wasFrozen freeze : Bool) (r : PrefixRead) :
    applyEntries (writerUpdates oldKey newKey oldUnits newUnits wasFrozen freeze) r =
      writeQuestion r ⟨oldUnits, oldKey.toNat⟩ ⟨newUnits, newKey.toNat⟩ wasFrozen freeze := by
  cases wasFrozen <;> cases freeze <;> by_cases h : oldKey = newKey <;>
    simp [writerUpdates, applyEntries, writeQuestion, entry, h, BitVec.toNat_inj]

private theorem run_reads {es s root out next before} (run : Inv42.Runs es s root next out)
    (empty : (s.nodes 0).amounts = zero) (model : Model s 25 root before)
    (r : PrefixRead) (reads : ∀ c : Key, (sum (through before c)).units = r c.toNat) :
    ∀ c : Key, (pinnedPrefix next c 25 out).map Amounts.units =
      some (applyEntries es r c.toNat) := by
  induction run generalizing before r with
  | start => intro c; simp [model.pinned empty, reads, applyEntries]
  | step returned _ ih =>
    obtain ⟨mid, valid, frame, answers⟩ := Inv42.step returned empty model
    have sentinel := (frame.rows 0 (Nat.zero_le _))
    apply ih (by rwa [sentinel]) valid
    intro c
    rw [answers]
    simp only [Amounts.plus, addDeadline, reads, effect_units]

theorem writer_prefix_return {s root next out before} (oldKey newKey : Key) (oldUnits newUnits : Nat)
    (wasFrozen freeze : Bool) (r : PrefixRead)
    (run : Inv42.Runs (writerUpdates oldKey newKey oldUnits newUnits wasFrozen freeze) s root next out)
    (empty : (s.nodes 0).amounts = zero) (model : Model s 25 root before)
    (reads : ∀ c : Key, (sum (through before c)).units = r c.toNat) (cut : Key) :
    (pinnedPrefix next cut 25 out).map Amounts.units =
      some (writeQuestion r ⟨oldUnits, oldKey.toNat⟩ ⟨newUnits, newKey.toNat⟩ wasFrozen freeze cut.toNat) := by
  rw [← updates_apply]
  exact run_reads run empty model r reads cut

theorem live_writer_read {s root next out before} (oldKey newKey : Key) (oldUnits newUnits : Nat)
    (freeze : Bool) (others : PrefixRead)
    (run : Inv42.Runs (writerUpdates oldKey newKey oldUnits newUnits false freeze) s root next out)
    (empty : (s.nodes 0).amounts = zero) (model : Model s 25 root before)
    (opening : ∀ c : Key, (sum (through before c)).units =
      others c.toNat + slotRead ⟨oldUnits, oldKey.toNat⟩ c.toNat) (cut : Key) :
    (pinnedPrefix next cut 25 out).map Amounts.units =
      some (others cut.toNat + if freeze then 0 else slotRead ⟨newUnits, newKey.toNat⟩ cut.toNat) := by
  rw [writer_prefix_return _ _ _ _ false freeze (fun t => others t + slotRead ⟨oldUnits, oldKey.toNat⟩ t) run empty model opening, writer_read]

#print axioms live_writer_read
#print axioms writer_prefix_return

end Inv03.FinalityCheckpoint
