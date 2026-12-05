import Catalogue
import PositionLayout

namespace Inv09.PositionStorage

/-- Mapping addresses are symbolic. A physical interpretation must separate the
accessed words (including auxiliary words) at the execution cuts. -/
inductive Address where
  | position (id offset : Nat)
  | node (key offset : Nat)
  | auxiliary (slot : Nat)
  deriving DecidableEq

abbrev Store := Address → Nat
abbrev Write := Address × Nat

def write (s : Store) (w : Write) : Store :=
  fun a => if a = w.1 then w.2 else s a

def applyWrites (s : Store) (ws : List Write) : Store := ws.foldl write s

def nodeOf (s : Store) (id : Nat) : Nat := s (.position id Layout.binding)
def repOf (s : Store) (node : Nat) : Nat := s (.node node Layout.rep)
def commitmentOf (s : Store) (node : Nat) : Nat := s (.node node Layout.commitment)
def targetOf (s : Store) (node : Nat) : Nat := s (.node node Layout.retained)

@[simp] private theorem repOf_write (s : Store) (w : Write) (key : Nat) :
    repOf (write s w) key =
      if Address.node key Layout.rep = w.1 then w.2 else repOf s key := rfl

@[simp] private theorem commitmentOf_write (s : Store) (w : Write) (key : Nat) :
    commitmentOf (write s w) key =
      if Address.node key Layout.commitment = w.1 then w.2 else commitmentOf s key := rfl

@[simp] private theorem targetOf_write (s : Store) (w : Write) (key : Nat) :
    targetOf (write s w) key =
      if Address.node key Layout.retained = w.1 then w.2 else targetOf s key := rfl

@[simp] private theorem nodeOf_write (s : Store) (w : Write) (id : Nat) :
    nodeOf (write s w) id =
      if Address.position id Layout.binding = w.1 then w.2 else nodeOf s id := rfl

private theorem read_apply (s : Store) (ws : List Write) (a : Address)
    (apart : ∀ w ∈ ws, a ≠ w.1) : applyWrites s ws a = s a := by
  induction ws generalizing s with
  | nil => rfl
  | cons w ws ih =>
    change applyWrites (write s w) ws a = s a
    rw [ih _ (fun x hx => apart x (List.mem_cons_of_mem _ hx))]
    simp [write, apart w (by simp)]

/-- Tree link, fee, max-price and health writes can address the selected leaf.
Branch refreshes can write economic offsets only at distinct branch keys.
Position metadata can update owner/batch or claim/health words. -/
def SideAddress (selected : Nat) : Address → Prop
  | .position _ offset => offset = Layout.ownerBatch ∨ offset = Layout.claimHealth
  | .node key offset => key ≠ selected ∨ offset ∈
      [Layout.parent, Layout.left, Layout.right, Layout.fees, Layout.maxPrice, Layout.packed]
  | .auxiliary _ => True

