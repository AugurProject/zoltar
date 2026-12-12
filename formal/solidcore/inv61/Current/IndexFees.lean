import Award

namespace Inv61.IndexFees

/-- The fee projection of a represented commitment tree. The two commitments
are the words read by `_push` and `_preview`; health tags and retired REP do
not participate in either fee calculation. -/
inductive Tree where
  | leaf (fees : Nat)
  | branch (fees leftCommitment commitment : Nat) (left right : Tree)
  deriving DecidableEq, Repr

def fees : Tree → Nat
  | .leaf n => n
  | .branch n _ _ _ _ => n

def credit (amount : Nat) : Tree → Tree
  | .leaf n => .leaf (n + amount)
  | .branch n l c a b => .branch (n + amount) l c a b

/-- A path is root first, with `true` selecting the left child. The Solidity
preview adds the current node's pending fees before splitting to its child. -/
def preview : Tree → List Bool → Nat → Option Nat
  | .leaf n, [], incoming => some (incoming + n)
  | .branch n l c a b, side :: rest, incoming =>
      let total := incoming + n
      let left := total * l / c
      if side then preview a rest left else preview b rest (total - left)
  | _, _, _ => none

/-- The successful read domain is kept separate from its mathematical
formula. In particular a zero branch commitment makes the actual preview
fail even when `_push` would skip a zero fee balance. -/
def checkedPreview : Tree → List Bool → Nat → Option Nat
  | .leaf n, [], incoming =>
      if 2^256 ≤ incoming+n then none else some (incoming+n)
  | .branch n l c a b, side :: rest, incoming =>
      let total := incoming+n
      let left := total*l/c
      if 2^256 ≤ total ∨ c = 0 ∨ 2^256 ≤ left then none
      else if side then checkedPreview a rest left
      else if total < left then none else checkedPreview b rest (total-left)
  | _, _, _ => none

theorem checkedPreview_formula (t : Tree) (path : List Bool) (incoming observed : Nat)
    (success : checkedPreview t path incoming = some observed) :
    preview t path incoming = some observed := by
  induction path generalizing t incoming with
  | nil =>
      cases t <;> simp only [checkedPreview] at success
      split at success
      · contradiction
      · exact success
      · contradiction
  | cons side rest ih =>
      cases t with
      | leaf => simp [checkedPreview] at success
      | branch n l c a b =>
          dsimp only [checkedPreview] at success
          split at success
          · contradiction
          · cases side
            · simp only [Bool.false_eq_true, ↓reduceIte] at success
              split at success
              · contradiction
              · exact ih b _ success
            · simp only [↓reduceIte] at success
              exact ih a _ success

/-- `_push` skips division for zero pending fees. Its two `_addFees` calls
and checked right subtraction must succeed. Failure remains failure rather
than being silently interpreted as an unbounded successful write. -/
def push (n l c : Nat) (a b : Tree) : Option (Tree × Tree) :=
  if n = 0 then some (a, b)
  else
    let left := n * l / c
    if c = 0 ∨ n < left ∨ 2^128 ≤ fees a + left ∨ 2^128 ≤ fees b + (n-left)
    then none
    else some (credit left a, credit (n-left) b)

