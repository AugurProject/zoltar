import { expect, test } from 'bun:test'
import { findUnreachableCode, type ScanOptions } from './find-unreachable-solidity.mts'
import { analyzeSolidity } from './unreachable-ast.mts'
import { branchCoverageFromLcov, createNameSearch, createReadSearch, lineCoverageFromLcov } from './unreachable-evidence.mts'

const { loadMainCompiler } = await import('../../solidity/ts/compile.ts')
const compiler = loadMainCompiler()
const header = '// SPDX-License-Identifier: UNLICENSED\npragma solidity ^0.8.0;\n'
const headerLines = header.split('\n').length - 1

/** Compiles the files and returns `[kind, line]` pairs, with lines counted from the first line after the header. */
function scan(files: Record<string, string>, shouldReport?: (file: string) => boolean, options: ScanOptions = {}) {
	const sources = new Map(Object.entries(files).map(([file, source]) => [file, `${header}${source}`]))
	return findUnreachableCode(analyzeSolidity(compiler, sources), { ...options, ...(shouldReport === undefined ? {} : { shouldReport }) }).map(finding => [finding.kind, finding.line - headerLines])
}

const single = (...lines: string[]) => scan({ 'Example.sol': lines.join('\n') })

test('statements after return, revert, break, continue, and always-failing checks are reported', () => {
	expect(
		single(
			'contract Example {',
			'bool public x;',
			'event E();',
			'function a() external returns (uint256) { return 1;',
			'x = true; }',
			'function b() external { revert("no");',
			'emit E(); }',
			'function c() external { for (uint256 i; i < 2; i++) { break;',
			'x = false; } }',
			'function d() external { while (x) { continue;',
			'x = false; } }',
			'function e() external { require(false, "no");',
			'x = true; }',
			'function f() external { if (x) return; else revert();',
			'x = true; }',
			'}',
		),
	).toEqual([
		['after-terminator', 5],
		['after-terminator', 7],
		['after-terminator', 9],
		['after-terminator', 11],
		['after-terminator', 13],
		['after-terminator', 15],
	])
})

test('statements after a branch that can fall through are not reported', () => {
	expect(single('contract Example {', 'bool public x;', 'function a(bool y) external returns (uint256) { if (y) return 1;', 'return 2; }', 'function b() external { for (;;) { if (x) break; }', 'x = true; }', '}')).toEqual([])
})

test('assembly, assert, unchecked, infinite loop, and try terminators are recognised', () => {
	expect(
		single(
			'contract Example {',
			'bool public x;',
			'function a() external { assembly { revert(0, 0) }',
			'x = true; }',
			'function b() external { assembly { return(0, 0) }',
			'x = true; }',
			'function c() external { assert(false);',
			'x = true; }',
			'function d() external { unchecked { revert(); }',
			'x = true; }',
			'function e() external { do { x = !x; } while (true);',
			'x = true; }',
			'function f() external { try this.a() { return; } catch { revert(); }',
			'x = true; }',
			'function g() external { while (true) { x = !x; }',
			'x = true; }',
			'}',
		),
	).toEqual([
		['after-terminator', 4],
		['after-terminator', 6],
		['after-terminator', 8],
		['after-terminator', 10],
		['after-terminator', 12],
		['after-terminator', 14],
		['after-terminator', 16],
	])
})

test('terminators that only run on some paths do not end the block', () => {
	expect(
		single(
			'contract Example {',
			'bool public x;',
			'function a() external { assembly { if 1 { revert(0, 0) } }',
			'x = true; }',
			'function b(bool y) external { do { if (y) continue; } while (y);',
			'x = true; }',
			'function c() external { do { if (x) break; } while (true);',
			'x = true; }',
			'function d() external { try this.a() { return; } catch {}',
			'x = true; }',
			'}',
		),
	).toEqual([])
})

test('calls to helpers that always revert end the block, including through wrappers', () => {
	expect(single('contract Example {', 'bool public x;', 'function fail() internal pure { revert("no"); }', 'function failWrapped() internal pure { fail(); }', 'function a() external { failWrapped();', 'x = true; }', '}')).toEqual([['after-terminator', 6]])
})

test('calls resolve to the exact overload and override', () => {
	expect(
		single(
			'abstract contract Base { function hook() internal virtual { revert(); } function run() external { hook(); emitDone(); } function emitDone() internal {} }',
			'contract Example is Base {',
			'bool public x;',
			'function hook() internal override { x = true; }',
			'function fail() internal pure { revert(); }',
			'function fail(uint256 value) internal pure returns (uint256) { return value; }',
			'function a() external { fail(1);',
			'x = true; }',
			'function b() external { fail();',
			'x = true; }',
			'}',
		),
	).toEqual([
		['constant-return', 6],
		['ignored-return-value', 6],
		['after-terminator', 10],
	])
})

test('a parameter that shares a reverting helper name is not treated as reverting', () => {
	expect(single('contract Example {', 'bool public x;', 'function fail() internal pure { revert(); }', 'function a(function() internal pure fail) internal { fail();', 'x = true; }', 'function b() external { a(fail); }', '}')).toEqual([])
})

test('branches guarded by literal constants are reported', () => {
	expect(
		single(
			'contract Example {',
			'bool public x;',
			'function a() external { if (false) {',
			'x = true; } }',
			'function b() external { if (!false) { x = true; } else {',
			'x = false; } }',
			'function c() external { while (false) {',
			'x = true; } }',
			'function d() external pure returns (uint256) { return true ? 1 :',
			'2; }',
			'function e() external view returns (bool) { return false &&',
			'x; }',
			'}',
		),
	).toEqual([
		['constant-condition', 3],
		['constant-condition', 5],
		['constant-condition', 7],
		['constant-condition', 10],
		['constant-condition', 12],
	])
})

test('functions and modifiers only reached from dead code are unused', () => {
	expect(
		single(
			'function freeUnused() pure {}',
			'function freeUsed() pure {}',
			'contract Example {',
			'modifier unused() { _; }',
			'modifier used() { _; }',
			'function deadEnd() internal { onlyFromDeadCode(); }',
			'function onlyFromDeadCode() internal {}',
			'function privateUsed() private { freeUsed(); }',
			'function a() external used { privateUsed(); }',
			'function publicEntry() public {}',
			'}',
		),
	).toEqual([
		['unused-function', 1],
		['unused-modifier', 4],
		['unused-function', 6],
		['unused-function', 7],
	])
})

test('a same-named function elsewhere does not keep a function alive', () => {
	expect(single('library Used { function f() internal {} }', 'library AlsoUsed { function f() internal {} function g() internal {} }', 'contract Example { function a() external { Used.f(); AlsoUsed.g(); } }')).toEqual([['unused-function', 2]])
})

test('overrides of live virtual functions are live, overridden bodies never reached are not', () => {
	expect(
		single(
			'abstract contract Base {',
			'function hook() internal virtual {}',
			'function shadowed() internal virtual {}',
			'function run() external { hook(); }',
			'}',
			'contract Example is Base {',
			'function hook() internal override {}',
			'function shadowed() internal override {}',
			'function b() external { shadowed(); }',
			'}',
		),
	).toEqual([['unused-function', 3]])
})

test('events that are never emitted and errors that are never raised are reported', () => {
	expect(single('contract Example {', 'event Emitted();', 'event Silent();', 'event RawLogged(uint256 value);', 'error Raised();', 'error Unraised();', 'bytes32 private constant TOPIC = keccak256("RawLogged(uint256)");', 'function a() external { emit Emitted(); if (TOPIC == 0) revert Raised(); }', '}')).toEqual([
		['unused-event', 3],
		['unused-error', 6],
	])
})

test('an interface event is used only when that declaration is emitted', () => {
	expect(single('interface IToken { event Transfer(uint256 amount); }', 'contract Token { event Transfer(uint256 amount); function a() external { emit Transfer(1); } }')).toEqual([['unused-contract', 1]])
	expect(single('interface IEvents { event Transfer(uint256 amount); }', 'contract Token is IEvents {', 'event Other();', 'function a() external { emit Transfer(1); } }')).toEqual([['unused-event', 3]])
})

