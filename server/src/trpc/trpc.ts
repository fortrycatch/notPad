import { initTRPC , TRPCError } from '@trpc/server';
import type { Context } from './context.js';

const t = initTRPC.context<Context>().create();

const needAuth = t.procedure.use(async ({ ctx, next }) => {
    if (!ctx.authenticated) {
        throw new TRPCError({ code: 'UNAUTHORIZED' });
    }
    return next({ ctx });
})

const needWorkspace = needAuth.use(async ({ ctx, next }) => {
    if (ctx.group_access_denied) {
        throw new TRPCError({ code: 'FORBIDDEN', message: '无权访问该群组或群组不存在' });
    }
    return next({ ctx });
})

const needGroupEditor = needWorkspace.use(async ({ ctx, next }) => {
    if (ctx.group_id && !['owner', 'admin', 'editor'].includes(ctx.group_role!))
        throw new TRPCError({ code: 'FORBIDDEN', message: '权限不足' });
    return next({ ctx });
})

const needGroupAdmin = needWorkspace.use(async ({ ctx, next }) => {
    if (ctx.group_id && !['owner', 'admin'].includes(ctx.group_role!))
        throw new TRPCError({ code: 'FORBIDDEN', message: '权限不足' });
    return next({ ctx });
})

export const router = t.router;
export const publicPro = t.procedure;
export { needAuth, needWorkspace, needGroupEditor, needGroupAdmin }