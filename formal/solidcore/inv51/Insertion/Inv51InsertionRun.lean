import Inv51InsertionTree

namespace Inv51.Insertion
open Storage

/-- Bid `a` precedes bid `b` in the stored `(price, id)` order. -/
def beforeBid (base : MappingBase) (m : Memory) (a b : Id) : Prop :=
  precedes (entry base m a) (entry base m b)

instance (base : MappingBase) (m : Memory) (a b : Id) : Decidable (beforeBid base m a b) :=
  inferInstanceAs (Decidable (precedes (entry base m a) (entry base m b)))

/-- Rebalancing at `id` after inserting `added`, returning the subtree root and memory. Fails
    when a rotation refresh fails. -/
def balance (base : MappingBase) (m : Memory) (id added : Id) : Option (Id × Memory) := do
  let l := child .left base m id
  let r := child .right base m id
  if height base m l > height base m r + 1 then
    let m' ← if beforeBid base m added l then pure m else do
      let (pivot, rotated) ← Storage.rotateLeft base m l
      pure (writeLink .left base rotated id pivot)
    Storage.rotateRight base m' id
  else if height base m r > height base m l + 1 then
    let m' ← if beforeBid base m added r then do
      let (pivot, rotated) ← Storage.rotateRight base m r
      pure (writeLink .right base rotated id pivot)
    else pure m
    Storage.rotateLeft base m' id
  else pure (id, m)

/-- The successful recursive trace. Each descent captures the child before the
    recursive call and writes the returned id on the resulting memory. -/
inductive Insert (base : MappingBase) : Memory → Id → Id → Id → Memory → Prop where
  /-- Reaching the sentinel returns the new bid ID as the subtree root. -/
  | leaf (m added) : Insert base m 0 added added m
  /-- Descend on the side given by the order, store the returned link, refresh, then rebalance. -/
  | step {m id added next childMem cached out final} (nz : id ≠ 0)
      (descend : Insert base m
        (child (if beforeBid base m added id then .left else .right) base m id)
        added next childMem)
      (refreshed : refresh base
        (writeLink (if beforeBid base m added id then .left else .right) base childMem id next)
        id = some cached)
      (balanced : balance base cached id added = some (out, final)) :
      Insert base m id added out final

/-- The stored node has a child on `side` to rotate about. -/
def HasPivot (side : Side) : Stored → Prop
  | .empty => False
  | .node _ _ _ l r => (match side with | .left => l | .right => r) ≠ .empty

theorem balance_left {base m id added out final a l r x}
    (sep : Separated base) (rep : Rep base m id (Stored.refresh a l r))
    (key : entry base m added = x) (heavy : l.height > r.height + 1)
    (inner : ¬ precedes x l.rootEntry → HasPivot .right l)
    (run : balance base m id added = some (out, final)) :
    Rep base final out (Stored.repair x a l r) ∧ Change base m final (Stored.refresh a l r) := by
  cases l with
  | empty => simp [Stored.height] at heavy
  | node b h w u v =>
    cases rep with
    | @node _ _ _ _ li ri _ _ nz head left right offL offR apart =>
      have lne : li ≠ 0 := by cases left; assumption
      have lh := left.metadata.1
      have rh := right.metadata.1
      have cmp : beforeBid base m added li ↔ precedes x b := by
        unfold beforeBid
        rw [key, left.root lne]
        rfl
      simp only [balance, head.2.2.2.1, head.2.2.2.2, lh, rh, if_pos heavy] at run
      simp only [Stored.repair, if_pos heavy, Stored.rootEntry]
      by_cases forward : precedes x b
      · simp only [if_pos forward, if_pos (cmp.mpr forward), pure] at run ⊢
        exact rotate_right_rep sep (.node nz head left right offL offR apart) run
      · have pivot := inner forward
        simp only [HasPivot] at pivot
        cases v with
        | empty => exact (pivot rfl).elim
        | node c j k s t =>
          simp only [if_neg forward, if_neg (mt cmp.mp forward)] at run ⊢
          cases rot : Storage.rotateLeft base m li with
          | none => simp [rot] at run
          | some result =>
            obtain ⟨mid, step⟩ := result
            simp [rot] at run
            have ⟨sub, frame⟩ := rotate_left_rep sep left rot
            have hsame := head.transport (frame id offL)
            have rsame := right.transport (fun i hi => frame i (by
              rcases hi with rfl | hi
              · exact left.zero_not_owned
              · exact fun hl => apart i hl hi))
            have off : ¬ Owns (Stored.refresh c (Stored.refresh b u s) t) id :=
              fun hi => offL ((owns_left _ id).mp hi)
            have disjoint i (hi : Owns (Stored.refresh c (Stored.refresh b u s) t) i) :=
              apart i ((owns_left (.node b h w u (.node c j k s t)) i).mp hi)
            have patched := patch .left sep nz hsame sub rsame off offR disjoint
            have ⟨rotated, outerFrame⟩ := rotate_right_rep sep patched run
            refine ⟨rotated, ?_⟩
            intro i hi
            simp only [Stored.refresh, Owns, head.id_eq] at hi
            refine (frame i (by simp only [Owns] at *; grind)).trans
              ((link_frame .left sep (by grind)).trans (outerFrame i ?_))
            change ¬ (i.toNat = a.1 ∨ Owns (Stored.node b h w u (.node c j k s t)).rotateLeft i ∨ Owns r i)
            rw [owns_left, head.id_eq]
            simpa only [Owns] using hi