test('structs, enums, and value types are used through type names and qualified paths', () => {
	expect(
		single(
			'library Types { struct Qualified { uint256 v; } }',
			'struct Unused { uint256 v; }',
			'enum UsedEnum { A }',
			'enum UnusedEnum { A }',
			'type UsedValue is uint256;',
			'type UnusedValue is uint256;',
			'contract Example { function a(Types.Qualified memory q) external pure returns (UsedValue) { if (UsedEnum.A == UsedEnum.A) return UsedValue.wrap(q.v); return UsedValue.wrap(0); } }',
		),
	).toEqual([
		['unused-type', 2],
		['unused-type', 4],
		['unused-type', 6],
	])
})

test('interfaces, libraries, and abstract contracts need a live user; their members are not reported separately', () => {
	expect(
		single(
			'interface IUnused { function f() external; }',
			'interface ICast { function f() external; }',
			'interface IBase { function f() external; }',
			'library Unused { function f() internal {} }',
			'library Used { function f() internal {} }',
			'abstract contract Lonely { function g() internal {} }',
			'interface IOnlyDead { function f() external; }',
			'contract Deployed is IBase { function f() external { ICast(address(this)).f(); Used.f(); } function dead() internal { IOnlyDead(address(this)).f(); } }',
		),
	).toEqual([
		['unused-contract', 1],
		['unused-contract', 4],
		['unused-contract', 6],
		['unused-contract', 7],
		['unused-function', 8],
	])
})

test('unused internal and private state variables and file constants are reported, public ones are not', () => {
	expect(
		single(
			'uint256 constant USED_FREE = 1;',
			'uint256 constant UNUSED_FREE = 2;',
			'contract Example {',
			'uint256 private unusedPrivate;',
			'uint256 internal immutable unusedImmutable = 1;',
			'uint256 public publicGetter;',
			'uint256 private used;',
			'function a() external view returns (uint256) { return used + USED_FREE; }',
			'}',
		),
	).toEqual([
		['unused-variable', 2],
		['unused-variable', 4],
		['unused-variable', 5],
		// Nothing assigns these, so every read returns zero.
		['never-assigned-variable', 6],
		['never-assigned-variable', 7],
	])
})

test('importing a name does not use it, and unreported files still make code live', () => {
	const library = 'library L { function f() internal {} }'
	expect(scan({ 'L.sol': library, 'C.sol': 'import { L } from "L.sol";\ncontract C {}' })).toEqual([
		['unused-import', 1],
		['unused-contract', 1],
	])
	expect(scan({ 'L.sol': library, 'C.sol': 'import { L } from "L.sol";\ncontract C { function a() external { L.f(); } }' }, file => file === 'L.sol')).toEqual([])
})

test('only a canonical event signature string keeps an event alive', () => {
	expect(
		single(
			'contract Example {',
			'event Permit(address owner, address spender, uint256 value);',
			'event Logged(uint256 value);',
			"bytes32 private constant PERMIT_TYPEHASH = keccak256('Permit(address owner,address spender,uint256 value)');",
			"bytes32 private constant LOGGED_TOPIC = keccak256('Logged(uint256)');",
			'function a() external pure returns (bytes32) { return PERMIT_TYPEHASH ^ LOGGED_TOPIC; }',
			'}',
		),
	).toEqual([['unused-event', 2]])
})

test('a helper never returns when every path reverts or ends the call in assembly, unless a modifier can skip it', () => {
	expect(
		single(
			'contract Example {',
			'bool public x;',
			'modifier maybeSkip() { if (x) return; _; }',
			'function halts() internal view { bool c = x; assembly { if c { return(0, 0) } revert(0, 0) } }',
			'function maybeReverts() internal view { bool c = x; assembly { if c { revert(0, 0) } } }',
			'function stops() internal pure { assembly { stop() } }',
			'function skipped() internal maybeSkip { revert(); }',
			'function a() external { halts();',
			'x = true; }',
			'function b() external { maybeReverts(); x = true; }',
			'function c() external { stops();',
			'x = true; }',
			'function d() external { skipped(); x = true; }',
			'}',
		),
	).toEqual([
		['after-terminator', 9],
		['after-terminator', 12],
	])
})

test('named boolean constants fold like literals', () => {
	expect(
		single(
			'library Config { bool internal constant ENABLED = !DISABLED; bool internal constant DISABLED = true; }',
			'bool constant DEBUG = false;',
			'contract Example {',
			'bool public x;',
			'bool private constant STRICT = true;',
			'function a() external { if (DEBUG) {',
			'x = true; } }',
			'function b() external { if (Config.ENABLED) {',
			'x = true; } }',
			'function c() external { require(!STRICT, "off");',
			'x = true; }',
			'}',
		),
	).toEqual([
		['constant-condition', 6],
		['constant-condition', 8],
		['after-terminator', 11],
	])
})

// External functions implemented by a live contract are entry points; an internal signature nothing calls is dead with its override.
test('interface and abstract signatures must be called or implemented by live code', () => {
	expect(
		single(
			'interface IToken {',
			'function called() external;',
			'function implemented() external;',
			'function neither() external;',
			'}',
			'abstract contract Base { function hook() internal virtual; function unimplemented() internal virtual; function run() external { hook(); } }',
			'contract Token is IToken, Base {',
			'function called() external {}',
			'function implemented() external {}',
			'function neither() external {}',
			'function hook() internal override {}',
			'function unimplemented() internal override {}',
			'function use() external { IToken(address(this)).called(); }',
			'}',
		),
	).toEqual([
		['unused-function', 6],
		['unused-function', 12],
	])
	expect(single('interface IRemote {', 'function called() external;', 'function neverCalled() external;', '}', 'contract Caller { function a(IRemote remote) external { remote.called(); } }')).toEqual([['unused-function', 3]])
})

test('contracts outside deployable files do not keep code alive', () => {
	const files = { 'L.sol': 'library L { function onlyForTests() internal {} function used() internal {} }', 'Prod.sol': 'import "L.sol";\ncontract Prod { function a() external { L.used(); } }', 'test/Harness.sol': 'import "L.sol";\ncontract Harness { function a() external { L.onlyForTests(); } }' }
	expect(scan(files)).toEqual([])
	const sources = new Map(Object.entries(files).map(([file, source]) => [file, `${header}${source}`]))
	const production = findUnreachableCode(analyzeSolidity(compiler, sources), { shouldReport: file => !file.startsWith('test/'), isDeployable: file => !file.startsWith('test/') })
	expect(production.map(finding => [finding.file, finding.kind, finding.line - headerLines])).toEqual([['L.sol', 'unused-function', 1]])
})

test('unused public library functions are reported even when the library is used', () => {
	expect(single('library L { function used() internal {} function unusedPublic() public {} }', 'contract Example { function a() external { L.used(); } }')).toEqual([['unused-function', 1]])
})

test('a halt inside an external call or delegatecall returns to the caller, but a revert still propagates', () => {
	expect(
		single(
			'library L { function halts() public pure { assembly { return(0, 0) } } }',
			'contract Example {',
			'bool public x;',
			'function h() public pure { assembly { stop() } }',
			'function r() public pure { revert(); }',
			'function haltsOrReverts(bool y) public pure { if (y) revert(); assembly { stop() } }',
			'function a() external { this.h(); L.halts(); this.haltsOrReverts(x); x = true; }',
			'function b() external { h();',
			'x = true; }',
			'function c() external { this.r();',
			'x = true; }',
			'}',
		),
	).toEqual([
		['after-terminator', 9],
		['after-terminator', 11],
	])
})

