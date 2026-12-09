"""Check the pinned Solidity closure and generate the two Lean time constants."""

import hashlib
import json
import re
import subprocess
import sys
from pathlib import Path

PACKAGE = Path(__file__).resolve().parent
REPO = PACKAGE.parents[3]
sys.path.insert(0, str(PACKAGE.parents[1] / "shared"))
from main_sources import main_compiler_sources  # noqa: E402

BASELINE = "4e35331bccf864d51559617cd82986ab517b20bc"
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
    # Main-bytecode evidence cited in CLAUSES.md for statements refuted on main.
    "solidity/ts/tests/statoblast/nestedChildFork.test.ts",
    "solidity/ts/tests/statoblast/forkCoverageBranchPaths.test.ts",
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
    if "Version: 0.8.39+commit.ce47f2c8." not in version:
        raise ValueError(f"Unexpected solc version: {version}")
    # The main compiler profile (solidity/ts/compile.ts) compiles OpenOracle's exact
    # 0.8.28 pragma and the imported WETH9 and Multicall3 0.8.35 pragmas as 0.8.39.
    # The roots are given here and solc reads their other imports from disk, so the
    # rewritten OpenOracle files are supplied explicitly. WETH9 and Multicall3 are not
    # in this closure; an import of either would fail on its unrewritten pragma.
    profile = main_compiler_sources(REPO / "solidity")
    sources = {name: {"content": profile["contracts/" + name]} for name in ROOTS}
    for key, content in profile.items():
        if key.startswith("contracts/statoblast/openOracle/") and content != (REPO / "solidity" / key).read_text():
            sources[key.removeprefix("contracts/")] = {"content": content}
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


