import Inv51RotationWrites
import Inv51StoredBridge

namespace Inv51.Insertion
open Storage

/-- Minimum price of bid `id`, read from the third bid word. -/
def price (base : MappingBase) (m : Memory) (id : Id) : Nat :=
  (m (bidCell base id 2)).toNat

/-- Payload of bid `id` read from storage. -/
def entry (base : MappingBase) (m : Memory) (id : Id) : Entry :=
  (id.toNat, price base m id, bidWeight base m id)

/-- Cached height of node `id`. -/
def height (base : MappingBase) (m : Memory) (id : Id) : Nat :=
  (decodeNode base m id).links.height.toNat

/-- Cached subtree lots of node `id`. -/
def weight (base : MappingBase) (m : Memory) (id : Id) : Nat :=
  (decodeNode base m id).lots.subtreeLots.toNat

/-- Child link of node `id` on `side`. -/
def child (side : Side) (base : MappingBase) (m : Memory) (id : Id) : Id :=
  side.get (decodeNode base m id).links

/-- Node `id` and bid `id` decode identically in both memories. -/
def Same (base : MappingBase) (m n : Memory) (id : Id) : Prop :=
  decodeNode base n id = decodeNode base m id ∧
  ∀ slot, slot < 3 → n (bidCell base id slot) = m (bidCell base id slot)

theorem Same.refl (base : MappingBase) (m : Memory) (id : Id) : Same base m m id :=
  ⟨rfl, fun _ _ => rfl⟩

theorem Same.trans {base m n o id} (a : Same base m n id) (b : Same base n o id) :
    Same base m o id :=
  ⟨b.1.trans a.1, fun s hs => (b.2 s hs).trans (a.2 s hs)⟩

theorem Same.entry {base m n id} (h : Same base m n id) :
    entry base n id = entry base m id := by
  simp only [Inv51.Insertion.entry, price, bidWeight, h.2 2 (by decide), h.2 1 (by decide), bidLots]

/-- Node `id` holds entry `a`, height `h`, subtree lots `w` and children `l` and `r`. -/
def Head (base : MappingBase) (m : Memory) (id : Id) (a : Entry) (h w : Nat)
    (l r : Id) : Prop :=
  entry base m id = a ∧ height base m id = h ∧ weight base m id = w ∧
  child .left base m id = l ∧ child .right base m id = r

theorem Head.transport {base m n id a h w l r} (old : Head base m id a h w l r)
    (same : Same base m n id) : Head base n id a h w l r := by
  simpa only [Head, same.entry, height, weight, child, same.1] using old

/-- `id` is the ID of an entry of the stored tree. -/
def Owns : Stored → Id → Prop
  | .empty, _ => False
  | .node a _ _ l r, id => id.toNat = a.1 ∨ Owns l id ∨ Owns r id

/-- The links from an ID in `m` represent the stored tree, with disjoint subtree IDs. -/
inductive Rep (base : MappingBase) (m : Memory) : Id → Stored → Prop where
  /-- The zero ID represents the empty tree when its height and lots read as zero. -/
  | empty (h : height base m 0 = 0) (w : weight base m 0 = 0) : Rep base m 0 .empty
  /-- A nonzero ID whose head matches the root and whose children represent the subtrees, which
      share no ID with each other or the root. -/
  | node {id a h w li ri l r} (nz : id ≠ 0) (head : Head base m id a h w li ri)
      (left : Rep base m li l) (right : Rep base m ri r)
      (offLeft : ¬ Owns l id) (offRight : ¬ Owns r id)
      (apart : ∀ i, Owns l i → ¬ Owns r i) : Rep base m id (.node a h w l r)

theorem Rep.metadata {base m id t} (rep : Rep base m id t) :
    height base m id = t.height ∧ weight base m id = t.lots := by
  cases rep with
  | empty h w => exact ⟨h, w⟩
  | node _ head _ _ _ _ _ => exact ⟨head.2.1, head.2.2.1⟩

theorem Rep.root {base m id t} (rep : Rep base m id t) (nz : id ≠ 0) :
    entry base m id = t.rootEntry := by
  cases rep with
  | empty => exact (nz rfl).elim
  | node _ head _ _ _ _ _ => exact head.1

