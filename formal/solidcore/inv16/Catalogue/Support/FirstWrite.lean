import Std

set_option warningAsError true

namespace FirstWrite

abbrev Snapshot (Q O : Type) := Q → Option O
abbrev Edge (Q O : Type) := Q × O
abbrev Update (Q O : Type) := Snapshot Q O → Edge Q O → Snapshot Q O

/-- Only one-edge obligations on the snapshot returned by a successful update. -/
structure LocalRules (update : Update Q O) : Prop where
  writeMissing : ∀ (m : Snapshot Q O) q o, m q = none → update m (q, o) q = some o
  keepFixed : ∀ (m : Snapshot Q O) q o old, m q = some old → update m (q, o) q = some old
  keepOther : ∀ (m : Snapshot Q O) q o k, k ≠ q → update m (q, o) k = m k

def run (update : Update Q O) (m : Snapshot Q O) (edges : List (Edge Q O)) : Snapshot Q O :=
  edges.foldl update m

/-- The earliest proposal for a key, computed from the edge list alone. -/
def firstProposal [DecidableEq Q] (k : Q) : List (Edge Q O) → Option O
  | [] => none
  | (q, o) :: tail => if k = q then some o else firstProposal k tail

theorem lineage [DecidableEq Q] {update : Update Q O} (laws : LocalRules update)
    (edges : List (Edge Q O)) (m : Snapshot Q O) (k : Q) :
    run update m edges k = (m k).or (firstProposal k edges) := by
  induction edges generalizing m with
  | nil =>
    cases h : m k <;> simp [run, firstProposal, h]
  | cons edge tail ih =>
    obtain ⟨q, o⟩ := edge
    change run update (update m (q, o)) tail k = _
    rw [ih]
    by_cases h : k = q
    · subst k
      cases hm : m q with
      | none => simp [firstProposal, laws.writeMissing m q o hm]
      | some old => simp [firstProposal, laws.keepFixed m q o old hm]
    · simp [firstProposal, h, laws.keepOther m q o k h]

theorem fixedPersists [DecidableEq Q] {update : Update Q O} (laws : LocalRules update)
    (prefixEdges suffix : List (Edge Q O)) (m : Snapshot Q O) (k : Q) (o : O)
    (fixed : run update m prefixEdges k = some o) :
    run update m (prefixEdges ++ suffix) k = some o := by
  rw [run, List.foldl_append]
  change run update (run update m prefixEdges) suffix k = some o
  rw [lineage laws, fixed]
  rfl

def advanceLeft (update : Update Q O) (edges : List (Edge Q O))
    (p : Snapshot Q O × Snapshot Q O) : Snapshot Q O × Snapshot Q O :=
  (run update p.1 edges, p.2)

def advanceRight (update : Update Q O) (edges : List (Edge Q O))
    (p : Snapshot Q O × Snapshot Q O) : Snapshot Q O × Snapshot Q O :=
  (p.1, run update p.2 edges)

theorem siblingOrder (update : Update Q O) (parent : Snapshot Q O)
    (left right : List (Edge Q O)) :
    advanceRight update right (advanceLeft update left (parent, parent)) =
      advanceLeft update left (advanceRight update right (parent, parent)) := rfl

theorem siblingResults [DecidableEq Q] {update : Update Q O} (laws : LocalRules update)
    (parent : Snapshot Q O) (left right : List (Edge Q O)) (k : Q) :
    let siblings := advanceRight update right (advanceLeft update left (parent, parent))
    (siblings.1 k, siblings.2 k) =
      ((parent k).or (firstProposal k left), (parent k).or (firstProposal k right)) := by
  simp only [advanceRight, advanceLeft, lineage laws]

/-- Fork outcome codes for which the Solidity checked addition succeeds.
    Actual edge admission can further restrict this type. -/