test('a caller classified before its halting callee is re-evaluated', () => {
	expect(single('contract Example {', 'bool public x;', 'function f() public { if (x) g(); revert(); }', 'function g() internal pure { assembly { return(0, 0) } }', 'function a() external { this.f(); x = true; }', 'function b() external { f();', 'x = true; }', '}')).toEqual([['after-terminator', 7]])
})

test('signatures hashed into type(I).interfaceId are in use', () => {
	expect(single('interface I { function f() external; function g() external; }', 'contract Example { function supportsInterface(bytes4 id) external pure returns (bool) { return id == type(I).interfaceId; } }')).toEqual([])
})

test('comparisons the operand type decides are reported', () => {
	expect(single('contract Example {', 'function a(uint256 u, uint8 small, int8 signed, uint256 limit) external pure returns (bool, bool, bool, bool, bool, bool) {', 'return (u >= 0,', '0 > u,', 'small <= type(uint8).max,', 'small == 256,', 'signed > -129,', 'u < limit);', '}', '}')).toEqual([
		['tautological-comparison', 3],
		['tautological-comparison', 4],
		['tautological-comparison', 5],
		['tautological-comparison', 6],
		['tautological-comparison', 7],
	])
})

test('conditions decided by an earlier check on the same path are reported', () => {
	expect(
		single(
			'contract Example {',
			'uint256 public stored;',
			'function a(uint256 value, bool flag) external {',
			'require(value > 0, "zero");',
			'if (value > 0) stored = 1;',
			'if (!flag) return;',
			'if (flag) stored = 2;',
			'value = stored;',
			'if (value > 0) stored = 3;',
			'}',
			'function b() external {',
			'if (stored == 1) { stored = 4; } else if (stored == 1) { stored = 5; }',
			'if (stored == 2) { stored = 6; } else { if (stored == 2) stored = 7; }',
			'}',
			'}',
		),
	).toEqual([
		['redundant-condition', 5],
		['redundant-condition', 7],
		['redundant-condition', 12],
		['unreachable-state', 12],
		['redundant-condition', 13],
		['unreachable-state', 13],
	])
})

test('facts end at assignments and do not survive into loops that change their variables', () => {
	expect(single('contract Example {', 'uint256 public stored;', 'function a(uint256 value) external {', 'require(value < 10, "big");', 'for (uint256 i; i < 3; i++) { if (value < 10) stored = i; value += 5; }', 'if (value < 10) stored = 1;', '}', '}')).toEqual([])
})

test('write-only state variables are reported; read, compound-assigned, and public ones are not', () => {
	expect(
		single(
			'contract Example {',
			'uint256 private writeOnly;',
			'mapping(uint256 => uint256) internal writeOnlyMap;',
			'uint256 private counted;',
			'uint256 private readBack;',
			'uint256 public exposed;',
			'function a(uint256 v) external returns (uint256) { writeOnly = v; writeOnlyMap[v] = v; counted += 1; readBack = v; exposed = v; delete writeOnly; return readBack; }',
			'}',
		),
	).toEqual([
		['write-only-variable', 2],
		['write-only-variable', 3],
	])
})

test('struct fields never read are reported unless the struct crosses the ABI', () => {
	expect(
		single(
			'struct Internal { uint256 read;',
			'uint256 writtenOnly;',
			'uint256 neverTouched; }',
			'struct Exposed { uint256 a; uint256 b; }',
			'struct Hashed { uint256 a; uint256 b; }',
			'contract Example {',
			'mapping(uint256 => Internal) private records;',
			'function a(uint256 k) external returns (uint256) { records[k].writtenOnly = 1; return records[k].read; }',
			'function b() external pure returns (Exposed memory) { return Exposed(1, 2); }',
			'function c() external pure returns (bytes32) { return keccak256(abi.encode(Hashed(1, 2))); }',
			'}',
		),
	).toEqual([
		['unused-struct-field', 2],
		['unused-struct-field', 3],
	])
})

test('enum values nothing can produce are reported unless the enum takes outside values', () => {
	expect(
		single(
			'enum Internal { Default, Named,',
			'Never }',
			'enum Converted { A, B, C }',
			'enum Exposed { A, B, C }',
			'contract Example {',
			'Internal private state;',
			'function a(uint8 raw, Exposed input) external returns (bool) { state = Internal.Named; return state == Internal.Default && Converted(raw) == Converted.A && input == Exposed.A; }',
			'}',
		),
	).toEqual([['unused-enum-value', 2]])
})

test('unused imports are reported for each form of import', () => {
	const files = {
		'Types.sol': 'struct P { uint256 a; }\nlibrary Q { function q() internal pure returns (uint256) { return 1; } }',
		'Other.sol': 'library R { function r() internal pure returns (uint256) { return 2; } }',
		'Main.sol': ['import { P, Q } from "Types.sol";', 'import "Types.sol" as T;', 'import "Other.sol";', 'import "Types.sol";', 'contract Main { function a() external pure returns (uint256) { return Q.q(); } }'].join('\n'),
	}
	expect(scan(files, file => file === 'Main.sol')).toEqual([
		['unused-import', 1],
		['unused-import', 2],
		['unused-import', 3],
	])
})

test('assembly statements after a terminator and uncalled assembly functions are reported', () => {
	expect(
		single('contract Example {', 'function a(uint256 v) external pure returns (uint256 r) {', 'assembly {', 'function used(x) -> y { y := add(x, 1) }', 'function unused(x) -> y { y := x }', 'function recursive(x) -> y { y := recursive(x) }', 'if gt(v, 10) { revert(0, 0)', 'r := 1 }', 'r := used(v)', '}', '}', '}'),
	).toEqual([
		['unused-assembly-function', 5],
		['unused-assembly-function', 6],
		['after-terminator', 8],
	])
})

test('an import used only as the qualifier of a type path is used', () => {
	const files = { 'Types.sol': 'library Types { enum Kind { A, B } }', 'Main.sol': 'import { Types } from "Types.sol";\nimport "Types.sol" as T;\ncontract Main { function a(Types.Kind kind, T.Types.Kind other) external pure returns (bool) { return kind == other; } }' }
	expect(scan(files, file => file === 'Main.sol')).toEqual([])
})

test('else-if chain facts do not survive a condition with side effects', () => {
	expect(
		single(
			'contract Example {',
			'uint256 public s;',
			'function bump() internal returns (bool) { s = 1; return s > 1; }',
			'function a() external { if (s == 1) { s = 2; } else if (bump()) { s = 3; } else if (s == 1) { s = 4; } }',
			'function b(uint256 x) external { if (x == 1) { s = 2; } else if ((x = 1) == 0) { s = 3; } else if (x == 1) { s = 4; } }',
			'}',
		),
	).toEqual([])
})

test('struct fields read through assembly are not reported', () => {
	expect(single('struct Pair { uint256 a; uint256 b; }', 'contract Example {', 'function a() external pure returns (uint256 r) { Pair memory p = Pair(1, 2); assembly { r := mload(add(p, 32)) } }', '}')).toEqual([])
})

test('an import that a whole-file importer relies on is used', () => {
	const files = { 'C.sol': 'struct S { uint256 a; }', 'B.sol': 'import "C.sol";\ncontract B {}', 'A.sol': 'import "B.sol" as Bee;\ncontract A { function a(Bee.S memory s) external pure returns (uint256) { return s.a; } }' }
	expect(scan(files, file => file === 'B.sol')).toEqual([])
	const bare = { ...files, 'A.sol': 'import "B.sol";\ncontract A { function a(S memory s) external pure returns (uint256) { return s.a; } }' }
	expect(scan(bare, file => file === 'B.sol')).toEqual([])
})

test('delegate functions are live only when a caller routes to them by reference', () => {
	expect(
		single(
			'contract WorkDelegate {',
			'function routed(uint256 v) external pure returns (uint256) { return v; }',
			'function viaSelector() external {}',
			'function unrouted() external {}',
			'}',
			'contract Router {',
			'WorkDelegate private immutable target = new WorkDelegate();',
			'function run(uint256 v) external returns (bytes memory result, bytes4 selector) {',
			'(, result) = address(target).delegatecall(abi.encodeCall(WorkDelegate.routed, (v)));',
			'selector = WorkDelegate.viaSelector.selector; }',
			'}',
		),
	).toEqual([['unused-function', 4]])
})

