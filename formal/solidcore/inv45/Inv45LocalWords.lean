import SolidCore.Solidity.Interpreter

open SolidCore.Solidity.Source
namespace Inv45.LocalWords

theorem frameEdit (frame : Frame) (name : String) (old value : Value)
    (found : Frame.lookup? frame name=some old) :
    ∃ updated, Frame.assign? frame name value=some updated ∧
      ∀ query, Frame.lookup? updated query=if query=name then some value else Frame.lookup? frame query := by
  induction frame with
  | nil => simp [Frame.lookup?] at found
  | cons entry rest ih =>
      obtain ⟨label,previous⟩ := entry
      by_cases same : label=name
      · subst label
        refine ⟨(name,value)::rest,by simp [Frame.assign?],?_⟩
        intro query
        by_cases hit : query=name
        · subst query;simp [Frame.lookup?]
        · simp [Frame.lookup?,Ne.symm hit,hit]
      · have tail : Frame.lookup? rest name=some old := by simpa [Frame.lookup?,same] using found
        obtain ⟨updated,assigned,reads⟩ := ih tail
        refine ⟨(label,previous)::updated,by simp [Frame.assign?,same,assigned],?_⟩
        intro query
        by_cases hit : label=query
        · subst query;simp [Frame.lookup?,same]
        · simp [Frame.lookup?,hit,reads]

theorem frameMissing (frame : Frame) (name : String) (value : Value)
    (missing : Frame.lookup? frame name=none) : Frame.assign? frame name value=none := by
  induction frame with
  | nil => rfl
  | cons entry rest ih =>
      obtain ⟨label,previous⟩ := entry
      by_cases same : label=name
      · simp [Frame.lookup?,same] at missing
      · have tail : Frame.lookup? rest name=none := by simpa [Frame.lookup?,same] using missing
        simp [Frame.assign?,same,ih tail]

theorem envEdit (locals : LocalEnv) (name : String) (old value : Value)
    (found : LocalEnv.lookup? locals name=some old) :
    ∃ updated, LocalEnv.assign? locals name value=some updated ∧
      ∀ query, LocalEnv.lookup? updated query=if query=name then some value else LocalEnv.lookup? locals query := by
  induction locals with
  | nil => simp [LocalEnv.lookup?] at found
  | cons frame rest ih =>
      cases hit : Frame.lookup? frame name with
      | none =>
          have noAssign := frameMissing frame name value hit
          have tail : LocalEnv.lookup? rest name=some old := by simpa [LocalEnv.lookup?,hit] using found
          obtain ⟨updated,assigned,reads⟩ := ih tail
          refine ⟨frame::updated,by simp [LocalEnv.assign?,noAssign,assigned],?_⟩
          intro query
          by_cases here : query=name
          · subst query;simp [LocalEnv.lookup?,hit,reads]
          · simp only [LocalEnv.lookup?,reads,here,ite_false]
      | some prior =>
          obtain ⟨updated,assigned,reads⟩ := frameEdit frame name prior value hit
          refine ⟨updated::rest,by simp [LocalEnv.assign?,assigned],?_⟩
          intro query
          by_cases here : query=name
          · subst query;simp [LocalEnv.lookup?,reads]
          · simp [LocalEnv.lookup?,reads,here]

def LocalsOnly (before after : Runtime) : Prop := ∃ locals, after={before with locals}

theorem wordEdit (r : Runtime) (name : String) (old value : Nat)
    (found : r.lookupLocal? name=some (.word old)) :
    ∃ after, r.assignLocal? name (.word value)=some after ∧ LocalsOnly r after ∧
      ∀ query, after.lookupLocal? query=if query=name then some (.word value) else r.lookupLocal? query := by
  obtain ⟨updated,assigned,reads⟩ := envEdit r.locals name (.word old) (.word value) found
  refine ⟨{r with locals:=updated},?_,⟨updated,rfl⟩,reads⟩
  simp [Runtime.assignLocal?,found,Value.coerceLike?,assigned]

theorem trans {r a b : Runtime} (first : LocalsOnly r a) (second : LocalsOnly a b) : LocalsOnly r b := by
  obtain ⟨x,rfl⟩ := first
  obtain ⟨y,rfl⟩ := second
  exact ⟨y,rfl⟩

theorem pushAssignment (r after : Runtime) (name : String) (old value : Nat)
    (found : r.lookupLocal? name=some (.word old))
    (stored : r.assignLocal? name (.word value)=some after) :
    r.pushScope.assignLocal? name (.word value)=some after.pushScope := by
  cases assignment : LocalEnv.assign? r.locals name (.word value) with
  | none => simp [Runtime.assignLocal?,found,Value.coerceLike?,assignment] at stored
  | some locals =>
      have eq : {r with locals:=locals}=after := by
        simpa [Runtime.assignLocal?,found,Value.coerceLike?,assignment] using stored
      subst after
      have localFound : LocalEnv.lookup? r.locals name=some (.word old) := found
      simp [Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.pushScope,LocalEnv.lookup?,Frame.lookup?,
        LocalEnv.assign?,Frame.assign?,Value.coerceLike?,localFound,assignment]

#print axioms wordEdit
#print axioms pushAssignment

end Inv45.LocalWords
