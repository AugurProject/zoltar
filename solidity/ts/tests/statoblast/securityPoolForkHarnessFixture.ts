import { encodeDeployData, type Hex } from '@zoltar/core-shared/evm/ethereum'
import {
	test_statoblast_CapitalLedgerHarness_CapitalLedgerTestComponents as componentsArtifact,
	test_statoblast_SecurityPoolForkHarness_SecurityPoolForkHarness as rootArtifact,
	test_statoblast_SecurityPoolForkHarness_SecurityPoolForkZoltarMock as zoltarArtifact,
	statoblast_securityPool_repair_SecurityPoolRepairAuction_SecurityPoolRepairAuction as auctionArtifact,
} from '../../types/contractArtifact'
import { deployCapitalImplementations, deployForkCoordinator, deployReporterLedger, deploySettlement, deploySettlementBook } from '../../testSupport/boundClones'
import { writeContractAndWait, type WriteClient } from '../../testSupport/simulator/utils/clients'

/** Deploys the security pool fork harness root with the real capital, settlement, book, reporter, and fork-coordinator modules, and returns its universe-zero capital ledger. */
export async function deploySecurityPoolForkHarness(owner: WriteClient) {
	const deploy = async (label: string, data: Hex) => {
		const receipt = await owner.waitForTransactionReceipt({ hash: await owner.sendTransaction({ data }) })
		if (receipt.contractAddress === undefined) throw new Error(`Fork harness deployment address missing: ${label}`)
		return receipt.contractAddress
	}
	const zoltar = await deploy('zoltar mock', `0x${zoltarArtifact.evm.bytecode.object}`)
	const { capital: capitalImplementation, lifecycle, repairAuction, commitments, fees } = await deployCapitalImplementations(owner)
	const components = await deploy('capital test components', encodeDeployData({ abi: componentsArtifact.abi, bytecode: `0x${componentsArtifact.evm.bytecode.object}`, args: [capitalImplementation, lifecycle, repairAuction, commitments, fees] }))
	const auction = await deploy('security pool repair auction implementation', `0x${auctionArtifact.evm.bytecode.object}`)
	const root = await deploy('fork harness root', encodeDeployData({ abi: rootArtifact.abi, bytecode: `0x${rootArtifact.evm.bytecode.object}`, args: [zoltar, components, auction] }))
	const collateral = await owner.readContract({ abi: rootArtifact.abi, address: root, functionName: 'collateralToken' })
	const engine = await deploySettlement(owner, root, collateral)
	const book = await deploySettlementBook(owner, engine, 10n ** 12n, 1)
	const reporter = await deployReporterLedger(owner, root, zoltar)
	const forks = await deployForkCoordinator(owner, root, zoltar, 0n)
	await writeContractAndWait(owner, () => owner.writeContract({ abi: rootArtifact.abi, address: root, functionName: 'initialize', args: [engine, book, reporter, forks] }))
	const capital = await owner.readContract({ abi: rootArtifact.abi, address: root, functionName: 'capitalLedger', args: [0n] })
	return { zoltar, root, engine, forks, capital }
}