test('named and numeric constants decide conditions', () => {
	expect(
		single(
			'library Limits { uint256 internal constant MAX = 10; uint256 internal constant DOUBLE = MAX * 2; }',
			'contract Example {',
			'uint256 public stored;',
			'uint256 private constant FLOOR = 3;',
			'function a() external { if (Limits.DOUBLE < FLOOR) {',
			'stored = 1; } }',
			'function b() external { while (Limits.MAX == 0) {',
			'stored = 2; } }',
			'}',
		),
	).toEqual([
		['constant-condition', 5],
		['constant-condition', 7],
	])
})

test('ranges established by earlier checks decide later comparisons of the same local', () => {
	expect(single('contract Example {', 'uint256 public stored;', 'function a(uint256 x, uint8 y) external {', 'require(x < 10, "big");', 'if (x > 20) stored = 1;', 'if (x <= 9) stored = 2;', 'if (y >= 100) return;', 'if (y == 150) stored = 3;', 'x = stored;', 'if (x > 20) stored = 4;', '}', '}')).toEqual([
		['redundant-condition', 5],
		['redundant-condition', 6],
		['redundant-condition', 8],
	])
})

test('parameters every caller passes the same constant for decide branches inside the callee', () => {
	expect(
		single(
			'contract Example {',
			'uint256 public stored;',
			'function helper(bool strict, uint256 value) private {',
			'if (strict) {',
			'stored = value; } }',
			'function bound(uint256 a, uint256 b) private pure returns (uint256) { while (b != 0) (a, b) = (b, a % b); return a; }',
			'function a(uint256 v) external { helper(false, v); stored = bound(v, 7); }',
			'function b() external { helper(false, 2); }',
			'}',
		),
	).toEqual([
		['constant-parameter', 3],
		['constant-condition', 4],
	])
})

test('an override is not folded from its direct callers, since calls to its virtual base also reach it', () => {
	expect(
		single(
			'abstract contract Base {',
			'uint256 public stored;',
			'function f(uint256 v) internal virtual { stored = v; }',
			'function go() external { f(1); } }',
			'contract Derived is Base {',
			'function f(uint256 v) internal override {',
			'if (v == 2) { stored = 2; } else { stored = 3; } }',
			'function h() external { f(2); } }',
		),
	).toEqual([])
})

test('values assigned to locals and parameters but never read are dead stores', () => {
	expect(
		single(
			'contract Example {',
			'uint256 public stored;',
			'function a(uint256 v) external returns (uint256 total) {',
			'uint256 x = v;',
			'x = v + 1;',
			'stored = x;',
			'v = 3;',
			'uint256 unused = v + 2;',
			'total = 1;',
			'total = 2;',
			'}',
			'function b(uint256 v) external returns (uint256) { uint256 y = v; if (v > 1) y = 2; return y; }',
			'}',
		),
	).toEqual([
		['dead-store', 4],
		['dead-store', 8],
		['dead-store', 9],
	])
})

test('unused parameters, unassigned named returns, and modifier arguments', () => {
	expect(
		single(
			'abstract contract Base { uint256 public seed; constructor(uint256 s) { seed = s; } }',
			'contract Example is Base {',
			'uint256 public stored;',
			'modifier above(uint256 limit) { require(stored > limit, "low"); _; }',
			'constructor(uint256 s) Base(s) {}',
			'function a(uint256 used, uint256 ignored) external above(used) { stored = 1; }',
			'function b() external view returns (uint256 forgotten) { stored; }',
			'function c() external view returns (uint256 explicit) { return stored; }',
			'function d(uint256[] memory items) external returns (uint256[] memory filled) { filled = items; filled[0] = 1; }',
			'}',
		),
	).toEqual([
		['could-be-immutable', 1],
		['unused-parameter', 6],
		['unassigned-return', 7],
	])
})

test('modifiers that never reach the placeholder are reported with the functions they disable', () => {
	const findings = scan({ 'Example.sol': ['contract Example {', 'uint256 public stored;', 'modifier closed() { revert("closed"); _; }', 'modifier open() { if (stored > 0) { _; } }', 'function a() external closed { stored = 1; }', 'function b() external open { stored = 2; }', '}'].join('\n') })
	expect(findings).toEqual([
		['modifier-skips-body', 3],
		['after-terminator', 3],
	])
})

test('never-deployed contracts and unconsumed events need off-chain evidence', () => {
	const files = { 'Example.sol': ['contract Created {}', 'contract Factory { event Made(address made); event Read(address made); function make() external { emit Made(address(new Created())); emit Read(address(this)); } }', 'contract Orphan {}'].join('\n') }
	expect(scan(files, undefined, { offChain: { isDeployedByName: name => name === 'Factory', isConsumedByName: name => name === 'Read', testReadsOf: () => [] } })).toEqual([
		['unconsumed-event', 2],
		['uncalled-entry-point', 2],
		['undeployed-contract', 3],
	])
	expect(scan(files)).toEqual([])
})

test('live statements the coverage report never ran are reported per function', () => {
	const source = ['contract Example {', 'uint256 public stored;', 'function a(uint256 v) external {', 'if (v > 1) {', 'stored = 1;', '}', 'stored = 2;', '}', '}'].join('\n')
	const line = (relative: number) => relative + headerLines
	const coverage = new Map([
		[
			'Example.sol',
			new Map([
				[line(4), 1],
				[line(5), 0],
				[line(7), 1],
			]),
		],
	])
	expect(scan({ 'Example.sol': source }, undefined, { coverage })).toEqual([['never-executed', 3]])
})

test('LCOV parsing and the off-chain name search', () => {
	const coverage = lineCoverageFromLcov('SF:/repo/solidity/contracts/A.sol\nDA:3,0\nDA:4,2\nLF:2\nLH:1\nend_of_record\nSF:./solidity/contracts/B.sol\nDA:1,1\nLF:1\nLH:1\nend_of_record\n', '/repo')
	expect([...(coverage.get('solidity/contracts/A.sol') ?? [])]).toEqual([
		[3, 0],
		[4, 2],
	])
	expect(coverage.has('solidity/contracts/B.sol')).toBe(true)
	const isNamed = createNameSearch(['const signed = { abi: statoblast_interfaces_IFoo_IFoo.abi }', "deploy('Factory')", 'FactoryLonger'])
	expect(['IFoo', 'Factory', 'Longer', 'Missing'].map(isNamed)).toEqual([true, true, false, false])
})

test('dead stores account for break, continue, nested blocks, and in-place filled returns', () => {
	expect(
		single(
			'struct Pair { uint256 a; }',
			'contract Example {',
			'uint256 public stored;',
			'function search(uint256 n) external pure returns (uint256) { uint256 found = 0; for (uint256 i = 0; i < n; i++) { found = i; if (i * i > n) break; found = 0; } return found; }',
			'function skip(uint256 n) external pure returns (uint256 last) { for (uint256 i = 0; i < n; i++) { last = i; if (i % 2 == 0) continue; last = 0; } }',
			'function fill(Pair memory p) private pure { p.a = 1; }',
			'function filled() external pure returns (Pair memory v) { fill(v); }',
			'function unchecked_(uint256 v) external returns (uint256) { uint256 x = v; unchecked {',
			'x = 1;',
			'x = 2; } stored = x; return x; }',
			'}',
		),
	).toEqual([['dead-store', 9]])
})

test('state only ever set to its default is reported, and its reads fold to the default', () => {
	expect(single('contract Example {', 'mapping(uint256 => uint256) public pending;', 'event Burned(uint256 amount);', 'function flush(uint256 id) external { uint256 amount = pending[id]; pending[id] = 0;', 'if (amount == 0) return;', 'emit Burned(amount); }', '}')).toEqual([
		['never-assigned-variable', 2],
		['after-terminator', 6],
	])
})