theorem Rep.transport {base m n id t} (rep : Rep base m id t)
    (same : ∀ i, (i = 0 ∨ Owns t i) → Same base m n i) : Rep base n id t := by
  induction rep with
  | empty h w =>
    have eq := (same 0 (.inl rfl)).1
    exact .empty (by simpa only [height, eq] using h) (by simpa only [weight, eq] using w)
  | node nz head left right offLeft offRight apart il ir =>
    exact .node nz (head.transport (same _ (.inr (.inl (congrArg Prod.fst head.1)))))
      (il (fun i hi => same i (by simp only [Owns]; grind)))
      (ir (fun i hi => same i (by simp only [Owns]; grind))) offLeft offRight apart

theorem link_frame (side : Side) {base m id value} (sep : Separated base) {i}
    (hne : i ≠ id) : Same base m (writeLink side base m id value) i :=
  ⟨writeLink_other side base sep _ _ _ _ hne, writeLink_bid side base sep _ _ _ _⟩

/-- Left link after writing `value` on `side`. -/
def updateLeft (side : Side) (old value : Id) : Id :=
  match side with | .left => value | .right => old

/-- Right link after writing `value` on `side`. -/
def updateRight (side : Side) (old value : Id) : Id :=
  match side with | .left => old | .right => value

theorem link_head (side : Side) {base m id a h w l r value} (sep : Separated base)
    (old : Head base m id a h w l r) :
    Head base (writeLink side base m id value) id a h w
      (updateLeft side l value) (updateRight side r value) := by
  have en : entry base (writeLink side base m id value) id = entry base m id := by
    simp [entry, price, bidWeight, bidLots, writeLink_bid side base sep m id id value 1 (by decide), writeLink_bid side base sep m id id value 2 (by decide)]
  cases side <;>
    simp_all [Head, height, weight, child, writeLink_decoded _ _ sep, Side.get, Side.set, updateLeft, updateRight]

theorem refresh_head {base m n id a h w l r tl tr} (sep : Separated base)
    (old : Head base m id a h w l r)
    (left : Rep base m l tl) (right : Rep base m r tr)
    (run : refresh base m id = some n) :
    Head base n id a (max tl.height tr.height + 1) (tl.lots + a.2.2 + tr.lots) l r ∧
    ∀ i, i ≠ id → Same base m n i := by
  obtain ⟨en, _, _, ll, rr⟩ := old
  obtain ⟨_, _, cache, others, bids⟩ := refresh_success base sep _ _ _ run
  have en' : entry base n id = a := by
    simpa only [entry, price, bidWeight, bidLots, bids id 1 (by decide), bids id 2 (by decide)] using en
  have ownLots : bidWeight base m id = a.2.2 := congrArg (fun e : Entry => e.2.2) en
  have ⟨ch, cw⟩ := refresh_matches_stored base sep m n id a tl tr run
    (by change height base m (child .left base m id) = _; rw [ll, left.metadata.1])
    (by change height base m (child .right base m id) = _; rw [rr, right.metadata.1])
    (by change weight base m (child .left base m id) = _; rw [ll, left.metadata.2])
    (by change weight base m (child .right base m id) = _; rw [rr, right.metadata.2])
    ownLots
  exact ⟨⟨en', ch, cw, by simpa only [child, cache, Node.cache] using ll,
    by simpa only [child, cache, Node.cache] using rr⟩, fun i hn => ⟨others i hn, bids i⟩⟩


theorem Head.id_eq {base m id a h w l r i} (head : Head base m id a h w l r) :
    i.toNat = a.1 ↔ i = id := by
  rw [← congrArg Prod.fst head.1]
  exact ⟨BitVec.eq_of_toNat_eq, fun h => congrArg BitVec.toNat h⟩

theorem Rep.zero_not_owned {base m id t} (rep : Rep base m id t) : ¬ Owns t 0 := by
  induction rep with
  | empty => simp [Owns]
  | node nz head _ _ _ _ _ il ir =>
    simp only [Owns, head.id_eq, not_or]
    exact ⟨Ne.symm nz, il, ir⟩

