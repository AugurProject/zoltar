import Cursor

namespace Inv09

/-- At the index request boundary, all three production query terms use the
same accepted price. The untouched current cohort can have any weight. -/
theorem request_transition {leaf : Leaf} {remaining price reservation : Nat}
    {activeBefore nextBefore activeAfter nextAfter : Option Tree}
    (trees : RequestTrees leaf remaining activeBefore nextBefore activeAfter nextAfter)
    (reduction : Source.requestReduces leaf.commitment remaining)
    (reserved : Source.requestReduction leaf.commitment remaining = some reservation)
    (current : Option Tree) :
    let query := Source.eligibleActiveCommitment (rootEligible price)
    query activeAfter current nextAfter +
      (if price ≤ leaf.price then reservation else 0) = query activeBefore current nextBefore := by
  have delta := combinedEligible_request (price := price) trees (Nat.le_of_lt reduction)
  have readback := (Word.sub_value reserved).2
  simp only [Source.eligibleActiveCommitment, combinedEligible] at delta ⊢
  rw [readback]
  omega

/-- A demand increase admitted by the ledger fits the exact full/retained/retained
sum, at the conservative price supplied to the demand guard. -/
theorem admission_fits {price demand : Nat} {active current next : Option Tree}
    (ha : rootOrdered active) (hc : rootOrdered current) (hn : rootOrdered next)
    (allowed : Source.admissionAllowed demand
      (Source.eligibleActiveCommitment (rootEligible price) active current next)) :
    demand ≤ eligibleSum price false (rootLeaves active) +
      eligibleSum price true (rootLeaves current) + eligibleSum price true (rootLeaves next) := by
  simpa only [Source.admissionAllowed, Source.eligibleActiveCommitment,
    rootEligible_eq_sum price false ha, rootEligible_eq_sum price true hc,
    rootEligible_eq_sum price true hn] using allowed

/-- The completion guard observes every cohort at full weight. -/
theorem full_query_eq_sum {price : Nat} {active current next : Option Tree}
    (ha : rootOrdered active) (hc : rootOrdered current) (hn : rootOrdered next) :
    Source.eligibleCommitment (rootEligible price) active current next =
      eligibleSum price false (rootLeaves active ++ rootLeaves current ++ rootLeaves next) := by
  simp only [Source.eligibleCommitment, eligibleSum_append, rootEligible_eq_sum price false ha,
    rootEligible_eq_sum price false hc, rootEligible_eq_sum price false hn]

/-- The non-import, live-pending Ready branch has passed each preceding guard.
Unhealthy commitment contributes zero to eligibleCommitment. -/
theorem ready_preserves_demand {healthy demand ahead price accepted reduction : Nat}
    (covers : ¬ Source.demandBlocked healthy demand)
    (earlier : ¬ Source.earlierBlocked (healthy - demand) ahead)
    (ready : ¬ Source.reductionBlocked price accepted (healthy - demand - ahead) reduction) :
    demand ≤ healthy - (if accepted ≤ price then reduction else 0) ∧
    (accepted ≤ price → demand + ahead + reduction ≤ healthy) := by
  unfold Source.demandBlocked at covers
  unfold Source.earlierBlocked at earlier
  unfold Source.reductionBlocked at ready
  by_cases eligible : accepted ≤ price
  · have spare : reduction ≤ healthy - demand - ahead := by omega
    simp only [ite_eq_left eligible]
    omega
  · simp only [ite_eq_right eligible, Nat.sub_zero]
    omega

/-- Full exit removes the leaf; partial service leaves exactly the target
commitment with the same REP. The price premise allows a rekey after service.
The permutations refer to the concatenation of the three full-mode cohorts. -/
theorem completion_preserves_demand
    {before after others : List Leaf} {leaf : Leaf} {remaining afterPrice price demand ahead : Nat}
    (listed : before.Perm (leaf :: others))
    (served : after.Perm
      (if remaining = 0 then others else
        {leaf with commitment := remaining, price := afterPrice, retainedCommitment := 0} :: others))
    (target : remaining ≤ leaf.commitment)
    (reprice : price ≤ leaf.price → remaining ≠ 0 → price ≤ afterPrice)
    (covers : ¬ Source.demandBlocked (eligibleSum price false before) demand)
    (earlier : ¬ Source.earlierBlocked (eligibleSum price false before - demand) ahead)
    (ready : ¬ Source.reductionBlocked leaf.price price
      (eligibleSum price false before - demand - ahead) (leaf.commitment - remaining)) :
    demand ≤ eligibleSum price false after := by
  have safety := (ready_preserves_demand covers earlier ready).1
  have old := eligibleSum_perm listed price false
  have new := eligibleSum_perm served price false
  by_cases healthy : price ≤ leaf.price
  · rw [ite_eq_left healthy] at safety
    by_cases full : remaining = 0
    · simp [eligibleSum, Leaf.eligible, Leaf.weight, healthy, full] at old new safety ⊢
      omega
    · simp [eligibleSum, Leaf.eligible, Leaf.weight, healthy, full, reprice healthy full] at old new ⊢
      simp only [eligibleSum] at safety
      omega
  · rw [ite_eq_right healthy, Nat.sub_zero] at safety
    by_cases full : remaining = 0
    · simp [eligibleSum, Leaf.eligible, healthy, full] at old new
      simpa only [eligibleSum, new, ← old] using safety
    · simp [eligibleSum, Leaf.eligible, Leaf.weight, healthy, full] at old new
      simp only [eligibleSum] at safety ⊢
      omega

/-- With REP and multiplier unchanged, the first mulDiv and precision product
give a common numerator. Lowering a positive divisor cannot lower the price. -/
theorem boundary_price_monotone {numerator remaining commitment : Nat}
    (positive : 0 < remaining) (reduced : remaining ≤ commitment) :
    numerator / commitment ≤ numerator / remaining :=
  Nat.div_le_div_left reduced positive

end Inv09
