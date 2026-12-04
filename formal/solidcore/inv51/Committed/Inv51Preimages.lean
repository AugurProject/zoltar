import Inv51InsertionSubmit

namespace Inv51.Committed
open Storage Insertion

/-- Big-endian serialization of these 512 bits is the two Solidity words
    in key-then-slot order, 32 bytes each. -/
def preimage (id : Id) (slot : Word) : BitVec 512 :=
  (id.zeroExtend 256) ++ slot

theorem preimage_eq_iff {i j : Id} {p q : Word} :
    preimage i p = preimage j q ↔ i = j ∧ p = q := by
  constructor
  · intro eq
    have key := congrArg (fun x : BitVec 512 => x.extractLsb' 256 256) eq
    have slot := congrArg (fun x : BitVec 512 => x.extractLsb' 0 256) eq
    simp only [preimage, BitVec.extractLsb'_append_eq_left] at key
    simp only [preimage, BitVec.extractLsb'_append_eq_right] at slot
    have keys := congrArg BitVec.toNat key
    have iFit : i.toNat < 2^256 := by have := i.isLt; omega
    have jFit : j.toNat < 2^256 := by have := j.isLt; omega
    exact ⟨BitVec.eq_of_toNat_eq (by simpa [Nat.mod_eq_of_lt iFit, Nat.mod_eq_of_lt jFit] using keys), slot⟩
  · rintro ⟨rfl, rfl⟩
    rfl

theorem nodes_bids_distinct (i j : Id) :
    preimage i (BitVec.ofNat 256 nodesSlot) ≠ preimage j (BitVec.ofNat 256 bidsSlot) := by
  intro eq
  exact (by decide : BitVec.ofNat 256 nodesSlot ≠ BitVec.ofNat 256 bidsSlot)
    (preimage_eq_iff.mp eq).2

/-- Solidity mapping base: the digest of the padded key followed by the slot. -/
def mappingBase (digest : BitVec 512 → Word) : MappingBase :=
  fun key slot => digest (key ++ slot)

/-- Word `offset` of the struct whose base digest input is `input`. -/
def derivedWord (digest : BitVec 512 → Word) (input : BitVec 512) (offset : Nat) : Word :=
  digest input + BitVec.ofNat 256 offset

/-- `input` is the digest input of a `nodes` or `bids` entry. -/
def AuctionPreimage (input : BitVec 512) : Prop :=
  ∃ id : Id, input = preimage id (BitVec.ofNat 256 nodesSlot) ∨
    input = preimage id (BitVec.ofNat 256 bidsSlot)

/-- Explicit address assumptions on the two mapping domains after modular slot
    addition. Distinct inputs alone cannot justify any of these fields. -/
structure AddressAssumptions (digest : BitVec 512 → Word) : Prop where
  /-- Words of distinct auction entries never coincide. -/
  disjoint : ∀ a b, AuctionPreimage a → AuctionPreimage b → a ≠ b →
    ∀ s t, s < 3 → t < 3 → derivedWord digest a s ≠ derivedWord digest b t
  /-- The counter slot is not an auction entry word. -/
  count : ∀ a, AuctionPreimage a → ∀ s, s < 3 → countCell ≠ derivedWord digest a s
  /-- The root slot is not an auction entry word. -/
  root : ∀ a, AuctionPreimage a → ∀ s, s < 3 → rootCell ≠ derivedWord digest a s

private theorem slot_distinct {d : Word} {s t : Nat} (hs : s < 3) (ht : t < 3)
    (ne : s ≠ t) : d + BitVec.ofNat 256 s ≠ d + BitVec.ofNat 256 t := by
  intro eq
  have offset := congrArg (fun x : Word => x - d) eq
  change d + BitVec.ofNat 256 s - d = d + BitVec.ofNat 256 t - d at offset
  simp only [BitVec.add_comm d, BitVec.add_sub_cancel] at offset
  have same := congrArg BitVec.toNat offset
  simp only [BitVec.toNat_ofNat] at same
  omega

theorem separation_of_addresses (h : AddressAssumptions digest) : Separation (mappingBase digest) := by
  have nodeInput (i : Id) : AuctionPreimage (preimage i (BitVec.ofNat 256 nodesSlot)) :=
    ⟨i, .inl rfl⟩
  have bidInput (i : Id) : AuctionPreimage (preimage i (BitVec.ofNat 256 bidsSlot)) :=
    ⟨i, .inr rfl⟩
  have within (p : Word) (domain : ∀ i, AuctionPreimage (preimage i p))
      (i j : Id) (s t : Nat) (hs : s < 3) (ht : t < 3) (diff : i ≠ j ∨ s ≠ t) :
      derivedWord digest (preimage i p) s ≠ derivedWord digest (preimage j p) t := by
    by_cases ids : i = j
    · subst j
      exact slot_distinct hs ht (diff.resolve_left (fun bad => bad rfl))
    · exact h.disjoint _ _ (domain i) (domain j) (fun eq => ids (preimage_eq_iff.mp eq).1) s t hs ht
  exact {
    nodes := within _ nodeInput
    nodeBid := fun i j s t hs ht =>
      h.disjoint _ _ (nodeInput i) (bidInput j) (nodes_bids_distinct i j) s t hs ht
    bids := within _ bidInput
    countNodes := fun i s hs => h.count _ (nodeInput i) s hs
    rootNodes := fun i s hs => h.root _ (nodeInput i) s hs
    countBids := fun i s hs => h.count _ (bidInput i) s hs
    rootBids := fun i s hs => h.root _ (bidInput i) s hs
  }

end Inv51.Committed
