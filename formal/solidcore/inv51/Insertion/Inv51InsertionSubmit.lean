import Inv51InsertionRun
import Inv51Frame

namespace Inv51.Insertion
open Storage

/-- Storage slot of `bidCount`. -/
def countCell : Word := 8
/-- Storage slot of the root ID. -/
def rootCell : Word := 18
/-- The root ID member of its slot. -/
def rootField : Field := ⟨0, 0, 96⟩
/-- The bidder, `settled` and `feesRemoved` members of the first bid word. -/
def bidHeader : Field := ⟨0, 0, 176⟩

/-- Address separation used by the submission proof, extending `Separated`. -/
structure Separation (base : MappingBase)  : Prop extends Separated base where
  /-- Distinct bid words have distinct addresses. -/
  bids : ∀ (i j : Id) (s t : Nat), s < 3 → t < 3 →
    (i ≠ j ∨ s ≠ t) → bidCell base i s ≠ bidCell base j t
  /-- The counter slot is not a node word. -/
  countNodes : OutsideNodes base countCell
  /-- The root slot is not a node word. -/
  rootNodes : OutsideNodes base rootCell
  /-- The counter slot is not a bid word. -/
  countBids : ∀ i s, s < 3 → countCell ≠ bidCell base i s
  /-- The root slot is not a bid word. -/
  rootBids : ∀ i s, s < 3 → rootCell ≠ bidCell base i s

/-- Stores a full word at `cell`. -/
def writeWord (m : Memory) (cell value : Word) : Memory :=
  fun i => if i = cell then value else m i

/-- `bidCount` read from storage. -/
def counter (m : Memory) : Nat := (m countCell).toNat
/-- Root ID read from storage. -/
def rootId (m : Memory) : Id := readField rootField (m rootCell)

/-- ID of the next bid. -/
def newId (m : Memory) : Id := BitVec.ofNat 96 (counter m + 1)

/-- Stores the bidder with cleared flags, then the lots and price words of the new bid. -/
def writeBid (base : MappingBase) (m : Memory) (id : Id)
    (bidder : BitVec 160) (price lots : Word) : Memory :=
  let header := writeField m (bidCell base id 0) bidHeader (bidder.zeroExtend 176)
  let weighted := writeWord header (bidCell base id 1) lots
  writeWord weighted (bidCell base id 2) price

/-- Writes before the recursive insertion: the counter, the bid, and the new node height one and
    lots. -/
def start (base : MappingBase) (m : Memory) (id : Id)
    (bidder : BitVec 160) (price lots : Word) : Memory :=
  let counted := writeWord m countCell (id.zeroExtend 256)
  let bid := writeBid base counted id bidder price lots
  let raised := writeNode base bid id nodeHeight 1
  writeNode base raised id nodeSubtreeLots (lots.truncate 128)

/-- Stores the returned root ID. -/
def publish (m : Memory) (id : Id) : Memory := writeField m rootCell rootField id

/-- Nodes above the counter have no children. -/
def Unused (base : MappingBase) (m : Memory) (count : Nat) : Prop :=
  ∀ i, count < i.toNat → child .left base m i = 0 ∧ child .right base m i = 0

/-- Memory represents the projected auction. -/
structure AuctionRep (base : MappingBase) (m : Memory) (s : Auction) : Prop where
  /-- The stored counter equals `bidCount`. -/
  count : counter m = s.bidCount
  /-- The stored root represents the decoded tree. -/
  tree : Rep base m (rootId m) s.root
  /-- Unassigned IDs have no children. -/
  unused : Unused base m s.bidCount

/-- Prefix guards unrelated to this projection are handled by the source
    correspondence. The projected trace starts at the counter increment. -/
inductive Submit (base : MappingBase) (m : Memory) (bidder : BitVec 160)
    (price lots : Word) : Memory → Prop where
  /-- Within the ID cap and with positive lots below 2^128, the insertion succeeds and its root
      is published. -/
  | success {out result} (cap : counter m < bidLimit)
      (positive : 0 < lots.toNat) (fit : lots.toNat < 2^128)
      (run : Insert base (start base m (newId m) bidder price lots)
        (rootId (start base m (newId m) bidder price lots)) (newId m) out result) :
      Submit base m bidder price lots (publish result out)

