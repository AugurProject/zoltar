import Std

namespace Inv57

abbrev Address := Fin (2 ^ 160)
abbrev Word := Fin (2 ^ 256)
abbrev NonceId := BitVec 256

structure AuthorizationKey where
  token : Address
  authorizer : Address
  nonce : NonceId
  deriving DecidableEq

structure PermitKey where
  token : Address
  owner : Address
  deriving DecidableEq

structure Storage where
  used : AuthorizationKey → Bool
  counter : PermitKey → Word

structure Transfer where
  token : Address
  sender : Address
  to : Address
  nonce : NonceId
  validAfter : Word
  validBefore : Word

inductive Authorization where
  | transfer (request : Transfer)
  | receive (request : Transfer) (caller : Address)
  | cancel (token authorizer : Address) (nonce : NonceId)

def Transfer.key (request : Transfer) : AuthorizationKey :=
  ⟨request.token, request.sender, request.nonce⟩

def Authorization.key : Authorization → AuthorizationKey
  | .transfer request | .receive request _ => request.key
  | .cancel token authorizer nonce => ⟨token, authorizer, nonce⟩

def Transfer.inWindow (request : Transfer) (now : Word) : Prop :=
  request.validAfter < now ∧ now < request.validBefore

def Authorization.entryGuard (call : Authorization) (now : Word) : Prop :=
  match call with
  | .transfer request => request.inWindow now
  | .receive request caller => request.to = caller ∧ request.inWindow now
  | .cancel .. => True

-- Signature acceptance and successful ERC20 continuation are source premises.
-- Cancellation has no ERC20 continuation.
def Authorization.continuation (call : Authorization) (transferOk : Bool) : Prop :=
  match call with
  | .transfer _ | .receive .. => transferOk = true
  | .cancel .. => True

def CanConsume (state : Storage) (call : Authorization) (now : Word)
    (signatureOk transferOk : Bool) : Prop :=
  call.entryGuard now ∧ state.used call.key = false ∧
    signatureOk = true ∧ call.continuation transferOk

def consume (state : Storage) (call : Authorization) : Storage :=
  { state with used := fun key => if key = call.key then true else state.used key }

def AuthorizedStep (before after : Storage) (call : Authorization) (now : Word)
    (signatureOk transferOk : Bool) : Prop :=
  CanConsume before call now signatureOk transferOk ∧ after = consume before call

def PermitEligible (state : Storage) (key : PermitKey) (now deadline : Word)
    (signatureOk approvalOk : Bool) : Prop :=
  now ≤ deadline ∧ (state.counter key).val + 1 < 2 ^ 256 ∧
    signatureOk = true ∧ approvalOk = true

def PermitStep (before after : Storage) (key : PermitKey) (now deadline : Word)
    (signatureOk approvalOk : Bool) : Prop :=
  ∃ eligible : PermitEligible before key now deadline signatureOk approvalOk,
    after = { before with counter := fun query =>
        if query = key then ⟨(before.counter key).val + 1, eligible.2.1⟩
        else before.counter query }

theorem consumes_key {before after call now signatureOk transferOk}
    (step : AuthorizedStep before after call now signatureOk transferOk) :
    before.used call.key = false ∧ after.used call.key = true := by
  obtain ⟨⟨_, fresh, _⟩, rfl⟩ := step
  exact ⟨fresh, by simp [consume]⟩

theorem preserves_other_key {before after call now signatureOk transferOk}
    (step : AuthorizedStep before after call now signatureOk transferOk)
    {query : AuthorizationKey} (different : query ≠ call.key) :
    after.used query = before.used query := by
  rw [step.2]
  simp [consume, different]

theorem token_scope {before after call now signatureOk transferOk}
    (step : AuthorizedStep before after call now signatureOk transferOk)
    {query : AuthorizationKey} (different : query.token ≠ call.key.token) :
    after.used query = before.used query :=
  preserves_other_key step (fun equal => different (congrArg AuthorizationKey.token equal))

theorem permit_counter_frame {before after call now signatureOk transferOk}
    (step : AuthorizedStep before after call now signatureOk transferOk) :
    after.counter = before.counter := by
  rw [step.2]
  rfl

theorem consumed_blocks_any_selector {before after first now signatureOk transferOk}
    (step : AuthorizedStep before after first now signatureOk transferOk)
    {next : Authorization} (same : next.key = first.key)
    (nextTime : Word) (nextSignature nextTransfer : Bool) :
    ¬ CanConsume after next nextTime nextSignature nextTransfer := by
  intro allowed
  have fresh := allowed.2.1
  rw [same, (consumes_key step).2] at fresh
  contradiction

theorem different_authorizers_independent {before after first now signatureOk transferOk}
    (step : AuthorizedStep before after first now signatureOk transferOk)
    {next : Authorization} (different : next.key.authorizer ≠ first.key.authorizer)
    (nextTime : Word) (nextSignature nextTransfer : Bool) :
    CanConsume after next nextTime nextSignature nextTransfer ↔
      CanConsume before next nextTime nextSignature nextTransfer := by
  have frame := preserves_other_key step
    (fun equal => different (congrArg AuthorizationKey.authorizer equal))
  unfold CanConsume
  rw [frame]

