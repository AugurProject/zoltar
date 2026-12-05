namespace Inv49.GenesisFunding.Examples

private theorem preserve (path : List (List String)) (w : Activation.World) :
    Activation.Calls path w w := by
  induction path with
  | nil => exact .done w
  | cons writes rest ih =>
    apply Activation.Calls.next w
    have unchanged : Activation.patch writes w w = w := by
      funext slot
      simp [Activation.patch]
    rw [unchanged]
    exact ih

theorem configuredWrapperShortfall :
    let i := invocation 12 16
    let final := Activation.firstReturn i externalTrace
      (fun owner => if owner = "CoordinatorClockReady" then 1 else 0)
    final.seal.token.balanceOf 11 + 8 = externalTrace.before.balanceOf 11 ∧
    final.seal.book.storage.project.claims = i.reporters.project.claims ∧
    readBalance final.seal.book.storage.project key = 16 ∧
    readBalance final.seal.book.storage.project foreign = readBalance i.reporters.project foreign := by
  let i := invocation 12 16
  let d : Activation.Deployment := ⟨fun _ => 5, fun _ => 22, fun _ => 12, fun _ => 13, fun _ _ => 21⟩
  let outside := fun (owner : String) => if owner = "CoordinatorClockReady" then 1 else 0
  let w := Activation.firstReturn i externalTrace outside
  let initial := OpeningState.initial ⟨22, 13, 21⟩
  have run : Admission.GenesisRun afterParentFork d i externalTrace outside w w w := by
    refine ⟨externalRun, ⟨rfl, rfl, rfl, rfl, rfl⟩, ?_, rfl, preserve _ w, ?_⟩
    · exact ⟨fun p o => p + o + 1, { initial with constructed := true },
        .construct rfl, rfl, rfl, rfl⟩
    · have frame : ActivationFrame i externalTrace w.seal := ⟨rfl, rfl, rfl, rfl⟩
      exact ⟨((activationReseal externalRun frame).2 _).mpr rfl, fun _ => rfl, preserve _ w⟩
  have result := Admission.configuredRep run
  have due : reporterThreshold i externalTrace - readBalance i.reporters.project i.key = 8 := by decide
  have post : max (readBalance i.reporters.project i.key) (reporterThreshold i externalTrace) -
      reporterThreshold i externalTrace / i.burnDivisor = 16 := by decide
  exact ⟨due ▸ result.debit, result.claims, result.balance.trans post, result.frame foreign (by decide)⟩

end Inv49.GenesisFunding.Examples
