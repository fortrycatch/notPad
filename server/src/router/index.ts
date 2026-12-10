import { router, publicPro, needAuth, needWorkspace } from '../trpc/trpc.js';
import { z } from 'zod';
import auth from './auth.js';
import notepad from './notepad.js';
import image_bed from './image_bed.js';
import file_drive from './file_drive.js';
import bookmark from './bookmark.js';
import setting from './setting.js';
import group from './group.js';
import groupChat from './groupChat.js';
import todo from './todo.js';
import { timelineData } from '../utils/sqlData.js';
import { getPublicHost, getPublicUrl } from '../utils/aliOss.js';

function resolveTimelinePublicUrl(type: string, bookmarkSubtype: string | null, url: string | null): string | null {
    if (!url) return null;
    if (type === 'image' || type === 'file') {
        return getPublicUrl(url);
    }
    if (type === 'bookmark' && bookmarkSubtype === 'image') {
        const trimmed = url.trim();
        if (!trimmed) return null;
        if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) return trimmed;
        return getPublicUrl(trimmed.replace(/^\/+/, ''));
    }
    return url;
}

const appRouter = router({
    hello: publicPro.input(z.string()).query(({ input }) => {
        return `Hello, ${input}!`
    }),
    hello2: needAuth.input(z.string()).query(({ input }) => {
        return `Hello, ${input}!`
    }),
    publicConfig: publicPro.query(() => {
        return {
            ossPublicHost: getPublicHost(),
        }
    }),
    timeline: needWorkspace.input(z.number().int().min(0).max(1000)).query(async ({ input, ctx }) => {
        const rows = await timelineData.getTimeline(ctx.user_id!, ctx.group_id, input)
        return rows.map((row) => ({
            ...row,
            public_url: resolveTimelinePublicUrl(row.type, row.bookmark_subtype, row.url),
        }))
    }),
    auth,
    notepad,
    image_bed,
    file_drive,
    bookmark,
    setting,
    group,
    groupChat,
    todo,
})
export default appRouter;
export type AppRouter = typeof appRouter;