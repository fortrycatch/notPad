import config from '../config.js'

interface AuthConfig {
  allowRegister?: boolean
  tokenTtlDays?: number
}

function getAuthConfig(): AuthConfig {
  return (config as { auth?: AuthConfig }).auth ?? {}
}

export function isRegistrationAllowed(): boolean {
  if (process.env.ALLOW_REGISTER !== undefined) {
    return process.env.ALLOW_REGISTER.toLowerCase() !== 'false'
  }
  return getAuthConfig().allowRegister ?? true
}

export function getTokenTtlMs(): number {
  const raw = process.env.TOKEN_TTL_DAYS !== undefined
    ? Number(process.env.TOKEN_TTL_DAYS)
    : (getAuthConfig().tokenTtlDays ?? 90)
  if (!Number.isFinite(raw) || raw <= 0) return 0
  return raw * 24 * 60 * 60 * 1000
}
