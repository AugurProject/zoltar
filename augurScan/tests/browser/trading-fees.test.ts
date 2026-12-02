import { expect } from 'bun:test'
import { withBrowserPage } from '../../../tooling/ui/browserSmoke.mts'
import { browserTest, origin, qaViewports } from './browser-test.ts'

for (const viewport of qaViewports) {
	browserTest(`Trading fees retain exact input outcomes in both activity windows at ${viewport.width}px`, async () => {
		await withBrowserPage(`${origin}/operations/trading/0x1111111111111111111111111111111111111111?demo=1&chainId=1`, viewport, async session => {
			await session.waitFor("document.body?.innerText.includes('24-hour activity')")
			const text = String(await session.evaluate('document.body.innerText'))
			expect(text).toContain('0.054 YES / 0 NO nominal fees')
			expect(text).toContain('0.273 YES / 0 NO nominal fees')
			expect(text).toContain('0.003 YES nominal fee')
		})
	})
}