theorem balance_right {base m id added out final a l r x}
    (sep : Separated base) (rep : Rep base m id (Stored.refresh a l r))
    (key : entry base m added = x) (heavy : r.height > l.height + 1)
    (inner : precedes x r.rootEntry → HasPivot .left r)
    (run : balance base m id added = some (out, final)) :
    Rep base final out (Stored.repair x a l r) ∧ Change base m final (Stored.refresh a l r) := by
  have notLeft : ¬ l.height > r.height + 1 := by omega
  cases r with
  | empty => simp [Stored.height] at heavy
  | node b h w u v =>
    cases rep with
    | @node _ _ _ _ li ri _ _ nz head left right offL offR apart =>
      have rne : ri ≠ 0 := by cases right; assumption
      have lh := left.metadata.1
      have rh := right.metadata.1
      have cmp : beforeBid base m added ri ↔ precedes x b := by
        unfold beforeBid
        rw [key, right.root rne]
        rfl
      simp only [balance, head.2.2.2.1, head.2.2.2.2, lh, rh,
        if_neg notLeft, if_pos heavy] at run
      simp only [Stored.repair, if_neg notLeft, if_pos heavy, Stored.rootEntry]
      by_cases forward : precedes x b
      · have pivot := inner forward
        simp only [HasPivot] at pivot
        cases u with
        | empty => exact (pivot rfl).elim
        | node c j k s t =>
          simp only [if_pos forward, if_pos (cmp.mpr forward)] at run ⊢
          cases rot : Storage.rotateRight base m ri with
          | none => simp [rot] at run
          | some result =>
            obtain ⟨mid, step⟩ := result
            simp [rot] at run
            have ⟨sub, frame⟩ := rotate_right_rep sep right rot
            have hsame := head.transport (frame id offR)
            have lsame := left.transport (fun i hi => frame i (by
              rcases hi with rfl | hi
              · exact right.zero_not_owned
              · exact apart i hi))
            have off : ¬ Owns (Stored.refresh c s (Stored.refresh b t v)) id :=
              fun hi => offR ((owns_right _ id).mp hi)
            have disjoint i (hi : Owns l i) : ¬ Owns (Stored.refresh c s (Stored.refresh b t v)) i :=
              fun h => apart i hi ((owns_right _ i).mp h)
            have patched := patch .right sep nz hsame lsame sub offL off disjoint
            have ⟨rotated, outerFrame⟩ := rotate_left_rep sep patched run
            refine ⟨rotated, ?_⟩
            intro i hi
            simp only [Stored.refresh, Owns, head.id_eq] at hi
            refine (frame i (by simp only [Owns] at *; grind)).trans
              ((link_frame .right sep (by grind)).trans (outerFrame i ?_))
            change ¬ (i.toNat = a.1 ∨ Owns l i ∨ Owns (Stored.node b h w (.node c j k s t) v).rotateRight i)
            rw [owns_right, head.id_eq]
            simpa only [Owns] using hi
      · simp only [if_neg forward, if_neg (mt cmp.mp forward), pure] at run ⊢
        exact rotate_left_rep sep (.node nz head left right offL offR apart) run

