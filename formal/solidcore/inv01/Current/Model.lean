import Lean

namespace Inv01.Current

def wordMax : Nat := 115792089237316195423570985008687907853269984665640564039457584007913129639935
def bps : Nat := 10000
def scale : Nat := 1000000000000000000

def ceilDiv (n d : Nat) : Nat := n / d + if n % d = 0 then 0 else 1

def checked (n : Nat) : Option Nat := if n ≤ wordMax then some n else none

def down (x y d : Nat) : Option Nat :=
  if d = 0 then none else checked (x * y / d)

def up (x y d : Nat) : Option Nat :=
  if d = 0 then none else checked (ceilDiv (x * y) d)

-- Source projection of requiredRepOf and of the file-level inverse call chain.
def requiredRep (k p m h : Nat) : Option Nat := do
  if h < bps ∨ p = 0 then none else
    let base ← up k p scale
    let base ← up base m bps
    up base h bps

def repBackedAmountAt (b a r m divisor : Nat) : Option Nat := do
  let base ← down r b m
  down base a divisor

def maximumHealthyPriceAt (b a r k m : Nat) : Option Nat :=
  if k = 0 then some wordMax else repBackedAmountAt b a r m k

def targetBoundaryAt (b a r k m h : Nat) : Option Nat := do
  let adjusted ← down r b h
  maximumHealthyPriceAt b a adjusted k m

def targetBoundary := targetBoundaryAt bps scale

end Inv01.Current