theorem scalar_same {base m n : _} {cell : Word}
    (outside : OutsideNodes base cell) (bids : ∀ i s, s < 3 → cell ≠ bidCell base i s)
    (other : ∀ i, i ≠ cell → n i = m i) (id : Id) : Same base m n id := by
  refine ⟨?_, fun s hs => other _ (bids id s hs).symm⟩
  unfold decodeNode
  rw [other _ (outside id 0 (by decide)).symm,
    other _ (outside id 1 (by decide)).symm,
    other _ (outside id 2 (by decide)).symm]

theorem publish_same {base m id} (sep : Separation base) (i : Id) :
    Same base m (publish m id) i :=
  scalar_same sep.rootNodes sep.rootBids (fun _ h => writeField_elsewhere _ _ _ _ _ h) i

theorem scalar_count {base m id} (sep : Separation base) (bidder : BitVec 160) (p l : Word) :
    counter (start base m id bidder p l) = id.toNat := by
  unfold counter start writeBid
  rw [node_at (by decide : nodeSubtreeLots.slot < 3) _ sep.countNodes,
    node_at (by decide : nodeHeight.slot < 3) _ sep.countNodes]
  simp only [writeWord, if_neg (sep.countBids id 1 (by decide)), if_neg (sep.countBids id 2 (by decide))]
  rw [writeField_elsewhere _ _ _ _ _ (sep.countBids id 0 (by decide))]
  have bound := id.isLt
  simp [writeWord]
  omega

theorem writeBid_node {base m id b p l} (sep : Separation base) (i : Id) :
    decodeNode base (writeBid base m id b p l) i = decodeNode base m i := by
  have keep (s : Nat) (hs : s < 3) :
      writeBid base m id b p l (nodeCell base i s) = m (nodeCell base i s) := by
    simp only [writeBid, writeWord, if_neg (sep.nodeBid i id s 2 hs (by decide)),
      if_neg (sep.nodeBid i id s 1 hs (by decide))]
    exact writeField_elsewhere _ _ _ _ _ (sep.nodeBid i id s 0 hs (by decide))
  simp only [decodeNode, keep 0 (by decide), keep 1 (by decide), keep 2 (by decide)]

theorem writeBid_other {base m id b p l} (sep : Separation base) {i : Id} (ne : i ≠ id) :
    Same base m (writeBid base m id b p l) i := by
  refine ⟨writeBid_node sep i, ?_⟩
  intro s hs
  simp only [writeBid, writeWord, if_neg (sep.bids i id s 2 hs (by decide) (.inl ne)),
    if_neg (sep.bids i id s 1 hs (by decide) (.inl ne))]
  exact writeField_elsewhere _ _ _ _ _ (sep.bids i id s 0 hs (by decide) (.inl ne))

theorem start_other {base m id b p l} (sep : Separation base) {i : Id} (ne : i ≠ id) :
    Same base m (start base m id b p l) i := by
  let counted := writeWord m countCell (id.zeroExtend 256)
  let bid := writeBid base counted id b p l
  let raised := writeNode base bid id nodeHeight 1
  have countFrame : Same base m counted i :=
    scalar_same sep.countNodes sep.countBids (fun _ hj => if_neg hj) i
  have bidFrame : Same base counted bid i := writeBid_other sep ne
  have heightFrame : NodeOnly base bid raised := node_at (by decide)
  have lotFrame : NodeOnly base raised (start base m id b p l) := node_at (by decide)
  refine countFrame.trans (bidFrame.trans ⟨?_, (heightFrame.trans lotFrame).bids sep.toSeparated i⟩)
  change decodeNode base (writeNode base raised id nodeSubtreeLots (l.truncate 128)) i =
    decodeNode base bid i
  rw [decodeNode_other base sep.toSeparated raised id i nodeSubtreeLots _ (by decide) ne]
  exact decodeNode_other base sep.toSeparated bid id i nodeHeight _ (by decide) ne