test('any write that may store a value other than the default keeps state assignable', () => {
	expect(
		single(
			'interface IFeed { function read() external view returns (uint256); }',
			'contract Example {',
			'mapping(uint256 => uint256) public added;',
			'uint256[] public pushed;',
			'IFeed public immutable feed;',
			'uint256 public delegated;',
			'constructor(IFeed source) { feed = source; }',
			'function add(uint256 id) external { added[id] += 1; pushed.push(feed.read()); }',
			'function write() external { assembly { sstore(delegated.slot, 1) } }',
			'}',
		),
	).toEqual([])
})

test('struct fields only ever set to their default are reported; fields set once to a constant are flags', () => {
	expect(
		single(
			'contract Example {',
			'struct Entry { uint256 amount; bool settled; bool locked; }',
			'mapping(uint256 => Entry) private entries;',
			'function open(uint256 id, uint256 amount) external { entries[id] = Entry({ amount: amount, settled: false, locked: false }); }',
			'function lock(uint256 id) external { entries[id].locked = true; }',
			'function read(uint256 id) external view returns (uint256, bool, bool) { Entry storage entry = entries[id]; return (entry.amount, entry.settled, entry.locked); }',
			'}',
		),
	).toEqual([['constant-struct-field', 2]])
})

test('locals that keep a constant initializer decide conditions', () => {
	expect(single('contract Example {', 'uint256 public stored;', 'function a(uint256 value) external { uint256 fee = 0;', 'if (fee > 0) {', 'stored = value; } }', '}')).toEqual([['constant-condition', 4]])
})

test('functions only a fixed contract may call are reported when no Solidity calls them', () => {
	const source = [
		'contract Pool { Services public immutable services; constructor() { services = new Services(address(this)); } function go() external { services.used(); } }',
		'contract Services {',
		'address public immutable pool; address public owner; uint256 public count;',
		'constructor(address authority) { pool = authority; owner = msg.sender; }',
		'modifier onlyPool() { require(msg.sender == pool, "pool"); _; }',
		'function used() external { require(msg.sender == pool, "pool"); count += 1; }',
		'function unused() external { require(msg.sender == pool, "pool"); count += 1; }',
		'function viaModifier() external onlyPool { count += 1; }',
		'function viaRevert() external { if (msg.sender != pool) revert("pool"); count += 1; }',
		'function byOwner() external { require(msg.sender == owner, "owner"); count += 1; }',
		'function byArgument(address who) external { require(msg.sender == who, "who"); count += 1; }',
		'address public admin; function setAdmin(address next) external { require(msg.sender == pool, "pool"); admin = next; }',
		'function byAdmin() external { require(msg.sender == admin, "admin"); count += 1; }',
		'function open() external { count += 1; }',
		'}',
	].join('\n')
	expect(scan({ 'Example.sol': source })).toEqual([
		['could-be-immutable', 3],
		['uncalled-restricted-function', 7],
		['uncalled-restricted-function', 8],
		['uncalled-restricted-function', 9],
		// An admin set through a setter may be an account, but the setter itself is only open to the pool.
		['uncalled-restricted-function', 12],
	])
})

test('return values every caller ignores are reported, including unused tuple slots', () => {
	expect(
		single(
			'contract Example {',
			'uint256 public stored;',
			'function bump() internal returns (uint256) { stored += 1; return stored; }',
			'function pair() internal returns (uint256 first, uint256 second) { stored += 2; return (stored, 2); }',
			'function used() internal returns (uint256) { stored += 3; return stored; }',
			'function a() external { bump(); (uint256 x, ) = pair(); stored = x + used(); }',
			'function b() external { bump(); }',
			'}',
		),
	).toEqual([
		['ignored-return-value', 3],
		['ignored-return-value', 4],
	])
})

test('if/else branches and conditional operands that are the same are reported', () => {
	expect(single('contract Example {', 'uint256 public stored;', 'function a(bool flag) external { if (flag) { stored = 1; } else { stored = 1; } }', 'function b(bool flag) external { stored = flag ? 2 : 2; }', 'function c(bool flag) external { stored = flag ? 2 : 3; }', '}')).toEqual([
		['identical-branches', 3],
		['identical-branches', 4],
	])
})

test('ranges every caller keeps an argument within decide conditions inside the callee', () => {
	expect(
		single(
			'contract Example {',
			'uint256 public stored;',
			'function helper(uint256 value) private { if (value > 20) {',
			'stored = value; } }',
			'function a(uint256 v) external { require(v < 10, "big"); helper(v); }',
			'function b() external { helper(5); }',
			'function c(uint256 v) external { helper2(v); }',
			'function helper2(uint256 value) private { if (value > 20) { stored = value; } }',
			'}',
		),
	).toEqual([['redundant-condition', 3]])
})

test('conditions and checks the coverage report saw go only one way are reported', () => {
	const body = ['contract Example {', 'uint256 public stored;', 'function a(uint256 x) external { if (x > 1) {', 'stored = 1; }', 'if (x > 150) return;', 'require(x < 100, "big");', 'stored = 2;', 'if (x != 7) {', 'stored = 3; }', 'if (x == 9) { stored = 4; } }', '}'].join('\n')
	const source = `${header}${body}`
	const range = (snippet: string) => ({ offset: source.indexOf(snippet), length: Buffer.byteLength(snippet) })
	const branch = (snippet: string, jumped: number, fell: number) => {
		const { offset, length } = range(snippet)
		return `BRDA:1,${offset},${length * 2},${jumped}\nBRDA:1,${offset},${length * 2 + 1},${fell}`
	}
	const lines = Array.from({ length: 10 }, (_, index) => `DA:${index + headerLines + 1},4`).join('\n')
	// `x > 1` always held (its body on its own line ran); `if (x > 150) return;` never held (the next line ran); the require
	// never failed; `x != 7` went both ways; and `x == 9` went one way with its body on its own line, so which way is unknown.
	const branches = [branch('x > 1', 0, 4), branch('if (x > 150) return;', 0, 4), branch('require(x < 100, "big")', 4, 0), branch('x != 7', 2, 2), branch('x == 9', 0, 4)]
	const report = `SF:Example.sol\n${lines}\n${branches.join('\n')}\nend_of_record\n`
	const options = { coverage: lineCoverageFromLcov(report, '/repo'), branches: branchCoverageFromLcov(report, '/repo') }
	expect(scan({ 'Example.sol': body }, undefined, options)).toEqual([
		['one-way-branch', 3],
		['one-way-branch', 5],
		['one-way-branch', 6],
	])
})

test('TypeScript tests that read never-assigned public state are reported', () => {
	const files = { 'Example.sol': ['contract Example {', 'uint256 public pending;', 'uint256 public assigned;', 'function set(uint256 v) external { assigned = v; }', '}'].join('\n') }
	const testReadsOf = createReadSearch([{ file: 'a.test.ts', source: "read({ functionName: 'assigned' })\nexpect(read({ functionName: 'pending' })).toBe(0n)" }])
	expect(testReadsOf('pending')).toEqual(['a.test.ts:2'])
	expect(scan(files, undefined, { offChain: { isDeployedByName: () => true, isConsumedByName: () => true, testReadsOf } })).toEqual([
		['never-assigned-variable', 2],
		['constant-test-read', 2],
	])
})

test('comparisons every value assigned to a state variable or field decides are reported', () => {
	expect(
		single(
			'contract Example {',
			'enum Status { None, Open, Closed, Settled }',
			'Status public status; mapping(uint256 => uint8) internal levels; uint256 public counter = 5; mapping(uint256 => uint256) internal amounts;',
			'function open(uint256 k, uint256 v) external { status = Status.Open; levels[1] = 2; amounts[k] = v; }',
			'function close() external { status = Status.Closed; }',
			'function check(uint256 k) external view returns (bool) {',
			'if (status == Status.Settled) return true;',
			'if (levels[k] > 2) return true;',
			'if (status != Status.None || amounts[k] == 7) return false;',
			'return counter == 5;',
			'}',
			'}',
		),
	).toEqual([
		['could-be-immutable', 3],
		['state-value-condition', 7],
		['state-value-condition', 8],
		['state-value-condition', 10],
	])
})