theorem balance_rep {base m id added out final a l r x}
    (sep : Separated base) (rep : Rep base m id (Stored.refresh a l r))
    (key : entry base m added = x)
    (left : l.height > r.height + 1 → ¬ precedes x l.rootEntry → HasPivot .right l)
    (right : r.height > l.height + 1 → precedes x r.rootEntry → HasPivot .left r)
    (run : balance base m id added = some (out, final)) :
    Rep base final out (Stored.repair x a l r) ∧ Change base m final (Stored.refresh a l r) := by
  by_cases hl : l.height > r.height + 1
  · exact balance_left sep rep key hl (left hl) run
  by_cases hr : r.height > l.height + 1
  · exact balance_right sep rep key hr (right hr) run
  cases rep with
  | node nz head lp rp offL offR apart =>
    simp [balance, head.2.2.2.1, head.2.2.2.2, lp.metadata.1, rp.metadata.1, hl, hr] at run
    obtain ⟨rfl, rfl⟩ := run
    exact ⟨by simpa only [Stored.repair, if_neg hl, if_neg hr] using Rep.node nz head lp rp offL offR apart, fun i _ => Same.refl _ _ i⟩


/-- Every bid word is equal in both memories. -/
def BidsSame (base : MappingBase) (m n : Memory) : Prop :=
  ∀ i s, s < 3 → n (bidCell base i s) = m (bidCell base i s)

theorem BidsSame.trans {base m n o} (a : BidsSame base m n) (b : BidsSame base n o) :
    BidsSame base m o := fun i s hs => (b i s hs).trans (a i s hs)

theorem BidsSame.entry {base m n} (same : BidsSame base m n) (i : Id) :
    entry base n i = entry base m i := by
  simp only [Inv51.Insertion.entry, price, bidWeight, bidLots, same i 1 (by decide), same i 2 (by decide)]

/-- `cell` is not a word of any node. -/
def OutsideNodes (base : MappingBase) (cell : Word) : Prop :=
  ∀ id slot, slot < 3 → cell ≠ nodeCell base id slot

/-- The memories agree outside node words. -/
def NodeOnly (base : MappingBase) (m n : Memory) : Prop :=
  ∀ cell, OutsideNodes base cell → n cell = m cell

theorem NodeOnly.trans {base m n o} (a : NodeOnly base m n) (b : NodeOnly base n o) :
    NodeOnly base m o := fun cell away => (b cell away).trans (a cell away)

theorem NodeOnly.bids {base m n} (same : NodeOnly base m n) (sep : Separated base) :
    BidsSame base m n :=
  fun i s hs => same _ (fun j t ht => (sep.nodeBid j i t s ht hs).symm)

theorem node_at {base m id field value} (bound : field.slot < 3) :
    NodeOnly base m (writeNode base m id field value) :=
  fun _ away => writeField_elsewhere _ _ _ _ _ (away id _ bound)

theorem link_at (side : Side) {base m id value} :
    NodeOnly base m (writeLink side base m id value) := by
  cases side <;> exact node_at (by decide)

theorem refresh_at {base m n id} (run : refresh base m id = some n) :
    NodeOnly base m n := by
  simp only [refresh] at run
  split at run
  · contradiction
  · split at run
    · contradiction
    · injection run with same
      subst n
      exact (node_at (by decide)).trans (node_at (by decide))

theorem refresh_bids {base m n id} (sep : Separated base) (run : refresh base m id = some n) :
    BidsSame base m n := (refresh_at run).bids sep

