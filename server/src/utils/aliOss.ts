import OSS from 'ali-oss';
import config from '../config.js';
import { generateUserCode, getUUID } from './userCode.js';
import { buildContentDisposition } from './contentDisposition.js';

export { buildContentDisposition };

export type OssPathKey = keyof typeof config.aliOss.paths;

const publicHost = config.aliOss.publicHost.replace(/\/$/, '');
export const aliOss = new OSS({
    accessKeyId: config.aliOss.accessKeyId,
    accessKeySecret: config.aliOss.accessKeySecret,
    endpoint: config.aliOss.endpoint,
    bucket: config.aliOss.bucket,
    region: config.aliOss.region,
    authorizationV4: true
} as any)

export function getObjectPrefix(pathKey: OssPathKey) {
    return config.aliOss.paths[pathKey];
}

export function isOwnedObjectKey(filename: string, ownerId: string, pathKey: OssPathKey): boolean {
    if (!filename || filename.includes('..') || filename.includes('\\') || filename.startsWith('/')) {
        return false;
    }
    const expectedPrefix = `${getObjectPrefix(pathKey)}/${generateUserCode(ownerId)}-`;
    if (!filename.startsWith(expectedPrefix)) {
        return false;
    }
    const rest = filename.slice(expectedPrefix.length);
    return rest.length > 0 && !rest.includes('/');
}

export function getPublicHost() {
    return publicHost;
}

export function getPublicUrl(filename: string) {
    return `${publicHost}/${filename}`;
}

export async function getDownloadUrl(ossKey: string, downloadName: string, expires = 300): Promise<string> {
    const disposition = buildContentDisposition(downloadName, ossKey);
    return await aliOss.signatureUrlV4('GET', expires, {
        queries: {
            'response-content-disposition': disposition
        }
    }, ossKey);
}

export async function list(userId: string, pathKey: OssPathKey = 'image') {
    const res = await aliOss.list({
        prefix: getObjectPrefix(pathKey) + '/' + generateUserCode(userId),
    })
    // console.log(res)
    return res.objects
}

export async function getUploadUrl(
    userId: string,
    pathKey: OssPathKey,
    suffix: string,
    type: string
) {
    const filename = getObjectPrefix(pathKey) + '/' + generateUserCode(userId) + "-" + Date.now() + "-" + getUUID() + suffix
    const url = await aliOss.signatureUrlV4('PUT', 3600, {
        headers: {
            'content-type': type
        }
    }, filename)
    return {
        url,
        filename
    }
}

export async function getInfo(filename: string) {
    try {
        const res = await aliOss.head(filename)
        return res
    } catch (error) {
        return null
    }
}

export async function deleteObject(filename: string): Promise<void> {
    if (!filename) return
    try {
        await aliOss.delete(filename)
    } catch (error: any) {
        if (error?.code === 'NoSuchKey' || error?.status === 404) return
        console.error('删除 OSS 对象失败:', filename, error)
    }
}

export async function deleteObjects(filenames: string[]): Promise<void> {
    const valid = filenames.filter(Boolean)
    if (valid.length === 0) return
    const CHUNK = 1000
    for (let i = 0; i < valid.length; i += CHUNK) {
        const chunk = valid.slice(i, i + CHUNK)
        try {
            await aliOss.deleteMulti(chunk, { quiet: true })
        } catch (error) {
            console.error('批量删除 OSS 对象失败:', error)
        }
    }
}