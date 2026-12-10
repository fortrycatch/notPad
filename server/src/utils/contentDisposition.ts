import path from 'node:path';

const SAFE_OSS_EXT_RE = /^\.[a-zA-Z0-9_-]{1,16}$/;

function encodeRFC5987Value(value: string): string {
    return encodeURIComponent(value).replace(
        /['()*]/g,
        (c) => `%${c.charCodeAt(0).toString(16).toUpperCase()}`
    );
}

export function buildContentDisposition(downloadName: string, ossKey?: string): string {
    let cleaned = (downloadName || '')
        .replace(/[\x00-\x1F\x7F]/g, '')
        .replace(/["\\/]/g, '_')
        .trim();
    if (!cleaned || cleaned === '.' || cleaned === '..') {
        cleaned = 'download';
    }

    if (ossKey && !path.extname(cleaned)) {
        const ext = path.extname(ossKey);
        if (ext && ext.toLowerCase() !== '.bin' && SAFE_OSS_EXT_RE.test(ext)) {
            cleaned += ext;
        }
    }

    const asciiFallback = cleaned
        .replace(/[^\x20-\x7E]/g, '_')
        .replace(/;/g, '_')
        .trim() || 'download';

    return `attachment; filename="${asciiFallback}"; filename*=UTF-8''${encodeRFC5987Value(cleaned)}`;
}
