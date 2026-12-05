import ServiceCompletion

namespace Inv09.WriterHistory

open Service

structure EconomicWords where
  rep : Nat
  commitment : Nat
  price : Nat

structure LotTerms where
  rep : Nat
  commitment : Nat
  price : Nat

inductive Entry where
  | position (words : EconomicWords)
  | cohort (terms : LotTerms) (count : Nat)

def LotTerms.words (terms : LotTerms) (count : Nat) : EconomicWords :=
  ⟨count * terms.rep, count * terms.commitment, terms.price⟩

def Entry.liveWords : Entry → Option EconomicWords
  | .position words => some words
  | .cohort terms count => if count = 0 then none else some (terms.words count)

def Entry.Valid (multiplier : Nat) : Entry → Prop
  | .position words => WriterKey multiplier words.rep words.commitment words.price
  | .cohort terms _ =>
      terms.rep * Source.serviceBps % multiplier = 0 ∧
        checkedBoundaryPrice terms.rep terms.commitment multiplier = some terms.price

abbrev Book := Nat → Option Entry

def setEntry (book : Book) (id : Nat) (entry : Option Entry) : Book :=
  fun observed => if observed = id then entry else book observed

def Valid (multiplier : Nat) (book : Book) : Prop :=
  ∀ id entry, book id = some entry → entry.Valid multiplier

theorem Valid.put {multiplier book id entry}
    (old : Valid multiplier book)
    (new : ∀ value, entry = some value → Entry.Valid multiplier value) :
    Valid multiplier (setEntry book id entry) := by
  intro observed value found
  by_cases same : observed = id
  · exact new value (by simpa [setEntry, same] using found)
  · exact old observed value (by simpa [setEntry, same] using found)

theorem Valid.position {multiplier book id} {words : EconomicWords}
    (old : Valid multiplier book)
    (key : WriterKey multiplier words.rep words.commitment words.price) :
    Valid multiplier (setEntry book id (some (.position words))) := by
  apply old.put
  intro value found
  cases found
  exact key

theorem Valid.remove {multiplier book id} (old : Valid multiplier book) :
    Valid multiplier (setEntry book id none) :=
  old.put (by simp)

theorem LotTerms.subtract {terms : LotTerms} {count filled : Nat} (fits : filled ≤ count) :
    terms.words (count - filled) =
      ⟨(terms.words count).rep - (terms.words filled).rep,
        (terms.words count).commitment - (terms.words filled).commitment, terms.price⟩ := by
  simp only [LotTerms.words, remaining_lots fits]

inductive FreshWriter where
  | authorize | importChoice

inductive ReplacementWriter where
  | authorize | deposit | withdraw | cure

inductive RemovalWriter where
  | cure | retirement

/-- One ledger's projection. A zero-lot cohort retains its descriptor and
    identity but has no live leaf. Ordinary writes cannot target that slot. -/
inductive Step (multiplier : Nat) : Book → Book → Prop
  | metadata {book} : Step multiplier book book
  | create {book id words} (writer : FreshWriter) :
      book id = none →
      checkedBoundaryPrice words.rep words.commitment multiplier = some words.price →
      Step multiplier book (setEntry book id (some (.position words)))
  | replace {book id old words} (writer : ReplacementWriter) :
      book id = some (.position old) →
      checkedBoundaryPrice words.rep words.commitment multiplier = some words.price →
      Step multiplier book (setEntry book id (some (.position words)))
  | remove {book id old} (writer : RemovalWriter) :
      book id = some (.position old) → Step multiplier book (setEntry book id none)
  | takeover {book source receiver old receiverBefore debit moved receivedRep sourcePrice receiverPrice} :
      source ≠ receiver →
      book source = some (.position old) →
      ((book receiver = none ∧ receiverBefore = ⟨0, 0, 0⟩) ∨
        book receiver = some (.position receiverBefore)) →
      debit ≤ old.rep → 0 < moved → moved ≤ old.commitment →
      (moved < old.commitment →
        checkedBoundaryPrice (old.rep - debit) (old.commitment - moved) multiplier =
          some sourcePrice) →
      checkedBoundaryPrice (receiverBefore.rep + receivedRep)
        (receiverBefore.commitment + moved) multiplier = some receiverPrice →
      Step multiplier book
        (setEntry (setEntry book source
          (if moved = old.commitment then none
           else some (.position ⟨old.rep - debit, old.commitment - moved, sourcePrice⟩)))
          receiver (some (.position
            ⟨receiverBefore.rep + receivedRep, receiverBefore.commitment + moved, receiverPrice⟩)))
  | partialRetirement {book id old retained price} :
      book id = some (.position old) →
      retained < old.commitment →
      checkedBoundaryPrice old.rep retained multiplier = some price →
      Step multiplier book (setEntry book id (some (.position ⟨old.rep, retained, price⟩)))
  | install {book id terms count} :
      book id = none → 0 < count →
      terms.rep * Source.serviceBps % multiplier = 0 →
      checkedBoundaryPrice terms.rep terms.commitment multiplier = some terms.price →
      Step multiplier book (setEntry book id (some (.cohort terms count)))
  | standalone {book source receiver terms count filled} :
      book source = some (.cohort terms count) → book receiver = none →
      0 < filled → filled ≤ count →
      Step multiplier book
        (setEntry (setEntry book source (some (.cohort terms (count - filled))))
          receiver (some (.position (terms.words filled))))
  | merge {book source receiver terms count filled old price} :
      book source = some (.cohort terms count) → book receiver = some (.position old) →
      0 < filled → filled ≤ count →
      checkedBoundaryPrice (old.rep + (terms.words filled).rep)
        (old.commitment + (terms.words filled).commitment) multiplier = some price →
      Step multiplier book
        (setEntry (setEntry book source (some (.cohort terms (count - filled))))
          receiver (some (.position
            ⟨old.rep + (terms.words filled).rep, old.commitment + (terms.words filled).commitment,
              price⟩)))

