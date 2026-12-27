// markdown-it accepts incomplete fences and normalizes short/long table rows.
// Inspect their original lines before that information is lost.
function columns(line) {
  const row = line.trim().replace(/^\|/, '').replace(/(?<!\\)\|$/, '')
  return row.split(/(?<!\\)\|/).length
}

export function checkFormat(file, source, tokens) {
  const lines = source.split(/\r?\n/)
  const errors = []
  const report = (i, message) => errors.push(`${file}:${i+1} ${message}`)
  let previous = 0
  let width
  for (const [index, token] of tokens.entries()) {
    const [start, end] = token.map ?? []
    switch (token.type) {
      case 'heading_open': {
        const level = Number(token.tag.slice(1))
        if (level > previous + 1) report(start, 'MD001 skipped heading level')
        if (level === 1 && previous) report(start, 'MD025 multiple top-level headings')
        if (!tokens[index+1].content.trim()) report(start, 'empty heading')
        previous = level
        break
      }
      case 'paragraph_open':
        for (let i = start; i < end; i++) {
          if (/^ {0,3}#{1,6}[^#\s]/.test(lines[i])) report(i, 'MD018 missing space after heading marker')
        }
        break
      case 'fence': {
        const marker = token.markup
        const last = lines[end-1].replace(/^(?:\s*>\s*)*/, '').trim()
        if (end <= start + 1 || !last.startsWith(marker) || [...last].some(c => c !== marker[0]))
          report(start, 'unclosed code fence')
        break
      }
      case 'table_open':
        width = columns(lines[start])
        break
      case 'tr_open':
        if (columns(lines[start]) !== width) report(start, 'inconsistent table column count')
        break
    }
    for (const part of token.children ?? [token]) {
      if (part.type.startsWith('html_') && /<\/?(?!img\b|a\b)[a-z]/i.test(part.content))
        report(start, 'MD033 unexpected HTML element')
    }
  }
  if (!previous) report(0, 'MD041 missing document heading')
  return errors
}
