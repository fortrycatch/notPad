import { useMainStore } from '../store/mainStore'

export function getOssPublicHost(): string {
  const mainStore = useMainStore()
  return mainStore.ossPublicHost.replace(/\/+$/, '')
}

/**
 * 将相对 OSS 对象路径或完整 URL 统一解析为可访问的完整 URL。
 * 优先使用服务端直接返回的 publicUrl；若仅有相对路径则拼接服务端配置的 ossPublicHost。
 */
export function resolveAssetUrl(raw: string | null | undefined, publicUrl?: string | null): string {
  const preferred = (publicUrl ?? '').trim()
  if (preferred) return preferred

  const trimmed = (raw ?? '').trim()
  if (!trimmed) return ''
  if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
    return trimmed
  }

  const host = getOssPublicHost()
  const cleanPath = trimmed.replace(/^\/+/, '')
  return host ? `${host}/${cleanPath}` : `/${cleanPath}`
}

export function isOssAssetUrl(fullUrl: string): boolean {
  const host = getOssPublicHost()
  if (!host || !fullUrl) return false
  return fullUrl.startsWith(`${host}/`) || fullUrl === host
}

/**
 * 为当前实例 OSS 图片附加缩略图缩放参数；非 OSS 域名或 SVG 原样返回。
 */
export function withOssImageResize(
  raw: string | null | undefined,
  width: number,
  publicUrl?: string | null
): string {
  const full = resolveAssetUrl(raw, publicUrl)
  if (!full) return ''
  if (!isOssAssetUrl(full)) return full
  if (/\.svg(?:[?#].*)?$/i.test(full)) return full
  const sep = full.includes('?') ? '&' : '?'
  return `${full}${sep}x-oss-process=image/resize,w_${width}`
}
