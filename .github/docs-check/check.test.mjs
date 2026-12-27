import test from 'node:test'
import assert from 'node:assert/strict'
import { check } from './check.mjs'

const base = new Map([
  ['README.md','# About v2.1.5\n\n![Preview](docs/demo.png)\n\n[Help](README.zh-TW.md#說明)\n'],
  ['README.zh-TW.md','# 說明\n\n下載 v2.1.5\n\n<img src="docs/demo.png" alt="範例">\n'],
  ['docs/demo.png','asset'],
  ['CHANGELOG.md','# Changes\n\n## 2.1.5\n\n## 2.1\n']
])
const offline = async () => { throw Error('HTTP 404') }
test('valid bilingual documentation and historical two-part versions', async () => {
  assert.deepEqual(await check(base,offline),[])
})
for (const [name,file,from,to,expected] of [
  ['heading','README.md','# About','#About',/MD0/],
  ['local link','README.md','README.zh-TW.md','gone.md',/missing link target/],
  ['anchor','README.md','#說明','#gone',/missing anchor/],
  ['remote link','README.md','README.zh-TW.md#說明','https://github.com/gone',/HTTP 404/],
  ['Markdown image','README.md','demo.png','gone.png',/missing image/],
  ['HTML screenshot','README.zh-TW.md','demo.png','gone.png',/missing image/],
  ['empty asset','docs/demo.png','asset','',/missing image/],
  ['translated version','README.zh-TW.md','v2.1.5','v2.1.4',/expected version/],
  ['build command','README.md','v2.1.5','v2.1.5 ScreenSnip-Mac-2.1.4.zip',/expected version/],
  ['format','CHANGELOG.md','## 2.1\n','## 2.x\n',/invalid version/],
  ['duplicate','CHANGELOG.md','## 2.1\n','## 2.1.5\n',/duplicate/],
  ['numeric order','CHANGELOG.md','## 2.1\n','## 2.1.10\n',/unordered/]
]) {
  test(name,async () => {
    const files = new Map(base)
    files.set(file,files.get(file).replace(from,to))
    assert.match((await check(files,offline)).join('\n'),expected)
  })
}

for (const [name, body, expected] of [
  ['heading jump', '### Jump', /MD001/],
  ['second title', '# Again', /MD025/],
  ['empty heading', '## ', /empty heading/],
  ['open fence', '```js\nconst x = 1', /unclosed code fence/],
  ['short closing fence', '~~~~\ntext\n~~~', /unclosed code fence/],
  ['short row', '| A | B |\n|---|---|\n| one |', /column count/],
  ['long row', 'A | B\n---|---\na | b | c', /column count/],
  ['unexpected HTML', '<script>test</script>', /MD033/],
  ['valid fenced example', '```md\n#Example\n<script>\n````', null],
  ['escaped pipe', '| A | B |\n|---|---|\n| one\\|two | three |', null],
  ['math as text', 'Inline $a + b$ and display math.\n\n$$\nx^2\n$$', null]
]) {
  test(name, async () => {
    const files = new Map(base)
    files.set('docs/sample.md', '# Sample\n\n' + body + '\n')
    const errors = await check(files, offline)
    if (expected) assert.match(errors.join('\n'), expected)
    else assert.deepEqual(errors, [])
  })
}