theorem writeBid_entry {base m id b p l} (sep : Separation base) :
    entry base (writeBid base m id b p l) id = (id.toNat, p.toNat, l.toNat) := by
  have priceWord : writeBid base m id b p l (bidCell base id 2) = p := by simp [writeBid, writeWord]
  have lotsWord : writeBid base m id b p l (bidCell base id 1) = l := by
    simp [writeBid, writeWord, sep.bids id id 1 2 (by decide) (by decide) (.inr (by decide))]
  simp only [entry, price, priceWord, bidWeight, bidLots, lotsWord]
  congr 1
  simp [readField]

theorem start_leaf {base m id b p l} (sep : Separation base)
    (nz : id ≠ 0) (fit : l.toNat < 2^128)
    (sentinel : Rep base m 0 .empty)
    (blank : child .left base m id = 0 ∧ child .right base m id = 0) :
    Rep base (start base m id b p l) id (encode (branch (id.toNat, p.toNat, l.toNat) .empty .empty)) := by
  have zero : Rep base (start base m id b p l) 0 .empty := sentinel.transport (fun _ hi => start_other sep (by
    rcases hi with rfl | h
    · exact Ne.symm nz
    · exact h.elim))
  have countFrame : Same base m (writeWord m countCell (id.zeroExtend 256)) id :=
    scalar_same sep.countNodes sep.countBids (fun _ hj => if_neg hj) id
  have links : decodeNode base (writeBid base (writeWord m countCell (id.zeroExtend 256)) id b p l) id =
    decodeNode base m id :=
    (writeBid_node sep id).trans countFrame.1
  have en : entry base (start base m id b p l) id = (id.toNat, p.toNat, l.toNat) := by
    let bid := writeBid base (writeWord m countCell (id.zeroExtend 256)) id b p l
    let raised := writeNode base bid id nodeHeight 1
    have heightFrame : NodeOnly base bid raised := node_at (by decide)
    have lotFrame : NodeOnly base raised (start base m id b p l) := node_at (by decide)
    rw [((heightFrame.trans lotFrame).bids sep.toSeparated).entry]
    exact writeBid_entry sep
  have width : (l.truncate 128).toNat = l.toNat := by
    exact Nat.mod_eq_of_lt fit
  simp only [encode, Stored.refresh, Stored.height, Stored.lots, Nat.zero_add, Nat.add_zero]
  change Rep base (start base m id b p l) id (.node (id.toNat, p.toNat, l.toNat) 1 l.toNat .empty .empty)
  refine Rep.node nz ⟨en, ?_, ?_, ?_, ?_⟩ zero zero (by simp [Owns]) (by simp [Owns])
    (by simp [Owns])
  all_goals simp only [start, height, weight, child, Side.get, write_height_decoded _ sep.toSeparated,
    write_lots_decoded _ sep.toSeparated, links]
  · decide
  · exact width
  · exact blank.1
  · exact blank.2


theorem root_start {base m id b p l} (sep : Separation base) :
    rootId (start base m id b p l) = rootId m := by
  unfold rootId start writeBid
  rw [node_at (by decide : nodeSubtreeLots.slot < 3) _ sep.rootNodes,
    node_at (by decide : nodeHeight.slot < 3) _ sep.rootNodes]
  simp only [writeWord, if_neg (sep.rootBids id 1 (by decide)), if_neg (sep.rootBids id 2 (by decide))]
  rw [writeField_elsewhere _ _ _ _ _ (sep.rootBids id 0 (by decide))]
  rfl