abbrev SideWrites (selected : Nat) :=
  {ws : List Write // ∀ w ∈ ws, SideAddress selected w.1}

def side (s : Store) {node : Nat} (ws : SideWrites node) : Store := applyWrites s ws.val

@[simp] theorem side_binding (s : Store) (ws : SideWrites node) (id : Nat) :
    nodeOf (side s ws) id = nodeOf s id := by
  apply read_apply
  intro w hw eq
  have allowed := ws.property w hw
  rw [← eq] at allowed
  simp [SideAddress, Layout.binding, Layout.ownerBatch, Layout.claimHealth] at allowed

private theorem side_node (s : Store) (ws : SideWrites node) (offset : Nat)
    (economic : offset ∈ [Layout.rep, Layout.commitment, Layout.retained, Layout.price]) :
    side s ws (.node node offset) = s (.node node offset) := by
  apply read_apply
  intro w hw eq
  have allowed := ws.property w hw
  rw [← eq] at allowed
  simp only [SideAddress, ne_eq, not_true_eq_false, false_or] at allowed
  simp_all [Layout.rep, Layout.commitment, Layout.retained, Layout.price, Layout.parent,
    Layout.left, Layout.right, Layout.fees, Layout.maxPrice, Layout.packed]
  omega

@[simp] theorem side_rep (s : Store) (ws : SideWrites node) :
    repOf (side s ws) node = repOf s node :=
  side_node s ws _ (by simp)

@[simp] theorem side_commitment (s : Store) (ws : SideWrites node) :
    commitmentOf (side s ws) node = commitmentOf s node :=
  side_node s ws _ (by simp)

@[simp] theorem side_target (s : Store) (ws : SideWrites node) :
    targetOf (side s ws) node = targetOf s node :=
  side_node s ws _ (by simp)

/-- The counters supply the two keys on successful checked increments. Whole
struct initialization is modeled in its economic projection, then insertion
and order/reservation updates run. Packed node metadata is outside this projection. -/
def create (s : Store) (lastId lastNode rep commitment price target : Nat)
    (suffix : SideWrites (lastNode + 1)) : Store :=
  let key := lastNode + 1
  side (applyWrites s [(.node key Layout.rep, rep), (.node key Layout.commitment, commitment),
    (.node key Layout.price, price), (.node key Layout.retained, target),
    (.position (lastId + 1) Layout.binding, key)]) suffix

theorem create_reads (s : Store) (lastId lastNode rep commitment price target : Nat)
    (suffix : SideWrites (lastNode + 1)) :
    nodeOf (create s lastId lastNode rep commitment price target suffix) (lastId + 1) =
      lastNode + 1 ∧
    repOf (create s lastId lastNode rep commitment price target suffix) (lastNode + 1) = rep := by
  simp [create, applyWrites, Layout.rep, Layout.commitment, Layout.price, Layout.retained]

/-- An optional earlier history can change REP. It may create other IDs, but
each creation must allocate a different ID. The source writer census supplies
the obligation that these writes are the only position-binding writers. -/
def BeforeRequest (s : Store) (id : Nat) (ws : List Write)
    (_fresh : ∀ w ∈ ws, w.1 ≠ .position id Layout.binding) : Store :=
  applyWrites s ws

theorem earlier_binding (s : Store) (id : Nat) (ws : List Write)
    (fresh : ∀ w ∈ ws, w.1 ≠ .position id Layout.binding) :
    nodeOf (BeforeRequest s id ws fresh) id = nodeOf s id :=
  read_apply s ws _ (fun w hw => Ne.symm (fresh w hw))

/-- Touch precedes pointer resolution. The middle block is detach, batch write
and retirement order. The suffix is insertion and reservation sync. -/
def request (s : Store) (id target : Nat)
    (pre middle post : SideWrites (nodeOf s id)) : Store :=
  let touched := side s pre
  let key := nodeOf touched id
  side (write (side touched middle) (.node key Layout.retained, target)) post

/-- Ready partial retire, up to the ledger's accountOf. The two side groups
are touch/promotion and detach/reservation clear, respectively. -/
def retire (s : Store) (id : Nat)
    (pre middle post : SideWrites (nodeOf s id)) : Store :=
  let promoted := side s pre
  let key := nodeOf promoted id
  let detached := side promoted middle
  side (applyWrites detached
    [(.node key Layout.commitment, targetOf detached key), (.node key Layout.retained, 0)]) post

/-- The live arm of accountOf reads REP and commitment through the binding.
Caller supplies successful nonzero-pointer and nonretired preview execution. -/
def liveAccount (s : Store) (id : Nat) : Nat × Nat :=
  (repOf s (nodeOf s id), commitmentOf s (nodeOf s id))

/-- Ledger _replace takes its inputs from the stored account. Price is the
result of the successful ledger calculation and is passed as a separate word.
After this service reinsert, retained=0 so the replacement reinsert skips
the clearing arm. The suffix includes reservation sync and liquidation cleanup. -/
def replace (s : Store) (id price : Nat)
    (pre middle post : SideWrites (nodeOf s id)) : Store :=
  let (rep, commitment) := liveAccount s id
  let touched := side s pre
  let key := nodeOf touched id
  side (applyWrites (side touched middle)
    [(.node key Layout.rep, rep), (.node key Layout.commitment, commitment),
      (.node key Layout.price, price)]) post

theorem request_reads (s : Store) (id target : Nat)
    (pre middle post : SideWrites (nodeOf s id)) :
    let out := request s id target pre middle post
    nodeOf out id = nodeOf s id ∧ repOf out (nodeOf s id) = repOf s (nodeOf s id) ∧
      targetOf out (nodeOf s id) = target := by
  simp [request, Layout.retained, Layout.rep]

theorem retire_reads (s : Store) (id : Nat)
    (pre middle post : SideWrites (nodeOf s id)) :
    let out := retire s id pre middle post
    nodeOf out id = nodeOf s id ∧ liveAccount out id =
      (repOf s (nodeOf s id), targetOf s (nodeOf s id)) ∧ targetOf out (nodeOf s id) = 0 := by
  simp [retire, liveAccount, applyWrites, Layout.commitment, Layout.retained, Layout.rep]

theorem replace_reads (s : Store) (id price : Nat)
    (pre middle post : SideWrites (nodeOf s id)) :
    let out := replace s id price pre middle post
    nodeOf out id = nodeOf s id ∧ liveAccount out id = liveAccount s id := by
  simp [replace, liveAccount, applyWrites, Layout.commitment, Layout.price, Layout.rep]

/-- The REP operand is taken at the interim account read, before the second
touch/detach. The replacement preserves that operand in storage. -/
theorem service_reads (s : Store) (id price : Nat)
    (pre middle post : SideWrites (nodeOf s id))
    (replacePre replaceMiddle replacePost : SideWrites (nodeOf (retire s id pre middle post) id)) :
    let interim := retire s id pre middle post
    let final := replace interim id price replacePre replaceMiddle replacePost
    nodeOf final id = nodeOf s id ∧
      liveAccount interim id = (repOf s (nodeOf s id), targetOf s (nodeOf s id)) ∧
      repOf final (nodeOf s id) = repOf s (nodeOf s id) := by
  dsimp only
  obtain ⟨retireBinding, account, _⟩ := retire_reads s id pre middle post
  obtain ⟨replaceBinding, replacedAccount⟩ :=
    replace_reads (retire s id pre middle post) id price replacePre replaceMiddle replacePost
  have finalBinding := replaceBinding.trans retireBinding
  have finalRep := congrArg Prod.fst (replacedAccount.trans account)
  exact ⟨finalBinding, account, by simpa [liveAccount, finalBinding] using finalRep⟩

/-- Compose the allocation, optional prefix, request and Ready partial service.
REP is compared with the word observed at request entry. -/
theorem created_request_service (s : Store) (lastId lastNode rep commitment oldPrice initialTarget
    target finalPrice : Nat) (createPost : SideWrites (lastNode + 1))
    (historyWrites : List Write) (fresh : ∀ w ∈ historyWrites, w.1 ≠ .position (lastId + 1) Layout.binding) :
    let before := BeforeRequest (create s lastId lastNode rep commitment oldPrice initialTarget
      createPost) (lastId + 1) historyWrites fresh
    ∀ (requestPre requestMiddle requestPost : SideWrites (nodeOf before (lastId + 1))),
    let queued := request before (lastId + 1) target requestPre requestMiddle requestPost
    ∀ (retirePre retireMiddle retirePost : SideWrites (nodeOf queued (lastId + 1))),
    let interim := retire queued (lastId + 1) retirePre retireMiddle retirePost
    ∀ (replacePre replaceMiddle replacePost : SideWrites (nodeOf interim (lastId + 1))),
    nodeOf queued (lastId + 1) = lastNode + 1 ∧
      liveAccount interim (lastId + 1) = (repOf before (lastNode + 1), target) ∧
      nodeOf (replace interim (lastId + 1) finalPrice replacePre replaceMiddle replacePost)
        (lastId + 1) = lastNode + 1 ∧
      repOf (replace interim (lastId + 1) finalPrice replacePre replaceMiddle replacePost)
        (lastNode + 1) = repOf before (lastNode + 1) := by
  intro before requestPre requestMiddle requestPost queued retirePre retireMiddle retirePost
    interim replacePre replaceMiddle replacePost
  have initial := (earlier_binding _ _ historyWrites fresh).trans
    (create_reads s lastId lastNode rep commitment oldPrice initialTarget createPost).1
  obtain ⟨queuedBinding, queuedRep, queuedTarget⟩ :=
    request_reads before (lastId + 1) target requestPre requestMiddle requestPost
  obtain ⟨finalBinding, account, finalRep⟩ :=
    service_reads queued (lastId + 1) finalPrice retirePre retireMiddle retirePost
      replacePre replaceMiddle replacePost
  have key := queuedBinding.trans initial
  refine ⟨key, ?_, finalBinding.trans key, ?_⟩
  · rw [queuedBinding, queuedRep, queuedTarget, initial] at account
    exact account
  · rw [queuedBinding, queuedRep, initial] at finalRep
    exact finalRep

/-- Supply actual snapshot decodings at the two cuts. Their equality is a
consequence of the writer lemmas and is not part of the decoding premise. -/
structure Reads (snapshot : Catalogue.Snapshot) (s : Store) (id node : Nat) : Prop where
  binding : snapshot.nodeOf id = nodeOf s id
  rep : snapshot.repOf node = repOf s node

theorem catalogue_frame {t : Catalogue.Trace} {before after : Store} {node : Nat}
    (initial : nodeOf before t.id = node)
    (start : Reads t.before before t.id node) (finish : Reads t.after after t.id node)
    (binding : nodeOf after t.id = nodeOf before t.id)
    (rep : repOf after (nodeOf before t.id) = repOf before (nodeOf before t.id)) :
    Catalogue.LiveFrame t node := by
  exact ⟨finish.binding.trans (binding.trans initial),
    finish.rep.trans ((initial ▸ rep).trans start.rep.symm)⟩

theorem request_catalogue {t : Catalogue.Trace} {s : Store} {node target : Nat}
    (pre middle post : SideWrites (nodeOf s t.id))
    (initial : nodeOf s t.id = node)
    (start : Reads t.before s t.id node)
    (finish : Reads t.after (request s t.id target pre middle post) t.id node) :
    Catalogue.LiveFrame t node := by
  obtain ⟨binding, rep, _⟩ := request_reads s t.id target pre middle post
  exact catalogue_frame initial start finish binding rep

theorem service_catalogue {t : Catalogue.Trace} {s : Store} {node price : Nat}
    (pre middle post : SideWrites (nodeOf s t.id))
    (replacePre replaceMiddle replacePost : SideWrites (nodeOf (retire s t.id pre middle post) t.id))
    (initial : nodeOf s t.id = node)
    (start : Reads t.before s t.id node)
    (finish : Reads t.after
      (replace (retire s t.id pre middle post) t.id price replacePre replaceMiddle replacePost)
      t.id node)
    (priced : let account := liveAccount (retire s t.id pre middle post) t.id
      Service.checkedBoundaryPrice account.1 account.2 t.multiplier = some price) :
    Catalogue.LiveFrame t node ∧
      Service.checkedBoundaryPrice (t.before.repOf node) (targetOf s node) t.multiplier =
        some price := by
  obtain ⟨binding, account, rep⟩ :=
    service_reads s t.id price pre middle post replacePre replaceMiddle replacePost
  refine ⟨catalogue_frame initial start finish binding rep, ?_⟩
  simpa [account, initial, start.rep] using priced

end Inv09.PositionStorage