/-- Only nodes and bids whose IDs belong to `t` may differ between the memories. -/
def Change (base : MappingBase) (m n : Memory) (t : Stored) : Prop :=
  ∀ i, ¬ Owns t i → Same base m n i

theorem refresh_rep {base m n id a h w l r} (sep : Separated base)
    (rep : Rep base m id (.node a h w l r))
    (run : refresh base m id = some n) :
    Rep base n id (Stored.refresh a l r) ∧ Change base m n (.node a h w l r) := by
  cases rep with
  | node nz head left right offLeft offRight apart =>
    have ⟨cached, frame⟩ := refresh_head sep head left right run
    have away (i : Id) (hi : i = 0 ∨ Owns l i ∨ Owns r i) : i ≠ id := by
      intro eq
      subst i
      grind
    exact ⟨.node nz cached
      (left.transport fun i hi => frame i (away i (by grind)))
      (right.transport fun i hi => frame i (away i (by grind))) offLeft offRight apart,
      fun i hi => frame i (fun eq => hi (Or.inl (head.id_eq.mpr eq)))⟩


theorem rewire_head_left {base m id a b h w j v li pi mi ri}
    (sep : Separated base) (root : Head base m id a h w li pi)
    (pivot : Head base m pi b j v mi ri) (ne : pi ≠ id) :
    let n := rewire .right base m id
    Head base n id a h w li mi ∧ Head base n pi b j v id ri ∧
    ∀ i, i ≠ id → i ≠ pi → Same base m n i := by
  have pick : rotationPivot .right base m id = pi := root.2.2.2.2
  obtain ⟨atRoot, atPivot, others, bids⟩ :=
    rewire_decoded .right base sep m id (pick ▸ ne)
  have read (i : Id) : entry base (rewire .right base m id) i = entry base m i := by
    simp only [entry, price, bidWeight, bidLots, bids i 1 (by decide), bids i 2 (by decide)]
  rw [pick] at atRoot atPivot others
  refine ⟨?_, ?_, fun i hi hp => ⟨others i hi hp, bids i⟩⟩
  · simp only [Head, read, height, weight, child, atRoot, Side.set, Side.get, Side.opposite]
    exact ⟨root.1, root.2.1, root.2.2.1, root.2.2.2.1, pivot.2.2.2.1⟩
  · simp only [Head, read, height, weight, child, atPivot, Side.set, Side.get, Side.opposite]
    exact ⟨pivot.1, pivot.2.1, pivot.2.2.1, trivial, pivot.2.2.2.2⟩

theorem rotate_left_rep {base m n id out a b h w j v l mid r}
    (sep : Separated base) (rep : Rep base m id (.node a h w l (.node b j v mid r)))
    (run : Storage.rotateLeft base m id = some (out, n)) :
    Rep base n out (Stored.refresh b (Stored.refresh a l mid) r) ∧
    Change base m n (.node a h w l (.node b j v mid r)) := by
  cases rep with
  | @node _ _ _ _ li pi _ _ nz root left p offL offP apart =>
    cases p with
    | @node _ _ _ _ mi ri _ _ pnz pivot middle right pOffM pOffR pApart =>
      have pNe : pi ≠ id := by
        intro eq
        exact offP (Or.inl (pivot.id_eq.mpr eq.symm))
      have pick : rotationPivot .right base m id = pi := root.2.2.2.2
      have ⟨wiredRoot, wiredPivot, wiredFrame⟩ := rewire_head_left sep root pivot pNe
      simp only [Owns, pivot.id_eq] at offP apart
      have transport (t : Stored) (ti : Id) (tr : Rep base m ti t)
          (away : ∀ i, Owns t i → i ≠ id ∧ i ≠ pi) :
          Rep base (rewire .right base m id) ti t := by
        apply tr.transport
        intro i hi
        rcases hi with rfl | hi
        · exact wiredFrame 0 (Ne.symm nz) (Ne.symm pnz)
        · exact wiredFrame i (away i hi).1 (away i hi).2
      have wl := transport _ _ left (by grind)
      have wm := transport _ _ middle (by grind)
      have wr := transport _ _ right (by grind)
      simp only [Storage.rotateLeft, rotate, pick] at run
      cases first : refresh base (rewire .right base m id) id with
      | none => simp [first] at run
      | some step =>
        cases second : refresh base step pi with
        | none => simp [first, second] at run
        | some final =>
          simp [first, second] at run
          obtain ⟨rfl, rfl⟩ := run
          have rootRep := Rep.node nz wiredRoot wl wm offL (by grind) (by grind)
          have ⟨newRoot, frame1⟩ := refresh_rep sep rootRep first
          have pHead := wiredPivot.transport (frame1 pi (by simp only [Owns, root.id_eq]; grind))
          have noL := left.zero_not_owned
          have noM := middle.zero_not_owned
          have newRight := wr.transport (fun i hi => frame1 i (by simp only [Owns, root.id_eq]; grind))
          have pivotRep := Rep.node pnz pHead newRoot newRight
            (by simp only [Stored.refresh, Owns, root.id_eq]; grind) pOffR
            (by simp only [Stored.refresh, Owns, root.id_eq]; grind)
          have ⟨newPivot, frame2⟩ := refresh_rep sep pivotRep second
          refine ⟨newPivot, ?_⟩
          intro i hi
          simp only [Owns, root.id_eq, pivot.id_eq] at hi
          exact (wiredFrame i (by grind) (by grind)).trans
            ((frame1 i (by simp only [Owns, root.id_eq]; grind)).trans
              (frame2 i (by simp only [Stored.refresh, Owns, root.id_eq, pivot.id_eq]; grind)))


