import FactoryHistory

namespace Inv39.FactoryHistory

open Current

private def factory : Factory := ⟨100, 1, 200, by decide, by decide, by decide⟩
private def first : Child :=
  ⟨factory.installation 10, ⟨10, 4, setBalance 7 4 []⟩⟩
private def reused : Child :=
  { first with token := ⟨10, 7, setBalance 7 7 first.token.balances⟩ }
private def burned : Child :=
  { reused with token := ⟨8, 5, setBalance 7 5 reused.token.balances⟩ }

private theorem replayed :
    History factory none
      [.idle, .install .splitIteration (factory.installation 10),
       .invoke 200 100 .mint 4, .invoke 200 100 .mint 3,
       .invoke 200 100 .burn 2, .idle]
      (some burned) := by
  have initial : History factory none
      [.install .splitIteration (factory.installation 10), .invoke 200 100 .mint 4]
      (some first) :=
    firstSplit (by decide : 10 < wordLimit) (.mint (a := 7) (by decide) (by decide))
  refine .cons (.idle _) (initial.append (.cons (next := some reused) ?_ (.cons ?_ (.cons (.idle _) .nil))))
  · exact reusedSplit (.mint (a := 7) (by decide) (by decide))
  · exact .invoke (.burn .burnRep) (fun _ => rfl) (.burn (a := 7) (by decide) (by decide) (by decide))

theorem firstReuseAndBurn :
    ∃ entries, History factory none entries (some burned) ∧
      entries.filterMap Entry.initialization = [factory.installation 10] ∧
      mintAmounts entries = [4, 3] ∧
      burned.installation.owner = 100 ∧
      burned.token.theoretical - burned.token.circulating = 3 := by
  obtain ⟨_, _, owner, _, _, _, unique, headroom, _⟩ := committedChild replayed
  exact ⟨_, replayed, unique, rfl, owner, headroom⟩

theorem repeatedDeploymentExcluded :
    ¬ Step factory (some first) (.install .standalone (factory.installation 10)) (some first) := by
  intro step
  cases step

theorem unauthorizedReuseExcluded (caller : Nat) (wrong : caller ≠ factory.address) :
    ¬ Step factory (some first) (.invoke 200 caller .mint 3) (some reused) := by
  intro step
  cases step with
  | invoke _ privileged _ => exact wrong (privileged (Or.inl rfl))

private def other : Factory := ⟨100, 2, 201, by decide, by decide, by decide⟩
private def creation (key : Nat) : Nat := if key = 1 then 200 else 201
private def empty : Registry := ⟨fun _ => none, fun _ => initialized 0⟩
private def installed := empty.install 1 (factory.installation 10)
private def both := installed.install 2 (other.installation 12)
private def firstMint := both.writeToken 200 first.token
private def otherToken : Token := ⟨12, 5, setBalance 8 5 []⟩
private def final := firstMint.writeToken 201 otherToken
private def interleaved : List RegistryEntry :=
  [.child 1 (.install .standalone (factory.installation 10)),
   .child 2 (.install .standalone (other.installation 12)),
   .child 1 (.invoke 200 100 .mint 4),
   .child 2 (.invoke 201 100 .mint 5)]

private theorem interleavedHistory : RegistryHistory 100 creation empty interleaved final := by
  refine .cons (next := installed) ?_ (.cons (next := both) ?_
    (.cons (next := firstMint) ?_ (.cons ?_ .nil)))
  · exact .install factory .standalone 10 rfl rfl rfl (by simp [Registry.separate, empty])
      (by decide)
  · refine .install other .standalone 12 rfl rfl rfl ?_ (by decide)
    intro k receipt _ row
    by_cases key : k = 1
    · subst k
      have eq : factory.installation 10 = receipt := Option.some.inj row
      subst receipt
      decide
    · simp [installed, Registry.install, key, empty] at row
  · refine RegistryStep.invoke factory (receipt := factory.installation 10) rfl rfl ?_
      .splitIteration (fun _ => rfl) (.mint (a := 7) (by decide) (by decide))
    intro k receipt foreign row
    change k ≠ 1 at foreign
    by_cases key : k = 2
    · subst k
      have eq : other.installation 12 = receipt := Option.some.inj row
      subst receipt
      decide
    · simp [both, installed, Registry.install, key, foreign, empty] at row
  · refine RegistryStep.invoke other (receipt := other.installation 12) rfl rfl ?_
      .splitIteration (fun _ => rfl) (.mint (a := 8) (by decide) (by decide))
    intro k receipt foreign row
    change k ≠ 2 at foreign
    by_cases key : k = 1
    · subst k
      have eq : factory.installation 10 = receipt := Option.some.inj row
      subst receipt
      decide
    · simp [firstMint, Registry.writeToken, both, installed, Registry.install, key, foreign, empty] at row

theorem twoKeysTwoMints :
    RegistryHistory 100 creation empty interleaved final ∧
    final.child 1 = some first ∧
    final.child 2 = some ⟨other.installation 12, otherToken⟩ ∧
    RegistryEntry.mints 1 interleaved = [4] ∧ RegistryEntry.mints 2 interleaved = [5] ∧
    first.token.theoretical - first.token.circulating = 6 ∧
    otherToken.theoretical - otherToken.circulating = 7 := by
  have one : History factory none (interleaved.map (RegistryEntry.project 1)) (some first) :=
    interleavedHistory.project (f := factory) rfl
  have two : History other none (interleaved.map (RegistryEntry.project 2))
      (some ⟨other.installation 12, otherToken⟩) := interleavedHistory.project (f := other) rfl
  obtain ⟨_, _, _, _, _, _, _, firstHeadroom, _⟩ := committedChild one
  obtain ⟨_, _, _, _, _, _, _, otherHeadroom, _⟩ := committedChild two
  exact ⟨interleavedHistory, rfl, rfl, rfl, rfl, firstHeadroom, otherHeadroom⟩

end Inv39.FactoryHistory
