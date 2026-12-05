"""Check the audited source snapshot and bind the auction partition to Lean."""

from pathlib import Path
import re
import subprocess
import sys

BASE = "45888efcf74ef4480575b462fec18680d2995248"
STATOBLAST = "solidity/contracts/statoblast/"
ENGINE = STATOBLAST + "SecurityPoolUniformPriceRepairAuction.sol"
AUDITED = (
    "docs/reference/invariants.html",
    ENGINE,
    STATOBLAST + "SecurityPoolRepairAuction.sol",
    STATOBLAST + "SecurityPoolForkCoordinator.sol",
    STATOBLAST + "SecurityPoolCapitalLedger.sol",
    STATOBLAST + "SecurityPoolCapitalState.sol",
    STATOBLAST + "SecurityPoolCapitalRepairAuctionDelegate.sol",
    STATOBLAST + "SecurityPoolCommitmentIndex.sol",
    STATOBLAST + "SecurityPoolCommitmentTree.sol",
    STATOBLAST + "openOracle/openzeppelin/contracts/utils/math/Math.sol",
)

repo = Path(sys.argv[1])
for path in AUDITED:
    pinned = subprocess.check_output(["git", "show", f"{BASE}:{path}"], cwd=repo)
    if (repo / path).read_bytes() != pinned:
        raise SystemExit(f"Audited source differs from {BASE}: {path}")

engine = (repo / ENGINE).read_text()
match = re.search(r"function _partition\([^{}]+\{([^{}]+)\}", engine)
expected = """
leftBudget = Math.mulDiv(budget, left, total);
uint256 throughOwn = Math.mulDiv(budget, left + own, total);
ownBudget = throughOwn - leftBudget;
rightBudget = budget - throughOwn;
"""
if match is None or match[1].split() != expected.split():
    raise SystemExit("Unsupported _partition body")

print("""import Std.Tactic

namespace Inv61

def partition (budget left own total : Nat) : Nat × Nat × Nat :=
  let leftBudget := budget * left / total
  let throughOwn := budget * (left + own) / total
  (leftBudget, throughOwn - leftBudget, budget - throughOwn)

end Inv61
""")
