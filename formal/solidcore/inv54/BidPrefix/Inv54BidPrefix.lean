import Inv54Book
import Inv51Refresh

set_option autoImplicit false

namespace Inv54.BidPrefix
open Inv51 Inv51.Storage

def rootField : Field := ⟨18, 0, 96⟩
def bidMinimumField : Field := ⟨2, 0, 256⟩

def rootId (memory : Memory) : Id :=
  readField rootField (memory (BitVec.ofNat 256 rootField.slot))

def price (base : MappingBase) (memory : Memory) (id : Id) : Nat :=
  (readField bidMinimumField (memory (bidCell base id bidMinimumField.slot))).toNat

def leftId (base : MappingBase) (memory : Memory) (id : Id) : Id :=
  (decodeNode base memory id).links.left

def rightId (base : MappingBase) (memory : Memory) (id : Id) : Id :=
  (decodeNode base memory id).links.right

def rawLots (base : MappingBase) (memory : Memory) (id : Id) : Nat :=
  (decodeNode base memory id).lots.subtreeLots.toNat

/-- Checked uint256 addition on decoded unsigned operands. -/
def add256 (a b : Nat) : Option Nat :=
  if a + b < 2^256 then some (a + b) else none

/-- At the word boundary, success agrees with uint256 addition and proves
    that the result is below the modulus. -/
theorem add256_exact (a b : Word) (result : Nat)
    (success : add256 a.toNat b.toNat = some result) :
    result = (a + b).toNat ∧ result < 2^256 := by
  unfold add256 at success
  split at success
  · rename_i fits
    have exactSum := Option.some.inj success
    rw [BitVec.toNat_add, Nat.mod_eq_of_lt fits, exactSum]
    exact ⟨rfl, exactSum ▸ fits⟩
  · cases success

/-- One unit of fuel admits one loop test, including the final equality
    test. Cursor zero receives the same treatment as any other cursor. -/
def run (base : MappingBase) (memory : Memory) (target : Id) :
    Nat → Id → Nat → Option Nat
  | 0, _, _ => none
  | fuel + 1, id, lots =>
    if id = target then add256 lots (rawLots base memory (leftId base memory id))
    else if precedes (target.toNat, price base memory target, 0) (id.toNat, price base memory id, 0) then
      run base memory target fuel (leftId base memory id) lots
    else
      (add256 (rawLots base memory (leftId base memory id)) (bidWeight base memory id)).bind
        (fun extra => (add256 lots extra).bind
          (run base memory target fuel (rightId base memory id)))

/-- Local read relation for a fixed storage snapshot. The root is supplied
    by the caller of this recursive predicate. -/
def Represents (base : MappingBase) (memory : Memory) (id : Id) : Tree → Prop
  | .empty => id = 0 ∧ rawLots base memory id = 0
  | .node i p n l r =>
    id ≠ 0 ∧ id.toNat = i ∧ price base memory id = p ∧ bidWeight base memory id = n ∧
    rawLots base memory id = l.weight + n + r.weight ∧
    Represents base memory (leftId base memory id) l ∧
    Represents base memory (rightId base memory id) r

private theorem cached {base : MappingBase} {memory : Memory} {id : Id} {t : Tree}
    (h : Represents base memory id t) : rawLots base memory id = t.weight := by
  cases t with
  | empty => exact h.2
  | node _ _ _ _ _ => exact h.2.2.2.2.1

private theorem target_price {base : MappingBase} {memory : Memory} {id target : Id}
    {t : Tree} {bid : Entry} (h : Represents base memory id t)
    (member : bid ∈ t.entries) (key : target.toNat = bid.1) :
    price base memory target = bid.2.1 := by
  induction t generalizing id with
  | empty => simp [Tree.entries] at member
  | node i p n l r hl hr =>
    obtain ⟨_, hid, hp, _, _, left, right⟩ := h
    simp only [Tree.entries, List.append_assoc, List.singleton_append, List.mem_append,
      List.mem_cons] at member
    rcases member with inLeft | rfl | inRight
    · exact hl left inLeft
    · rw [BitVec.toNat_inj.mp (key.trans hid.symm)]
      exact hp
    · exact hr right inRight