test('calls to functions that always return one constant fold, through interfaces only when the repository closes them', () => {
	const files = {
		'Example.sol': [
			'interface IGate { function open() external view returns (bool); }',
			'contract Gate is IGate { function open() external pure returns (bool) { return false; } }',
			'contract Example {',
			'IGate public gate; uint256 public x; constructor(IGate g) { gate = g; }',
			'function enabled() internal pure returns (bool) { return true; }',
			'function limit(bool big) internal pure returns (uint256) { if (big) return 10; return 10; }',
			'function run() external { if (!enabled()) { x = 1; } x = limit(x > 1); }',
			'function gated() external { if (gate.open()) x = 2; }',
			'}',
		].join('\n'),
	}
	expect(scan(files)).toEqual([
		['could-be-immutable', 4],
		['constant-return', 5],
		['constant-return', 6],
		['constant-condition', 7],
	])
	expect(scan(files, undefined, { isOwnedProduction: () => true })).toEqual([
		['could-be-immutable', 4],
		['constant-return', 5],
		['constant-return', 6],
		['constant-condition', 7],
		['constant-condition', 8],
	])
	// A public state variable is an implementation too, and it can hold anything.
	const getter = 'contract Flag is IGate { bool public override open = true; }'
	expect(scan({ 'Example.sol': `${files['Example.sol']}\n${getter}` }, undefined, { isOwnedProduction: () => true })).toEqual([
		['could-be-immutable', 4],
		['constant-return', 5],
		['constant-return', 6],
		['constant-condition', 7],
		['could-be-immutable', 10],
	])
})

test('checks a modifier or an earlier statement already made on unchanged state are reported', () => {
	expect(
		single(
			'contract Example {',
			'address public owner; uint256 public total; mapping(address => uint256) public balance;',
			'modifier onlyOwner() { require(msg.sender == owner, "owner"); _; }',
			'function a() external onlyOwner { require(msg.sender == owner, "again"); total = 1; }',
			'function b(address who) external view { require(balance[who] > 0, "empty"); require(balance[who] > 0, "still"); }',
			'function c(address who) external { require(balance[who] > 0, "empty"); balance[who] = 0; require(balance[who] > 0, "x"); }',
			'function d(address payable who) external { require(total > 0, "t"); who.transfer(1); require(total > 0, "t"); }',
			'function deposit() external payable { balance[msg.sender] += msg.value; owner = msg.sender; }',
			'struct F { uint256 x; }',
			'function clear(F memory f) internal pure { f.x = 0; }',
			'function e(F memory f, uint256[] memory list) external { require(f.x > 0, "f"); clear(f); if (f.x > 0) total = 2; uint256[] memory copy = list; require(list[0] > 0, "l"); copy[0] = 0; if (list[0] > 0) total = 3; }',
			'modifier trailing() { if (total > 0) { _; } require(total == 1, "one"); }',
			'function g() external trailing { if (total == 1) owner = address(0); }',
			'}',
		),
	).toEqual([
		['redundant-condition', 4],
		['redundant-condition', 5],
	])
})

test('checked subtraction and division bound their operands for later conditions', () => {
	expect(
		single(
			'contract Example {',
			'uint256 public stored;',
			'function a(uint256 x, uint256 y) external { uint256 d = x - y; if (x < y) stored = d; }',
			'function b(uint256 x) external { stored = 100 / x; if (x == 0) stored = 1; }',
			'function c(uint256 x, uint256 y) external { unchecked { stored = x - y; } if (x < y) stored = 2; }',
			'function d(uint256 x, uint256 y, bool f) external { stored = f ? x - y : 0; if (x < y) stored = 3; }',
			'function e(uint256 x) external { stored = x - 5; if (x >= 5) stored = 4; }',
			'function f(uint256 x, uint256 y) external { x = x - y; if (x < y) stored = 5; }',
			'}',
		),
	).toEqual([
		['redundant-condition', 3],
		['redundant-condition', 4],
		['redundant-condition', 7],
	])
})

test('state writes the next statements overwrite before anything reads them are dead stores', () => {
	expect(
		single(
			'contract Example {',
			'uint256 public a; uint256 public b;',
			'function f(uint256 x) external { a = 1; b = 2; a = x; }',
			'function g(uint256 x) external { a = 1; b = a; a = x; }',
			'function h(uint256 x) external { a = 1; check(); a = x; }',
			'function check() internal view { require(a != 7, "seven"); }',
			'function i(uint256 x) external { a = 1; if (x > 1) return; a = x; }',
			'struct Foo { uint256 x; } Foo internal s; uint256 public out;',
			'function j(uint256 v) external { Foo storage p = s; s = Foo(1); out = p.x; s = Foo(v); }',
			'}',
		),
	).toEqual([['dead-store', 3]])
})

test('a function whose every line the coverage report missed is reported as never called', () => {
	const source = ['contract Example {', 'uint256 public stored;', 'function a(uint256 v) external {', 'stored = v;', 'stored += 1;', '}', '}'].join('\n')
	const line = (relative: number) => relative + headerLines
	const coverage = new Map([
		[
			'Example.sol',
			new Map([
				[line(4), 0],
				[line(5), 0],
			]),
		],
	])
	expect(scan({ 'Example.sol': source }, undefined, { coverage })).toEqual([['never-executed', 3]])
})

test('operands of && and || are checked against the operands before them', () => {
	expect(
		single(
			'contract Example {',
			'uint256 public stored;',
			'function a(uint256 x, bool flag) external {',
			'if (x > 5 && x < 3) stored = 1;',
			'if (x < 3 || x < 2) stored = 2;',
			'if (flag && !flag) stored = 3;',
			'if (x > 5 && x > 7) stored = 4;',
			'}',
			'function bump() internal returns (bool) { stored = 0; return stored > 1; }',
			'function b() external { require(stored > 0, "s"); if (bump() || stored > 0) stored = 5; }',
			'}',
		),
	).toEqual([
		['redundant-condition', 4],
		['redundant-condition', 5],
		['redundant-condition', 6],
	])
})

test('loops whose constant bounds let the body run never or at most once are reported', () => {
	expect(
		single(
			'contract Example {',
			'uint256 public stored;',
			'function a() external { for (uint256 i = 5; i < 5; i++) { stored += i; } }',
			'function b() external { for (uint256 i = 3; i < 4; i++) { stored += i; } }',
			'function c() external { for (uint256 i = 0; i < 2; i++) { stored += i; } }',
			'function d() external { for (uint256 i = 0; i < 1; i++) { i = 5; } }',
			'}',
		),
	).toEqual([
		['fixed-loop', 3],
		['fixed-loop', 4],
	])
})

test('external functions no Solidity and no production TypeScript calls are reported', () => {
	const files = {
		'Example.sol': [
			'contract Example {',
			'uint256 public stored;',
			'function used() external { stored = 1; }',
			'function viaSolidity() external { stored = 2; }',
			'function caller() external { this.viaSolidity(); }',
			'function orphan() external { stored = 3; }',
			'function testOnly() external { stored = 4; }',
			'}',
		].join('\n'),
	}
	const production = new Set(['used', 'caller', 'Example'])
	const offChain = { isDeployedByName: (name: string) => production.has(name) || name === 'testOnly', isConsumedByName: (name: string) => production.has(name), testReadsOf: () => [] }
	expect(scan(files, undefined, { offChain })).toEqual([
		['uncalled-entry-point', 6],
		['uncalled-entry-point', 7],
	])
	// Harnesses exist for tests to call, so only functions nothing at all names are reported there.
	expect(scan(files, undefined, { offChain, isTestFile: () => true })).toEqual([['uncalled-entry-point', 6]])
})