# Statements of the projected bodies, in order. Each entry lists the complete
# top-level statement sequence (comments removed, whitespace normalized).
BODIES = {
    ("statoblast/SecurityPoolForkCoordinator.sol", "SecurityPoolForkCoordinator", "securityPoolTime"): [
        "uint256 wall = zoltar().getForkTime(universeId)",
        "return _forkAwareTimeAt(universeId, wall == 0 ? block.timestamp : Math.min(wall, block.timestamp))",
    ],
    ("statoblast/SecurityPoolForkCoordinator.sol", "SecurityPoolForkCoordinator", "_forkAwareTimeAt"): [
        "UniverseClock memory clock = clocks[universeId]",
        "if (clock.ready && universeId != originUniverseId()) wall = Math.max(wall, clock.wallAnchor)",
        "return _securityPoolTimeAt(universeId, wall)",
    ],
    ("statoblast/SecurityPoolForkCoordinator.sol", "SecurityPoolForkCoordinator", "_securityPoolTimeAt"): [
        "UniverseClock memory clock = clocks[universeId]",
        "require(clock.registered, 'Unknown security pool universe')",
        "uint256 wallAnchor = _effectiveWallAnchor(universeId, clock)",
        "uint256 securityPoolTimestamp = clock.securityPoolTimeAnchor + ((clock.ready || universeId == originUniverseId()) && wall > wallAnchor ? wall - wallAnchor : 0)",
        "require(securityPoolTimestamp <= type(uint48).max, 'Security pool clock exhausted')",
        "return uint48(securityPoolTimestamp)",
    ],
    ("statoblast/SecurityPoolForkCoordinator.sol", "SecurityPoolForkCoordinator", "_effectiveWallAnchor"): [
        "return clock.ready && universeId != originUniverseId() ? uint256(clock.wallAnchor) - 1 : clock.wallAnchor",
    ],
    ("statoblast/SecurityPoolForkCoordinator.sol", "SecurityPoolForkCoordinator", "forkSecurityPoolTime"): [
        "uint256 forkTime = zoltar().getForkTime(universeId)",
        "require(forkTime != 0, 'Universe has not forked')",
        "return _forkAwareTimeAt(universeId, forkTime)",
    ],
    ("statoblast/SecurityPoolForkCoordinator.sol", "SecurityPoolForkCoordinator", "securityPoolTimeForNative"): [
        "return _securityPoolTimeAt(universeId, timestamp)",
    ],
    ("statoblast/SecurityPoolForkCoordinator.sol", "SecurityPoolForkCoordinator", "nativeTimeForSecurityPoolTime"): [
        "UniverseClock memory clock = clocks[universeId]",
        "require(clock.registered && timestamp >= clock.securityPoolTimeAnchor, 'Security pool time precedes universe')",
        "uint256 wall = _effectiveWallAnchor(universeId, clock) + timestamp - clock.securityPoolTimeAnchor",
        "require(wall <= type(uint48).max, 'Native clock exhausted')",
        "return uint48(wall)",
    ],
    ("statoblast/SecurityPoolForkCoordinator.sol", "SecurityPoolForkCoordinator", "activateOrigin"): [
        "require(msg.sender == address(securityPool()), 'Origin activation unavailable')",
        "UniverseClock storage clock = clocks[originUniverseId()]",
        "clock.registered = true",
        "clock.ready = true",
    ],
}
# Statements that must occur, in this order, among a body's top-level statements.
SLICES = {
    ("statoblast/SecurityPoolForkCoordinator.sol", "SecurityPoolForkCoordinator", "_prepare"): [
        "uint256 anchor = _recapitalizationDeadline(parent)",
        "require(anchor <= type(uint48).max, 'Fork clock exhausted')",
        "clocks[child] = UniverseClock({securityPoolTimeAnchor: _forkAwareTimeAt(parent, zoltar().getForkTime(parent)), wallAnchor: uint48(anchor), registered: true, ready: false})",
    ],
    ("statoblast/SecurityPoolForkCoordinator.sol", "SecurityPoolForkCoordinator", "_finalize"): [
        "if (clocks[child].ready) return",
        "clocks[child].wallAnchor = CheckedCast.toUint48(block.timestamp)",
        "clocks[child].ready = true",
    ],
    ("statoblast/EscalationGameDepositDelegate.sol", "EscalationGameDepositDelegate", "resumeFromFork"): [
        "require(forkResumedAt == 0, 'Fork resumed')",
        "uint48 securityPoolTimeAnchor = clock.securityPoolTimeForNative(universeId, 0)",
        "forkResumedAt = clock.nativeTimeForSecurityPoolTime(universeId, securityPoolTimeAnchor)",
        "require(block.timestamp >= forkResumedAt, 'Security pool response period has not started')",
    ],
    ("statoblast/EscalationGameCalculations.sol", "EscalationGameCalculations", "totalCostAttoRep"): [
        "uint256 timestamp = block.timestamp",
        "if (_getUniverseForkTime() != 0) { ISecurityPoolForkCoordinator clock = ISecurityPool(EscalationGameRepCustody.securityPool(address(questionLedger))).forkController(); uint248 universe = questionLedger.universeId(); timestamp = clock.nativeTimeForSecurityPoolTime(universe, clock.securityPoolTime(universe)); }",
        "int256 elapsed",
        "if (forkContinuation) { elapsed = forkElapsedAtStart; if (forkResumedAt != 0 && timestamp > forkResumedAt) elapsed += int256(timestamp - forkResumedAt); } else elapsed = int256(timestamp) - int256(activationTime)",
        "if (elapsed <= 0) return 0",
        "if (elapsed >= int256(ESCALATION_TIME_LENGTH)) return nonDecisionThresholdAttoRep",
    ],
    ("statoblast/EscalationGameCalculations.sol", "EscalationGameCalculations", "getFinalQuestionResolution"): [
        "uint256 endDate = getEscalationGameEndDate()",
        "if (block.timestamp <= endDate) return BinaryOutcomes.BinaryOutcome.None",
        "if (_getUniverseForkTime() != 0 && !_isFinalOnSecurityPoolClock(endDate)) return BinaryOutcomes.BinaryOutcome.None",
    ],
    ("statoblast/EscalationGameCalculations.sol", "EscalationGameCalculations", "_isFinalOnSecurityPoolClock"): [
        "return clock.securityPoolTime(universe) > clock.securityPoolTimeForNative(universe, uint48(endDate))",
    ],
    ("statoblast/EscalationGameCalculations.sol", "EscalationGameCalculations", "_fixedQuestionEndDate"): [
        "return clock.nativeTimeForSecurityPoolTime(universe, finalAfter)",
    ],
    ("statoblast/EscalationGameCalculations.sol", "EscalationGameCalculations", "_fixedQuestionDeadline"): [
        "finalAfter = EscalationGameRepCustody.fixedQuestionFinalAfter(authority, universe, questionLedger.questionId())",
        "if (finalAfter == 0) finalAfter = clock.securityPoolTimeForNative(universe, 0)",
    ],
    ("statoblast/QuestionForker.sol", "QuestionForker", "getQuestionOutcome"): [
        "uint48 finalAfter = EscalationGameRepCustody.fixedQuestionFinalAfter(address(securityPool), pool.universeId(), pool.questionId())",
        "if (finalAfter == 0) finalAfter = securityPool.forkController().securityPoolTimeForNative(pool.universeId(), 0)",
        "return securityPool.forkController().securityPoolTime(pool.universeId()) > finalAfter ? fixedOutcome : BinaryOutcomes.BinaryOutcome.None",
    ],
    ("statoblast/QuestionForker.sol", "QuestionForker", "_initializeReporterGame"): [
        "uint48 securityPoolTimeAnchor = securityPool.forkController().securityPoolTimeForNative(child.universeId(), 0)",
        "uint256 sourceStart = sourceIsContinuation ? game.forkResumedAt() : game.activationTime()",
        "require(sourceStart != 0 && sourceStart <= type(uint48).max, 'Source reporter clock is invalid')",
        "uint256 securityPoolStartTime = securityPool.forkController().securityPoolTimeForNative(source.universeId(), uint48(sourceStart))",
        "int256 elapsed = sourceIsContinuation ? game.forkElapsedAtStart() : int256(0)",
        "elapsed += int256(uint256(securityPoolTimeAnchor)) - int256(securityPoolStartTime)",
        "if (elapsed > int256(ESCALATION_TIME_LENGTH)) elapsed = int256(ESCALATION_TIME_LENGTH)",
    ],
    ("statoblast/EscalationGameRepCustody.sol", "EscalationGameRepCustody", "_finalityInSecurityPoolTime"): [
        "return finalAfter == 0 ? 0 : ISecurityPool(authority).forkController().securityPoolTimeForNative(IQuestionLedger(payable(questionLedger)).universeId(), finalAfter)",
    ],
    ("statoblast/EscalationGameRepCustody.sol", "EscalationGameRepCustody", "normalizeFinalAfter"): [
        "return finalAfter != 0 && finalAfter < block.timestamp ? CheckedCast.toUint48(block.timestamp) : finalAfter",
    ],
}


