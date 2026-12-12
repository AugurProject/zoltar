private def observed : InstallJournal := ⟨21, 21, (registrySlot 1, 21)⟩

theorem installedParentCap :
    WordStep keys accounts 8 creation initialWorld (.created 1 21 .standalone 10)
      (initialWorld.install 21 observed.registry (init 1) []) ∧
    ((initialWorld.install 21 observed.registry (init 1) []).accounts 21).loadSlot theoretical.slot = 10 ∧
    initialWorld.factory.loadSlot (snapshotSlot 1) = 0 := by
  have parent : initialWorld.factory.loadSlot (snapshotSlot 0) = 10 := by native_decide
  have actual : InitializedReturn (constructorExit 1) (init 1) 8 21 1 10 1 := by
    unfold init
    exact capturedReturn (initializeCall 1) (by native_decide)
  have frame : InitializerCap.MetadataSeparated accounts (constructorExit 1) 1 1 := by
    have nameEq : InitializerCap.writtenName 1 = initializerName 1 := by native_decide
    have symbolEq : InitializerCap.writtenSymbol 1 = initializerSymbol 1 := by native_decide
    unfold InitializerCap.MetadataSeparated
    rw [nameEq, symbolEq]
    refine ⟨metadataClear (Or.inl rfl : keys 1) (Or.inl rfl), ?_⟩
    intro a ha
    rcases ha with rfl | rfl
    · exact metadataClear (Or.inl rfl : keys 1) (Or.inr (Or.inl rfl))
    · exact metadataClear (Or.inl rfl : keys 1) (Or.inr (Or.inr rfl))
  have edge := InitializerCap.checkedInstall (keys := keys) (A := accounts) (owner := 8)
    (creation := creation) initialWorld childOne .standalone 0 rfl rfl (Or.inl rfl)
    (by native_decide) observed ⟨rfl, rfl, rfl⟩ (· = 8) rfl (by decide)
    (by intro k hk; rcases hk with rfl | rfl <;> exact fun h => False.elim (h (by native_decide)))
    (constructorExit 1) (init 1) (constructed (Or.inl rfl : keys 1)) []
    (fun _ _ => by simp [Avoids]) 1 (by rw [parent]; decide)
    (by rw [parent]; exact actual) frame
  rw [parent] at edge
  exact ⟨edge.1, edge.2, by native_decide⟩

end Inv39.CommittedWrites