theorem rotate_at (side : Side) {base m n id out}
    (run : rotate side base m id = some (out, n)) : NodeOnly base m n := by
  unfold rotate at run
  cases h : refresh base (rewire side base m id) id with
  | none => simp [h] at run
  | some mid =>
    cases h' : refresh base mid (rotationPivot side base m id) with
    | none => simp [h, h'] at run
    | some final =>
      simp [h, h'] at run
      obtain ⟨rfl, rfl⟩ := run
      have wired : NodeOnly base m (rewire side base m id) :=
        (link_at side).trans (link_at side.opposite)
      exact wired.trans ((refresh_at h).trans (refresh_at h'))

theorem balance_at {base m n id added out}
    (run : balance base m id added = some (out, n)) : NodeOnly base m n := by
  dsimp only [balance] at run
  split at run
  · split at run
    · exact rotate_at .left run
    · cases h : Storage.rotateLeft base m (child .left base m id) with
      | none => simp [h] at run
      | some pair =>
        obtain ⟨p, mid⟩ := pair
        simp [h] at run
        exact (rotate_at .right h).trans ((link_at .left).trans (rotate_at .left run))
  · split at run
    · split at run
      · cases h : Storage.rotateRight base m (child .right base m id) with
        | none => simp [h] at run
        | some pair =>
          obtain ⟨p, mid⟩ := pair
          simp [h] at run
          exact (rotate_at .left h).trans ((link_at .right).trans (rotate_at .right run))
      · exact rotate_at .right run
    · simp at run
      obtain ⟨rfl, rfl⟩ := run
      exact fun _ _ => rfl

theorem Insert.outside {base m n id added out} (run : Insert base m id added out n) :
    NodeOnly base m n := by
  induction run with
  | leaf => exact fun _ _ => rfl
  | step _ _ refreshed balanced ih =>
    exact ih.trans ((link_at _).trans ((refresh_at refreshed).trans (balance_at balanced)))

theorem Insert.bids {base m n id added out} (run : Insert base m id added out n)
    (sep : Separated base) : BidsSame base m n := run.outside.bids sep

theorem left_pivot (x : Entry) (l : Tree) (tall : l.height > 1)
    (dir : direction x l) (test : ¬ precedes x (encode l).rootEntry) :
    HasPivot .right (encode l) := by
  cases l with
  | empty => simp [Tree.height] at tall
  | node i p n u v =>
    rw [encoded_entry] at test
    simp only [rootEntry] at test
    simp only [direction, if_neg test] at dir
    cases v with
    | empty => simp only [Tree.height] at dir tall; omega
    | node => simp [encode, Stored.refresh, HasPivot]

theorem right_pivot (x : Entry) (r : Tree) (tall : r.height > 1)
    (dir : direction x r) (test : precedes x (encode r).rootEntry) :
    HasPivot .left (encode r) := by
  cases r with
  | empty => simp [Tree.height] at tall
  | node i p n u v =>
    rw [encoded_entry] at test
    simp only [rootEntry] at test
    simp only [direction, if_pos test] at dir
    cases u with
    | empty => simp only [Tree.height] at dir tall; omega
    | node => simp [encode, Stored.refresh, HasPivot]

theorem repair_run {base m cached final id added out a h w l r x}
    (sep : Separated base) (patched : Rep base m id (.node a h w (encode l) (encode r)))
    (key : entry base m added = x)
    (left : l.height > r.height + 1 → direction x l)
    (right : r.height > l.height + 1 → direction x r)
    (refreshed : refresh base m id = some cached)
    (repaired : balance base cached id added = some (out, final)) :
    Rep base final out (encode (repair x a l r)) ∧ Change base m final (.node a h w (encode l) (encode r)) := by
  obtain ⟨ready, frame1⟩ := refresh_rep sep patched refreshed
  have cmp := ((refresh_bids sep refreshed).entry added).trans key
  obtain ⟨rep, frame2⟩ := balance_rep sep ready cmp
    (by simpa only [(encoded_metadata l).2.1, (encoded_metadata r).2.1] using
      fun (hl : l.height > r.height + 1) test => left_pivot x l (by omega) (left hl) test)
    (by simpa only [(encoded_metadata l).2.1, (encoded_metadata r).2.1] using
      fun (hr : r.height > l.height + 1) test => right_pivot x r (by omega) (right hr) test)
    repaired
  exact ⟨encoded_repair x a l r ▸ rep,
    fun i hi => (frame1 i hi).trans (frame2 i (by simpa only [Stored.refresh, Owns] using hi))⟩


theorem insert_refines {base : MappingBase} (sep : Separated base) (t : Tree)
    {m final : Memory} {id added out : Id} {x : Entry}
    (rep : Rep base m id (encode t)) (balanced : t.balanced)
    (leaf : Rep base m added (encode (branch x .empty .empty)))
    (fresh : ¬ Owns (encode t) added)
    (run : Insert base m id added out final) :
    Rep base final out (encode (insert x t)) ∧
    ∀ i, i ≠ added → ¬ Owns (encode t) i → Same base m final i := by
  induction t generalizing m final id out with
  | empty =>
    cases rep
    cases run with
    | leaf => exact ⟨leaf, fun i _ _ => Same.refl _ _ i⟩
    | step nz => exact (nz rfl).elim
  | node k p v l r il ir =>
    obtain ⟨bl, br, lr, rl⟩ := balanced
    cases rep with
    | @node _ _ _ _ li ri _ _ nz head left right offL offR apart =>
      have addedNz : added ≠ 0 := by cases leaf; assumption
      have key := leaf.root addedNz
      change entry base m added = x at key
      have notId : id ≠ added := by
        intro eq
        exact fresh (.inl (head.id_eq.mpr eq.symm))
      have freshL : ¬ Owns (encode l) added := fun h => fresh (.inr (.inl h))
      have freshR : ¬ Owns (encode r) added := fun h => fresh (.inr (.inr h))
      have compare : beforeBid base m added id ↔ precedes x (k, p, v) := by
        unfold beforeBid
        rw [key, head.1]
      cases run with
      | leaf => exact (nz rfl).elim
      | @step _ _ next childMem cached _ _ _ descent refreshed repaired =>
        have cmpLinkL := head.2.2.2.1
        have cmpLinkR := head.2.2.2.2
        simp only [insert]
        by_cases test : precedes x (k, p, v)
        · simp only [if_pos test, if_pos (compare.mpr test), cmpLinkL] at descent refreshed ⊢
          have ⟨newLeft, changes⟩ := il left bl leaf freshL descent
          have head' := head.transport (changes id notId offL)
          have right' := right.transport (fun i hi => changes i
            (by rcases hi with rfl | hr; exact Ne.symm addedNz; exact fun eq => freshR (eq ▸ hr))
            (by rcases hi with rfl | hr; exact left.zero_not_owned; exact fun hl => apart i hl hr))
          have owns i : Owns (encode (insert x l)) i ↔ i = added ∨ Owns (encode l) i := by
            rw [← encoded_insert, owns_insert, ← congrArg Prod.fst key]
            exact or_congr ⟨BitVec.eq_of_toNat_eq, congrArg BitVec.toNat⟩ Iff.rfl
          have patched := patch .left sep nz head' newLeft right'
            (by rw [owns]; exact not_or.mpr ⟨notId, offL⟩) offR
            (fun i hi => (owns i).mp hi |>.elim
              (fun eq => eq ▸ freshR) (apart i))
          have key' := (((descent.bids sep).trans
            ((link_at .left (id := id) (value := next) (m := childMem)).bids sep)).entry added).trans key
          have ⟨_, lo, _, dir⟩ := insert_growth x l bl
          have ⟨finalRep, frame⟩ := repair_run sep patched key'
            (fun h => dir (by omega)) (fun h => False.elim (by omega)) refreshed repaired
          refine ⟨finalRep, ?_⟩
          intro i notAdded outside
          simp only [encode, Stored.refresh, Owns, head.id_eq, not_or] at outside
          exact (changes i notAdded outside.2.1).trans
            ((link_frame .left sep outside.1).trans
              (frame i (by simp only [Owns, head.id_eq, owns, not_or]; grind)))
        · simp only [if_neg test, if_neg (mt compare.mp test), cmpLinkR] at descent refreshed ⊢
          have ⟨newRight, changes⟩ := ir right br leaf freshR descent
          have head' := head.transport (changes id notId offR)
          have left' := left.transport (fun i hi => changes i
            (by rcases hi with rfl | hl; exact Ne.symm addedNz; exact fun eq => freshL (eq ▸ hl))
            (by rcases hi with rfl | hl; exact right.zero_not_owned; exact apart i hl))
          have owns i : Owns (encode (insert x r)) i ↔ i = added ∨ Owns (encode r) i := by
            rw [← encoded_insert, owns_insert, ← congrArg Prod.fst key]
            exact or_congr ⟨BitVec.eq_of_toNat_eq, congrArg BitVec.toNat⟩ Iff.rfl
          have patched := patch .right sep nz head' left' newRight offL
            (by rw [owns]; exact not_or.mpr ⟨notId, offR⟩)
            (fun i hi => fun hj => ((owns i).mp hj).elim (fun eq => freshL (eq ▸ hi)) (apart i hi))
          have key' := (((descent.bids sep).trans
            ((link_at .right (id := id) (value := next) (m := childMem)).bids sep)).entry added).trans key
          have ⟨_, lo, _, dir⟩ := insert_growth x r br
          have ⟨finalRep, frame⟩ := repair_run sep patched key'
            (fun h => False.elim (by omega)) (fun h => dir (by omega)) refreshed repaired
          refine ⟨finalRep, ?_⟩
          intro i notAdded outside
          simp only [encode, Stored.refresh, Owns, head.id_eq, not_or] at outside
          exact (changes i notAdded outside.2.2).trans
            ((link_frame .right sep outside.1).trans
              (frame i (by simp only [Owns, head.id_eq, owns, not_or]; grind)))

end Inv51.Insertion
