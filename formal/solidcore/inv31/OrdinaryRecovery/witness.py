"""Price a normal maximum-budget recovery using the repository's existing positive fixture."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shlex
import subprocess
import tempfile

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[3]
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--solc', required=True)
parser.add_argument('--built-project', type=Path, help='reuse a matching source tree and exact build')
args = parser.parse_args()
temporary = tempfile.TemporaryDirectory(prefix='inv31-production-witness-')
project = args.built_project or Path(temporary.name)
if args.built_project is None:
    archive = subprocess.check_output(['git', 'archive', 'HEAD', 'solidity/contracts', 'solidity/ts',
                                        'solidity/package.json', 'solidity/tsconfig.json', 'solidity/bunfig.toml'], cwd=ROOT)
    subprocess.run(['tar', '-x', '-C', str(project)], input=archive, check=True)
    for folder in ('node_modules', 'shared', 'ui'):
        (project / folder).symlink_to(ROOT / folder, target_is_directory=True)
    (project / 'solidity/node_modules').symlink_to(ROOT / 'solidity/node_modules', target_is_directory=True)
    subprocess.run(['bun', './ts/compile.ts'], cwd=project / 'solidity', check=True,
                   env={**os.environ, 'ZOLTAR_SOLC_NATIVE_PATH': args.solc})
deployed = json.loads((project / 'solidity/artifacts/Contracts.json').read_text())['contracts'][
    'contracts/statoblast/SharedPoolPriceFeed.sol']['SharedPoolPriceFeed']['evm']['deployedBytecode']
digest = hashlib.sha256(bytes.fromhex(deployed['object'])).hexdigest()
assert digest == 'c8aa28da4372e6eeeb150a5e5c5554a54272745b3a9eb135354ea55eaede6049', digest
CASE = project / 'solidity/ts/tests/statoblast/sharedPriceFeedBaseFeeDeferral.test.ts'
SOURCE = CASE.read_text()
TEST = "test('recovery at the ceiling accepts the settled price at its original timestamp and runs the sponsor operations'"


def once(source, old, new):
    assert source.count(old) == 1, old
    return source.replace(old, new)


setup = SOURCE[:SOURCE.index("\n\ttest(")]
case = SOURCE[SOURCE.index(TEST):].split("\n\ttest(", 1)[0]
setup = once(setup, 'gasLimit: 500_000,', 'gasLimit: 5_900_000,')
setup = once(setup, 'gasLimit: 600_000,', 'gasLimit: 6_000_000,')
case = once(case, 'gas: 5_000_000n', 'gas: 16_777_216n')
guard_assertions = """
        const tx = await sponsor.getTransaction({ hash: receipt.transactionHash })
        expect(tx.gas).toBe(16_777_216n)
        const trace = await fixture.base.mockWindow.requestRaw({
            method: 'debug_traceTransaction',
            params: [receipt.transactionHash, { tracer: 'callTracer' }]
        })
        if (!trace || typeof trace !== 'object' || !('calls' in trace) || !Array.isArray(trace.calls))
            throw new Error('Missing clone call trace')
        const frame = trace.calls[0]
        if (frame?.type !== 'DELEGATECALL' || frame.error) throw new Error('Missing successful implementation frame')
        const start = BigInt(frame.gas)
        const spent = BigInt(frame.gasUsed)
        const cloneCode = await sponsor.getCode({ address: feed.address })
        if (!cloneCode?.startsWith('0x363d3d373d3d3d363d73')) throw new Error('Unrecognized feed clone')
        expect(frame.to.toLowerCase()).toBe('0x' + cloneCode.slice(22, 62).toLowerCase())
        const implementation = await sponsor.getCode({ address: frame.to })
        if (!implementation) throw new Error('Missing installed implementation')
        const normalized = Uint8Array.fromHex(implementation.slice(2))
        for (const [start, length] of IMMUTABLE_RANGES) normalized.fill(0, start, start + length)
        expect(new Bun.CryptoHasher('sha256').update(normalized).digest('hex')).toBe('PRODUCTION_DIGEST')
        const steps = await fixture.base.mockWindow.requestRaw({
            method: 'debug_traceTransaction',
            params: [receipt.transactionHash, { disableStack: true, disableMemory: true, disableStorage: true }]
        })
        if (!steps || typeof steps !== 'object' || !('structLogs' in steps) || !Array.isArray(steps.structLogs))
            throw new Error('Missing recovery step trace')
        const first = steps.structLogs.find(log => log.depth === 2 && log.pc === 0)
        const guard = steps.structLogs.find(log => log.depth === 2 && log.pc === 15738 && log.op === 'GAS')
        if (!first || !guard) throw new Error('Missing production dispatch entry sample')
        const available = BigInt(guard.gas) - 2n
        const prefix = BigInt(first.gas) - available
        expect(start).toBe(BigInt(first.gas))
        expect(start).toBeGreaterThanOrEqual(16_490_325n)
        expect(start - spent).toBeGreaterThan(6_180_547n)
        expect(prefix).toBeLessThanOrEqual(610_000n)
        console.log('Canonical recovery gas', JSON.stringify({
            implementationEntry: String(start), implementationUsed: String(spent),
            batchEntry: String(available), prefix: String(prefix), transactionUsed: String(receipt.gasUsed)
        }))
"""
ranges = [[r['start'], r['length']] for refs in deployed['immutableReferences'].values() for r in refs]
guard_assertions = guard_assertions.replace('IMMUTABLE_RANGES', json.dumps(ranges)).replace('PRODUCTION_DIGEST', digest)
case = once(case, 'expect(feedEvents(receipt.logs, feed.address))',
            guard_assertions + '\n\t\texpect(feedEvents(receipt.logs, feed.address))')
with tempfile.TemporaryDirectory(dir=HERE) as name:
    folder = Path(name)
    source = setup + '\n\t' + case + '\n})\n'
    def relocate(m):
        return "from '" + os.path.relpath((CASE.parent / m[1]).resolve(), folder) + "'"
    source = re.sub(r"from '(\.[^']+)'", relocate, source)
    test = folder / 'recovery.test.ts'
    test.write_text(source)
    anvil = ROOT / 'node_modules/.bin/anvil'
    wrapper = folder / 'anvil-steps'
    wrapper.write_text('#!/bin/sh\nexec ' + shlex.quote(str(anvil)) + ' "$@" --steps-tracing\n')
    wrapper.chmod(0o700)
    subprocess.run(['bun', './tooling/testing/bun-test.mts', './' + str(test.relative_to(ROOT))], cwd=ROOT, check=True,
                   env={**os.environ, 'ANVIL_BIN': str(wrapper)})
