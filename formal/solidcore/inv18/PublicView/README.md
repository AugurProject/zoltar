# INV-18 public clearing preview

At baseline `c11e5e56f5`, `Inv18.PublicView.represented_preview` proves that
the source-level model of `previewFinalization` succeeds on the represented
fresh view and returns the greatest fundable prefix. Feasibility means
that a prefix fits both demand and the raise limit and that its length
times the greater of the floor and its last lot's bid minimum fits the
inventory. The catalogue orders bids by minimum, then submission ID.
An ordinal can terminate inside a bid's interval.

The proof composes `Inv18.Clearing.represented_catalogue` with
`Inv18.OrdinalPrices.represented_lotAt_price` on the same packed snapshot.
`fundedRun_eq` connects the checked storage traversal of `_fundedLots` to
the decoded INV-54 result. The represented uint128 root cache bounds
the traversal additions, and admission history supplies positive
divisors. On the right branch, repeating the checked addition yields
the same value because both operands and the snapshot are unchanged.
The ordinal theorem supplies the marginal minimum only for positive
in-range fills. Both zero exits return the default struct with a false
`raiseLimitReached`, including when the cap is zero. Positive fills return
the maximum of the marginal minimum and floor, the fill, the two checked
products, and the cap-equality flag. Feasibility bounds the REP product.

`represented_floor_order` proves success for both admissible floors and
compares their returned fills while keeping the snapshot and cap fixed.
`finalized_readback` proves that a finalized view returns the stored struct
before any guards or helper calls, independently of cap and floor.

[`Inv18.Eligible.represented_preview_floor_order`](../Eligible/Eligible.lean#L393)
gives the greatest eligible prefix at each of two admissible floors and compares
the fills in the same conclusion. Both previews use the same represented book,
cap, opening terms and recorded refund history. The eligible sequence removes
the IDs from successful early refund steps in that history. Unsettled bids
remain eligible even if they could have obtained an early refund.

## Premises and remaining links

- `Inv54.Extension Inv54.genesis s` supplies abstract admission history.
  `Represents base memory (rootId memory) s.root.erase` supplies the packed
  root and recursively matching IDs, links, minima, lot counts and subtree
  caches, including the zero cursor and its zero cache. For a concrete
  instance, `memory` must denote its unchanged storage words and `base`
  must supply the Solidity mapping addresses for the padded key and slot.
  The theorem assumes the representation at the call snapshot. Concrete
  transaction history must establish the representation and supply the
  corresponding modeled history for the eligible theorem.
- The fresh branch requires the decoded `finalized` bit to be false,
  `closesAt != 0`, a cap at most the decoded target, a nonzero grid and an
  aligned floor. The higher floor in the comparison must also be aligned.
  Inputs and scalar reads are uint256 words. The source requires no
  timestamp comparison in this view.
- The cash product uses `targetLots * lotAttoEth < 2^256`. The current
  `startRepairAuction` guard gives the stronger uint128 bound by requiring
  a positive lot size and bounding the target by the quotient. Relating
  those setup arguments to the live storage words at the call is an
  external reachability step.
- Fuel must exceed the represented root height. This admits the final
  zero-cursor loop test as well as all node visits. Fuel is a model
  parameter, separate from concrete EVM gas.
- The checker binds the hand-modeled source semantics to the current
  source and compiler layout. A compiler or bytecode execution theorem,
  ABI encoding, precise revert data, finalized clearing provenance, and
  the state changes or transfers in `finalize` are outside the result.
  The fresh represented prefix and floor clauses have no additional
  mathematical premise.

See the [source-only INV-18 replay](../README.md#replay) to verify this proof.