theorem Valid.cohort {multiplier book id terms count}
    (old : Valid multiplier book) (key : Entry.Valid multiplier (.cohort terms count)) :
    Valid multiplier (setEntry book id (some (.cohort terms count))) := by
  apply old.put
  intro value found
  cases found
  exact key

theorem Step.preserves {multiplier before after} (step : Step multiplier before after)
    (old : Valid multiplier before) : Valid multiplier after := by
  cases step with
  | metadata => exact old
  | create _ _ priced | replace _ _ priced | partialRetirement _ _ priced =>
    exact old.position (.priced priced)
  | remove => exact old.remove
  | takeover _ _ _ _ _ fits sourcePrice receiverPrice =>
    apply Valid.position _ (.priced receiverPrice)
    split
    · exact old.remove
    · exact old.position (.priced (sourcePrice (by omega)))
  | install _ _ exactLot priced => exact old.cohort ⟨exactLot, priced⟩
  | standalone source _ positive _ =>
    have ⟨exactLot, installed⟩ := old _ _ source
    exact (old.cohort ⟨exactLot, installed⟩).position (.lots positive exactLot installed)
  | merge source _ _ _ priced =>
    have ⟨exactLot, installed⟩ := old _ _ source
    apply Valid.position (old.cohort ⟨exactLot, installed⟩)
    exact .priced priced

inductive History (multiplier : Nat) : Book → Prop
  | initial : History multiplier (fun _ => none)
  | commit {before after} :
      History multiplier before → Step multiplier before after → History multiplier after

theorem History.valid {multiplier book} (history : History multiplier book) :
    Valid multiplier book := by
  induction history with
  | initial => simp [Valid]
  | commit _ step ih => exact step.preserves ih

/-- Bind the proof to the observed position ID and its live economic words. -/
theorem History.incomingKey {multiplier book rep entry} {leaf : Leaf}
    (history : History multiplier book)
    (position : book leaf.id = some entry)
    (observed : entry.liveWords = some ⟨rep, leaf.commitment, leaf.price⟩) :
    WriterKey multiplier rep leaf.commitment leaf.price := by
  have valid := history.valid _ _ position
  cases entry with
  | position words =>
    change some words = some _ at observed
    cases observed
    exact valid
  | cohort terms count =>
    have ⟨exactLot, installed⟩ := valid
    by_cases empty : count = 0
    · simp [Entry.liveWords, empty] at observed
    · have wordsEq := Option.some.inj (show some (terms.words count) = some _ by
        simpa [Entry.liveWords, empty] using observed)
      have key : WriterKey multiplier (terms.words count).rep
          (terms.words count).commitment (terms.words count).price :=
        .lots (by omega) exactLot installed
      rw [wordsEq] at key
      exact key

theorem successful_service_preserves_demand_from_history
    {multiplier book rep entry words active current next after others} {leaf : Leaf}
    {imports batch healthy demand ahead accepted reduction}
    (history : History multiplier book)
    (position : book leaf.id = some entry)
    (observed : entry.liveWords = some ⟨rep, leaf.commitment, leaf.price⟩)
    (read : FullRead words accepted active current next healthy)
    (listed : (liveLeaves active current next).Perm (leaf :: others))
    (subtracted : Word.sub leaf.commitment leaf.retainedCommitment = some reduction)
    (ready : previewStatus imports batch leaf.commitment healthy demand ahead leaf.price accepted
      reduction = .ready)
    (final : FinalTree leaf rep multiplier others after) :
    demand ≤ eligibleSum accepted false after :=
  successful_service_preserves_demand read listed
    (fun _ _ => history.incomingKey position observed) subtracted ready final

end Inv09.WriterHistory
