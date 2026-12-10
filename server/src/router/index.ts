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
import { timelineData, globalSearchData, type TimelineFilterType } from '../utils/sqlData.js';
import { getPublicHost, getPublicUrl } from '../utils/aliOss.js';

const timelineFilterSchema = z.enum(['all', 'note', 'murmur', 'image', 'file', 'bookmark']);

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
    timeline: needWorkspace.input(
        z.union([
            z.number().int().min(0).max(1000),
            z.object({
                page: z.number().int().min(0).max(1000).default(0),
                type: timelineFilterSchema.optional().default('all'),
            }),
        ])
    ).query(async ({ input, ctx }) => {
        const page = typeof input === 'number' ? input : input.page;
        const type: TimelineFilterType = typeof input === 'number' ? 'all' : input.type;
        const rows = await timelineData.getTimeline(ctx.user_id!, ctx.group_id, page, type)
        return rows.map((row) => ({
            ...row,
            public_url: resolveTimelinePublicUrl(row.type, row.bookmark_subtype, row.url),
        }))
    }),
    globalSearch: needWorkspace.input(z.object({
        query: z.string().trim().min(1).max(200),
        limitPerType: z.number().int().min(1).max(20).optional().default(6),
    })).query(async ({ input, ctx }) => {
        const result = await globalSearchData.search(
            ctx.user_id!,
            ctx.group_id,
            input.query,
            input.limitPerType
        );
        return {
            notes: result.notes.map((n) => ({
                ...n,
                is_murmur: !n.summary || n.summary.trim() === '',
            })),
            bookmarks: result.bookmarks.map((b) => ({
                ...b,
                public_url: resolveTimelinePublicUrl('bookmark', b.type, b.url),
            })),
            files: result.files.map((f) => ({
                ...f,
                public_url: getPublicUrl(f.oss_key),
            })),
            images: result.images.map((img) => ({
                ...img,
                public_url: getPublicUrl(img.url),
            })),
            todos: result.todos,
        };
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