theorem both_holders_consume_same_id {before middle first next now nextTime
    signatureOk transferOk nextSignature nextTransfer}
    (firstStep : AuthorizedStep before middle first now signatureOk transferOk)
    (sameId : next.key.nonce = first.key.nonce)
    (different : next.key.authorizer ≠ first.key.authorizer)
    (nextReady : CanConsume before next nextTime nextSignature nextTransfer) :
    ∃ after, AuthorizedStep middle after next nextTime nextSignature nextTransfer ∧
      after.used first.key = true ∧
      after.used { next.key with nonce := first.key.nonce } = true := by
  have nextStep : AuthorizedStep middle (consume middle next) next
      nextTime nextSignature nextTransfer :=
    ⟨(different_authorizers_independent firstStep different _ _ _).2 nextReady, rfl⟩
  have firstFrame := preserves_other_key nextStep
    (fun equal => different (congrArg AuthorizationKey.authorizer equal.symm))
  refine ⟨_, nextStep, firstFrame.trans (consumes_key firstStep).2, ?_⟩
  simpa only [← sameId] using (consumes_key nextStep).2

theorem permit_preserves_authorizations {before after key now deadline signatureOk approvalOk}
    (step : PermitStep before after key now deadline signatureOk approvalOk) :
    after.used = before.used := by
  obtain ⟨_, rfl⟩ := step
  rfl

theorem permit_deadline {state key now deadline signatureOk approvalOk}
    (counterRoom : (state.counter key).val + 1 < 2 ^ 256)
    (signed : signatureOk = true) (approved : approvalOk = true) :
    (∃ after, PermitStep state after key now deadline signatureOk approvalOk) ↔
      now ≤ deadline := by
  constructor
  · rintro ⟨_, eligible, _⟩
    exact eligible.1
  · intro onTime
    exact ⟨_, ⟨onTime, counterRoom, signed, approved⟩, rfl⟩

theorem permit_at_deadline {state key deadline signatureOk approvalOk}
    (counterRoom : (state.counter key).val + 1 < 2 ^ 256)
    (signed : signatureOk = true) (approved : approvalOk = true) :
    ∃ after, PermitStep state after key deadline deadline signatureOk approvalOk :=
  (permit_deadline counterRoom signed approved).2 (Nat.le_refl deadline.val)

theorem transfer_window {state request now signatureOk transferOk}
    (fresh : state.used request.key = false)
    (signed : signatureOk = true) (transferred : transferOk = true) :
    (∃ after, AuthorizedStep state after (.transfer request) now signatureOk transferOk) ↔
      request.validAfter < now ∧ now < request.validBefore := by
  simp [AuthorizedStep, CanConsume, Authorization.entryGuard, Authorization.key,
    Authorization.continuation, Transfer.inWindow, fresh, signed, transferred]

theorem receive_window {state request caller now signatureOk transferOk}
    (recipient : request.to = caller) (fresh : state.used request.key = false)
    (signed : signatureOk = true) (transferred : transferOk = true) :
    (∃ after, AuthorizedStep state after (.receive request caller) now signatureOk transferOk) ↔
      request.validAfter < now ∧ now < request.validBefore := by
  simp [AuthorizedStep, CanConsume, Authorization.entryGuard, Authorization.key,
    Authorization.continuation, Transfer.inWindow, recipient, fresh, signed, transferred]

theorem transfer_excludes_boundaries {before after request now signatureOk transferOk}
    (step : AuthorizedStep before after (.transfer request) now signatureOk transferOk) :
    now ≠ request.validAfter ∧ now ≠ request.validBefore :=
  ⟨fun equal => by simpa [equal] using step.1.1.1,
    fun equal => by simpa [equal] using step.1.1.2⟩

theorem receive_excludes_boundaries {before after request caller now signatureOk transferOk}
    (step : AuthorizedStep before after (.receive request caller) now signatureOk transferOk) :
    now ≠ request.validAfter ∧ now ≠ request.validBefore :=
  ⟨fun equal => by simpa [equal] using step.1.1.2.1,
    fun equal => by simpa [equal] using step.1.1.2.2⟩

theorem cancellation_ignores_time {state token authorizer nonce now signatureOk transferOk} :
    (∃ after, AuthorizedStep state after (.cancel token authorizer nonce) now signatureOk transferOk) ↔
      state.used ⟨token, authorizer, nonce⟩ = false ∧ signatureOk = true := by
  simp [AuthorizedStep, CanConsume, Authorization.entryGuard, Authorization.key,
    Authorization.continuation]

#print axioms consumes_key
#print axioms preserves_other_key
#print axioms token_scope
#print axioms permit_counter_frame
#print axioms consumed_blocks_any_selector
#print axioms different_authorizers_independent
#print axioms both_holders_consume_same_id
#print axioms permit_preserves_authorizations
#print axioms permit_deadline
#print axioms permit_at_deadline
#print axioms transfer_window
#print axioms receive_window
#print axioms transfer_excludes_boundaries
#print axioms receive_excludes_boundaries
#print axioms cancellation_ignores_time

end Inv57
