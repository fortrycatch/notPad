import type { CreateExpressContextOptions } from '@trpc/server/adapters/express'
import { auth } from '../solt.js'
import { groupMemberData } from '../utils/sqlData.js'

function readUserAgent(req: CreateExpressContextOptions['req']): string | null {
    const raw = req.headers['user-agent']
    if (typeof raw !== 'string' || raw.length === 0) return null
    return raw.length > 512 ? raw.slice(0, 512) : raw
}

function readClientIp(req: CreateExpressContextOptions['req']): string {
    const forwarded = req.headers['x-forwarded-for']
    if (typeof forwarded === 'string' && forwarded.length > 0) {
        return forwarded.split(',')[0].trim()
    }
    return req.socket?.remoteAddress || req.ip || 'unknown'
}

async function createContext(opts: CreateExpressContextOptions) {
    const userAgent = readUserAgent(opts.req)
    const clientIp = readClientIp(opts.req)
    const authContext = await auth(opts)
    if (!authContext.ok) {
        return {
            authenticated: false,
            user_id: null as string | null,
            tokenHash: null as string | null,
            userAgent,
            clientIp,
            group_id: null as string | null,
            group_role: null as string | null,
            group_access_denied: false,
        }
    }

    let group_id: string | null = null
    let group_role: string | null = null
    let group_access_denied = false
    const rawGroupId = opts.req.headers['x-group-id']
    if (typeof rawGroupId === 'string' && rawGroupId.length > 0) {
        const membership = await groupMemberData.getMembership(rawGroupId, authContext.user_id!)
        if (membership) {
            group_id = rawGroupId
            group_role = membership.role
        } else {
            group_access_denied = true
        }
    }

    return {
        authenticated: authContext.ok,
        user_id: authContext.user_id,
        tokenHash: authContext.tokenHash,
        userAgent,
        clientIp,
        group_id,
        group_role,
        group_access_denied,
    }
}

export type Context = Awaited<ReturnType<typeof createContext>>;
export { createContext };