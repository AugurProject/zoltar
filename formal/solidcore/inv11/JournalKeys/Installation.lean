import JournalKeys

namespace Inv11.JournalKeys

set_option autoImplicit false

open ChildSlots (Request nativeKey)

/-- A decoded committed DeployChild receipt, with position in the global execution order. -/
structure Installation where
  zoltar : Nat
  cut : Nat
  request : Request
  child : Nat
  token : Nat
deriving DecidableEq

/-- Reads around the native-token branch of SecurityPool.prepareForkChild.
The cut is the nested deployment write for creation and the token read for reuse. -/
structure NativePrepare where
  cut : Nat
  request : Request
  beforeToken : Nat
  afterToken : Nat

def NativePrepare.matches (read : NativePrepare) (zoltar : Nat) (receipt : Installation) : Bool :=
  receipt.zoltar == zoltar &&
    receipt.child == nativeKey read.request &&
    receipt.child == nativeKey receipt.request &&
    receipt.token == read.afterToken && receipt.token != 0 &&
    (if read.beforeToken = 0 then
      receipt.cut == read.cut && receipt.request == read.request
    else
      receipt.cut < read.cut && read.beforeToken == read.afterToken &&
        receipt.request.source == read.request.source)

def NativePrepare.check (read : NativePrepare) (zoltar : Nat)
    (committedReceipts : List Installation) : Bool :=
  committedReceipts.any (read.matches zoltar)

theorem installation_provenance (read : NativePrepare) (zoltar : Nat)
    (committedReceipts : List Installation)
    (checked : read.check zoltar committedReceipts = true) :
    ∃ receipt ∈ committedReceipts,
      receipt.zoltar = zoltar ∧
      receipt.child = nativeKey read.request ∧
      receipt.child = nativeKey receipt.request ∧
      receipt.token = read.afterToken ∧ receipt.token ≠ 0 ∧
      (if read.beforeToken = 0 then
        receipt.cut = read.cut ∧ receipt.request = read.request
      else
        receipt.cut < read.cut ∧ read.beforeToken = read.afterToken ∧
          receipt.request.source = read.request.source) := by
  obtain ⟨receipt, mem, matched⟩ := List.any_eq_true.mp checked
  refine ⟨receipt, mem, ?_⟩
  by_cases created : read.beforeToken = 0 <;>
    simpa [NativePrepare.matches, created, and_assoc] using matched

/-- The coordinator's prepared shortcut never enters the pool's native-token branch.
Only the occurrence that first prepares the slot needs this native receipt witness. -/
theorem prepare_provenance (before after : List Occurrence) (event : ChildSlots.Event)
    (seals : Nat → GrossShare.Seal) (read : NativePrepare) (zoltar : Nat)
    (receipts : List Installation)
    (found : event.request = some read.request)
    (certified : check nativeKey (before ++ .slot event :: after) = true)
    (receiptCheck :
      (ChildSlots.run nativeKey seals (events before)).preparedBy (nativeKey read.request) = none →
        read.check zoltar receipts = true) :
    match (ChildSlots.run nativeKey seals (events before)).preparedBy (nativeKey read.request) with
    | some installed => installed.source = read.request.source
    | none => ∃ receipt ∈ receipts,
        receipt.zoltar = zoltar ∧ receipt.child = nativeKey read.request ∧
        receipt.token = read.afterToken ∧ receipt.request.source = read.request.source := by
  split
  next installed prepared =>
    exact coordinator_reuse before after event seals found certified prepared
  next fresh =>
    obtain ⟨receipt, mem, canonical, child, _, token, _, provenance⟩ :=
      installation_provenance read zoltar receipts (receiptCheck fresh)
    refine ⟨receipt, mem, canonical, child, token, ?_⟩
    split at provenance
    · exact congrArg Request.source provenance.2
    · exact provenance.2.2

#print axioms installation_provenance
#print axioms prepare_provenance

end Inv11.JournalKeys
