import Inv39CurrentProof

namespace Inv39.Current.Ordinary

/-- ABI selector and the ERC20 movement operands for one selected token.
For approval and read calls the decoded words carry no token movement. -/
structure Invocation where
  selector : Selector
  sender : Nat
  recipient : Nat
  amount : Nat

def Invocation.entry (i : Invocation) : Option Selector × Nat :=
  (some i.selector, if i.selector ∈ framingSelectors then 0 else i.amount)

/-- Execute the token's two supply counters and its balance map. Caller,
allowance and signature checks restrict which public invocations can return. -/
def applyCall (s : Token) (i : Invocation) : Option Token :=
  if i.selector = .mint then
    if i.recipient ≠ 0 ∧ s.circulating + i.amount ≤ s.theoretical then
      some ⟨s.theoretical, s.circulating + i.amount,
        setBalance i.recipient ((balance i.recipient s.balances + i.amount) % wordLimit) s.balances⟩
    else none
  else if i.selector = .burn then
    if i.sender ≠ 0 ∧ i.amount ≤ balance i.sender s.balances ∧ i.amount ≤ s.theoretical then
      some ⟨s.theoretical - i.amount, (wordLimit + s.circulating - i.amount) % wordLimit,
        setBalance i.sender (balance i.sender s.balances - i.amount) s.balances⟩
    else none
  else if i.selector = .transfer ∨ i.selector = .transferFrom ∨
      i.selector = .transferWithAuthorization ∨ i.selector = .receiveWithAuthorization then
    if i.sender ≠ 0 ∧ i.recipient ≠ 0 ∧ i.amount ≤ balance i.sender s.balances then
      let debit := setBalance i.sender (balance i.sender s.balances - i.amount) s.balances
      let credit := (balance i.recipient debit + i.amount) % wordLimit
      some {s with balances := setBalance i.recipient credit debit}
    else none
  else if i.selector ∈ framingSelectors then some s else none

private theorem decoded {s t : Token} {i : Invocation} (ok : applyCall s i = some t) :
    Call s i.entry.1 i.entry.2 t := by
  unfold applyCall at ok
  split at ok
  · rename_i sel
    split at ok
    · obtain ⟨nz, fits⟩ := ‹_ ∧ _›
      cases ok
      simpa [Invocation.entry, sel, framingSelectors] using Call.mint nz fits
    · contradiction
  · split at ok
    · rename_i sel
      split at ok
      · obtain ⟨nz, funds, fits⟩ := ‹_ ∧ _›
        cases ok
        simpa [Invocation.entry, sel, framingSelectors] using Call.burn nz funds fits
      · contradiction
    · split at ok
      · rename_i kind
        split at ok
        · obtain ⟨fromNZ, toNZ, funds⟩ := ‹_ ∧ _›
          cases ok
          have outside : i.selector ∉ framingSelectors := by
            rcases kind with h | h | h | h <;> simp [h, framingSelectors]
          simpa [Invocation.entry, outside] using Call.transfer kind fromNZ toNZ funds
        · contradiction
      · split at ok
        · rename_i framed
          cases ok
          simpa [Invocation.entry, framed] using Call.frame s i.selector framed
        · contradiction

inductive Calls where
  | empty
  | call (i : Invocation)
  | seq (first second : Calls)
  | frame (body : Calls) (returned : Bool)

def Calls.committed : Calls → List Invocation
  | .empty | .frame _ false => []
  | .call i => [i]
  | .seq first second => first.committed ++ second.committed
  | .frame body true => body.committed

private theorem steps {s t : Token} {calls : List Invocation}
    (ok : calls.foldlM applyCall s = some t) :
    History (some s) (some t) (calls.map Invocation.entry) ∧ (s.valid → t.valid) := by
  induction calls generalizing s with
  | nil => simp at ok; subst t; exact ⟨.nil _, id⟩
  | cons i rest ih =>
    cases h : applyCall s i with
    | none => simp [List.foldlM, h] at ok
    | some mid =>
      obtain ⟨tail, valid⟩ := ih (s := mid) (by simpa [List.foldlM, h] using ok)
      exact ⟨.cons (.call (decoded h)) tail, fun start => valid ((callRefines (decoded h) start).2)⟩

/-- Any finite committed prefix determines the ledger and the initial-cap
identity. A subsequent burn or transfer uses the validity derived at that
very cut. The caller supplies neither a balance invariant nor a Call proof. -/
theorem catalogue {cap : Nat} (fit : cap < wordLimit) (calls : Calls) {s : Token}
    (run : calls.committed.foldlM applyCall (initialized cap) = some s) :
    let minted := (calls.committed.filterMap fun i =>
      if i.selector = .mint then some i.amount else none).sum
    s.theoretical - s.circulating = cap - minted ∧ minted ≤ cap ∧
    ∀ (i : Invocation) (t : Token), applyCall s i = some t →
      (i.selector = .burn → t.theoretical + i.amount = s.theoretical ∧
        t.circulating + i.amount = s.circulating ∧
        t.theoretical - t.circulating = s.theoretical - s.circulating) ∧
      ((i.selector = .transfer ∨ i.selector = .transferFrom ∨
        i.selector = .transferWithAuthorization ∨ i.selector = .receiveWithAuthorization) →
        t.supply = s.supply) := by
  obtain ⟨hist, sound⟩ := steps run
  have valid := sound ⟨rfl, Nat.zero_le _, fit⟩
  have books := headroom fit hist
  have eqMint (i : Invocation) : successfulMint i.entry.1 i.entry.2 =
      (if i.selector = .mint then some i.amount else none) := by
    by_cases h : i.selector = .mint <;> simp [successfulMint, Invocation.entry, h, framingSelectors]
  simp only [List.filterMap_map, Function.comp_def, eqMint] at books
  refine ⟨books.1, books.2, ?_⟩
  intro i t ok
  have call := decoded ok
  constructor
  · intro burn
    have typed : Call s (some .burn) i.amount t := by
      simpa [Invocation.entry, burn, framingSelectors] using call
    obtain ⟨cap', circ', same⟩ := burnLowersBoth typed valid
    simp [applyCall, burn] at ok
    have funded := Nat.le_trans ok.1.2.1 (balanceLE i.sender s.balances)
    rw [← valid.1] at funded
    exact ⟨by rw [cap', Nat.sub_add_cancel ok.1.2.2],
      by rw [circ', Nat.sub_add_cancel funded], same⟩
  · intro transfer
    exact transferPreservesBoth transfer call valid

/-- Starting at cap 23, a discarded mint and a signed transfer leave
the two supply counters determined solely by the surviving mint and burn. -/
theorem committed_example :
    let calls := Calls.seq (.frame (.call ⟨.mint, 0, 1, 4⟩) false)
      (.seq (.call ⟨.mint, 0, 1, 7⟩)
        (.seq (.call ⟨.transferWithAuthorization, 1, 2, 3⟩) (.call ⟨.burn, 2, 0, 1⟩)))
    (calls.committed.foldlM applyCall (initialized 23)).map
      (fun s => (s.theoretical, s.circulating, balance 1 s.balances, balance 2 s.balances)) =
        some (22, 6, 4, 2) := by decide

#print axioms committed_example
#print axioms catalogue
end Inv39.Current.Ordinary