abbrev Outcome := { n : Nat // n < 2^256 - 1 }

def invalid : Outcome := ⟨0, by decide⟩

def storedWord : Option Outcome → Nat
  | none => 0
  | some o => o.val + 1

theorem encodedInRange (o : Outcome) : storedWord (some o) < 2^256 := by
  have bound := o.property
  change o.val + 1 < 2^256
  omega

theorem emptyWord (v : Option Outcome) : storedWord v = 0 ↔ v = none := by
  cases v <;> simp [storedWord]

theorem invalidWord : storedWord (some invalid) = 1 := rfl

/-- Pointwise model of the persistent set operation, including its frame. -/
def write [DecidableEq Q] (m : Snapshot Q Outcome) (edge : Edge Q Outcome) :
    Snapshot Q Outcome :=
  fun k => if k = edge.1 then some edge.2 else m k

/-- _prepare reads the parent root, tests the encoded word, and assigns the resulting root to the child. -/
def guardedPrepare (setKey : Update Q Outcome) : Update Q Outcome :=
  fun parent edge => if storedWord (parent edge.1) = 0 then setKey parent edge else parent

theorem guardedPrepareRules {setKey : Update Q Outcome}
    (writes : ∀ (m : Snapshot Q Outcome) q o, setKey m (q, o) q = some o)
    (frame : ∀ (m : Snapshot Q Outcome) q o k, k ≠ q → setKey m (q, o) k = m k) :
    LocalRules (guardedPrepare setKey) where
  writeMissing m q o h := by simp [guardedPrepare, h, storedWord, writes]
  keepFixed m q o old h := by simp [guardedPrepare, h, storedWord]
  keepOther m q o k h := by
    by_cases hg : storedWord (m q) = 0 <;> simp [guardedPrepare, hg, frame, h]

def prepareEdge [DecidableEq Q] : Update Q Outcome := guardedPrepare write

theorem prepareEdgeRules (Q : Type) [DecidableEq Q] :
    LocalRules (prepareEdge : Update Q Outcome) :=
  guardedPrepareRules
    (by intro m q o; simp [write])
    (by intro m q o k h; simp [write, h])

theorem invalidPersists [DecidableEq Q] (m : Snapshot Q Outcome) (q : Q)
    (tail : List (Edge Q Outcome)) (fresh : m q = none) :
    run prepareEdge m ((q, invalid) :: tail) q = some invalid := by
  simp [lineage (prepareEdgeRules Q), firstProposal, fresh]

theorem siblingSameQuestion [DecidableEq Q] (parent : Snapshot Q Outcome) (q : Q)
    (left right : Outcome) (fresh : parent q = none) :
    let siblings := advanceRight prepareEdge [(q, right)]
      (advanceLeft prepareEdge [(q, left)] (parent, parent))
    (siblings.1 q, siblings.2 q) = (some left, some right) := by
  dsimp only
  rw [siblingResults (prepareEdgeRules Q)]
  simp [firstProposal, fresh]

theorem invalidAndDifferentSibling [DecidableEq Q] (parent : Snapshot Q Outcome) (q : Q)
    (right : Outcome) (different : right ≠ invalid) (fresh : parent q = none) :
    run prepareEdge parent [(q, invalid)] q ≠ run prepareEdge parent [(q, right)] q := by
  intro same
  have results := siblingSameQuestion parent q invalid right fresh
  change (run prepareEdge parent [(q, invalid)] q, run prepareEdge parent [(q, right)] q) =
    (some invalid, some right) at results
  rw [same] at results
  exact different (Option.some.inj ((congrArg Prod.snd results).symm.trans (congrArg Prod.fst results)))

#print axioms lineage
#print axioms fixedPersists
#print axioms siblingOrder
#print axioms siblingResults
#print axioms encodedInRange
#print axioms invalidWord
#print axioms emptyWord
#print axioms guardedPrepareRules
#print axioms prepareEdgeRules
#print axioms invalidPersists
#print axioms siblingSameQuestion
#print axioms invalidAndDifferentSibling

end FirstWrite
