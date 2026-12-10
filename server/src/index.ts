import { getServerPort } from './utils/configHelper.js';
import cors from 'cors';
import { createContext } from './trpc/context.js';
import appRouter from './router/index.js';
import express from 'express';
import * as trpcExpress from '@trpc/server/adapters/express';
import { initDatabase, testConnection } from './database.js';
import { userData, tokenData, groupMemberData } from './utils/sqlData.js';
import {
    consumeGroupChatStreamTicket,
    registerGroupChatConnection,
    subscribeGroupChat,
} from './groupChatBus.js';

export type AppRouter = typeof appRouter;

const app = express();
app.use(cors());
app.use('/trpc', trpcExpress.createExpressMiddleware({ router: appRouter, createContext }));

app.get('/api/group-chat/stream', async (req, res) => {
    let closed = false;
    let cleanup: () => void = () => {
        closed = true;
    };
    const onDisconnect = () => cleanup();
    req.on('close', onDisconnect);

    try {
        let userId = '';
        let groupId = '';

        const ticket = typeof req.query.ticket === 'string' ? req.query.ticket : '';
        if (ticket) {
            const consumed = consumeGroupChatStreamTicket(ticket);
            if (!consumed) {
                res.status(401).end();
                return;
            }
            userId = consumed.userId;
            groupId = consumed.groupId;
        } else {
            // 仅允许通过 Header 传递长期 token，禁止在 URL query 中携带长期 token
            const headerToken = typeof req.headers.token === 'string' ? req.headers.token : '';
            const queryGroupId = typeof req.query.groupId === 'string' ? req.query.groupId : '';
            if (!headerToken || !queryGroupId) {
                res.status(400).end();
                return;
            }
            const auth = await tokenData.verifyToken(headerToken);
            if (!auth.ok || !auth.user_id) {
                res.status(401).end();
                return;
            }
            userId = auth.user_id;
            groupId = queryGroupId;
        }

        if (closed) return;

        const membership = await groupMemberData.getMembership(groupId, userId);
        if (closed) return;
        if (!membership) {
            res.status(403).end();
            return;
        }

        res.setHeader('Content-Type', 'text/event-stream; charset=utf-8');
        res.setHeader('Cache-Control', 'no-cache, no-transform');
        res.setHeader('Connection', 'keep-alive');
        res.setHeader('X-Accel-Buffering', 'no');
        ;(res as { flushHeaders?: () => void }).flushHeaders?.();

        let cleaned = false;
        let ping: ReturnType<typeof setInterval> | null = null;
        let unsub: (() => void) | null = null;
        let unregister: (() => void) | null = null;

        cleanup = () => {
            closed = true;
            if (cleaned) return;
            cleaned = true;
            if (ping) clearInterval(ping);
            unsub?.();
            unregister?.();
            req.off('close', onDisconnect);
            if (!res.writableEnded) {
                try { res.end(); } catch { /* ignore */ }
            }
        };

        const safeWrite = (chunk: string) => {
            if (cleaned || res.writableEnded) {
                cleanup();
                return;
            }
            try {
                res.write(chunk);
            } catch {
                cleanup();
            }
        };

        unsub = subscribeGroupChat(groupId, (message) => {
            safeWrite(`data: ${JSON.stringify({ type: 'message', message })}\n\n`);
        });
        unregister = registerGroupChatConnection(groupId, userId, cleanup);
        ping = setInterval(() => {
            safeWrite(': ping\n\n');
        }, 25000);

        if (closed) {
            cleanup();
        }
    } catch (error) {
        console.error('群聊 SSE 连接异常:', error);
        if (!res.headersSent) {
            res.status(500).end();
        } else {
            cleanup();
        }
    }
});

app.use(express.static('public'));
// 处理所有未匹配的路由，返回 index.html 用于客户端路由
app.use((req, res, next) => {
    if (req.path.startsWith('/trpc') || req.path.startsWith('/api')) {
        return next();
    }
    res.sendFile('public/index.html', { root: '.' });
});
async function startServer() {
    const connected = await testConnection();
    if (!connected) {
        console.error('数据库连接失败，服务启动中止');
        process.exit(1);
    }
    await initDatabase();
    await userData.ensureDefaultUserIfEmpty();

    const port = getServerPort();
    app.listen(port, () => {
        console.log(`Server is running on port ${port}`);
    });
}

startServer().catch((error) => {
    console.error('服务启动失败:', error);
    process.exit(1);
});
