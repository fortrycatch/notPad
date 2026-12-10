/**
 * 仅允许 http / https（以及可选的站内相对路径 /...），拦截 javascript: / data: / vbscript: 等危险协议。
 */
export function sanitizeSafeUrl(raw: string | null | undefined, allowRelative = true): string {
  const trimmed = (raw ?? '').trim()
  if (!trimmed) return ''

  if (allowRelative && trimmed.startsWith('/') && !trimmed.startsWith('//')) {
    return trimmed
  }

  try {
    const parsed = new URL(trimmed)
    if (parsed.protocol === 'http:' || parsed.protocol === 'https:') {
      return parsed.toString()
    }
  } catch {
    // invalid URL
  }

  return ''
}