test('state only assigned during construction could be immutable, or constant when only its initializer sets it', () => {
	expect(
		single(
			'contract Example {',
			'address public owner; uint256 public rate = 5; uint256 public changing;',
			'address public later;',
			'constructor() { owner = msg.sender; later = msg.sender; }',
			'function set() external { changing = 1; later = address(0); }',
			'}',
			'contract Store { address public admin; constructor() { admin = msg.sender; } }',
			'contract StoreDelegate is Store {}',
		),
	).toEqual([
		['could-be-immutable', 2],
		['could-be-immutable', 2],
	])
})

test('writes guarded by a state the variable never reaches never run', () => {
	expect(
		single(
			'contract Example {',
			'enum Phase { Setup, Open, Closed, Settled, Disputed }',
			'Phase public phase;',
			'function open() external { require(phase == Phase.Setup, "setup"); phase = Phase.Open; }',
			'function close() external { if (phase != Phase.Open) revert("open"); phase = Phase.Closed; }',
			'function dispute() external { require(phase == Phase.Settled, "settled"); phase = Phase.Disputed; }',
			'function settle() external { require(phase == Phase.Disputed, "disputed"); phase = Phase.Settled; }',
			'function check() external view returns (bool) { return phase == Phase.Closed; }',
			'}',
		),
	).toEqual([
		['state-value-condition', 6],
		['unreachable-state', 6],
		['state-value-condition', 7],
		['unreachable-state', 7],
	])
	// The body behind a modifier's `_`, and the external call of a `try`, may move the state between a check and a write.
	expect(
		single(
			'contract Example {',
			'enum S { A, B, C }',
			'S public s;',
			'modifier m() { require(s == S.A, "a"); _; if (s == S.B) s = S.C; }',
			'function go() external m { s = S.B; }',
			'function adv() external { s = S.B; }',
			'function viaTry() external { require(s == S.A, "a"); try this.adv() { if (s == S.B) s = S.C; } catch {} }',
			'}',
		),
	).toEqual([])
})

test('checks at the start of a function that every caller already made are reported', () => {
	const lines = [
		'contract Example {',
		'uint256 public stored; address public owner;',
		'function setOwner(address o) external { owner = o; }',
		'function _pay(address to, uint256 amount) internal { require(to != address(0), "zero"); require(amount <= stored, "big"); stored -= amount; }',
		'function pay(address to, uint256 amount) external { require(to != address(0), "zero"); _pay(to, amount); }',
		'function payOwner(uint256 amount) external { require(owner != address(0), "owner"); _pay(owner, amount); }',
	]
	expect(single(...lines, '}')).toEqual([['redundant-condition', 4]])
	expect(single(...lines, 'function payAny(address to) external { _pay(to, 1); }', '}')).toEqual([])
})

test('internal function parameters every one of several callers passes the same constant for are reported', () => {
	const callee = 'function _scale(uint256 value, uint256 factor) internal pure returns (uint256) { return value * factor; }'
	expect(single('contract Example {', callee, 'function a(uint256 x) external pure returns (uint256) { return _scale(x, 10); }', 'function b(uint256 x) external pure returns (uint256) { return _scale(x + 1, 10); }', '}')).toEqual([['constant-parameter', 2]])
	expect(single('contract Example {', callee, 'function a(uint256 x) external pure returns (uint256) { return _scale(x, 10); }', 'function b(uint256 x) external pure returns (uint256) { return _scale(x, 20); }', '}')).toEqual([])
	// One caller passing a constant is a matter of taste, not a finding.
	expect(single('contract Example {', callee, 'function a(uint256 x) external pure returns (uint256) { return _scale(x, 10); }', '}')).toEqual([])
})

test('constructor arguments every creation passes fold, and conditions they decide name where the value comes from', () => {
	const pool = ['contract Pool {', 'uint256 public immutable fee;', 'constructor(uint256 _fee) { fee = _fee; }', 'function charge(uint256 amount) external view returns (uint256) { if (fee == 0) return amount; return amount - amount / fee; }', '}']
	const deployments = new Map([
		[
			'Example.sol:Pool',
			[
				{ label: 'sepolia yes', values: [30n] },
				{ label: 'mainnet yes', values: [30n] },
			],
		],
	])
	const findings = findUnreachableCode(analyzeSolidity(compiler, new Map([['Example.sol', `${header}${pool.join('\n')}`]])), { deployments })
	expect(findings.map(finding => [finding.kind, finding.line - headerLines, finding.message])).toEqual([['constant-condition', 4, 'if branch can never execute because its condition is a constant: _fee is 30 in every deployment plan step (sepolia yes, mainnet yes)']])
	// Deployments that disagree fold nothing.
	expect(
		scan({ 'Example.sol': pool.join('\n') }, undefined, {
			deployments: new Map([
				[
					'Example.sol:Pool',
					[
						{ label: 'a', values: [30n] },
						{ label: 'b', values: [0n] },
					],
				],
			]),
		}),
	).toEqual([])
	// Solidity creations count, through `new` and base constructor arguments; reading the creation code hides creations.
	const factory = 'contract Factory { function make() external returns (Pool) { return new Pool(30); } }'
	expect(scan({ 'Example.sol': [...pool, factory].join('\n') })).toEqual([['constant-condition', 4]])
	expect(scan({ 'Example.sol': [...pool, factory, 'contract Child is Pool(30) {}'].join('\n') })).toEqual([['constant-condition', 4]])
	expect(scan({ 'Example.sol': [...pool, factory, 'contract Child is Pool(5) {}'].join('\n') })).toEqual([])
	expect(scan({ 'Example.sol': [...pool, factory, 'contract Code { function code() external pure returns (bytes memory) { return type(Pool).creationCode; } }'].join('\n') })).toEqual([])
})

test('msg.value reads in code that only runs without value are reported', () => {
	expect(
		single(
			'contract Example {',
			'uint256 public total;',
			'function _record() internal { total += msg.value; }',
			'function deposit() external payable { _record(); }',
			'function poke() external { _record(); }',
			'function _onlyPlain() internal view returns (uint256) { return msg.value; }',
			'function read() public view returns (uint256) { return _onlyPlain(); }',
			'}',
		),
	).toEqual([['non-payable-value', 6]])
	// solc rejects msg.value in non-payable entry points and their modifiers, but not in what a base constructor calls,
	// which runs with the value a payable derived constructor accepts.
	const base = 'abstract contract Base { uint256 public immutable seed; constructor() { seed = _value(); } function _value() internal view returns (uint256) { return msg.value; } }'
	expect(single(base, 'contract Example is Base { constructor() payable {} }')).toEqual([])
	expect(single(base, 'contract Example is Base { constructor() {} }')).toEqual([['non-payable-value', 1]])
	// Value reaches code through a virtual base (here through `super` in a diamond), a function pointer, a modifier on a
	// payable function, and a state initializer run by a payable constructor.
	const valueReads = 'abstract contract V { function _value() internal view returns (uint256) { return msg.value; } }'
	expect(
		single(
			valueReads,
			'abstract contract A is V { function g() internal view virtual returns (uint256) { return 0; } }',
			'abstract contract B is A { function g() internal view virtual override returns (uint256) { return _value() + super.g(); } }',
			'abstract contract C is A { function g() internal view virtual override returns (uint256) { return super.g(); } }',
			'contract D is B, C { uint256 public last; function g() internal view override(B, C) returns (uint256) { return super.g(); } function p() external payable { last = g(); } }',
		),
	).toEqual([])
	expect(single(valueReads, 'contract P is V { uint256 public last; function p() external payable { function() internal view returns (uint256) f = _value; last = f(); } }')).toEqual([])
	expect(single(valueReads, 'contract P is V { uint256 public last; modifier m() { last = _value(); _; } function p() external payable m {} }')).toEqual([])
	expect(single(valueReads, 'contract P is V { uint256 public immutable t = _value(); constructor() payable {} }')).toEqual([])
})