theorem root_publish (m : Memory) (id : Id) : rootId (publish m id) = id := by
  simp only [rootId, publish, writeField_here]
  apply BitVec.eq_of_getLsbD_eq
  intro i hi
  simp only [readField, BitVec.getLsbD_extractLsb']
  change (decide (i < 96) && (replaceField rootField (m rootCell) id).getLsbD (0 + i)) = _
  rw [Nat.zero_add, replace_bit _ _ _ _ (by change i < 96 at hi; omega)]
  change i < 96 at hi
  simp [rootField, hi]

theorem Rep.sentinel {base m id t} (rep : Rep base m id t) : Rep base m 0 .empty := by
  induction rep with
  | empty h w => exact .empty h w
  | node _ _ _ _ _ _ _ ih _ => exact ih

theorem owns_entry (t : Tree) (i : Id) (owned : Owns (encode t) i) :
    ∃ a ∈ t.entries, i.toNat = a.1 := by
  induction t with
  | empty => exact owned.elim
  | node k p v l r il ir =>
    rcases (show i.toNat = k ∨ Owns (encode l) i ∨ Owns (encode r) i from owned) with eq | hl | hr
    · exact ⟨(k, p, v), by simp [Tree.entries], eq⟩
    · obtain ⟨a, ha, eq⟩ := il hl
      exact ⟨a, by simp [Tree.entries, ha], eq⟩
    · obtain ⟨a, ha, eq⟩ := ir hr
      exact ⟨a, by simp [Tree.entries, ha], eq⟩

theorem submit_refines {base m final bidder p l s} (sep : Separation base)
    (previous : Reachable s) (rep : AuctionRep base m s)
    (run : Submit base m bidder p l final) :
    ∃ next, s.submit p.toNat l.toNat = some next ∧ AuctionRep base final next := by
  obtain ⟨count, tree, unused⟩ := rep
  obtain ⟨_, t, shape, balanced, _, _, _, ids, _⟩ := reachable_invariant previous
  rw [shape] at tree
  cases run with
  | @success out result cap positive width inserted =>
    rw [root_start sep] at inserted
    have idNat : (newId m).toNat = s.bidCount + 1 := by
      unfold newId
      rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt]
      · rw [count]
      · unfold bidLimit at cap
        omega
    have nz : newId m ≠ 0 := by
      intro eq
      rw [eq] at idNat
      change 0 = s.bidCount + 1 at idNat
      omega
    have blank := unused (newId m) (by omega)
    have fresh i (hi : Owns (encode t) i) : i.toNat ≤ s.bidCount := by
      obtain ⟨a, ha, eq⟩ := owns_entry t i hi
      exact eq ▸ (ids a ha).2
    have leaf := start_leaf (b := bidder) (p := p) sep nz width tree.sentinel blank
    have old := tree.transport (n := start base m (newId m) bidder p l) (fun i hi =>
      start_other sep (by
        intro eq
        subst i
        rcases hi with h | h
        · exact nz h
        · have := fresh _ h
          omega))
    have noAdded : ¬ Owns (encode t) (newId m) := fun h => by have := fresh _ h; omega
    have ⟨updated, changes⟩ := insert_refines sep.toSeparated t old balanced leaf noAdded inserted
    let x := (s.bidCount + 1, p.toNat, l.toNat)
    have newTree : Rep base result out (encode (insert x t)) := by
      simpa only [idNat, x] using updated
    have bound : (encode (insert x t)).lots ≤ lotLimit := by
      rw [← newTree.metadata.2]
      have := (decodeNode base result out).lots.subtreeLots.isLt
      unfold weight lotLimit
      omega
    have committed : Rep base (publish result out) (rootId (publish result out)) (encode (insert x t)) := by
      rw [root_publish]
      exact newTree.transport (fun i _ => publish_same sep i)
    refine ⟨⟨s.bidCount + 1, encode (insert x t)⟩, ?_, ⟨?_, committed, ?_⟩⟩
    · unfold Auction.submit
      rw [shape]
      dsimp only
      rw [encoded_insert]
      exact if_pos ⟨count ▸ cap, positive, bound⟩
    · unfold counter
      rw [show (publish result out) countCell = result countCell from
        writeField_elsewhere _ _ _ _ _ (by decide), inserted.outside _ sep.countNodes]
      exact (scalar_count sep bidder p l).trans idNat
    · intro i hi
      change s.bidCount + 1 < i.toNat at hi
      have ne : i ≠ newId m := fun eq => by rw [eq] at hi; omega
      have outside : ¬ Owns (encode t) i := fun h => by have := fresh _ h; omega
      have same := (start_other (b := bidder) (p := p) (l := l) sep ne).trans
        ((changes i ne outside).trans (publish_same (id := out) sep i))
      simpa only [child, same.1] using unused i (by omega)

end Inv51.Insertion