theorem rewire_head_right {base m id a b h w j v li pi mi ri}
    (sep : Separated base) (root : Head base m id a h w pi ri)
    (pivot : Head base m pi b j v li mi) (ne : pi ≠ id) :
    let n := rewire .left base m id
    Head base n id a h w mi ri ∧ Head base n pi b j v li id ∧
    ∀ i, i ≠ id → i ≠ pi → Same base m n i := by
  have pick : rotationPivot .left base m id = pi := root.2.2.2.1
  obtain ⟨atRoot, atPivot, others, bids⟩ :=
    rewire_decoded .left base sep m id (pick ▸ ne)
  have read (i : Id) : entry base (rewire .left base m id) i = entry base m i := by
    simp only [entry, price, bidWeight, bidLots, bids i 1 (by decide), bids i 2 (by decide)]
  rw [pick] at atRoot atPivot others
  refine ⟨?_, ?_, fun i hi hp => ⟨others i hi hp, bids i⟩⟩
  · simp only [Head, read, height, weight, child, atRoot, Side.set, Side.get, Side.opposite]
    exact ⟨root.1, root.2.1, root.2.2.1, pivot.2.2.2.2, root.2.2.2.2⟩
  · simp only [Head, read, height, weight, child, atPivot, Side.set, Side.get, Side.opposite]
    exact ⟨pivot.1, pivot.2.1, pivot.2.2.1, pivot.2.2.2.1, trivial⟩