test('overflow guards checked arithmetic already enforces are reported', () => {
	expect(
		single(
			'contract Example {',
			'function add(uint256 a, uint256 b) external pure returns (uint256) { require(a + b >= a, "overflow"); return a + b; }',
			'function viaLocal(uint256 a, uint256 b) external pure returns (uint256) { uint256 c = a + b; require(c >= b, "overflow"); return c; }',
			'function sub(uint256 a, uint256 b) external pure returns (uint256) { if (a - b > a) revert("underflow"); return a - b; }',
			'function mul(uint256 a, uint256 b) external pure returns (uint256) { require(a == 0 || (a * b) / a == b, "overflow"); return a * b; }',
			'function wraps(uint256 a, uint256 b) external pure returns (uint256) { unchecked { require(a + b >= a, "overflow"); return a + b; } }',
			'function signed(int256 a, int256 b) external pure returns (int256) { require(a + b >= a, "negative"); return a + b; }',
			'function changed(uint256 a, uint256 b) external pure returns (uint256) { uint256 c = a + b; a = 0; require(c >= a, "reset"); return c; }',
			'}',
		),
	).toEqual([
		['tautological-comparison', 2],
		['tautological-comparison', 3],
		['tautological-comparison', 4],
		['tautological-comparison', 5],
	])
})

test('else-if chains that have handled every value an enum or state can hold are reported', () => {
	expect(
		single(
			'contract Example {',
			'enum Side { Yes, No, Invalid }',
			'enum Phase { Open, Closed, Settled }',
			'Phase public phase;',
			'function close() external { phase = Phase.Closed; }',
			'function name(Side side) external pure returns (string memory) {',
			'if (side == Side.Yes) return "yes";',
			'else if (side == Side.No || side == Side.Invalid) return "other";',
			'else revert("unknown"); }',
			'function label() external view returns (uint256) {',
			'if (phase == Phase.Open) return 1;',
			'else if (phase == Phase.Closed) return 2;',
			'else return 3; }',
			'function some(Side side) external pure returns (uint256) { if (side == Side.Yes) return 1; else if (side == Side.No) return 2; else return 3; }',
			'}',
		),
	).toEqual([
		['exhausted-enum', 8],
		['exhausted-enum', 9],
		['exhausted-enum', 12],
		['exhausted-enum', 13],
	])
})

test('return values of external functions only Solidity calls, and every call ignores, are reported', () => {
	const files = {
		'Example.sol': ['contract Store { uint256 public total; function add(uint256 amount) external returns (uint256) { total += amount; return total; } }', 'contract User { Store public immutable store; constructor(Store s) { store = s; } function use() external { store.add(1); } }'].join('\n'),
	}
	const offChain = (named: string) => ({ isDeployedByName: (name: string) => name === named || ['Store', 'User', 'Raw'].includes(name), isConsumedByName: () => true, testReadsOf: () => [] })
	expect(scan(files, undefined, { offChain: offChain('') })).toEqual([['ignored-return-value', 1]])
	expect(scan(files, undefined, { offChain: offChain('add') })).toEqual([])
	// A call through an unrelated interface with the same signature, or by its selector, may use the result.
	const viaInterface = `${files['Example.sol']}\ninterface IAdder { function add(uint256 amount) external returns (uint256); }\ncontract Other { function use(IAdder a) external returns (uint256) { return a.add(1); } }`
	expect(scan({ 'Example.sol': viaInterface }, undefined, { offChain: offChain('Other') })).toEqual([])
	const viaSelector = `${files['Example.sol']}\ninterface IAdder { function add(uint256 amount) external returns (uint256); }\ncontract Other { function use(address a) external returns (bytes memory r) { (, r) = a.call(abi.encodeWithSelector(IAdder.add.selector, 1)); } }`
	expect(scan({ 'Example.sol': viaSelector }, undefined, { offChain: offChain('Other') })).toEqual([])
	// A call by signature string may use the result, and the scanner cannot see it.
	const bySignature = { 'Example.sol': `${files['Example.sol']}\ncontract Raw { function call(address s) external returns (bytes memory r) { (, r) = s.call(abi.encodeWithSignature("add(uint256)", 1)); } }` }
	expect(scan(bySignature, undefined, { offChain: offChain('') })).toEqual([])
})

test('revert messages no TypeScript test mentions are reported when test evidence is given', () => {
	const files = { 'Example.sol': 'contract Example { function a(uint256 x) external pure returns (uint256) { require(x > 1, "too small"); if (x > 9) revert("too big"); return x; } }' }
	expect(scan(files, undefined, { isMentionedInTests: message => message === 'too big' })).toEqual([['untested-revert', 1]])
	expect(scan(files)).toEqual([])
})

test('immutables fold only when every construction sets them before any construction code can read them', () => {
	const reader = 'function g() external view returns (uint256) { if (x == 5) return 1; return 2; }'
	expect(single('contract A {', 'uint256 public immutable x;', 'constructor() { x = 5; }', reader, '}')).toEqual([['after-terminator', 4]])
	expect(single('contract A {', 'uint256 public immutable x = 5;', reader, '}')).toEqual([
		['state-value-condition', 3],
		['after-terminator', 3],
	])
	// A branch, an early return, or a modifier can leave the immutable zero.
	expect(single('contract A {', 'uint256 public immutable x;', 'constructor(bool f) { if (f) x = 5; }', reader, '}')).toEqual([])
	expect(single('contract A {', 'uint256 public immutable x;', 'constructor(bool f) { if (f) return; x = 5; }', reader, '}')).toEqual([])
	expect(single('contract A {', 'uint256 public immutable x;', 'modifier when(bool f) { if (f) _; }', 'constructor(bool f) when(f) { x = 5; }', reader, '}')).toEqual([])
	// Construction code that reads it first, directly, through a call, or through an override a base constructor calls, sees zero.
	expect(single('contract A {', 'uint256 public immutable x; uint256 public immutable y;', 'constructor() { y = x == 5 ? 1 : 2; x = 5; }', reader, '}')).toEqual([])
	expect(single('contract A {', 'uint256 public immutable x; uint256 public immutable y;', 'constructor() { y = g(); x = 5; }', 'function g() public view returns (uint256) { if (x == 5) return 1; return 2; }', '}')).toEqual([])
	expect(
		single(
			'abstract contract B { uint256 public immutable y; constructor() { y = f(); } function f() internal view virtual returns (uint256); }',
			'contract A is B {',
			'uint256 public immutable x;',
			'constructor() { x = 5; }',
			'function f() internal view override returns (uint256) { if (x == 5) return 1; return 2; }',
			'}',
		),
	).toEqual([])
})

test('constructor arguments do not fold for contracts TypeScript may deploy outside the given deployments', () => {
	const files = {
		'Example.sol': [
			'contract Pool { uint256 public immutable fee; constructor(uint256 _fee) { fee = _fee; } function charge(uint256 amount) external view returns (uint256) { if (fee == 0) return amount; return amount - amount / fee; } }',
			'contract Factory { function make() external returns (Pool) { return new Pool(30); } }',
		].join('\n'),
	}
	const offChain = (deployedNames: readonly string[]) => ({ isDeployedByName: () => true, isConsumedByName: (name: string) => ['charge', 'make', ...deployedNames].includes(name), testReadsOf: () => [] })
	expect(scan(files, undefined, { offChain: offChain(['Factory']) })).toEqual([['constant-condition', 1]])
	expect(scan(files, undefined, { offChain: offChain(['Factory', 'Pool']) })).toEqual([])
	// A contract the given deployments include is assumed to be deployed outside Solidity only as they record.
	expect(scan(files, undefined, { offChain: offChain(['Factory', 'Pool']), deployments: new Map([['Example.sol:Pool', [{ label: 'sepolia yes', values: [30n] }]]]) })).toEqual([['constant-condition', 1]])
})
