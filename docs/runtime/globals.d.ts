interface StatoblastDocumentationSection {
	id: string
	title: string
}

interface StatoblastDocumentationPage {
	path: string
	section: string
	topic: string
	title: string
	summary: string
	keywords: string[]
}

interface StatoblastDocumentationData {
	sections: StatoblastDocumentationSection[]
	pages: StatoblastDocumentationPage[]
}

interface StatoblastDocumentationSearchEntry {
	fragment: string
	heading: string
	path: string
	text: string
}

interface Window {
	statoblastDocs?: unknown
	statoblastDocsSearch?: unknown
}