def check_bodies(contracts, output):
    def statements(path, contract, function):
        unit = output["sources"][path]["ast"]
        owner = next(node for node in unit["nodes"]
                     if node["nodeType"] == "ContractDefinition" and node["name"] == contract)
        matches = [node for node in owner["nodes"]
                   if node["nodeType"] == "FunctionDefinition" and node["name"] == function]
        if len(matches) != 1:
            raise ValueError(f"Expected one {contract}.{function}")
        data = (contracts / path).read_bytes()
        result = []
        for statement in matches[0]["body"]["statements"]:
            offset, length, _ = map(int, statement["src"].split(":"))
            text = data[offset:offset + length].decode()
            text = re.sub(r"//[^\n]*", "", text)
            result.append(" ".join(text.split()).rstrip(";"))
        return result

    for key, expected in BODIES.items():
        if statements(*key) != expected:
            raise ValueError(f"Clock body changed: {key[1]}.{key[2]}")
    for key, expected in SLICES.items():
        found = statements(*key)
        position = 0
        for statement in expected:
            try:
                position = found.index(statement, position) + 1
            except ValueError:
                raise ValueError(f"Missing clock statement in {key[1]}.{key[2]}: {statement}") from None


def main(solc, destination):
    contracts, output = compile_solidity(solc)
    check_layout(output)
    check_bodies(contracts, output)
    sources = sorted(f"solidity/contracts/{name}" for name in output["sources"])
    manifest = {path: baseline_hash(path) for path in [*sources, *FIXTURES]}
    expected = json.loads((PACKAGE / "sources.json").read_text())
    if manifest != expected:
        raise ValueError("Solidity closure or fixture hashes differ from sources.json")
    Path(destination).write_text(time_constants(contracts, output))
    print(f"solc 0.8.39 checked {len(sources)} sources at {BASELINE[:10]}, {len(ROOTS)} code-generation roots "
          f"and {len(BODIES) + len(SLICES)} clock bodies, "
          f"plus baseline identity for {len(FIXTURES)} test fixtures")


if __name__ == "__main__":
    main(*sys.argv[1:])
