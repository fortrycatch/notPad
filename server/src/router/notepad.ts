import { noteData, noteTagData, usageStatsData } from '../utils/sqlData.js';
import { router, needWorkspace, needGroupEditor } from '../trpc/trpc.js';
import { TRPCError } from '@trpc/server';
import z from 'zod';
export default router({
    getNotes: needWorkspace.input(z.object({
        page: z.number().int().min(0),
        tag_id: z.number().int().positive().nullable().optional(),
        search: z.string().optional()
    })).query(async ({ input, ctx }) => {
        return await noteData.getNotes(
            ctx.user_id!,
            ctx.group_id,
            input.page,
            input.tag_id ?? null,
            input.search || ''
        );
    }),

    getNoteById: needWorkspace.input(z.object({
        id: z.string()
    })).query(async ({ input, ctx }) => {
        const note = await noteData.getNoteById(input.id, ctx.user_id!, ctx.group_id);
        if (!note) {
            throw new TRPCError({ code: 'NOT_FOUND', message: '笔记不存在' });
        }
        return note;
    }),

    createNote: needGroupEditor.input(z.object({
        title: z.string(),
        content: z.string()
    })).mutation(async ({ input, ctx }) => {
        const note = await noteData.createNote(input.title, input.content, ctx.user_id!, ctx.group_id);
        usageStatsData.increment(ctx.user_id!, ctx.group_id, 'stat_notes_count', 1).catch(() => {});
        return note;
    }),

    updateNote: needGroupEditor.input(z.object({
        id: z.string(),
        title: z.string(),
        content: z.string()
    })).mutation(async ({ input, ctx }) => {
        const note = await noteData.updateNote(input.id, input.title, input.content, ctx.user_id!, ctx.group_id);
        if (!note) {
            throw new TRPCError({ code: 'NOT_FOUND', message: '笔记不存在' });
        }
        return note;
    }),

    deleteNote: needGroupEditor.input(z.object({
        id: z.string()
    })).mutation(async ({ input, ctx }) => {
        const success = await noteData.deleteNote(input.id, ctx.user_id!, ctx.group_id);
        if (!success) {
            throw new TRPCError({ code: 'NOT_FOUND', message: '笔记不存在' });
        }
        usageStatsData.increment(ctx.user_id!, ctx.group_id, 'stat_notes_count', -1).catch(() => {});
        return { success: true };
    }),

    listTags: needWorkspace.query(async ({ ctx }) => {
        return await noteTagData.list(ctx.user_id!, ctx.group_id);
    }),

    createTag: needGroupEditor.input(z.object({
        name: z.string().trim().min(1).max(64)
    })).mutation(async ({ input, ctx }) => {
        return await noteTagData.create(input.name, ctx.user_id!, ctx.group_id);
    }),

    deleteTag: needGroupEditor.input(z.object({
        id: z.number().int().positive()
    })).mutation(async ({ input, ctx }) => {
        const ok = await noteTagData.remove(input.id, ctx.user_id!, ctx.group_id);
        if (!ok) {
            throw new TRPCError({ code: 'NOT_FOUND', message: '标签不存在' });
        }
        return true;
    }),

    getNoteTags: needWorkspace.input(z.object({
        note_id: z.string()
    })).query(async ({ input, ctx }) => {
        const note = await noteData.getNoteById(input.note_id, ctx.user_id!, ctx.group_id);
        if (!note) {
            throw new TRPCError({ code: 'NOT_FOUND', message: '笔记不存在' });
        }
        return await noteTagData.getTagsForNote(input.note_id);
    }),

    addTagToNote: needGroupEditor.input(z.object({
        note_id: z.string(),
        tag_id: z.number().int().positive()
    })).mutation(async ({ input, ctx }) => {
        const [note, tag] = await Promise.all([
            noteData.getNoteById(input.note_id, ctx.user_id!, ctx.group_id),
            noteTagData.getById(input.tag_id, ctx.user_id!, ctx.group_id),
        ]);
        if (!note) {
            throw new TRPCError({ code: 'NOT_FOUND', message: '笔记不存在' });
        }
        if (!tag) {
            throw new TRPCError({ code: 'NOT_FOUND', message: '标签不存在' });
        }
        return await noteTagData.addTagToNote(input.note_id, input.tag_id);
    }),

    removeTagFromNote: needGroupEditor.input(z.object({
        note_id: z.string(),
        tag_id: z.number().int().positive()
    })).mutation(async ({ input, ctx }) => {
        const [note, tag] = await Promise.all([
            noteData.getNoteById(input.note_id, ctx.user_id!, ctx.group_id),
            noteTagData.getById(input.tag_id, ctx.user_id!, ctx.group_id),
        ]);
        if (!note) {
            throw new TRPCError({ code: 'NOT_FOUND', message: '笔记不存在' });
        }
        if (!tag) {
            throw new TRPCError({ code: 'NOT_FOUND', message: '标签不存在' });
        }
        return await noteTagData.removeTagFromNote(input.note_id, input.tag_id);
    }),
})