/-- Successful modeled searches agree with the checked storage traversal. -/
theorem run_matches {base : MappingBase} {memory : Memory} {target : Id}
    {bid : Entry} (key : target.toNat = bid.1) (limit : price base memory target = bid.2.1)
    (t : Tree) (id : Id) (fuel lots ahead : Nat) (h : Represents base memory id t)
    (enough : t.height ≤ fuel) (bound : lots + t.weight < 2^256)
    (found : bidPrefix bid (encode t) = some ahead) :
    run base memory target fuel id lots = some (lots + ahead) := by
  induction t generalizing id fuel lots ahead with
  | empty => simp [encode, bidPrefix] at found
  | node i p n l r hl hr =>
    obtain ⟨_, hid, hp, hn, _, left, right⟩ := h
    have leftCache := cached left
    simp only [Tree.height] at enough
    simp only [Tree.weight] at bound
    cases fuel with
    | zero => omega
    | succ fuel =>
      have leftFuel : l.height ≤ fuel := by omega
      have rightFuel : r.height ≤ fuel := by omega
      simp only [encode, Stored.refresh, bidPrefix, (encoded_metadata l).2.2] at found
      simp only [run, BitVec.toNat_eq, hid, key, limit, hp, leftCache, hn]
      by_cases same : i = bid.1
      · simp only [ite_eq_left same, Option.some.injEq] at found
        rw [ite_eq_left same, ← found, add256, ite_eq_left (by omega)]
      · rw [ite_eq_right same] at found ⊢
        change (if precedes bid (i,p,n) then _ else _) = _
        by_cases earlier : precedes bid (i,p,n)
        · rw [ite_eq_left earlier] at found ⊢
          exact hl _ _ _ _ left leftFuel (by omega) found
        · rw [ite_eq_right earlier] at found ⊢
          cases result : bidPrefix bid (encode r) with
          | none => simp [result] at found
          | some count =>
            simp only [result, Option.map_some, Option.some.injEq] at found
            simp only [add256, ite_eq_left (show l.weight + n < 2^256 by omega),
              ite_eq_left (show lots + (l.weight + n) < 2^256 by omega), Option.bind_some]
            rw [hr _ _ _ _ right rightFuel (by omega) result]
            simp [← found, Nat.add_assoc]

/-- Every sufficient budget returns the mathematical prefix for an existing
    bid, starting from the production root and zero accumulator. -/
theorem represented_prefix {base : MappingBase} {memory : Memory}
    {s : Auction} (reachable : Reachable s)
    (represented : Represents base memory (rootId memory) s.root.erase)
    (bid : Entry) (member : bid ∈ s.root.erase.entries)
    (target : Id) (key : target.toNat = bid.1)
    (fuel : Nat) (enough : 137 ≤ fuel) :
    run base memory target fuel (rootId memory) 0 = some (rank bid s.root.erase.entries) := by
  obtain ⟨cap, t, root, balance, sorted, count, unique, _, weight⟩ :=
    reachable_invariant reachable
  rw [root, (encoded_metadata t).1] at represented member ⊢
  have height := maximum_height t balance (count ▸ cap)
  have bound : 0 + t.weight < 2^256 :=
    Nat.lt_of_le_of_lt (by simpa using weight) (by decide : lotLimit < 2^256)
  simpa only [Nat.zero_add] using
    run_matches key (target_price represented member key) t (rootId memory) fuel 0 _
      represented (by omega) bound (model_rank t bid member sorted unique)

/-- The empty tree's sentinel is read normally if the target is zero. -/
theorem empty_zero {base : MappingBase} {memory : Memory} (fuel : Nat)
    (represented : Represents base memory (rootId memory) .empty)
    (sentinelLeft : leftId base memory 0 = 0) :
    run base memory 0 (fuel + 1) (rootId memory) 0 = some 0 := by
  obtain ⟨root, cache⟩ := represented
  rw [root] at cache ⊢
  rw [run, ite_eq_left rfl, sentinelLeft, cache]
  rfl

end Inv54.BidPrefix

#print axioms Inv54.BidPrefix.represented_prefix
#print axioms Inv54.BidPrefix.empty_zero
#print axioms Inv54.BidPrefix.add256_exact
#print axioms Inv54.BidPrefix.run_matches
