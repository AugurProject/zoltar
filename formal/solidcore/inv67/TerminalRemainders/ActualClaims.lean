import PublicReservations.Certificate
import TerminalRemainders.Terminal

namespace Inv67.ActualClaims
open Inv66 Portfolio PublicRun PublicReservations
open OrdinaryPrefixes (Metadata)

def actualBook (s : World) : Book :=
  {s.project.active with questions := s.rows.map (fun q => q.toQuestionRow.project)}

theorem exact_reads {m o cs s value clock} (run : Prefix m o cs s)
    (empty : Opening o) (reads : Reads m s value clock) :
    observed s value = (actualBook s).aggregateQuote := by
  obtain ⟨route, wf, _, _⟩ := project run empty
  have active (q : Position) (mem : q ∈ s.rows) :
      value q = (s.project.active.account q.toQuestionRow.project).quote := by
    obtain ⟨through,h⟩ := reads.active q mem
    have hu := wf.1.2.1 q.upper (List.mem_map_of_mem mem)
    have actual : q.toQuestionRow.project.WellFormed :=
      ⟨Nat.le_trans (Nat.le_add_right q.balances.held q.gifted) hu.1,hu.2⟩
    unfold activeRead at h
    rw [PublicQuote.read_active _ _ _ actual] at h
    rw [← PublicQuote.active_source _ _ actual]
    by_cases zero : q.balances.held = 0
    · have burn : redeemed q.units q.supply q.balances.held = 0 := by
        rw [redeemed_eq q.units q.supply _ hu.2,zero]; simp
      simp [PublicQuote.activeCash,QuestionRow.project,burn,PublicQuote.cashForUnits] at h ⊢
      exact h.symm
    · have pos : 0 < q.upper.held := by change 0 < q.balances.held+q.gifted; omega
      simpa [route q mem pos] using h.symm
  have frozen (e : Position × Nat) (mem : e ∈ s.frozen) : value e.1 = 0 := by
    obtain ⟨through,same,h⟩ := reads.frozen e mem
    have eq := wf.2.1 (e.1.upper,e.2) (List.mem_map_of_mem mem)
    change e.1.balances.held + e.1.gifted = 0 at eq
    have zero : e.1.balances.held = 0 := by omega
    by_cases sup : e.1.supply = 0
    · simpa [frozenRead,PublicQuote.readCash,QuestionRow.project,sup] using h.symm
    · have ne := Ne.symm sup
      cases same <;> simpa [frozenRead,PublicQuote.readCash,QuestionRow.project,sup,ne,zero,
        PublicQuote.cashForUnits,redeemed] using h.symm
  have ha := List.map_congr_left (l := s.rows) active
  have hf := List.map_congr_left (l := s.frozen) frozen
  unfold observed
  rw [ha,hf]
  simp [actualBook,Book.aggregateQuote,List.map_const',List.map_map,Function.comp_def,Book.account]

theorem actual_wellformed {s : World} (wf : s.project.WellFormed) : (actualBook s).WellFormed := by
  obtain ⟨ids, upper, units, rest⟩ := wf.1
  refine ⟨?_, ?_, ?_, rest⟩
  · simpa [actualBook,World.project,List.map_map,Function.comp_def,Position.upper,QuestionRow.project] using ids
  · intro q hq
    obtain ⟨row, member, rfl⟩ := List.mem_map.mp hq
    have hu := upper row.upper (List.mem_map_of_mem member)
    exact ⟨Nat.le_trans (Nat.le_add_right row.balances.held row.gifted) hu.1,hu.2⟩
  · simpa [actualBook,World.project,Portfolio.units,List.map_map,Function.comp_def,Position.upper,QuestionRow.project] using units

theorem public_partial_iff {m o cs s value clock} (run : Prefix m o cs s)
    (empty : Opening o) (reads : Reads m s value clock) (positive : 0 < (actualBook s).weight)
    (part : ∀ q ∈ (actualBook s).questions, q.claim < (actualBook s).weight) :
    ∃ costs releases dust paidCarry,
      RealizedPrincipal.History o.project (deposits cs) (payouts cs) costs s.project releases dust paidCarry ∧
      (payouts cs + observed s value ≤ deposits cs ↔
        (o.project.active.net+paidCarry)*(actualBook s).weight ≤
          (releases+dust)*(actualBook s).weight + TerminalRemainders.outsideUnits (actualBook s)*(actualBook s).net +
            TerminalRemainders.residues (actualBook s) (actualBook s).questions) := by
  obtain ⟨_,wf,costs,h⟩ := project run empty
  obtain ⟨r,d,p,cuts⟩ := RealizedPrincipal.annotate h
  refine ⟨costs,r,d,p,cuts,?_⟩
  rw [exact_reads run empty reads]
  exact TerminalRemainders.actual_book_iff cuts _ (actual_wellformed wf) rfl rfl positive part

#print axioms public_partial_iff
#print axioms exact_reads
#print axioms actual_wellformed
end Inv67.ActualClaims
