import { router, publicPro, needAuth } from '../trpc/trpc.js';
import { TRPCError } from '@trpc/server';
import { z } from 'zod';
import { userData, tokenData } from '../utils/sqlData.js';
import { hashPassword, verifyPassword } from '../utils/password.js';
import { RateLimiter } from '../utils/rateLimit.js';
import { isRegistrationAllowed } from '../utils/configHelper.js';

const registerLimiter = new RateLimiter({ maxHits: 5, windowMs: 60 * 60_000 });
const loginIpLimiter = new RateLimiter({ maxHits: 30, windowMs: 15 * 60_000 });
const loginFailLimiter = new RateLimiter({ maxHits: 10, windowMs: 15 * 60_000 });

export default router({
    register: publicPro.input(z.object({
        user_id: z.string().trim().min(1, '用户ID不能为空').max(36, '用户ID最多36位'),
        name: z.string().trim().min(1, '昵称不能为空').max(255),
        email: z.string().trim().email('邮箱格式不正确').max(255),
        password: z.string().min(6, '密码长度至少6位').max(128)
    })).mutation(async ({ input, ctx }) => {
        if (!isRegistrationAllowed()) {
            return {
                success: false,
                message: '当前已关闭新用户注册'
            };
        }

        registerLimiter.consume(ctx.clientIp, '注册过于频繁，请稍后再试');

        try {
            // 检查用户ID是否已被注册
            const existingUserById = await userData.getUserById(input.user_id);
            if (existingUserById) {
                return {
                    success: false,
                    message: '该用户ID已被注册'
                };
            }
            
            // 检查邮箱是否已被注册
            const existingUserByEmail = await userData.getUserByEmail(input.email);
            if (existingUserByEmail) {
                return {
                    success: false,
                    message: '该邮箱已被注册'
                };
            }
            
            // name是昵称，可以重复，不需要检查
            
            // 创建用户（使用用户提供的user_id）
            const user = await userData.createUser(
                input.user_id,
                input.name,
                input.email,
                input.password
            );
            
            if (!user) {
                return {
                    success: false,
                    message: '注册失败，请稍后重试'
                };
            }
            
            const token = await tokenData.createToken(user.id, ctx.userAgent);
            
            return {
                success: true,
                token,
                user: {
                    id: user.id,
                    name: user.name,
                    email: user.email
                },
                message: '注册成功'
            };
        } catch (error: any) {
            console.error('注册失败:', error);
            if (error?.code === 'ER_DUP_ENTRY') {
                return {
                    success: false,
                    message: '用户ID或邮箱已被注册'
                };
            }
            return {
                success: false,
                message: error.message || '注册失败，请稍后重试'
            };
        }
    }),
    login: publicPro.input(z.object({
        username: z.string().trim().min(1),
        password: z.string().min(1)
    })).mutation(async ({ input, ctx }) => {
        loginIpLimiter.consume(ctx.clientIp, '登录尝试过于频繁，请15分钟后再试');
        const failKey = `${ctx.clientIp}:${input.username.toLowerCase()}`;
        loginFailLimiter.assertAllowed(failKey, '密码错误次数过多，请15分钟后再试');

        try {
            // 先尝试通过用户ID查找用户
            let user = await userData.getUserById(input.username);
            
            // 如果没找到，再尝试通过邮箱查找
            if (!user) {
                user = await userData.getUserByEmail(input.username);
            }
            
            // 如果用户不存在，返回失败
            if (!user) {
                loginFailLimiter.recordHit(failKey);
                return {
                    success: false,
                    token: null,
                    message: '用户ID/邮箱或密码错误'
                };
            }
            
            // 验证密码（兼容历史 SHA256 并在通过后自动升级为 scrypt）
            const check = await verifyPassword(input.password, user.password);
            if (!check.valid) {
                loginFailLimiter.recordHit(failKey);
                return {
                    success: false,
                    token: null,
                    message: '用户ID/邮箱或密码错误'
                };
            }

            loginFailLimiter.reset(failKey);

            if (check.needsUpgrade) {
                const upgraded = await hashPassword(input.password);
                userData.updatePassword(user.id, upgraded).catch((err) => {
                    console.error('升级用户密码哈希失败:', err);
                });
            }
            
            const token = await tokenData.createToken(user.id, ctx.userAgent);
            
            return {
                success: true,
                token,
                user: {
                    id: user.id,
                    name: user.name,
                    email: user.email
                },
            };
        } catch (error) {
            console.error('登录失败:', error);
            return {
                success: false,
                token: null,
                message: '登录失败，请稍后重试'
            };
        }
    }),
    verifyToken: publicPro.input(z.string()).query(async ({ input }) => {
        try {
            const result = await tokenData.verifyToken(input);
            if (!result.ok) return { ok: false as const }
            return { ok: true as const }
        } catch (error) {
            console.error('验证token失败:', error);
            return { ok: false as const }
        }
    }),
    getProfile: needAuth.query(async ({ ctx }) => {
        const user = await userData.getUserById(ctx.user_id!);
        if (!user) throw new TRPCError({ code: 'NOT_FOUND', message: '用户不存在' });
        const meta = await userData.getMeta(ctx.user_id!);
        return {
            id: user.id,
            name: user.name,
            email: user.email,
            meta,
        };
    }),
    updateMeta: needAuth.input(z.record(z.string(), z.unknown())).mutation(async ({ ctx, input }) => {
        const existing = await userData.getMeta(ctx.user_id!);
        await userData.updateMeta(ctx.user_id!, { ...existing, ...input });
        return await userData.getMeta(ctx.user_id!);
    }),
    updateProfile: needAuth.input(z.object({
        name: z.string().trim().min(1, '昵称不能为空').max(255),
        email: z.string().trim().email('邮箱格式不正确').max(255),
        password: z.string().optional(),
        currentPassword: z.string().optional(),
    })).mutation(async ({ ctx, input }) => {
        const user = await userData.getUserById(ctx.user_id!);
        if (!user) throw new TRPCError({ code: 'NOT_FOUND', message: '用户不存在' });

        if (input.email !== user.email) {
            const existingByEmail = await userData.getUserByEmail(input.email);
            if (existingByEmail && existingByEmail.id !== user.id) {
                throw new TRPCError({ code: 'CONFLICT', message: '该邮箱已被其他账号使用' });
            }
        }

        let newPassword = user.password;
        const changingPassword = Boolean(input.password && input.password.length > 0);
        if (changingPassword) {
            if (input.password!.length < 6) {
                throw new TRPCError({ code: 'BAD_REQUEST', message: '密码长度至少6位' });
            }
            if (!input.currentPassword) {
                throw new TRPCError({ code: 'BAD_REQUEST', message: '修改密码需提供当前密码' });
            }
            const currentCheck = await verifyPassword(input.currentPassword, user.password);
            if (!currentCheck.valid) {
                throw new TRPCError({ code: 'BAD_REQUEST', message: '当前密码不正确' });
            }
            newPassword = await hashPassword(input.password!);
        }

        const updatedUser = await userData.updateUser(
            user.id,
            input.name,
            input.email,
            newPassword
        );

        if (changingPassword) {
            await tokenData.deleteOtherTokens(user.id, ctx.tokenHash);
        }
        
        return {
            success: true,
            user: {
                id: updatedUser?.id,
                name: updatedUser?.name,
                email: updatedUser?.email
            }
        };
    }),
    getTokens: needAuth.query(async ({ ctx }) => {
        const tokens = await tokenData.getTokenByUserId(ctx.user_id!);
        return tokens
            ? tokens.map((t) => ({
                  token: t.token,
                  created_at: t.created_at,
                  used_at: t.used_at,
                  user_agent: t.user_agent ?? null,
                  alias: t.alias ?? null,
                  is_current: ctx.tokenHash !== null && t.token === ctx.tokenHash
              }))
            : [];
    }),
    logout: needAuth.mutation(async ({ ctx }) => {
        if (ctx.tokenHash) {
            await tokenData.deleteTokenByHash(ctx.tokenHash);
        }
        return { success: true };
    }),
    setTokenAlias: needAuth
        .input(
            z.object({
                tokenHash: z.string().min(1),
                alias: z.string().max(128).optional()
            })
        )
        .mutation(async ({ ctx, input }) => {
            const alias =
                input.alias === undefined || input.alias.trim() === ''
                    ? null
                    : input.alias.trim();
            const ok = await tokenData.updateTokenAlias(
                ctx.user_id!,
                input.tokenHash,
                alias
            );
            if (!ok) throw new TRPCError({ code: 'NOT_FOUND', message: 'Token不存在或无权操作' });
            return { success: true };
        }),
    revokeToken: needAuth.input(z.object({
        tokenHash: z.string()
    })).mutation(async ({ ctx, input }) => {
        const tokens = await tokenData.getTokenByUserId(ctx.user_id!);
        const targetToken = tokens?.find(t => t.token === input.tokenHash);
        
        if (!targetToken) {
            throw new TRPCError({ code: 'NOT_FOUND', message: 'Token不存在或无权操作' });
        }
        
        return await tokenData.deleteTokenByHash(input.tokenHash);
    }),
})