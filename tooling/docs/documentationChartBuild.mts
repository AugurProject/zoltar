import path from 'node:path'
import { repositoryRoot } from '../repo/root.mts'

import { createDiagramLayouts } from '../../docs/charts/diagramLayout'
import type { DiagramLayoutSpec, DiagramPlotSpec, DiagramPlotText } from '../../docs/charts/diagramTypes'

const entrypoint = path.join(repositoryRoot, 'docs/charts/chartRuntime.ts')
const virtualLayoutsModule = 'virtual:diagram-layouts'

const diagramTextStyles = {
	'elk-edge-label': { fontSize: 11, fontWeight: 700 },
	'elk-panel-description': { fontSize: 11, fontWeight: 500 },
	'svg-label': { fontSize: 17, fontWeight: 800 },
	'svg-small': { fontSize: 13, fontWeight: 650 },
}

function diagramPlotText(text: string, className: keyof typeof diagramTextStyles, x: number, y: number, textAnchor: DiagramPlotText['textAnchor'] = 'middle', nodeId?: string): DiagramPlotText {
	return { ...diagramTextStyles[className], className, ...(nodeId === undefined ? {} : { nodeId }), text: text.trim(), textAnchor, x, y }
}

function diagramPlotSpec({ ariaDescription, ariaLabel, edges, height, nodes, panels, width }: DiagramLayoutSpec): DiagramPlotSpec {
	const rectangles: DiagramPlotSpec['rectangles'] = []
	const lines: DiagramPlotSpec['lines'] = []
	const texts: DiagramPlotSpec['texts'] = []
	for (const { description, height, title, width, x, y } of panels) {
		rectangles.push({ className: 'elk-panel', height, rx: 14, width, x, y })
		if (title !== undefined) texts.push(diagramPlotText(title, 'svg-label', x + 18, y + 19, 'start'))
		if (description !== undefined) texts.push(diagramPlotText(description, 'elk-panel-description', x + 18, y + 39, 'start'))
	}
	for (const { className, dashed, id, label, labelX, labelY, points } of edges) {
		lines.push({ className, id, points, ...(dashed ? { strokeDasharray: '6,5' } : {}) })
		if (label !== undefined && labelX !== undefined && labelY !== undefined) texts.push(diagramPlotText(label, 'elk-edge-label', labelX, labelY))
	}
	for (const { className, details, height, id, title, width, x, y } of nodes) {
		rectangles.push({ className, height, nodeId: id, rx: 10, width, x, y })
		const centerX = x + width / 2
		const titleY = y + height / 2 - details.length * 9
		texts.push(diagramPlotText(title, 'svg-label', centerX, titleY, 'middle', id))
		for (const [index, detail] of details.entries()) texts.push(diagramPlotText(detail, 'svg-small', centerX, titleY + 21 + index * 17, 'middle', id))
	}
	return { ariaDescription, ariaLabel, height, lines, rectangles, texts, width }
}

export async function buildDocumentationChartBundle(): Promise<string> {
	const layouts = await createDiagramLayouts()
	const chartSpecs = Object.fromEntries(Object.entries(layouts).map(([chartId, layout]) => [chartId, diagramPlotSpec(layout)]))
	const result = await Bun.build({
		entrypoints: [entrypoint],
		minify: true,
		plugins: [
			{
				name: 'documentation-elk-layouts',
				setup(build) {
					build.onResolve({ filter: /^virtual:diagram-layouts$/ }, () => ({ namespace: 'documentation-elk-layouts', path: virtualLayoutsModule }))
					build.onLoad({ filter: /.*/, namespace: 'documentation-elk-layouts' }, () => ({ contents: `export default ${JSON.stringify(chartSpecs)}`, loader: 'js' }))
				},
			},
		],
		target: 'browser',
	})
	if (!result.success) throw new AggregateError(result.logs, 'Could not build documentation charts')
	const output = result.outputs.find(candidate => candidate.kind === 'entry-point')
	if (output === undefined) throw new Error('Documentation chart build did not produce an entry-point')
	return output.text()
}
