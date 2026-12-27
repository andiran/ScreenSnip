import { execFileSync } from 'node:child_process'
import { readFileSync, lstatSync } from 'node:fs'
import { check } from './check.mjs'

const files = new Map()
for (const f of execFileSync('git',['ls-files','-z'],{encoding:'utf8'}).split('\0')) {
  if (!f || !lstatSync(f,{throwIfNoEntry:false})?.isFile()) continue
  files.set(f, f.endsWith('.md') ? readFileSync(f,'utf8') : lstatSync(f).size ? 'asset' : '')
}

// Only contact known documentation hosts, including each redirect hop.
async function probe(link) {
  let url = new URL(link)
  for (let i=0; i<5; i++) {
    if (url.protocol !== 'https:' || !['github.com','codeload.github.com'].includes(url.host))
      throw Error('unapproved documentation host or protocol')
    const res = await fetch(url,{method:'HEAD',redirect:'manual',signal:AbortSignal.timeout(15000)})
    if (res.ok) { console.log(res.status,link); return }
    if (res.status >= 300 && res.status < 400 && res.headers.has('location'))
      url = new URL(res.headers.get('location'),url)
    else throw Error('HTTP '+res.status)
  }
  throw Error('too many redirects')
}
const errors = await check(files,probe)
if (errors.length) { console.error(errors.join('\n')); process.exitCode=1 }
else console.log('PASS: Markdown, links, screenshots, bilingual versions and changelog')
