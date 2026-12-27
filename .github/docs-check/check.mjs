import { lint } from 'markdownlint/promise'
import MarkdownIt from 'markdown-it'
import Slugger from 'github-slugger'
import { posix as path } from 'node:path'

const parser = new MarkdownIt({ html: true })
const readmes = ['README.md', 'README.zh-TW.md']

export async function check(files, probe) {
  const errors = []
  const docs = Object.fromEntries([...files].filter(([f]) => f.endsWith('.md')))
  // Preserve bilingual prose, bold labels, literal "cd " and compact tables.
  const config = { MD013:false, MD036:false, MD038:false, MD060:false,
    MD033:{allowed_elements:['img','a']} }
  for (const [file, issues] of Object.entries(await lint({strings:docs, config}))) {
    for (const e of issues) errors.push(`${file}:${e.lineNumber} ${e.ruleNames[0]} ${e.ruleDescription}`)
  }

  const links = [], anchors = new Map(), versions = []
  for (const [file, source] of Object.entries(docs)) {
    const slugger = new Slugger(), ids = new Set()
    anchors.set(file, ids)
    const tokens = parser.parse(source, {})
    const add = (url, image) => links.push({file,url,image})
    function visit(t) {
      if (t.type === 'image') add(t.attrGet('src'), true)
      if (t.type === 'link_open') add(t.attrGet('href'), false)
      if (t.type.startsWith('html_')) {
        for (const m of t.content.matchAll(/<(img|a)\b[^>]*?\s(?:src|href)\s*=\s*["']([^"']*)["']/gi))
          add(m[2], m[1].toLowerCase() === 'img')
      }
      t.children?.forEach(visit)
    }
    tokens.forEach((t,i) => {
      if (t.type === 'heading_open') {
        const title = tokens[i+1].content
        ids.add(slugger.slug(title))
        if (file === 'CHANGELOG.md' && t.tag === 'h2') versions.push(title)
      }
      visit(t)
    })
  }
  const remote = new Set()
  for (const {file,url,image} of links) {
    if (/^https?:\/\//i.test(url)) { remote.add(url); continue }
    if (/^mailto:/i.test(url)) continue
    try {
      const [ref, fragment] = url.split('#')
      const name = decodeURIComponent(ref.split('?')[0])
      const target = name ? path.join(path.dirname(file),name) : file
      if (!url || !files.has(target) || (image && !files.get(target).length))
        errors.push(`${file}: missing ${image ? 'image' : 'link target'} ${url}`)
      else if (fragment && !anchors.get(target)?.has(decodeURIComponent(fragment)))
        errors.push(`${file}: missing anchor ${url}`)
    } catch { errors.push(`${file}: invalid URL ${url}`) }
  }
  for (const file of readmes) {
    if (!links.some(l => l.file === file && l.image)) errors.push(`${file}: missing screenshot`)
    const tags = [...(docs[file] || '').matchAll(/(?:\bv|ScreenSnip-(?:Mac-)?)(\d+\.\d+\.\d+)\b/g)]
    if (!tags.length || tags.some(m => m[1] !== versions[0]))
      errors.push(`${file}: expected version ${versions[0]} from CHANGELOG.md`)
  }
  // Older entries use major.minor. Treat omitted patch numbers as zero.
  if (!versions.length) errors.push('CHANGELOG.md: missing versions')
  let last
  for (const v of versions) {
    if (!/^(0|[1-9]\d*)(\.(0|[1-9]\d*)){1,2}$/.test(v))
      errors.push(`CHANGELOG.md: invalid version ${v}`)
    const parts = v.split('.').map(Number)
    if (parts.length === 2) parts.push(0)
    if (last) {
      const i = parts.findIndex((n,i) => n !== last[i])
      if (i < 0 || parts[i] > last[i]) errors.push(`CHANGELOG.md: duplicate or unordered version ${v}`)
    }
    last = parts
  }
  for (const url of remote) {
    try { await probe(url) } catch (e) { errors.push(`${url}: ${e.message}`) }
  }
  return errors
}
