import path from 'node:path';
import { TRPCError } from '@trpc/server';
import { z } from 'zod';
import { router, needWorkspace, needGroupEditor } from '../trpc/trpc.js';
import { deleteObject, deleteObjects, getDownloadUrl as getOssDownloadUrl, getInfo, getPublicUrl, getUploadUrl, isOwnedObjectKey } from '../utils/aliOss.js';
import { DRIVE_PAGE_SIZE, fileData, fileFolderData, usageStatsData } from '../utils/sqlData.js';

const driveSortSchema = z.enum(['time', 'time_desc', 'name']);
const driveSearchScopeSchema = z.enum(['current', 'all']);

const nullableFolderId = z.string().nullable().optional().transform((value) => value ?? null);

const toPublicFile = <T extends { oss_key: string }>(file: T) => ({
    ...file,
    public_url: getPublicUrl(file.oss_key)
});

const ensureFolderAccessible = async (folderId: string | null, userId: string, groupId: string | null) => {
    if (!folderId) return null;
    const folder = await fileFolderData.getFolderById(folderId, userId, groupId);
    if (!folder) {
        throw new TRPCError({ code: 'NOT_FOUND', message: '文件夹不存在' });
    }
    return folder;
};

const SAFE_EXT_RE = /^\.[a-zA-Z0-9_-]{1,16}$/;

const getUploadSuffix = (filename: string, type: string) => {
    const ext = path.extname(filename);
    if (ext && SAFE_EXT_RE.test(ext)) return ext;
    if (type === 'text/plain') return '.txt';
    if (type === 'application/pdf') return '.pdf';
    return '.bin';
};

