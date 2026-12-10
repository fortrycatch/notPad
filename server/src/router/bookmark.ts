import { router, needWorkspace, needGroupEditor } from '../trpc/trpc.js';
import { z } from 'zod';
import { TRPCError } from '@trpc/server';
import { bookmarkData, bookmarkTagData, usageStatsData } from '../utils/sqlData.js';
import { getJinaApiKey } from '../utils/configHelper.js';

function assertHttpUrl(raw: string) {
    let parsed: URL;
    try {
        parsed = new URL(raw);
    } catch {
        throw new TRPCError({ code: 'BAD_REQUEST', message: '无效的链接地址' });
    }
    if (parsed.protocol !== 'http:' && parsed.protocol !== 'https:') {
        throw new TRPCError({ code: 'BAD_REQUEST', message: '仅支持 http/https 链接' });
    }
}

export default router({
    list: needWorkspace.input(z.object({
        offset: z.number().int().min(0),
        sort: z.enum(['time', 'time_desc', 'name']).optional(),
        search: z.string().optional(),
        tag_id: z.number().int().positive().nullable().optional(),
        type: z.enum(['url', 'image', 'note', 'file']).nullable().optional()
    })).query(async ({ input, ctx }) => {
        return await bookmarkData.list(
            ctx.user_id!,
            ctx.group_id,
            input.offset,
            input.sort || 'time_desc',
            input.search || '',
            input.tag_id ?? null,
            input.type ?? null
        )
    }),

    add: needGroupEditor.input(z.object({
        type: z.enum(['url', 'image', 'note', 'file']),
        title: z.string().trim().min(1).max(255),
        description: z.string().max(10000).optional(),
        content: z.string().optional(),
        url: z.string().max(1024).optional(),
        ref_id: z.string().max(255).nullable().optional(),
        tag_ids: z.array(z.number().int().positive()).optional()
    })).mutation(async ({ input, ctx }) => {
        const trimmedUrl = input.url?.trim() || '';
        if (input.type === 'url' && trimmedUrl) {
            assertHttpUrl(trimmedUrl);
        }

        if (input.ref_id) {
            const existing = await bookmarkData.findByRef(ctx.user_id!, ctx.group_id, input.type, input.ref_id)
            if (existing) {
                throw new TRPCError({ code: 'CONFLICT', message: '该资源已收藏' })
            }
        } else if (input.type === 'url' && trimmedUrl) {
            const existing = await bookmarkData.findByUrl(ctx.user_id!, ctx.group_id, trimmedUrl)
            if (existing) {
                throw new TRPCError({ code: 'CONFLICT', message: '该链接已收藏' })
            }
        }

        let validTagIds: number[] = []
        if (input.tag_ids && input.tag_ids.length > 0) {
            const uniqueIds = [...new Set(input.tag_ids)]
            const ownedTags = await bookmarkTagData.getByIds(uniqueIds, ctx.user_id!, ctx.group_id)
            if (ownedTags.length !== uniqueIds.length) {
                throw new TRPCError({ code: 'BAD_REQUEST', message: '包含不存在或无权使用的标签' })
            }
            validTagIds = ownedTags.map(t => t.id)
        }

        const bookmark = await bookmarkData.add(
            input.type,
            input.title,
            input.description || '',
            trimmedUrl,
            input.ref_id ?? null,
            ctx.user_id!,
            ctx.group_id,
            input.content ?? null
        )

        if (validTagIds.length > 0) {
            await Promise.all(
                validTagIds.map(tagId => bookmarkTagData.addTagToBookmark(bookmark.id, tagId))
            )
        }

        usageStatsData.increment(ctx.user_id!, ctx.group_id, 'stat_bookmarks_count', 1).catch(() => {});
        return bookmark
    }),

    update: needGroupEditor.input(z.object({
        id: z.number().int().positive(),
        title: z.string().trim().min(1).max(255),
        description: z.string().max(10000).optional(),
        url: z.string().max(1024).optional(),
        content: z.string().nullable().optional()
    })).mutation(async ({ input, ctx }) => {
        const existing = await bookmarkData.getById(input.id, ctx.user_id!, ctx.group_id)
        if (!existing) {
            throw new TRPCError({ code: 'NOT_FOUND', message: '书签不存在' })
        }

        let nextUrl: string | undefined
        if (input.url !== undefined) {
            const trimmedUrl = input.url.trim()
            if (existing.type === 'url' && trimmedUrl) {
                assertHttpUrl(trimmedUrl)
                if (trimmedUrl !== existing.url) {
                    const dup = await bookmarkData.findByUrl(ctx.user_id!, ctx.group_id, trimmedUrl)
                    if (dup && dup.id !== existing.id) {
                        throw new TRPCError({ code: 'CONFLICT', message: '该链接已收藏' })
                    }
                }
            }
            nextUrl = trimmedUrl
        }

        const updated = await bookmarkData.update(
            input.id,
            {
                title: input.title,
                description: input.description,
                url: nextUrl,
                content: input.content,
            },
            ctx.user_id!,
            ctx.group_id
        )
        if (!updated) {
            throw new TRPCError({ code: 'NOT_FOUND', message: '书签不存在' })
        }
        return updated
    }),

    remove: needGroupEditor.input(z.object({
        id: z.number().int().positive()
    })).mutation(async ({ input, ctx }) => {
        const ok = await bookmarkData.remove(input.id, ctx.user_id!, ctx.group_id)
        if (!ok) {
            throw new TRPCError({ code: 'NOT_FOUND', message: '书签不存在' })
        }
        usageStatsData.increment(ctx.user_id!, ctx.group_id, 'stat_bookmarks_count', -1).catch(() => {});
        return true
    }),

    isBookmarked: needWorkspace.input(z.object({
        type: z.enum(['url', 'image', 'note', 'file']),
        ref_id: z.string().max(255)
    })).query(async ({ input, ctx }) => {
        const bookmark = await bookmarkData.findByRef(ctx.user_id!, ctx.group_id, input.type, input.ref_id)
        return bookmark ? { bookmarked: true, id: bookmark.id } : { bookmarked: false, id: null }
    }),

    fetchUrl: needWorkspace.input(z.object({
        url: z.string().url().max(2048)
    })).query(async ({ input }) => {
        assertHttpUrl(input.url)

        const apiKey = getJinaApiKey()
        if (!apiKey) {
            throw new TRPCError({ code: 'PRECONDITION_FAILED', message: '未配置 Jina API Key（config.jina.apiKey）' })
        }

        const resp = await fetch(`https://r.jina.ai/${input.url}`, {
            headers: {
                'Accept': 'application/json',
                'Authorization': `Bearer ${apiKey}`
            },
            signal: AbortSignal.timeout(15_000)
        })

        if (!resp.ok) {
            throw new TRPCError({ code: 'BAD_REQUEST', message: `获取页面摘要失败: ${resp.status}` })
        }

        const json = await resp.json() as {
            data?: { title?: string; description?: string; content?: string; url?: string }
        }

        const data = json.data
        if (!data) {
            throw new TRPCError({ code: 'BAD_REQUEST', message: '无法解析页面内容' })
        }

        const content = data.content || ''
        return {
            title: data.title || '',
            description: data.description || content.slice(0, 500),
            content,
            url: data.url || input.url
        }
    }),

    getById: needWorkspace.input(z.object({
        id: z.number().int().positive()
    })).query(async ({ input, ctx }) => {
        const bookmark = await bookmarkData.getById(input.id, ctx.user_id!, ctx.group_id)
        if (!bookmark) {
            throw new TRPCError({ code: 'NOT_FOUND', message: '书签不存在' })
        }
        return bookmark
    }),

    listTags: needWorkspace.query(async ({ ctx }) => {
        return await bookmarkTagData.list(ctx.user_id!, ctx.group_id)
    }),

    createTag: needGroupEditor.input(z.object({
        name: z.string().trim().min(1).max(64)
    })).mutation(async ({ input, ctx }) => {
        return await bookmarkTagData.create(input.name, ctx.user_id!, ctx.group_id)
    }),

    deleteTag: needGroupEditor.input(z.object({
        id: z.number().int().positive()
    })).mutation(async ({ input, ctx }) => {
        const ok = await bookmarkTagData.remove(input.id, ctx.user_id!, ctx.group_id)
        if (!ok) {
            throw new TRPCError({ code: 'NOT_FOUND', message: '标签不存在' })
        }
        return true
    }),

    getBookmarkTags: needWorkspace.input(z.object({
        bookmark_id: z.number().int().positive()
    })).query(async ({ input, ctx }) => {
        const bookmark = await bookmarkData.getById(input.bookmark_id, ctx.user_id!, ctx.group_id)
        if (!bookmark) {
            throw new TRPCError({ code: 'NOT_FOUND', message: '书签不存在' })
        }
        return await bookmarkTagData.getTagsForBookmark(input.bookmark_id)
    }),

    addTagToBookmark: needGroupEditor.input(z.object({
        bookmark_id: z.number().int().positive(),
        tag_id: z.number().int().positive()
    })).mutation(async ({ input, ctx }) => {
        const [bookmark, tag] = await Promise.all([
            bookmarkData.getById(input.bookmark_id, ctx.user_id!, ctx.group_id),
            bookmarkTagData.getById(input.tag_id, ctx.user_id!, ctx.group_id),
        ])
        if (!bookmark) {
            throw new TRPCError({ code: 'NOT_FOUND', message: '书签不存在' })
        }
        if (!tag) {
            throw new TRPCError({ code: 'NOT_FOUND', message: '标签不存在' })
        }
        return await bookmarkTagData.addTagToBookmark(input.bookmark_id, input.tag_id)
    }),

    removeTagFromBookmark: needGroupEditor.input(z.object({
        bookmark_id: z.number().int().positive(),
        tag_id: z.number().int().positive()
    })).mutation(async ({ input, ctx }) => {
        const [bookmark, tag] = await Promise.all([
            bookmarkData.getById(input.bookmark_id, ctx.user_id!, ctx.group_id),
            bookmarkTagData.getById(input.tag_id, ctx.user_id!, ctx.group_id),
        ])
        if (!bookmark) {
            throw new TRPCError({ code: 'NOT_FOUND', message: '书签不存在' })
        }
        if (!tag) {
            throw new TRPCError({ code: 'NOT_FOUND', message: '标签不存在' })
        }
        return await bookmarkTagData.removeTagFromBookmark(input.bookmark_id, input.tag_id)
    }),
})