/-- Root-first `_touch`, returning the selected leaf fee as an observation.
Only ancestors are pushed. The whole updated tree includes sibling credits
and cleared parent fees; no assumed equality to the preview occurs here. -/
def touch : Tree → List Bool → Option (Tree × Nat)
  | .leaf n, [] => some (.leaf n, n)
  | .branch n l c a b, side :: rest => do
      let (a', b') ← push n l c a b
      if side then
        let (after, paid) ← touch a' rest
        return (.branch 0 l c after b', paid)
      else
        let (after, paid) ← touch b' rest
        return (.branch 0 l c a' after, paid)
  | _, _ => none

theorem preview_credit (t : Tree) (path : List Bool) (incoming : Nat) :
    preview (credit incoming t) path 0 = preview t path incoming := by
  cases t <;> cases path <;> simp [credit, preview, Nat.add_comm]

theorem preview_zero (t : Tree) (path : List Bool) :
    preview t path 0 = preview (credit 0 t) path 0 := by
  cases t <;> simp [credit]

/-- Every successful materialization agrees with the preceding preview on
the same represented tree, including arbitrary pending fees at every level,
both child choices, and right-child rounding residuals. -/
theorem touch_preview (t after : Tree) (path : List Bool) (paid : Nat)
    (success : touch t path = some (after, paid)) :
    preview t path 0 = some paid := by
  induction path generalizing t after paid with
  | nil =>
      cases t with
      | leaf n =>
          simp only [touch, Option.some.injEq, Prod.mk.injEq] at success
          rw [← success.2]
          simp [preview]
      | branch => simp [touch] at success
  | cons side rest ih =>
      cases t with
      | leaf n => simp [touch] at success
      | branch n l c a b =>
          cases pushed : push n l c a b with
          | none => simp [touch, pushed] at success
          | some pair =>
              obtain ⟨a', b'⟩ := pair
              have links : preview a' rest 0 = preview a rest (n*l/c) ∧
                  preview b' rest 0 = preview b rest (n-n*l/c) := by
                unfold push at pushed
                split at pushed
                · rename_i zero
                  subst n
                  simp only [Option.some.injEq, Prod.mk.injEq] at pushed
                  obtain ⟨rfl, rfl⟩ := pushed
                  simp
                · dsimp only at pushed
                  split at pushed
                  · contradiction
                  · simp only [Option.some.injEq, Prod.mk.injEq] at pushed
                    obtain ⟨rfl, rfl⟩ := pushed
                    exact ⟨preview_credit _ _ _, preview_credit _ _ _⟩
              cases side with
              | false =>
                  cases moved : touch b' rest with
                  | none => simp [touch, pushed, moved] at success
                  | some pair =>
                      obtain ⟨updated, amount⟩ := pair
                      have eq : amount = paid := by
                        have both := success
                        simp [touch, pushed, moved] at both
                        exact both.2
                      have same := ih b' updated amount moved
                      rw [links.2, eq] at same
                      simpa [preview] using same
              | true =>
                  cases moved : touch a' rest with
                  | none => simp [touch, pushed, moved] at success
                  | some pair =>
                      obtain ⟨updated, amount⟩ := pair
                      have eq : amount = paid := by
                        have both := success
                        simp [touch, pushed, moved] at both
                        exact both.2
                      have same := ih a' updated amount moved
                      rw [links.1, eq] at same
                      simpa [preview] using same

/-- The auction preview and payment now use independently computed index
observations: the read-only preview versus root-first materialization. -/
theorem auction_preview_payment (cohort : Inv22Current.Cohort) (lots : Nat)
    (t after : Tree) (path : List Bool) (paid observed : Nat)
    (read : checkedPreview t path 0 = some observed)
    (success : touch t path = some (after, paid)) :
    Inv22Current.preview cohort observed lots = (Inv22Current.claim cohort lots paid).2 := by
  have formula := checkedPreview_formula t path 0 observed read
  rw [touch_preview t after path paid success] at formula
  have same := Option.some.inj formula
  rw [← same]
  exact Inv22Current.preview_is_payment cohort paid lots

private def roundingTree : Tree :=
  .branch 11 2 5 (.branch 3 1 2 (.leaf 1) (.leaf 2)) (.leaf 7)

/-- Multiple lazy levels, pre-existing child balances and the asymmetric
rounding residual are exercised without native evaluator axioms. -/
theorem rounding_examples :
    checkedPreview roundingTree [true, true] 0 = some 4 ∧
    checkedPreview roundingTree [true, false] 0 = some 6 ∧
    checkedPreview roundingTree [false] 0 = some 14 ∧
    touch roundingTree [true, false] = some
      (.branch 0 2 5 (.branch 0 1 2 (.leaf 4) (.leaf 6)) (.leaf 14), 6) := by decide

theorem failure_examples :
    touch (.branch 1 1 2 (.leaf (2^128-1)) (.leaf 0)) [false] = some
      (.branch 0 1 2 (.leaf (2^128-1)) (.leaf 1), 1) ∧
    touch (.branch 2 1 2 (.leaf (2^128-1)) (.leaf 0)) [false] = none ∧
    touch (.branch 0 0 0 (.leaf 0) (.leaf 0)) [false] = some
      (.branch 0 0 0 (.leaf 0) (.leaf 0), 0) ∧
    checkedPreview (.branch 0 0 0 (.leaf 0) (.leaf 0)) [false] 0 = none ∧
    checkedPreview (.leaf 1) [] (2^256-1) = none ∧
    touch (.leaf 1) [true] = none := by decide

#print axioms touch_preview
#print axioms auction_preview_payment
#print axioms rounding_examples
#print axioms failure_examples

end Inv61.IndexFees