theorem rotate_right_rep {base m n id out a b h w j v l mid r}
    (sep : Separated base) (rep : Rep base m id (.node a h w (.node b j v l mid) r))
    (run : Storage.rotateRight base m id = some (out, n)) :
    Rep base n out (Stored.refresh b l (Stored.refresh a mid r)) ∧
    Change base m n (.node a h w (.node b j v l mid) r) := by
  cases rep with
  | @node _ _ _ _ pi ri _ _ nz root p right offP offR apart =>
    cases p with
    | @node _ _ _ _ li mi _ _ pnz pivot left middle pOffL pOffM pApart =>
      have pNe : pi ≠ id := by
        intro eq
        exact offP (Or.inl (pivot.id_eq.mpr eq.symm))
      have pick : rotationPivot .left base m id = pi := root.2.2.2.1
      have ⟨wiredRoot, wiredPivot, wiredFrame⟩ := rewire_head_right sep root pivot pNe
      simp only [Owns, pivot.id_eq] at offP apart
      have transport (t : Stored) (ti : Id) (tr : Rep base m ti t)
          (away : ∀ i, Owns t i → i ≠ id ∧ i ≠ pi) :
          Rep base (rewire .left base m id) ti t := by
        apply tr.transport
        intro i hi
        rcases hi with rfl | hi
        · exact wiredFrame 0 (Ne.symm nz) (Ne.symm pnz)
        · exact wiredFrame i (away i hi).1 (away i hi).2
      have wl := transport _ _ left (by grind)
      have wm := transport _ _ middle (by grind)
      have wr := transport _ _ right (by grind)
      simp only [Storage.rotateRight, rotate, pick] at run
      cases first : refresh base (rewire .left base m id) id with
      | none => simp [first] at run
      | some step =>
        cases second : refresh base step pi with
        | none => simp [first, second] at run
        | some final =>
          simp [first, second] at run
          obtain ⟨rfl, rfl⟩ := run
          have rootRep := Rep.node nz wiredRoot wm wr (by grind) offR (by grind)
          have ⟨newRoot, frame1⟩ := refresh_rep sep rootRep first
          have pHead := wiredPivot.transport (frame1 pi (by simp only [Owns, root.id_eq]; grind))
          have noM := middle.zero_not_owned
          have noR := right.zero_not_owned
          have newLeft := wl.transport (fun i hi => frame1 i (by simp only [Owns, root.id_eq]; grind))
          have pivotRep := Rep.node pnz pHead newLeft newRoot pOffL
            (by simp only [Stored.refresh, Owns, root.id_eq]; grind)
            (by simp only [Stored.refresh, Owns, root.id_eq]; grind)
          have ⟨newPivot, frame2⟩ := refresh_rep sep pivotRep second
          refine ⟨newPivot, ?_⟩
          intro i hi
          simp only [Owns, root.id_eq, pivot.id_eq] at hi
          exact (wiredFrame i (by grind) (by grind)).trans
            ((frame1 i (by simp only [Owns, root.id_eq]; grind)).trans
              (frame2 i (by simp only [Stored.refresh, Owns, root.id_eq, pivot.id_eq]; grind)))

theorem patch {base m id a h w li ri l r value} (side : Side) (sep : Separated base)
    (nz : id ≠ 0) (head : Head base m id a h w li ri)
    (left : Rep base m (updateLeft side li value) l)
    (right : Rep base m (updateRight side ri value) r)
    (offL : ¬ Owns l id) (offR : ¬ Owns r id) (apart : ∀ i, Owns l i → ¬ Owns r i) :
    Rep base (writeLink side base m id value) id (.node a h w l r) := by
  exact .node nz (link_head side sep head)
    (left.transport fun i hi => link_frame side sep (fun eq => hi.elim (fun z => nz (eq.symm.trans z)) (fun h => offL (eq ▸ h))))
    (right.transport fun i hi => link_frame side sep (fun eq => hi.elim (fun z => nz (eq.symm.trans z)) (fun h => offR (eq ▸ h)))) offL offR apart

@[simp] theorem owns_left (t : Stored) (i : Id) : Owns t.rotateLeft i ↔ Owns t i := by
  cases t with
  | empty => rfl
  | node a h w l r =>
    cases r <;> simp only [Stored.rotateLeft, Stored.refresh, Owns] <;> grind

@[simp] theorem owns_right (t : Stored) (i : Id) : Owns t.rotateRight i ↔ Owns t i := by
  cases t with
  | empty => rfl
  | node a h w l r =>
    cases l <;> simp only [Stored.rotateRight, Stored.refresh, Owns] <;> grind

@[simp] theorem owns_repair (x a : Entry) (l r : Stored) (i : Id) :
    Owns (Stored.repair x a l r) i ↔ i.toNat = a.1 ∨ Owns l i ∨ Owns r i := by
  unfold Stored.repair
  repeat' first | split | simp only [owns_left, owns_right, Stored.refresh, Stored.setLeft,
    Stored.setRight, Owns]

theorem owns_insert (x : Entry) (t : Stored) (i : Id) :
    Owns (t.insert x) i ↔ i.toNat = x.1 ∨ Owns t i := by
  induction t with
  | empty => simp [Stored.insert, Owns]
  | node a h w l r il ir =>
    simp only [Stored.insert]
    split <;> simp only [owns_repair, il, ir, Owns] <;> grind

end Inv51.Insertion
