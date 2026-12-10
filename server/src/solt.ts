import type { CreateExpressContextOptions } from '@trpc/server/adapters/express'
import { tokenData } from './utils/sqlData.js'

async function auth(
  opts: CreateExpressContextOptions
): Promise<{ ok: boolean; user_id: string | null; tokenHash: string | null }> {
    try {
        const { req } = opts;
        const token = req.headers.token as string | undefined;
        
        if (!token || typeof token !== 'string') {
            return {
                ok: false,
                user_id: null,
                tokenHash: null
            };
        }
        
        const result = await tokenData.verifyToken(token);
        if (!result.ok) {
            return {
                ok: false,
                user_id: null,
                tokenHash: null
            };
        }
        return {
            ok: true,
            user_id: result.user_id,
            tokenHash: result.tokenHash
        };
    } catch (error) {
        console.error('认证失败:', error);
        return {
            ok: false,
            user_id: null,
            tokenHash: null
        };
    }
}

export { auth };