import Std

set_option warningAsError true

namespace AlreadyFixed

abbrev Root := BitVec 64
abbrev Universe := BitVec 248
abbrev Word := BitVec 256

/-- The coordinator's map boundary. A successful view returns a word,
    and a successful setter returns the updated map state and its root. -/
structure MapInterface (Store : Type) where
  get : Store → Root → Word → Option Word
  set : Store → Root → Word → Word → Option (Store × Root)

inductive Action where
  | get (root : Root) (question : Word)
  | set (root : Root) (question word : Word)
  | assignFixedRoot (child : Universe) (root : Root)

structure Result (Store : Type) where
  store : Store
  fixedRoots : Universe → Root
  actions : List Action

/-- The reached tail of _prepare, after the fresh-child setup succeeds.
    The second field of universes(parent) is supplied by forkQuestion. -/
def prepareTail (map : MapInterface Store) (store : Store)
    (fixedRoots : Universe → Root) (forkQuestion : Universe → Word)
    (parent child : Universe) (outcome : Word) : Option (Result Store) := do
  let root := fixedRoots parent
  let question := forkQuestion parent
  let word ← map.get store root question
  let (store', root', calls) ←
    if word = 0 then do
      if outcome = BitVec.allOnes 256 then none
      else
        let proposed := outcome + 1
        let (nextStore, nextRoot) ← map.set store root question proposed
        pure (nextStore, nextRoot, [.set root question proposed])
    else pure (store, root, [])
  pure ⟨store', fun branch => if branch = child then root' else fixedRoots branch,
    .get root question :: calls ++ [.assignFixedRoot child root']⟩

/-- The inherited hit reaches the child storage assignment. Its exact
    action sequence contains the getter and assignment and excludes set. -/
theorem sameQuestionAlreadyFixed (map : MapInterface Store) (store : Store)
    (fixedRoots : Universe → Root) (forkQuestion : Universe → Word)
    (parent child : Universe) (question word outcome : Word)
    (sameQuestion : forkQuestion parent = question)
    (hit : map.get store (fixedRoots parent) question = some word)
    (nonzero : word ≠ 0) :
    ∃ result, prepareTail map store fixedRoots forkQuestion parent child outcome = some result ∧
      result.actions = [.get (fixedRoots parent) question, .assignFixedRoot child (fixedRoots parent)] ∧
      result.fixedRoots child = fixedRoots parent ∧ result.store = store := by
  change word ≠ 0#256 at nonzero
  simp [prepareTail, sameQuestion, hit, nonzero]

#print axioms sameQuestionAlreadyFixed

end AlreadyFixed
