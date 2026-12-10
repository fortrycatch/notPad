import rawConfig from '../config.js'

export interface DbConfig {
  host?: string
  port?: number
  user?: string
  password?: string
  database?: string
}

export interface AliOssConfig {
  accessKeyId?: string
  accessKeySecret?: string
  endpoint?: string
  region?: string
  bucket?: string
  publicHost?: string
  paths?: {
    image?: string
    file?: string
  }
}

export interface JinaConfig {
  apiKey?: string
}

export interface AuthConfig {
  allowRegister?: boolean
  tokenTtlDays?: number
}

export interface AppConfig {
  port?: number
  db?: DbConfig
  aliOss?: AliOssConfig
  jina?: JinaConfig
  auth?: AuthConfig
}

const appConfig = (rawConfig ?? {}) as AppConfig

export function getServerPort(): number {
  return appConfig.port ?? 4000
}

export function getDbConfig(): Required<DbConfig> {
  const db = appConfig.db ?? {}
  return {
    host: db.host ?? 'localhost',
    port: db.port ?? 3306,
    user: db.user ?? 'root',
    password: db.password ?? '',
    database: db.database ?? 'notpad',
  }
}

export function getAliOssConfig(): AliOssConfig {
  return appConfig.aliOss ?? {}
}

export function getJinaApiKey(): string {
  return process.env.JINA_API_KEY ?? appConfig.jina?.apiKey ?? ''
}

function getAuthConfig(): AuthConfig {
  return appConfig.auth ?? {}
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
