"""Check the pinned Solidity closure and generate the two Lean time constants."""

import hashlib
import json
import re
import subprocess
import sys
from pathlib import Path

PACKAGE = Path(__file__).resolve().parent
REPO = PACKAGE.parents[3]
BASELINE = "86a319552b"
ROOTS = {
    "statoblast/SecurityPoolForkCoordinator.sol": "SecurityPoolForkCoordinator",
    "statoblast/SecurityPool.sol": "SecurityPool",
    "statoblast/QuestionForker.sol": "QuestionForker",
    "statoblast/EscalationGame.sol": "EscalationGame",
    "statoblast/EscalationGameDepositDelegate.sol": "EscalationGameDepositDelegate",
    "test/statoblast/EscalationGameSecurityPoolClockHarness.sol": "EscalationGameSecurityPoolClockHarness",
}
FIXTURES = [
    "solidity/ts/tests/statoblast/escalationSecurityPoolClock.test.ts",
    "solidity/ts/tests/statoblast/securityPoolContinuationFinality.test.ts",
    "solidity/ts/tests/statoblast/delayedForkCarry.test.ts",
    "solidity/ts/tests/statoblast/fixedOutcomeEncoding.test.ts",
]


def run(*args, **kwargs):
    return subprocess.run(args, cwd=REPO, check=True, capture_output=True, **kwargs).stdout


def baseline_hash(path):
    baseline = run("git", "show", f"{BASELINE}:{path}")
    if (REPO / path).read_bytes() != baseline:
        raise ValueError(f"{path} differs from {BASELINE}")
    return hashlib.sha256(baseline).hexdigest()


def compile_solidity(solc):
    contracts = REPO / "solidity/contracts"
    version = run(solc, "--version").decode()
    if "Version: 0.8.35+commit.47b9dedd." not in version:
        raise ValueError(f"Unexpected solc version: {version}")
    sources = {name: {"content": (contracts / name).read_text()} for name in ROOTS}
    # The repository's main profile makes this exact pragma substitution;
    # upstream OpenOracle has a separate compiler profile.
    for path in sorted((contracts / "statoblast/openOracle").rglob("*.sol")):
        content = path.read_text()
        if "pragma solidity 0.8.28;" in content:
            sources[path.relative_to(contracts).as_posix()] = {
                "content": content.replace("pragma solidity 0.8.28;", "pragma solidity 0.8.35;", 1)
            }
    request = {
        "language": "Solidity",
        "sources": sources,
        "settings": {
            "remappings": ["@openzeppelin/contracts/=statoblast/openOracle/openzeppelin/contracts/"],
            "viaIR": True,
            "evmVersion": "osaka",
            "optimizer": {"enabled": True, "runs": 0},
            "metadata": {"appendCBOR": False, "bytecodeHash": "none"},
            "outputSelection": {
                "*": {"": ["ast"]},
                **{path: {contract: ["evm.deployedBytecode.object", "storageLayout"]}
                   for path, contract in ROOTS.items()},
            },
        },
    }
    output = json.loads(run(solc, "--standard-json", "--base-path", str(contracts),
                            input=json.dumps(request).encode()))
    errors = [item["formattedMessage"] for item in output.get("errors", [])
              if item["severity"] == "error"]
    if errors:
        raise ValueError("\n".join(errors))
    return contracts, output


def time_constants(contracts, output):
    names = {"FORK_RESPONSE_DELAY": ("responseDelay", "days", 86400),
             "ESCALATION_TIME_LENGTH": ("curveLength", "weeks", 604800)}
    source = (contracts / "Constants.sol").read_bytes()
    constants = next(node for node in output["sources"]["Constants.sol"]["ast"]["nodes"]
                     if node["nodeType"] == "ContractDefinition" and node["name"] == "Constants")
    lean = ["namespace Inv15Current"]
    for node in constants["nodes"]:
        if node.get("name") not in names:
            continue
        name, unit, multiplier = names.pop(node["name"])
        offset, length, _ = map(int, node["value"]["src"].split(":"))
        match = re.fullmatch(rb"(\d+) " + unit.encode(), source[offset:offset + length])
        if match is None:
            raise ValueError(f"Unexpected Solidity literal for {name}")
        lean.append(f"def {name} : Nat := {int(match[1]) * multiplier}")
    if names:
        raise ValueError(f"Missing Solidity constants: {list(names)}")
    return "\n".join([*lean, "end Inv15Current", ""])


def check_layout(output):
    coordinator = output["contracts"]["statoblast/SecurityPoolForkCoordinator.sol"]["SecurityPoolForkCoordinator"]["storageLayout"]
    clocks = next(item for item in coordinator["storage"] if item["label"] == "clocks")
    members = coordinator["types"][coordinator["types"][clocks["type"]]["value"]]["members"]
    if [(item["label"], item["slot"], item["offset"], coordinator["types"][item["type"]]["label"]) for item in members] != [
        ("securityPoolTimeAnchor", "0", 0, "uint48"), ("wallAnchor", "0", 6, "uint48"),
        ("registered", "0", 12, "bool"), ("ready", "0", 13, "bool"),
    ] or clocks["slot"] != "1":
        raise ValueError("Unexpected packed clock layout")
    for path in ["statoblast/EscalationGame.sol", "statoblast/EscalationGameDepositDelegate.sol"]:
        layout = output["contracts"][path][ROOTS[path]]["storageLayout"]
        slots = {item["label"]: (item["slot"], item["offset"], layout["types"][item["type"]]["label"])
                 for item in layout["storage"]}
        if (slots["forkElapsedAtStart"], slots["forkResumedAt"]) != (("6", 0, "int256"), ("7", 0, "uint256")):
            raise ValueError(f"Unexpected continuation storage layout in {path}")


def main(solc, destination):
    contracts, output = compile_solidity(solc)
    check_layout(output)
    sources = sorted(f"solidity/contracts/{name}" for name in output["sources"])
    manifest = {path: baseline_hash(path) for path in [*sources, *FIXTURES]}
    expected = json.loads((PACKAGE / "sources.json").read_text())
    if manifest != expected:
        raise ValueError("Solidity closure or fixture hashes differ from sources.json")
    Path(destination).write_text(time_constants(contracts, output))
    print(f"solc checked {len(sources)} current sources and {len(ROOTS)} code-generation roots, "
          f"plus baseline identity for {len(FIXTURES)} test fixtures")


if __name__ == "__main__":
    main(*sys.argv[1:])