export default router({
    getUploadUrl: needGroupEditor.input(z.object({
        filename: z.string(),
        type: z.string().default('application/octet-stream'),
        folder_id: nullableFolderId
    })).query(async ({ input, ctx }) => {
        await ensureFolderAccessible(input.folder_id, ctx.user_id!, ctx.group_id);
        return await getUploadUrl(
            ctx.group_id ?? ctx.user_id!,
            'file',
            getUploadSuffix(input.filename, input.type),
            input.type || 'application/octet-stream'
        );
    }),
    addFile: needGroupEditor.input(z.object({
        name: z.string(),
        filename: z.string(),
        folder_id: nullableFolderId,
        mime_type: z.string().default('application/octet-stream')
    })).mutation(async ({ input, ctx }) => {
        await ensureFolderAccessible(input.folder_id, ctx.user_id!, ctx.group_id);

        if (!isOwnedObjectKey(input.filename, ctx.group_id ?? ctx.user_id!, 'file')) {
            throw new TRPCError({ code: 'FORBIDDEN', message: '非法的文件对象路径' });
        }

        const info = await getInfo(input.filename);
        if (!info) {
            throw new TRPCError({ code: 'BAD_REQUEST', message: '文件不存在' });
        }

        const size = Number(info.res.headers['content-length'] || 0);
        const file = await fileData.addFile(
            input.name,
            input.filename,
            size,
            input.mime_type || 'application/octet-stream',
            input.folder_id,
            ctx.user_id!,
            ctx.group_id
        );

        if (!file) {
            throw new TRPCError({ code: 'INTERNAL_SERVER_ERROR', message: '文件登记失败' });
        }

        usageStatsData.increment(ctx.user_id!, ctx.group_id, 'stat_files_count', 1).catch(() => {});
        usageStatsData.increment(ctx.user_id!, ctx.group_id, 'stat_files_size', size).catch(() => {});
        return toPublicFile(file);
    }),
    createFolder: needGroupEditor.input(z.object({
        name: z.string().trim().min(1).max(255),
        parent_id: nullableFolderId
    })).mutation(async ({ input, ctx }) => {
        await ensureFolderAccessible(input.parent_id, ctx.user_id!, ctx.group_id);

        const existing = await fileFolderData.findByNameInParent(
            input.name,
            input.parent_id,
            ctx.user_id!,
            ctx.group_id
        );
        if (existing) {
            throw new TRPCError({ code: 'CONFLICT', message: '同级目录下已存在同名文件夹' });
        }

        const folder = await fileFolderData.createFolder(input.name, input.parent_id, ctx.user_id!, ctx.group_id);
        if (!folder) {
            throw new TRPCError({ code: 'INTERNAL_SERVER_ERROR', message: '创建文件夹失败' });
        }

        return folder;
    }),
    list: needWorkspace.input(z.object({
        folder_id: nullableFolderId,
        offset: z.number().int().min(0).default(0),
        sort: driveSortSchema.optional(),
        search: z.string().optional(),
        search_scope: driveSearchScopeSchema.optional()
    })).query(async ({ input, ctx }) => {
        const gid = ctx.group_id;
        const uid = ctx.user_id!;
        const currentFolder = await ensureFolderAccessible(input.folder_id, uid, gid);
        const search = input.search?.trim() || '';
        const sort = input.sort || 'time_desc';
        const searchScope = input.search_scope || 'current';
        const searchAll = search !== '' && searchScope === 'all';
        const [folders, files, breadcrumbs] = await Promise.all([
            searchAll
                ? fileFolderData.searchFolders(uid, gid, search, sort, input.offset)
                : fileFolderData.listByParent(uid, gid, input.folder_id, sort, search, input.offset),
            search
                ? fileData.searchFiles(uid, gid, search, input.offset, input.folder_id, sort, searchAll)
                : fileData.listByFolder(uid, gid, input.folder_id, sort, search, input.offset),
            fileFolderData.getBreadcrumbs(input.folder_id, uid, gid)
        ]);

        return {
            currentFolder,
            breadcrumbs,
            folders,
            files: files.map((file) => toPublicFile(file)),
            hasMore: folders.length >= DRIVE_PAGE_SIZE || files.length >= DRIVE_PAGE_SIZE
        };
    }),
    renameFile: needGroupEditor.input(z.object({
        id: z.number().int().positive(),
        name: z.string().trim().min(1).max(255)
    })).mutation(async ({ input, ctx }) => {
        const ok = await fileData.renameFile(input.id, input.name, ctx.user_id!, ctx.group_id);
        if (!ok) {
            throw new TRPCError({ code: 'NOT_FOUND', message: '文件不存在' });
        }
        return true;
    }),
    renameFolder: needGroupEditor.input(z.object({
        id: z.string().trim().min(1),
        name: z.string().trim().min(1).max(255)
    })).mutation(async ({ input, ctx }) => {
        const folder = await fileFolderData.getFolderById(input.id, ctx.user_id!, ctx.group_id);
        if (!folder) {
            throw new TRPCError({ code: 'NOT_FOUND', message: '文件夹不存在' });
        }
        const duplicate = await fileFolderData.findByNameInParent(
            input.name,
            folder.parent_id,
            ctx.user_id!,
            ctx.group_id,
            input.id
        );
        if (duplicate) {
            throw new TRPCError({ code: 'CONFLICT', message: '同级目录下已存在同名文件夹' });
        }
        const ok = await fileFolderData.renameFolder(input.id, input.name, ctx.user_id!, ctx.group_id);
        if (!ok) {
            throw new TRPCError({ code: 'NOT_FOUND', message: '文件夹不存在' });
        }
        return true;
    }),
    listAllFolders: needWorkspace.query(async ({ ctx }) => {
        return await fileFolderData.listAll(ctx.user_id!, ctx.group_id);
    }),
    moveFile: needGroupEditor.input(z.object({
        id: z.number().int().positive(),
        folder_id: nullableFolderId
    })).mutation(async ({ input, ctx }) => {
        await ensureFolderAccessible(input.folder_id, ctx.user_id!, ctx.group_id);
        const ok = await fileData.moveFile(input.id, input.folder_id, ctx.user_id!, ctx.group_id);
        if (!ok) {
            throw new TRPCError({ code: 'NOT_FOUND', message: '文件不存在' });
        }
        return true;
    }),
    moveFolder: needGroupEditor.input(z.object({
        id: z.string().trim().min(1),
        parent_id: nullableFolderId
    })).mutation(async ({ input, ctx }) => {
        const folder = await fileFolderData.getFolderById(input.id, ctx.user_id!, ctx.group_id);
        if (!folder) {
            throw new TRPCError({ code: 'NOT_FOUND', message: '文件夹不存在' });
        }
        await ensureFolderAccessible(input.parent_id, ctx.user_id!, ctx.group_id);
        if (input.parent_id) {
            const subtree = await fileFolderData.getSubtreeFolderIds(input.id, ctx.user_id!, ctx.group_id);
            if (subtree.includes(input.parent_id)) {
                throw new TRPCError({ code: 'BAD_REQUEST', message: '不能将文件夹移动到自身或其子目录下' });
            }
        }
        const duplicate = await fileFolderData.findByNameInParent(
            folder.name,
            input.parent_id,
            ctx.user_id!,
            ctx.group_id,
            input.id
        );
        if (duplicate) {
            throw new TRPCError({ code: 'CONFLICT', message: '目标目录下已存在同名文件夹' });
        }
        const ok = await fileFolderData.moveFolder(input.id, input.parent_id, ctx.user_id!, ctx.group_id);
        if (!ok) {
            throw new TRPCError({ code: 'NOT_FOUND', message: '文件夹不存在' });
        }
        return true;
    }),
    deleteFile: needGroupEditor.input(z.object({
        id: z.number().int().positive()
    })).mutation(async ({ input, ctx }) => {
        const deleted = await fileData.deleteFile(input.id, ctx.user_id!, ctx.group_id);
        if (!deleted) {
            throw new TRPCError({ code: 'NOT_FOUND', message: '文件不存在' });
        }
        usageStatsData.increment(ctx.user_id!, ctx.group_id, 'stat_files_count', -1).catch(() => {});
        usageStatsData.increment(ctx.user_id!, ctx.group_id, 'stat_files_size', -Number(deleted.size || 0)).catch(() => {});
        void deleteObject(deleted.oss_key);
        return { success: true };
    }),
    deleteFolder: needGroupEditor.input(z.object({
        id: z.string().trim().min(1)
    })).mutation(async ({ input, ctx }) => {
        const { deletedFiles, deletedFolderCount } = await fileFolderData.deleteFolderTree(
            input.id,
            ctx.user_id!,
            ctx.group_id
        );
        if (deletedFolderCount === 0) {
            throw new TRPCError({ code: 'NOT_FOUND', message: '文件夹不存在' });
        }
        if (deletedFiles.length > 0) {
            const totalSize = deletedFiles.reduce((sum, f) => sum + f.size, 0);
            usageStatsData.increment(ctx.user_id!, ctx.group_id, 'stat_files_count', -deletedFiles.length).catch(() => {});
            usageStatsData.increment(ctx.user_id!, ctx.group_id, 'stat_files_size', -totalSize).catch(() => {});
            void deleteObjects(deletedFiles.map(f => f.oss_key));
        }
        return { success: true, deletedFiles: deletedFiles.length, deletedFolders: deletedFolderCount };
    }),
    getDownloadUrl: needWorkspace.input(z.object({
        file_id: z.number().int().positive()
    })).query(async ({ input, ctx }) => {
        const file = await fileData.getFileById(input.file_id, ctx.user_id!, ctx.group_id);
        if (!file) {
            throw new TRPCError({ code: 'NOT_FOUND', message: '文件不存在' });
        }

        return {
            name: file.name,
            url: await getOssDownloadUrl(file.oss_key, file.name),
            public_url: getPublicUrl(file.oss_key)
        };
    })
});
