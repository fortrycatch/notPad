/**
 * 需要拆分，重构
 */

import { pool } from '../database.js'
import type { RowDataPacket, ResultSetHeader } from 'mysql2'
import crypto from 'node:crypto'
import { hashPassword } from './password.js'
import { getTokenTtlMs } from './configHelper.js'

function parseMeta(raw: unknown): Record<string, unknown> {
  if (!raw) return {}
  if (typeof raw === 'string') {
    try {
      const parsed = JSON.parse(raw)
      return parsed && typeof parsed === 'object' ? (parsed as Record<string, unknown>) : {}
    } catch {
      return {}
    }
  }
  if (typeof raw === 'object') return raw as Record<string, unknown>
  return {}
}

export interface TodoRef {
  type: 'note' | 'image' | 'file' | 'bookmark'
  refId: string
  title: string
  url?: string
  mimeType?: string
  bookmarkType?: 'url' | 'image' | 'note' | 'file'
  targetRefId?: string
}

function parseTodoRefs(raw: unknown): TodoRef[] {
  if (!raw) return []
  let parsed: unknown = raw
  if (typeof raw === 'string') {
    try {
      parsed = JSON.parse(raw)
    } catch {
      return []
    }
  }
  if (!Array.isArray(parsed)) return []
  return parsed
    .filter((item): item is Record<string, unknown> => !!item && typeof item === 'object')
    .map((item) => {
      const rawType = item.type
      const type =
        rawType === 'image' || rawType === 'file' || rawType === 'bookmark'
          ? rawType
          : 'note'
      const ref: TodoRef = {
        type,
        refId: String(item.refId ?? ''),
        title: String(item.title ?? ''),
      }
      if ((type === 'image' || type === 'bookmark') && typeof item.url === 'string' && item.url) {
        ref.url = item.url
      }
      if (type === 'file' && typeof item.mimeType === 'string' && item.mimeType) {
        ref.mimeType = item.mimeType
      }
      if (type === 'bookmark') {
        if (
          item.bookmarkType === 'url'
          || item.bookmarkType === 'image'
          || item.bookmarkType === 'note'
          || item.bookmarkType === 'file'
        ) {
          ref.bookmarkType = item.bookmarkType
        }
        if (typeof item.targetRefId === 'string' && item.targetRefId) {
          ref.targetRefId = item.targetRefId
        }
      }
      return ref
    })
    .filter(ref => ref.refId && ref.title)
}

export function ownerWhere(userId: string, groupId: string | null): { sql: string; params: string[] } {
  if (groupId) return { sql: 'group_id = ?', params: [groupId] }
  return { sql: 'user_id = ? AND group_id IS NULL', params: [userId] }
}

function ownerWhereAliased(alias: string, userId: string, groupId: string | null): { sql: string; params: string[] } {
  if (groupId) return { sql: `${alias}.group_id = ?`, params: [groupId] }
  return { sql: `${alias}.user_id = ? AND ${alias}.group_id IS NULL`, params: [userId] }
}

function ownerScopeKey(userId: string, groupId: string | null): string {
  return groupId ? `group:${groupId}` : `user:${userId}`
}

export interface Note extends RowDataPacket {
  id: string
  title: string
  content: string
  user_id: string
  created_at: Date
  updated_at: Date
}

// 笔记列表项接口（简化版，只包含部分字段）
export interface NoteListItem extends RowDataPacket {
  id: string
  title: string
  content: string // LEFT(content,100) 的结果
  created_at: Date
  updated_at: Date
}

// 图片接口定义
export interface Image extends RowDataPacket {
  id: number
  name: string
  url: string
  size: number
  user_id: string
  created_at: Date
  remark: string
}

export const noteData = {
  getNotes: async (
    userId: string,
    groupId: string | null,
    offset: number,
    tagId: number | null = null,
    search: string = ''
  ): Promise<NoteListItem[]> => {
    const ow = ownerWhere(userId, groupId)
    const params: (string | number)[] = [...ow.params]
    let query: string

    if (tagId) {
      query = `SELECT n.id, n.title, LEFT(n.content,100) AS content, n.created_at, n.updated_at FROM notes n INNER JOIN note_tag_map m ON n.id = m.note_id WHERE n.${ow.sql} AND m.tag_id = ?`
      params.push(tagId)
      if (search.trim() !== '') {
        query += ' AND (n.title LIKE ? OR n.content LIKE ?)'
        const kw = `%${search.trim()}%`
        params.push(kw, kw)
      }
      query += ' ORDER BY n.updated_at DESC LIMIT 30 OFFSET ?'
    } else {
      query = `SELECT id, title, LEFT(content,100) AS content, created_at, updated_at FROM notes WHERE ${ow.sql}`
      if (search.trim() !== '') {
        query += ' AND (title LIKE ? OR content LIKE ?)'
        const kw = `%${search.trim()}%`
        params.push(kw, kw)
      }
      query += ' ORDER BY updated_at DESC LIMIT 30 OFFSET ?'
    }

    params.push(offset * 30)

    const [rows] = await pool.execute<NoteListItem[]>(query, params)
    return rows
  },

  getNoteById: async (id: string, userId: string, groupId: string | null = null): Promise<Note | null> => {
    const ow = ownerWhere(userId, groupId)
    const [rows] = await pool.execute<Note[]>(
      `SELECT * FROM notes WHERE id = ? AND ${ow.sql}`,
      [id, ...ow.params]
    )
    return rows[0] ?? null
  },

  createNote: async (title: string, content: string, userId: string, groupId: string | null = null): Promise<Note | null> => {
    const id = crypto.hash('sha1', userId + Date.now().toString() + crypto.randomUUID()).slice(0, 36)
    await pool.execute<ResultSetHeader>(
      'INSERT INTO notes (id, title, content, user_id, group_id) VALUES (?, ?, ?, ?, ?)',
      [id, title, content, userId, groupId]
    )
    return await noteData.getNoteById(id, userId, groupId)
  },

  updateNote: async (id: string, title: string, content: string, userId: string, groupId: string | null = null): Promise<Note | null> => {
    const ow = ownerWhere(userId, groupId)
    const [result] = await pool.execute<ResultSetHeader>(
      `UPDATE notes SET title = ?, content = ? WHERE id = ? AND ${ow.sql}`,
      [title, content, id, ...ow.params]
    )
    if (result.affectedRows === 0) return null
    return await noteData.getNoteById(id, userId, groupId)
  },

  deleteNote: async (id: string, userId: string, groupId: string | null = null): Promise<boolean> => {
    const ow = ownerWhere(userId, groupId)
    const [result] = await pool.execute<ResultSetHeader>(
      `DELETE FROM notes WHERE id = ? AND ${ow.sql}`,
      [id, ...ow.params]
    )
    if (result.affectedRows > 0) {
      await pool.execute('DELETE FROM note_tag_map WHERE note_id = ?', [id])
      return true
    }
    return false
  }
}
export interface User extends RowDataPacket {
  id: string
  name: string
  email: string
  password: string
  created_at: Date
  updated_at: Date
}
export const userData = {
  getUserById: async (id: string): Promise<User | null> => {
    try {
      const [rows] = await pool.execute<User[]>(
        'SELECT * FROM users WHERE id = ?',
        [id]
      )
      return rows.length > 0 ? rows[0] : null
    } catch (error) {
      console.error('获取用户失败:', error)
      throw error
    }
  },
  getUserByEmail: async (email: string): Promise<User | null> => {
    try {
      const [rows] = await pool.execute<User[]>(
        'SELECT * FROM users WHERE email = ?',
        [email]
      )
      return rows.length > 0 ? rows[0] : null
    } catch (error) {
      console.error('根据邮箱获取用户失败:', error)
      throw error
    }
  },
  getUserByName: async (name: string): Promise<User | null> => {
    try {
      const [rows] = await pool.execute<User[]>(
        'SELECT * FROM users WHERE name = ?',
        [name]
      )
      return rows.length > 0 ? rows[0] : null
    } catch (error) {
      console.error('根据用户名获取用户失败:', error)
      throw error
    }
  },
  getUserByUserId: async (id:string): Promise<User | null> => {
    try {
      const [rows] = await pool.execute<User[]>(
        'SELECT * FROM users WHERE id = ?',
        [id]
      )
      return rows.length > 0 ? rows[0] : null
    }
    catch (error) {
      console.error('根据用户ID获取用户失败:', error)
      throw error
    }
  },
  createUser: async (id:string, name: string, email: string, password: string): Promise<User | null> => {
    try {
      const hashedPassword = await hashPassword(password)
      const user = await userData.getUserById(id)
      if(user){
        throw new Error('用户已存在')
      }
      await pool.execute<ResultSetHeader>(
        'INSERT INTO users (id, name, email, password) VALUES (?, ?, ?, ?)',
        [id, name, email, hashedPassword]
      )
      return await userData.getUserById(id)
    } catch (error) {
      console.error('创建用户失败:', error)
      throw error
    }
  },
  updatePassword: async (id: string, hashedPassword: string): Promise<void> => {
    await pool.execute<ResultSetHeader>(
      'UPDATE users SET password = ? WHERE id = ?',
      [hashedPassword, id]
    )
  },
  /** 首次部署：若 users 表无任何用户，则创建默认账号（可用环境变量 DEFAULT_USER_ID / DEFAULT_USER_NAME / DEFAULT_USER_EMAIL / DEFAULT_USER_PASSWORD 覆盖） */
  ensureDefaultUserIfEmpty: async (): Promise<void> => {
    try {
      const [rows] = await pool.execute<RowDataPacket[]>(
        'SELECT COUNT(*) AS cnt FROM users'
      )
      const cnt = Number((rows[0] as RowDataPacket & { cnt: number }).cnt)
      if (cnt > 0) return

      const id = process.env.DEFAULT_USER_ID || 'admin'
      const name = process.env.DEFAULT_USER_NAME || '管理员'
      const email = process.env.DEFAULT_USER_EMAIL || 'admin@localhost'
      const password = process.env.DEFAULT_USER_PASSWORD || 'admin123'

      await userData.createUser(id, name, email, password)
      console.warn(
        '[seed] 数据库中尚无用户，已创建默认账号：用户ID=%s，邮箱=%s。请尽快登录并在设置中修改密码；生产环境请设置 DEFAULT_USER_PASSWORD。',
        id,
        email
      )
    } catch (error) {
      console.error('创建默认用户失败:', error)
      throw error
    }
  },
  updateUser: async (id:string, name: string, email: string, password: string): Promise<User | null> => {
    try {
      const user = await userData.getUserById(id)
      if(!user){
        throw new Error('用户不存在')
      }
      await pool.execute<ResultSetHeader>(
        'UPDATE users SET name = ?, email = ?, password = ? WHERE id = ?',
        [name, email, password, id]
      )
      return await userData.getUserById(id)
    } catch (error) {
      console.error('更新用户失败:', error)
      throw error
    }
  },
  getMeta: async (id: string): Promise<Record<string, unknown>> => {
    const [rows] = await pool.execute<RowDataPacket[]>(
      'SELECT meta FROM users WHERE id = ?', [id]
    )
    return parseMeta(rows[0]?.meta)
  },
  updateMeta: async (id: string, meta: Record<string, unknown>): Promise<void> => {
    await pool.execute('UPDATE users SET meta = ? WHERE id = ?', [JSON.stringify(meta), id])
  },
}
export interface Token extends RowDataPacket {
  user_id: string
  token: string
  created_at: Date
  used_at: Date | null
  user_agent: string | null
  alias: string | null
}
export const tokenData = {
  //用户操作凭据
  createToken: async (
    user_id: string,
    user_agent: string | null = null,
    alias: string | null = null
  ): Promise<string> => {
    try {
      //生成随机加盐的token
      const token = crypto.randomBytes(32).toString('base64')
      const tokenHash = crypto.createHash('sha256').update(token).digest('hex')
      await pool.execute<ResultSetHeader>(
        'INSERT INTO tokens (user_id, token, user_agent, alias) VALUES (?, ?, ?, ?)',
        [user_id, tokenHash, user_agent, alias]
      )
      return token
    } catch (error) {
      console.error('创建token失败:', error)
      throw error
    }
  },
  verifyToken: async (token: string): Promise<{ user_id: string; ok: boolean; tokenHash: string }> => {
    try {
      const tokenHash = crypto.createHash('sha256').update(token).digest('hex')
      const [rows] = await pool.execute<Token[]>(
        'SELECT * FROM tokens WHERE token = ?',
        [tokenHash]
      )
      if (rows.length === 0) {
        return { user_id: '', ok: false, tokenHash: '' }
      }
      const row = rows[0]
      const now = Date.now()
      const ttlMs = getTokenTtlMs()
      if (ttlMs > 0) {
        const lastActive = new Date(row.used_at ?? row.created_at).getTime()
        if (Number.isFinite(lastActive) && now - lastActive > ttlMs) {
          await pool.execute('DELETE FROM tokens WHERE token = ?', [tokenHash]).catch(() => {})
          return { user_id: '', ok: false, tokenHash: '' }
        }
      }
      const lastUsed = row.used_at ? new Date(row.used_at).getTime() : 0
      if (!lastUsed || now - lastUsed > 5 * 60_000) {
        pool.execute('UPDATE tokens SET used_at = NOW() WHERE token = ?', [tokenHash]).catch(() => {})
      }
      return { user_id: row.user_id, ok: true, tokenHash }
    } catch (error) {
      console.error('验证token失败:', error)
      return { user_id: '', ok: false, tokenHash: '' }
    }
  },
  deleteOtherTokens: async (userId: string, keepTokenHash: string | null): Promise<void> => {
    if (keepTokenHash) {
      await pool.execute<ResultSetHeader>(
        'DELETE FROM tokens WHERE user_id = ? AND token <> ?',
        [userId, keepTokenHash]
      )
    } else {
      await pool.execute<ResultSetHeader>(
        'DELETE FROM tokens WHERE user_id = ?',
        [userId]
      )
    }
  },
  deleteToken: async (token: string): Promise<boolean> => {
    try {
      const tokenHash = crypto.createHash('sha256').update(token).digest('hex')
      const [result] = await pool.execute<ResultSetHeader>(
        'DELETE FROM tokens WHERE token = ?',
        [tokenHash]
      )
      return result.affectedRows > 0
    } catch (error) {
      console.error('删除token失败:', error)
      throw error
    }
  },
  deleteTokenByHash: async (tokenHash: string): Promise<boolean> => {
    try {
      const [result] = await pool.execute<ResultSetHeader>(
        'DELETE FROM tokens WHERE token = ?',
        [tokenHash]
      )
      return result.affectedRows > 0
    } catch (error) {
      console.error('删除token失败:', error)
      throw error
    }
  },
  getTokenByUserId: async (user_id: string): Promise<Token[] | null> => {
    try {
      const [rows] = await pool.execute<Token[]>(
        'SELECT * FROM tokens WHERE user_id = ?',
        [user_id]
      )
      return rows.length > 0 ? rows : null
    } catch (error) {
      console.error('获取用户token失败:', error)
      throw error
    }
  },
  updateTokenAlias: async (
    user_id: string,
    tokenHash: string,
    alias: string | null
  ): Promise<boolean> => {
    try {
      const [result] = await pool.execute<ResultSetHeader>(
        'UPDATE tokens SET alias = ? WHERE token = ? AND user_id = ?',
        [alias, tokenHash, user_id]
      )
      return result.affectedRows > 0
    } catch (error) {
      console.error('更新 token 别名失败:', error)
      throw error
    }
  }
}
export const imageData = {
  getById: async (id: number, userId: string, groupId: string | null = null): Promise<Image | null> => {
    const ow = ownerWhere(userId, groupId)
    const [rows] = await pool.execute<Image[]>(
      `SELECT * FROM images WHERE id = ? AND ${ow.sql}`,
      [id, ...ow.params]
    )
    return rows[0] ?? null
  },
  getImageList: async (userId: string, groupId: string | null, offset: number, sort: 'time' | 'time_desc' | 'name' = 'time_desc', search: string = '', tagId: number | null = null): Promise<Image[]> => {
    const sortMap: Record<string, string> = {
      'time': 'i.created_at',
      'time_desc': 'i.created_at DESC',
      'name': 'i.name'
    }
    const sortSql = sortMap[sort] || 'i.created_at DESC'
    const ow = ownerWhere(userId, groupId)

    let query: string
    const params: (string | number)[] = [...ow.params]

    if (tagId) {
      query = `SELECT i.* FROM images i INNER JOIN image_tag_map m ON i.id = m.image_id WHERE i.${ow.sql} AND m.tag_id = ?`
      params.push(tagId)
    } else {
      query = `SELECT i.* FROM images i WHERE i.${ow.sql}`
    }

    if (search && search.trim() !== '') {
      query += ' AND i.name LIKE ?'
      params.push(`%${search.trim()}%`)
    }

    query += ` ORDER BY ${sortSql} LIMIT 30 OFFSET ?`
    params.push(offset * 30)

    const [rows] = await pool.execute<Image[]>(query, params)
    return rows
  },
  addImage: async (name: string, url: string, size: number, userId: string, groupId: string | null, remark: string): Promise<ResultSetHeader> => {
    const [result] = await pool.execute<ResultSetHeader>(
      'INSERT INTO images (name, url, size, user_id, group_id, remark) VALUES (?, ?, ?, ?, ?, ?)',
      [name, url, size, userId, groupId, remark]
    )
    return result
  },
  renameImage: async (id: number, name: string, userId: string, groupId: string | null = null): Promise<boolean> => {
    const ow = ownerWhere(userId, groupId)
    const [result] = await pool.execute<ResultSetHeader>(
      `UPDATE images SET name = ? WHERE id = ? AND ${ow.sql}`,
      [name, id, ...ow.params]
    )
    return result.affectedRows > 0
  },
  updateRemark: async (id: number, remark: string, userId: string, groupId: string | null = null): Promise<boolean> => {
    const ow = ownerWhere(userId, groupId)
    const [result] = await pool.execute<ResultSetHeader>(
      `UPDATE images SET remark = ? WHERE id = ? AND ${ow.sql}`,
      [remark, id, ...ow.params]
    )
    return result.affectedRows > 0
  },
  deleteImage: async (id: number, userId: string, groupId: string | null = null): Promise<Image | null> => {
    const existing = await imageData.getById(id, userId, groupId)
    if (!existing) return null
    const ow = ownerWhere(userId, groupId)
    const [result] = await pool.execute<ResultSetHeader>(
      `DELETE FROM images WHERE id = ? AND ${ow.sql}`,
      [id, ...ow.params]
    )
    if (result.affectedRows > 0) {
      await pool.execute('DELETE FROM image_tag_map WHERE image_id = ?', [id])
      return existing
    }
    return null
  }
}

export interface ImageTag extends RowDataPacket {
  id: number
  name: string
  user_id: string
  created_at: Date
}

export const imageTagData = {
  getById: async (id: number, userId: string, groupId: string | null = null): Promise<ImageTag | null> => {
    const ow = ownerWhere(userId, groupId)
    const [rows] = await pool.execute<ImageTag[]>(
      `SELECT * FROM image_tags WHERE id = ? AND ${ow.sql}`,
      [id, ...ow.params]
    )
    return rows[0] ?? null
  },
  list: async (userId: string, groupId: string | null = null): Promise<ImageTag[]> => {
    const ow = ownerWhere(userId, groupId)
    const [rows] = await pool.execute<ImageTag[]>(
      `SELECT * FROM image_tags WHERE ${ow.sql} ORDER BY name`,
      ow.params
    )
    return rows
  },
  create: async (name: string, userId: string, groupId: string | null = null): Promise<ImageTag> => {
    const scopeKey = ownerScopeKey(userId, groupId)
    const [existingRows] = await pool.execute<ImageTag[]>(
      'SELECT * FROM image_tags WHERE scope_key = ? AND name = ? LIMIT 1',
      [scopeKey, name]
    )
    if (existingRows[0]) return existingRows[0]
    try {
      const [result] = await pool.execute<ResultSetHeader>(
        'INSERT INTO image_tags (name, user_id, group_id, scope_key) VALUES (?, ?, ?, ?)',
        [name, userId, groupId, scopeKey]
      )
      const [rows] = await pool.execute<ImageTag[]>(
        'SELECT * FROM image_tags WHERE id = ?',
        [result.insertId]
      )
      return rows[0]
    } catch (e: unknown) {
      const err = e as { code?: string }
      if (err.code !== 'ER_DUP_ENTRY') throw e
      const [rows] = await pool.execute<ImageTag[]>(
        'SELECT * FROM image_tags WHERE scope_key = ? AND name = ? LIMIT 1',
        [scopeKey, name]
      )
      if (rows[0]) return rows[0]
      throw e
    }
  },
  remove: async (id: number, userId: string, groupId: string | null = null): Promise<boolean> => {
    const ow = ownerWhere(userId, groupId)
    const [result] = await pool.execute<ResultSetHeader>(
      `DELETE FROM image_tags WHERE id = ? AND ${ow.sql}`,
      [id, ...ow.params]
    )
    if (result.affectedRows > 0) {
      await pool.execute('DELETE FROM image_tag_map WHERE tag_id = ?', [id])
      return true
    }
    return false
  },
  getTagsForImage: async (imageId: number): Promise<ImageTag[]> => {
    const [rows] = await pool.execute<ImageTag[]>(
      'SELECT t.* FROM image_tags t INNER JOIN image_tag_map m ON t.id = m.tag_id WHERE m.image_id = ? ORDER BY t.name',
      [imageId]
    )
    return rows
  },
  addTagToImage: async (imageId: number, tagId: number): Promise<boolean> => {
    try {
      await pool.execute(
        'INSERT INTO image_tag_map (image_id, tag_id) VALUES (?, ?)',
        [imageId, tagId]
      )
      return true
    } catch (e: unknown) {
      const err = e as { code?: string }
      if (err.code === 'ER_DUP_ENTRY') return false
      throw e
    }
  },
  removeTagFromImage: async (imageId: number, tagId: number): Promise<boolean> => {
    const [result] = await pool.execute<ResultSetHeader>(
      'DELETE FROM image_tag_map WHERE image_id = ? AND tag_id = ?',
      [imageId, tagId]
    )
    return result.affectedRows > 0
  }
}

export interface NoteTag extends RowDataPacket {
  id: number
  name: string
  user_id: string
  created_at: Date
}

export const noteTagData = {
  getById: async (id: number, userId: string, groupId: string | null = null): Promise<NoteTag | null> => {
    const ow = ownerWhere(userId, groupId)
    const [rows] = await pool.execute<NoteTag[]>(
      `SELECT * FROM note_tags WHERE id = ? AND ${ow.sql}`,
      [id, ...ow.params]
    )
    return rows[0] ?? null
  },
  list: async (userId: string, groupId: string | null = null): Promise<NoteTag[]> => {
    const ow = ownerWhere(userId, groupId)
    const [rows] = await pool.execute<NoteTag[]>(
      `SELECT * FROM note_tags WHERE ${ow.sql} ORDER BY name`,
      ow.params
    )
    return rows
  },
  create: async (name: string, userId: string, groupId: string | null = null): Promise<NoteTag> => {
    const scopeKey = ownerScopeKey(userId, groupId)
    const [existingRows] = await pool.execute<NoteTag[]>(
      'SELECT * FROM note_tags WHERE scope_key = ? AND name = ? LIMIT 1',
      [scopeKey, name]
    )
    if (existingRows[0]) return existingRows[0]
    try {
      const [result] = await pool.execute<ResultSetHeader>(
        'INSERT INTO note_tags (name, user_id, group_id, scope_key) VALUES (?, ?, ?, ?)',
        [name, userId, groupId, scopeKey]
      )
      const [rows] = await pool.execute<NoteTag[]>(
        'SELECT * FROM note_tags WHERE id = ?',
        [result.insertId]
      )
      return rows[0]
    } catch (e: unknown) {
      const err = e as { code?: string }
      if (err.code !== 'ER_DUP_ENTRY') throw e
      const [rows] = await pool.execute<NoteTag[]>(
        'SELECT * FROM note_tags WHERE scope_key = ? AND name = ? LIMIT 1',
        [scopeKey, name]
      )
      if (rows[0]) return rows[0]
      throw e
    }
  },
  remove: async (id: number, userId: string, groupId: string | null = null): Promise<boolean> => {
    const ow = ownerWhere(userId, groupId)
    const [result] = await pool.execute<ResultSetHeader>(
      `DELETE FROM note_tags WHERE id = ? AND ${ow.sql}`,
      [id, ...ow.params]
    )
    if (result.affectedRows > 0) {
      await pool.execute('DELETE FROM note_tag_map WHERE tag_id = ?', [id])
      return true
    }
    return false
  },
  getTagsForNote: async (noteId: string): Promise<NoteTag[]> => {
    const [rows] = await pool.execute<NoteTag[]>(
      'SELECT t.* FROM note_tags t INNER JOIN note_tag_map m ON t.id = m.tag_id WHERE m.note_id = ? ORDER BY t.name',
      [noteId]
    )
    return rows
  },
  addTagToNote: async (noteId: string, tagId: number): Promise<boolean> => {
    try {
      await pool.execute(
        'INSERT INTO note_tag_map (note_id, tag_id) VALUES (?, ?)',
        [noteId, tagId]
      )
      return true
    } catch (e: unknown) {
      const err = e as { code?: string }
      if (err.code === 'ER_DUP_ENTRY') return false
      throw e
    }
  },
  removeTagFromNote: async (noteId: string, tagId: number): Promise<boolean> => {
    const [result] = await pool.execute<ResultSetHeader>(
      'DELETE FROM note_tag_map WHERE note_id = ? AND tag_id = ?',
      [noteId, tagId]
    )
    return result.affectedRows > 0
  }
}

export interface DriveFolder extends RowDataPacket {
  id: string
  name: string
  parent_id: string | null
  user_id: string
  created_at: Date
}

export interface DriveFile extends RowDataPacket {
  id: number
  name: string
  oss_key: string
  size: number
  mime_type: string
  folder_id: string | null
  user_id: string
  created_at: Date
}

/** 网盘列表单次查询条数（文件夹、文件各自 LIMIT） */
export const DRIVE_PAGE_SIZE = 30

const createDriveId = () => crypto.randomUUID()

const getDriveSortSql = (sort: 'time' | 'time_desc' | 'name' = 'time_desc') => {
  const sortMap: Record<string, string> = {
    time: 'created_at',
    time_desc: 'created_at DESC',
    name: 'name'
  }

  return sortMap[sort] || 'created_at DESC'
}

export const fileFolderData = {
  getFolderById: async (id: string, userId: string, groupId: string | null = null): Promise<DriveFolder | null> => {
    const ow = ownerWhere(userId, groupId)
    const [rows] = await pool.execute<DriveFolder[]>(
      `SELECT * FROM drive_folders WHERE id = ? AND ${ow.sql}`,
      [id, ...ow.params]
    )
    return rows[0] ?? null
  },
  createFolder: async (name: string, parentId: string | null, userId: string, groupId: string | null = null): Promise<DriveFolder | null> => {
    const id = createDriveId()
    await pool.execute<ResultSetHeader>(
      'INSERT INTO drive_folders (id, name, parent_id, user_id, group_id) VALUES (?, ?, ?, ?, ?)',
      [id, name, parentId, userId, groupId]
    )
    return await fileFolderData.getFolderById(id, userId, groupId)
  },
  listByParent: async (
    userId: string,
    groupId: string | null,
    parentId: string | null,
    sort: 'time' | 'time_desc' | 'name' = 'name',
    search: string = '',
    offset: number = 0
  ): Promise<DriveFolder[]> => {
    const ow = ownerWhere(userId, groupId)
    let query = `SELECT * FROM drive_folders WHERE ${ow.sql} AND parent_id <=> ?`
    const params: Array<string | number | null> = [...ow.params, parentId]

    if (search.trim() !== '') {
      query += ' AND name LIKE ?'
      params.push(`%${search.trim()}%`)
    }

    query += ` ORDER BY ${getDriveSortSql(sort)} LIMIT ${DRIVE_PAGE_SIZE} OFFSET ?`
    params.push(offset * DRIVE_PAGE_SIZE)

    const [rows] = await pool.execute<DriveFolder[]>(query, params)
    return rows
  },
  searchFolders: async (
    userId: string,
    groupId: string | null,
    search: string,
    sort: 'time' | 'time_desc' | 'name' = 'name',
    offset: number = 0
  ): Promise<DriveFolder[]> => {
    const ow = ownerWhere(userId, groupId)
    const [rows] = await pool.execute<DriveFolder[]>(
      `SELECT * FROM drive_folders WHERE ${ow.sql} AND name LIKE ? ORDER BY ${getDriveSortSql(sort)} LIMIT ${DRIVE_PAGE_SIZE} OFFSET ?`,
      [...ow.params, `%${search.trim()}%`, offset * DRIVE_PAGE_SIZE]
    )
    return rows
  },
  renameFolder: async (id: string, name: string, userId: string, groupId: string | null = null): Promise<boolean> => {
    const ow = ownerWhere(userId, groupId)
    const [result] = await pool.execute<ResultSetHeader>(
      `UPDATE drive_folders SET name = ? WHERE id = ? AND ${ow.sql}`,
      [name, id, ...ow.params]
    )
    return result.affectedRows > 0
  },
  findByNameInParent: async (
    name: string,
    parentId: string | null,
    userId: string,
    groupId: string | null = null,
    excludeId?: string
  ): Promise<DriveFolder | null> => {
    const ow = ownerWhere(userId, groupId)
    let query = `SELECT * FROM drive_folders WHERE ${ow.sql} AND parent_id <=> ? AND name = ?`
    const params: Array<string | null> = [...ow.params, parentId, name]
    if (excludeId) {
      query += ' AND id <> ?'
      params.push(excludeId)
    }
    query += ' LIMIT 1'
    const [rows] = await pool.execute<DriveFolder[]>(query, params)
    return rows[0] ?? null
  },
  listAll: async (userId: string, groupId: string | null = null): Promise<DriveFolder[]> => {
    const ow = ownerWhere(userId, groupId)
    const [rows] = await pool.execute<DriveFolder[]>(
      `SELECT * FROM drive_folders WHERE ${ow.sql} ORDER BY name`,
      ow.params
    )
    return rows
  },
  getSubtreeFolderIds: async (rootFolderId: string, userId: string, groupId: string | null = null): Promise<string[]> => {
    const all = await fileFolderData.listAll(userId, groupId)
    if (!all.some(f => f.id === rootFolderId)) return []
    const childrenMap = new Map<string, string[]>()
    for (const f of all) {
      if (!f.parent_id) continue
      let list = childrenMap.get(f.parent_id)
      if (!list) {
        list = []
        childrenMap.set(f.parent_id, list)
      }
      list.push(f.id)
    }
    const result: string[] = []
    const visited = new Set<string>()
    const queue = [rootFolderId]
    while (queue.length > 0) {
      const cur = queue.shift()!
      if (visited.has(cur)) continue
      visited.add(cur)
      result.push(cur)
      const children = childrenMap.get(cur)
      if (children) {
        for (const childId of children) {
          if (!visited.has(childId)) queue.push(childId)
        }
      }
    }
    return result
  },
  moveFolder: async (id: string, targetParentId: string | null, userId: string, groupId: string | null = null): Promise<boolean> => {
    const ow = ownerWhere(userId, groupId)
    const [result] = await pool.execute<ResultSetHeader>(
      `UPDATE drive_folders SET parent_id = ? WHERE id = ? AND ${ow.sql}`,
      [targetParentId, id, ...ow.params]
    )
    return result.affectedRows > 0
  },
  deleteFolderTree: async (
    folderId: string,
    userId: string,
    groupId: string | null = null
  ): Promise<{ deletedFiles: Array<{ oss_key: string; size: number }>; deletedFolderCount: number }> => {
    const folderIds = await fileFolderData.getSubtreeFolderIds(folderId, userId, groupId)
    if (folderIds.length === 0) {
      return { deletedFiles: [], deletedFolderCount: 0 }
    }
    const ow = ownerWhere(userId, groupId)
    const placeholders = folderIds.map(() => '?').join(',')
    const connection = await pool.getConnection()
    try {
      await connection.beginTransaction()
      const [fileRows] = await connection.execute<DriveFile[]>(
        `SELECT oss_key, size FROM drive_files WHERE folder_id IN (${placeholders}) AND ${ow.sql}`,
        [...folderIds, ...ow.params]
      )
      await connection.execute<ResultSetHeader>(
        `DELETE FROM drive_files WHERE folder_id IN (${placeholders}) AND ${ow.sql}`,
        [...folderIds, ...ow.params]
      )
      const [folderResult] = await connection.execute<ResultSetHeader>(
        `DELETE FROM drive_folders WHERE id IN (${placeholders}) AND ${ow.sql}`,
        [...folderIds, ...ow.params]
      )
      await connection.commit()
      return {
        deletedFiles: fileRows.map(r => ({ oss_key: r.oss_key, size: Number(r.size || 0) })),
        deletedFolderCount: folderResult.affectedRows,
      }
    } catch (error) {
      await connection.rollback()
      throw error
    } finally {
      connection.release()
    }
  },
  getBreadcrumbs: async (folderId: string | null, userId: string, groupId: string | null = null): Promise<DriveFolder[]> => {
    if (!folderId) return []
    const breadcrumbs: DriveFolder[] = []
    const visited = new Set<string>()
    const MAX_DEPTH = 64
    let currentId: string | null = folderId
    while (currentId && breadcrumbs.length < MAX_DEPTH) {
      if (visited.has(currentId)) break
      visited.add(currentId)
      const folder = await fileFolderData.getFolderById(currentId, userId, groupId)
      if (!folder) break
      breadcrumbs.unshift(folder)
      currentId = folder.parent_id
    }
    return breadcrumbs
  }
}

export const fileData = {
  getFileById: async (id: number, userId: string, groupId: string | null = null): Promise<DriveFile | null> => {
    const ow = ownerWhere(userId, groupId)
    const [rows] = await pool.execute<DriveFile[]>(
      `SELECT * FROM drive_files WHERE id = ? AND ${ow.sql}`,
      [id, ...ow.params]
    )
    return rows[0] ?? null
  },
  addFile: async (
    name: string,
    ossKey: string,
    size: number,
    mimeType: string,
    folderId: string | null,
    userId: string,
    groupId: string | null = null
  ): Promise<DriveFile | null> => {
    const [result] = await pool.execute<ResultSetHeader>(
      'INSERT INTO drive_files (name, oss_key, size, mime_type, folder_id, user_id, group_id) VALUES (?, ?, ?, ?, ?, ?, ?)',
      [name, ossKey, size, mimeType, folderId, userId, groupId]
    )
    return await fileData.getFileById(result.insertId, userId, groupId)
  },
  renameFile: async (id: number, name: string, userId: string, groupId: string | null = null): Promise<boolean> => {
    const ow = ownerWhere(userId, groupId)
    const [result] = await pool.execute<ResultSetHeader>(
      `UPDATE drive_files SET name = ? WHERE id = ? AND ${ow.sql}`,
      [name, id, ...ow.params]
    )
    return result.affectedRows > 0
  },
  moveFile: async (id: number, folderId: string | null, userId: string, groupId: string | null = null): Promise<boolean> => {
    const ow = ownerWhere(userId, groupId)
    const [result] = await pool.execute<ResultSetHeader>(
      `UPDATE drive_files SET folder_id = ? WHERE id = ? AND ${ow.sql}`,
      [folderId, id, ...ow.params]
    )
    return result.affectedRows > 0
  },
  deleteFile: async (id: number, userId: string, groupId: string | null = null): Promise<DriveFile | null> => {
    const existing = await fileData.getFileById(id, userId, groupId)
    if (!existing) return null
    const ow = ownerWhere(userId, groupId)
    const [result] = await pool.execute<ResultSetHeader>(
      `DELETE FROM drive_files WHERE id = ? AND ${ow.sql}`,
      [id, ...ow.params]
    )
    return result.affectedRows > 0 ? existing : null
  },
  listByFolder: async (
    userId: string,
    groupId: string | null,
    folderId: string | null,
    sort: 'time' | 'time_desc' | 'name' = 'time_desc',
    search: string = '',
    offset: number = 0
  ): Promise<DriveFile[]> => {
    const ow = ownerWhere(userId, groupId)
    let query = `SELECT * FROM drive_files WHERE ${ow.sql} AND folder_id <=> ?`
    const params: Array<string | number | null> = [...ow.params, folderId]

    if (search.trim() !== '') {
      query += ' AND name LIKE ?'
      params.push(`%${search.trim()}%`)
    }

    query += ` ORDER BY ${getDriveSortSql(sort)} LIMIT ${DRIVE_PAGE_SIZE} OFFSET ?`
    params.push(offset * DRIVE_PAGE_SIZE)

    const [rows] = await pool.execute<DriveFile[]>(query, params)
    return rows
  },
  searchFiles: async (
    userId: string,
    groupId: string | null,
    search: string,
    offset: number = 0,
    folderId: string | null = null,
    sort: 'time' | 'time_desc' | 'name' = 'time_desc',
    searchAll: boolean = false
  ): Promise<DriveFile[]> => {
    if (searchAll) {
      const ow = ownerWhere(userId, groupId)
      const [rows] = await pool.execute<DriveFile[]>(
        `SELECT * FROM drive_files WHERE ${ow.sql} AND name LIKE ? ORDER BY ${getDriveSortSql(sort)} LIMIT ${DRIVE_PAGE_SIZE} OFFSET ?`,
        [...ow.params, `%${search.trim()}%`, offset * DRIVE_PAGE_SIZE]
      )
      return rows
    }
    return await fileData.listByFolder(userId, groupId, folderId, sort, search, offset)
  }
}

export interface Bookmark extends RowDataPacket {
  id: number
  type: string
  title: string
  description: string
  content: string | null
  url: string
  ref_id: string | null
  user_id: string
  created_at: Date
}

const BOOKMARK_PAGE_SIZE = 30

export const bookmarkData = {
  list: async (
    userId: string,
    groupId: string | null,
    offset: number,
    sort: 'time' | 'time_desc' | 'name' = 'time_desc',
    search: string = '',
    tagId: number | null = null,
    type: string | null = null
  ): Promise<Bookmark[]> => {
    const sortMap: Record<string, string> = {
      time: 'b.created_at',
      time_desc: 'b.created_at DESC',
      name: 'b.title'
    }
    const sortSql = sortMap[sort] || 'b.created_at DESC'
    const ow = ownerWhere(userId, groupId)
    const params: (string | number)[] = [...ow.params]
    let query: string

    if (tagId) {
      query = `SELECT b.* FROM bookmarks b INNER JOIN bookmark_tag_map m ON b.id = m.bookmark_id WHERE b.${ow.sql} AND m.tag_id = ?`
      params.push(tagId)
    } else {
      query = `SELECT b.* FROM bookmarks b WHERE b.${ow.sql}`
    }

    if (type) {
      query += ' AND b.type = ?'
      params.push(type)
    }

    if (search.trim()) {
      query += ' AND (b.title LIKE ? OR b.description LIKE ?)'
      const kw = `%${search.trim()}%`
      params.push(kw, kw)
    }

    query += ` ORDER BY ${sortSql} LIMIT ${BOOKMARK_PAGE_SIZE} OFFSET ?`
    params.push(offset * BOOKMARK_PAGE_SIZE)

    const [rows] = await pool.execute<Bookmark[]>(query, params)
    return rows
  },
  add: async (
    type: string,
    title: string,
    description: string,
    url: string,
    refId: string | null,
    userId: string,
    groupId: string | null = null,
    content: string | null = null
  ): Promise<Bookmark> => {
    const scopeKey = ownerScopeKey(userId, groupId)
    const [result] = await pool.execute<ResultSetHeader>(
      'INSERT INTO bookmarks (type, title, description, content, url, ref_id, user_id, group_id, scope_key) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [type, title, description, content, url, refId, userId, groupId, scopeKey]
    )
    const [rows] = await pool.execute<Bookmark[]>(
      'SELECT * FROM bookmarks WHERE id = ?',
      [result.insertId]
    )
    return rows[0]
  },
  getById: async (id: number, userId: string, groupId: string | null = null): Promise<Bookmark | null> => {
    const ow = ownerWhere(userId, groupId)
    const [rows] = await pool.execute<Bookmark[]>(
      `SELECT * FROM bookmarks WHERE id = ? AND ${ow.sql}`,
      [id, ...ow.params]
    )
    return rows[0] ?? null
  },
  update: async (
    id: number,
    fields: { title?: string; description?: string; url?: string; content?: string | null },
    userId: string,
    groupId: string | null = null
  ): Promise<Bookmark | null> => {
    const ow = ownerWhere(userId, groupId)
    const sets: string[] = []
    const params: Array<string | number | null> = []
    if (fields.title !== undefined) { sets.push('title = ?'); params.push(fields.title) }
    if (fields.description !== undefined) { sets.push('description = ?'); params.push(fields.description) }
    if (fields.url !== undefined) { sets.push('url = ?'); params.push(fields.url) }
    if (fields.content !== undefined) { sets.push('content = ?'); params.push(fields.content) }
    if (sets.length === 0) return await bookmarkData.getById(id, userId, groupId)
    params.push(id, ...ow.params)
    const [result] = await pool.execute<ResultSetHeader>(
      `UPDATE bookmarks SET ${sets.join(', ')} WHERE id = ? AND ${ow.sql}`,
      params
    )
    if (result.affectedRows === 0) return null
    return await bookmarkData.getById(id, userId, groupId)
  },
  remove: async (id: number, userId: string, groupId: string | null = null): Promise<boolean> => {
    const ow = ownerWhere(userId, groupId)
    const [result] = await pool.execute<ResultSetHeader>(
      `DELETE FROM bookmarks WHERE id = ? AND ${ow.sql}`,
      [id, ...ow.params]
    )
    if (result.affectedRows > 0) {
      await pool.execute('DELETE FROM bookmark_tag_map WHERE bookmark_id = ?', [id])
      return true
    }
    return false
  },
  findByRef: async (userId: string, groupId: string | null, type: string, refId: string): Promise<Bookmark | null> => {
    const ow = ownerWhere(userId, groupId)
    const [rows] = await pool.execute<Bookmark[]>(
      `SELECT * FROM bookmarks WHERE ${ow.sql} AND type = ? AND ref_id = ?`,
      [...ow.params, type, refId]
    )
    return rows[0] ?? null
  },
  findByUrl: async (userId: string, groupId: string | null, url: string): Promise<Bookmark | null> => {
    const ow = ownerWhere(userId, groupId)
    const [rows] = await pool.execute<Bookmark[]>(
      `SELECT * FROM bookmarks WHERE ${ow.sql} AND type = ? AND url = ?`,
      [...ow.params, 'url', url]
    )
    return rows[0] ?? null
  }
}

export interface BookmarkTag extends RowDataPacket {
  id: number
  name: string
  user_id: string
  created_at: Date
}

export const bookmarkTagData = {
  getById: async (id: number, userId: string, groupId: string | null = null): Promise<BookmarkTag | null> => {
    const ow = ownerWhere(userId, groupId)
    const [rows] = await pool.execute<BookmarkTag[]>(
      `SELECT * FROM bookmark_tags WHERE id = ? AND ${ow.sql}`,
      [id, ...ow.params]
    )
    return rows[0] ?? null
  },
  getByIds: async (ids: number[], userId: string, groupId: string | null = null): Promise<BookmarkTag[]> => {
    if (ids.length === 0) return []
    const ow = ownerWhere(userId, groupId)
    const placeholders = ids.map(() => '?').join(',')
    const [rows] = await pool.execute<BookmarkTag[]>(
      `SELECT * FROM bookmark_tags WHERE id IN (${placeholders}) AND ${ow.sql}`,
      [...ids, ...ow.params]
    )
    return rows
  },
  list: async (userId: string, groupId: string | null = null): Promise<BookmarkTag[]> => {
    const ow = ownerWhere(userId, groupId)
    const [rows] = await pool.execute<BookmarkTag[]>(
      `SELECT * FROM bookmark_tags WHERE ${ow.sql} ORDER BY name`,
      ow.params
    )
    return rows
  },
  create: async (name: string, userId: string, groupId: string | null = null): Promise<BookmarkTag> => {
    const scopeKey = ownerScopeKey(userId, groupId)
    const [existingRows] = await pool.execute<BookmarkTag[]>(
      'SELECT * FROM bookmark_tags WHERE scope_key = ? AND name = ? LIMIT 1',
      [scopeKey, name]
    )
    if (existingRows[0]) return existingRows[0]
    try {
      const [result] = await pool.execute<ResultSetHeader>(
        'INSERT INTO bookmark_tags (name, user_id, group_id, scope_key) VALUES (?, ?, ?, ?)',
        [name, userId, groupId, scopeKey]
      )
      const [rows] = await pool.execute<BookmarkTag[]>(
        'SELECT * FROM bookmark_tags WHERE id = ?',
        [result.insertId]
      )
      return rows[0]
    } catch (e: unknown) {
      const err = e as { code?: string }
      if (err.code !== 'ER_DUP_ENTRY') throw e
      const [rows] = await pool.execute<BookmarkTag[]>(
        'SELECT * FROM bookmark_tags WHERE scope_key = ? AND name = ? LIMIT 1',
        [scopeKey, name]
      )
      if (rows[0]) return rows[0]
      throw e
    }
  },
  remove: async (id: number, userId: string, groupId: string | null = null): Promise<boolean> => {
    const ow = ownerWhere(userId, groupId)
    const [result] = await pool.execute<ResultSetHeader>(
      `DELETE FROM bookmark_tags WHERE id = ? AND ${ow.sql}`,
      [id, ...ow.params]
    )
    if (result.affectedRows > 0) {
      await pool.execute('DELETE FROM bookmark_tag_map WHERE tag_id = ?', [id])
      return true
    }
    return false
  },
  getTagsForBookmark: async (bookmarkId: number): Promise<BookmarkTag[]> => {
    const [rows] = await pool.execute<BookmarkTag[]>(
      'SELECT t.* FROM bookmark_tags t INNER JOIN bookmark_tag_map m ON t.id = m.tag_id WHERE m.bookmark_id = ? ORDER BY t.name',
      [bookmarkId]
    )
    return rows
  },
  addTagToBookmark: async (bookmarkId: number, tagId: number): Promise<boolean> => {
    try {
      await pool.execute(
        'INSERT INTO bookmark_tag_map (bookmark_id, tag_id) VALUES (?, ?)',
        [bookmarkId, tagId]
      )
      return true
    } catch (e: unknown) {
      const err = e as { code?: string }
      if (err.code === 'ER_DUP_ENTRY') return false
      throw e
    }
  },
  removeTagFromBookmark: async (bookmarkId: number, tagId: number): Promise<boolean> => {
    const [result] = await pool.execute<ResultSetHeader>(
      'DELETE FROM bookmark_tag_map WHERE bookmark_id = ? AND tag_id = ?',
      [bookmarkId, tagId]
    )
    return result.affectedRows > 0
  }
}

export interface UserSetting extends RowDataPacket {
  user_id: string
  k: string
  v: string
}

export const settingData = {
  getAll: async (userId: string): Promise<Record<string, string>> => {
    const [rows] = await pool.execute<UserSetting[]>(
      "SELECT k, v FROM user_settings WHERE user_id = ? AND k NOT LIKE 'stat\\_%'",
      [userId]
    )
    const result: Record<string, string> = {}
    for (const row of rows) {
      result[row.k] = row.v
    }
    return result
  },
  set: async (userId: string, key: string, value: string): Promise<void> => {
    await pool.execute(
      'INSERT INTO user_settings (user_id, k, v) VALUES (?, ?, ?) ON DUPLICATE KEY UPDATE v = VALUES(v)',
      [userId, key, value]
    )
  },
  remove: async (userId: string, key: string): Promise<boolean> => {
    const [result] = await pool.execute<ResultSetHeader>(
      'DELETE FROM user_settings WHERE user_id = ? AND k = ?',
      [userId, key]
    )
    return result.affectedRows > 0
  }
}

export interface UsageStats {
  notes_count: number
  bookmarks_count: number
  images_count: number
  images_size: number
  files_count: number
  files_size: number
}

const STAT_COLUMN_MAP = {
  stat_notes_count: 'notes_count',
  stat_bookmarks_count: 'bookmarks_count',
  stat_images_count: 'images_count',
  stat_images_size: 'images_size',
  stat_files_count: 'files_count',
  stat_files_size: 'files_size',
} as const

type StatKey = keyof typeof STAT_COLUMN_MAP

interface UsageStatsRow extends RowDataPacket {
  notes_count: number
  bookmarks_count: number
  images_count: number
  images_size: number
  files_count: number
  files_size: number
}

export const usageStatsData = {
  recalculate: async (userId: string, groupId: string | null = null): Promise<UsageStats> => {
    const ow = ownerWhere(userId, groupId)
    const [[notes], [bookmarks], [images], [files]] = await Promise.all([
      pool.execute<RowDataPacket[]>(`SELECT COUNT(*) AS cnt FROM notes WHERE ${ow.sql}`, ow.params),
      pool.execute<RowDataPacket[]>(`SELECT COUNT(*) AS cnt FROM bookmarks WHERE ${ow.sql}`, ow.params),
      pool.execute<RowDataPacket[]>(`SELECT COUNT(*) AS cnt, COALESCE(SUM(size), 0) AS total_size FROM images WHERE ${ow.sql}`, ow.params),
      pool.execute<RowDataPacket[]>(`SELECT COUNT(*) AS cnt, COALESCE(SUM(size), 0) AS total_size FROM drive_files WHERE ${ow.sql}`, ow.params),
    ])

    const stats: UsageStats = {
      notes_count: Number(notes[0].cnt),
      bookmarks_count: Number(bookmarks[0].cnt),
      images_count: Number(images[0].cnt),
      images_size: Number(images[0].total_size),
      files_count: Number(files[0].cnt),
      files_size: Number(files[0].total_size),
    }

    const scopeKey = ownerScopeKey(userId, groupId)
    await pool.execute(
      `INSERT INTO usage_stats
        (scope_key, notes_count, bookmarks_count, images_count, images_size, files_count, files_size)
       VALUES (?, ?, ?, ?, ?, ?, ?)
       ON DUPLICATE KEY UPDATE
        notes_count = VALUES(notes_count),
        bookmarks_count = VALUES(bookmarks_count),
        images_count = VALUES(images_count),
        images_size = VALUES(images_size),
        files_count = VALUES(files_count),
        files_size = VALUES(files_size)`,
      [
        scopeKey,
        stats.notes_count,
        stats.bookmarks_count,
        stats.images_count,
        stats.images_size,
        stats.files_count,
        stats.files_size,
      ]
    )

    return stats
  },

  get: async (userId: string, groupId: string | null = null): Promise<UsageStats> => {
    const scopeKey = ownerScopeKey(userId, groupId)
    const [rows] = await pool.execute<UsageStatsRow[]>(
      'SELECT notes_count, bookmarks_count, images_count, images_size, files_count, files_size FROM usage_stats WHERE scope_key = ?',
      [scopeKey]
    )

    if (rows.length === 0) {
      return await usageStatsData.recalculate(userId, groupId)
    }

    const row = rows[0]
    return {
      notes_count: Number(row.notes_count || 0),
      bookmarks_count: Number(row.bookmarks_count || 0),
      images_count: Number(row.images_count || 0),
      images_size: Number(row.images_size || 0),
      files_count: Number(row.files_count || 0),
      files_size: Number(row.files_size || 0),
    }
  },

  increment: async (userId: string, groupId: string | null, key: StatKey, delta: number): Promise<void> => {
    const col = STAT_COLUMN_MAP[key]
    if (!col) return
    const scopeKey = ownerScopeKey(userId, groupId)
    // 仅在统计行已初始化时做增量更新；尚未初始化时留给下次 get() 全量重算，避免出现部分字段为 0 的脏数据
    await pool.execute(
      `UPDATE usage_stats SET ${col} = GREATEST(0, ${col} + ?) WHERE scope_key = ?`,
      [delta, scopeKey]
    )
  },
}

export interface TimelineItem extends RowDataPacket {
  type: 'note' | 'image' | 'file' | 'bookmark'
  id: string
  name: string
  summary: string
  url: string | null
  size: number
  created_at: Date
  bookmark_subtype: 'url' | 'image' | 'note' | 'file' | null
  ref_id: string | null
}

export type TimelineFilterType = 'all' | 'note' | 'murmur' | 'image' | 'file' | 'bookmark'

const TIMELINE_PAGE_SIZE = 30

export const timelineData = {
  getTimeline: async (
    userId: string,
    groupId: string | null,
    offset: number,
    filterType: TimelineFilterType = 'all'
  ): Promise<TimelineItem[]> => {
    const C = 'COLLATE utf8mb4_unicode_ci'
    const safeOffset = Math.max(0, Math.floor(offset))
    const offsetRows = safeOffset * TIMELINE_PAGE_SIZE
    const ow = ownerWhere(userId, groupId)

    if (filterType === 'note') {
      const [rows] = await pool.execute<TimelineItem[]>(
        `SELECT 'note' ${C} AS type, id ${C} AS id, title ${C} AS name, LEFT(content, 400) ${C} AS summary, NULL AS url, 0 AS size, created_at, NULL AS bookmark_subtype, NULL AS ref_id
         FROM notes
         WHERE ${ow.sql} AND TRIM(COALESCE(content, '')) <> ''
         ORDER BY created_at DESC
         LIMIT ${TIMELINE_PAGE_SIZE} OFFSET ${offsetRows}`,
        ow.params
      )
      return rows
    }

    if (filterType === 'murmur') {
      const [rows] = await pool.execute<TimelineItem[]>(
        `SELECT 'note' ${C} AS type, id ${C} AS id, title ${C} AS name, '' ${C} AS summary, NULL AS url, 0 AS size, created_at, NULL AS bookmark_subtype, NULL AS ref_id
         FROM notes
         WHERE ${ow.sql} AND TRIM(COALESCE(content, '')) = ''
         ORDER BY created_at DESC
         LIMIT ${TIMELINE_PAGE_SIZE} OFFSET ${offsetRows}`,
        ow.params
      )
      return rows
    }

    if (filterType === 'image') {
      const [rows] = await pool.execute<TimelineItem[]>(
        `SELECT 'image' ${C} AS type, CAST(id AS CHAR) ${C} AS id, name ${C} AS name, LEFT(COALESCE(remark, ''), 200) ${C} AS summary, url ${C} AS url, size, created_at, NULL AS bookmark_subtype, NULL AS ref_id
         FROM images
         WHERE ${ow.sql}
         ORDER BY created_at DESC
         LIMIT ${TIMELINE_PAGE_SIZE} OFFSET ${offsetRows}`,
        ow.params
      )
      return rows
    }

    if (filterType === 'file') {
      const [rows] = await pool.execute<TimelineItem[]>(
        `SELECT 'file' ${C} AS type, CAST(id AS CHAR) ${C} AS id, name ${C} AS name, mime_type ${C} AS summary, oss_key ${C} AS url, size, created_at, NULL AS bookmark_subtype, NULL AS ref_id
         FROM drive_files
         WHERE ${ow.sql}
         ORDER BY created_at DESC
         LIMIT ${TIMELINE_PAGE_SIZE} OFFSET ${offsetRows}`,
        ow.params
      )
      return rows
    }

    if (filterType === 'bookmark') {
      const owB = ownerWhereAliased('b', userId, groupId)
      const [rows] = await pool.execute<TimelineItem[]>(
        `SELECT 'bookmark' ${C} AS type, CAST(b.id AS CHAR) ${C} AS id, b.title ${C} AS name, LEFT(COALESCE(b.description, ''), 200) ${C} AS summary, b.url ${C} AS url, 0 AS size, b.created_at, b.type ${C} AS bookmark_subtype, b.ref_id ${C} AS ref_id
         FROM bookmarks b
         WHERE ${owB.sql}
         ORDER BY b.created_at DESC
         LIMIT ${TIMELINE_PAGE_SIZE} OFFSET ${offsetRows}`,
        owB.params
      )
      return rows
    }

    const cap = offsetRows + TIMELINE_PAGE_SIZE
    const owB = ownerWhereAliased('b', userId, groupId)
    const [rows] = await pool.execute<TimelineItem[]>(
      `(SELECT 'note' ${C} AS type, id ${C} AS id, title ${C} AS name, LEFT(content, 400) ${C} AS summary, NULL AS url, 0 AS size, created_at, NULL AS bookmark_subtype, NULL AS ref_id
        FROM notes WHERE ${ow.sql} ORDER BY created_at DESC LIMIT ${cap})
       UNION ALL
       (SELECT 'image' ${C} AS type, CAST(id AS CHAR) ${C} AS id, name ${C} AS name, LEFT(COALESCE(remark, ''), 200) ${C} AS summary, url ${C} AS url, size, created_at, NULL AS bookmark_subtype, NULL AS ref_id
        FROM images WHERE ${ow.sql} ORDER BY created_at DESC LIMIT ${cap})
       UNION ALL
       (SELECT 'file' ${C} AS type, CAST(id AS CHAR) ${C} AS id, name ${C} AS name, mime_type ${C} AS summary, oss_key ${C} AS url, size, created_at, NULL AS bookmark_subtype, NULL AS ref_id
        FROM drive_files WHERE ${ow.sql} ORDER BY created_at DESC LIMIT ${cap})
       UNION ALL
       (SELECT 'bookmark' ${C} AS type, CAST(b.id AS CHAR) ${C} AS id, b.title ${C} AS name, LEFT(COALESCE(b.description, ''), 200) ${C} AS summary, b.url ${C} AS url, 0 AS size, b.created_at, b.type ${C} AS bookmark_subtype, b.ref_id ${C} AS ref_id
        FROM bookmarks b WHERE ${owB.sql} ORDER BY b.created_at DESC LIMIT ${cap})
       ORDER BY created_at DESC
       LIMIT ${TIMELINE_PAGE_SIZE} OFFSET ${offsetRows}`,
      [...ow.params, ...ow.params, ...ow.params, ...owB.params]
    )
    return rows
  }
}

export interface GlobalSearchNoteRow extends RowDataPacket {
  id: string
  title: string
  summary: string
  created_at: Date
  updated_at: Date
}

export interface GlobalSearchBookmarkRow extends RowDataPacket {
  id: number
  type: 'url' | 'image' | 'note' | 'file'
  title: string
  description: string
  url: string
  ref_id: string | null
  created_at: Date
}

export interface GlobalSearchFileRow extends RowDataPacket {
  id: number
  name: string
  oss_key: string
  size: number
  mime_type: string
  folder_id: string | null
  folder_name: string | null
  created_at: Date
}

export interface GlobalSearchImageRow extends RowDataPacket {
  id: number
  name: string
  url: string
  size: number
  remark: string
  created_at: Date
}

export interface GlobalSearchTodoRow extends RowDataPacket {
  id: string
  list_id: string
  list_name: string
  list_color: string
  title: string
  description: string
  done: number
  color: string | null
  updated_at: Date
}

export const globalSearchData = {
  search: async (
    userId: string,
    groupId: string | null,
    keyword: string,
    limitPerType: number = 6
  ) => {
    const trimmed = keyword.trim()
    const safeLimit = Math.min(Math.max(Math.floor(limitPerType), 1), 20)
    if (!trimmed) {
      return {
        notes: [] as GlobalSearchNoteRow[],
        bookmarks: [] as GlobalSearchBookmarkRow[],
        files: [] as GlobalSearchFileRow[],
        images: [] as GlobalSearchImageRow[],
        todos: [] as GlobalSearchTodoRow[],
      }
    }

    const kw = `%${trimmed}%`
    const ow = ownerWhere(userId, groupId)
    const owF = ownerWhereAliased('f', userId, groupId)
    const owTl = ownerWhereAliased('tl', userId, groupId)

    const [
      [notes],
      [bookmarks],
      [files],
      [images],
      [todos],
    ] = await Promise.all([
      pool.execute<GlobalSearchNoteRow[]>(
        `SELECT id, title, LEFT(content, 160) AS summary, created_at, updated_at
         FROM notes
         WHERE ${ow.sql} AND (title LIKE ? OR content LIKE ?)
         ORDER BY updated_at DESC
         LIMIT ${safeLimit}`,
        [...ow.params, kw, kw]
      ),
      pool.execute<GlobalSearchBookmarkRow[]>(
        `SELECT id, type, title, LEFT(COALESCE(description, ''), 160) AS description, url, ref_id, created_at
         FROM bookmarks
         WHERE ${ow.sql} AND (title LIKE ? OR description LIKE ? OR url LIKE ? OR content LIKE ?)
         ORDER BY created_at DESC
         LIMIT ${safeLimit}`,
        [...ow.params, kw, kw, kw, kw]
      ),
      pool.execute<GlobalSearchFileRow[]>(
        `SELECT f.id, f.name, f.oss_key, f.size, f.mime_type, f.folder_id, df.name AS folder_name, f.created_at
         FROM drive_files f
         LEFT JOIN drive_folders df ON f.folder_id = df.id
         WHERE ${owF.sql} AND f.name LIKE ?
         ORDER BY f.created_at DESC
         LIMIT ${safeLimit}`,
        [...owF.params, kw]
      ),
      pool.execute<GlobalSearchImageRow[]>(
        `SELECT id, name, url, size, LEFT(COALESCE(remark, ''), 160) AS remark, created_at
         FROM images
         WHERE ${ow.sql} AND (name LIKE ? OR remark LIKE ?)
         ORDER BY created_at DESC
         LIMIT ${safeLimit}`,
        [...ow.params, kw, kw]
      ),
      pool.execute<GlobalSearchTodoRow[]>(
        `SELECT ti.id, ti.list_id, tl.name AS list_name, tl.color AS list_color, ti.title, LEFT(COALESCE(ti.description, ''), 160) AS description, ti.done, ti.color, ti.updated_at
         FROM todo_items ti
         INNER JOIN todo_lists tl ON ti.list_id = tl.id
         WHERE ${owTl.sql} AND (ti.title LIKE ? OR ti.description LIKE ?)
         ORDER BY ti.done ASC, ti.updated_at DESC
         LIMIT ${safeLimit}`,
        [...owTl.params, kw, kw]
      ),
    ])

    return { notes, bookmarks, files, images, todos }
  }
}

// ─── Group helpers ───

export interface Group extends RowDataPacket {
  id: string
  name: string
  description: string
  created_by: string
  created_at: Date
  updated_at: Date
}

export interface GroupMember extends RowDataPacket {
  group_id: string
  user_id: string
  role: 'owner' | 'admin' | 'editor' | 'viewer'
  joined_at: Date
  user_name?: string
  user_email?: string
}

export interface GroupInvite extends RowDataPacket {
  id: string
  group_id: string
  invite_code: string | null
  invited_user_id: string | null
  role: 'admin' | 'editor' | 'viewer'
  created_by: string
  created_at: Date
  expires_at: Date | null
  used_at: Date | null
}

export const groupData = {
  create: async (id: string, name: string, description: string, createdBy: string): Promise<Group> => {
    await pool.execute<ResultSetHeader>(
      'INSERT INTO `groups` (id, name, description, created_by) VALUES (?, ?, ?, ?)',
      [id, name, description, createdBy]
    )
    const [rows] = await pool.execute<Group[]>('SELECT * FROM `groups` WHERE id = ?', [id])
    return rows[0]
  },
  getById: async (id: string): Promise<Group | null> => {
    const [rows] = await pool.execute<Group[]>('SELECT * FROM `groups` WHERE id = ?', [id])
    return rows[0] ?? null
  },
  listByUser: async (userId: string): Promise<(Group & { role: string; meta: Record<string, unknown> })[]> => {
    const [rows] = await pool.execute<(Group & { role: string } & RowDataPacket)[]>(
      'SELECT g.*, gm.role FROM `groups` g INNER JOIN group_members gm ON g.id = gm.group_id WHERE gm.user_id = ? ORDER BY g.updated_at DESC',
      [userId]
    )
    return rows.map(r => ({ ...r, meta: parseMeta(r.meta) }))
  },
  update: async (id: string, name: string, description: string): Promise<boolean> => {
    const [result] = await pool.execute<ResultSetHeader>(
      'UPDATE `groups` SET name = ?, description = ? WHERE id = ?',
      [name, description, id]
    )
    return result.affectedRows > 0
  },
  remove: async (id: string): Promise<boolean> => {
    const connection = await pool.getConnection()
    try {
      await connection.beginTransaction()
      await connection.execute(
        'DELETE FROM note_tag_map WHERE note_id IN (SELECT id FROM notes WHERE group_id = ?) OR tag_id IN (SELECT id FROM note_tags WHERE group_id = ?)',
        [id, id]
      )
      await connection.execute(
        'DELETE FROM image_tag_map WHERE image_id IN (SELECT id FROM images WHERE group_id = ?) OR tag_id IN (SELECT id FROM image_tags WHERE group_id = ?)',
        [id, id]
      )
      await connection.execute(
        'DELETE FROM bookmark_tag_map WHERE bookmark_id IN (SELECT id FROM bookmarks WHERE group_id = ?) OR tag_id IN (SELECT id FROM bookmark_tags WHERE group_id = ?)',
        [id, id]
      )
      await connection.execute('DELETE FROM note_tags WHERE group_id = ?', [id])
      await connection.execute('DELETE FROM image_tags WHERE group_id = ?', [id])
      await connection.execute('DELETE FROM bookmark_tags WHERE group_id = ?', [id])
      await connection.execute('DELETE FROM notes WHERE group_id = ?', [id])
      await connection.execute('DELETE FROM images WHERE group_id = ?', [id])
      await connection.execute('DELETE FROM drive_files WHERE group_id = ?', [id])
      await connection.execute('DELETE FROM drive_folders WHERE group_id = ?', [id])
      await connection.execute('DELETE FROM bookmarks WHERE group_id = ?', [id])
      await connection.execute('DELETE FROM todo_lists WHERE group_id = ?', [id])
      await connection.execute('DELETE FROM group_chat_messages WHERE group_id = ?', [id])
      await connection.execute('DELETE FROM group_members WHERE group_id = ?', [id])
      await connection.execute('DELETE FROM group_invites WHERE group_id = ?', [id])
      await connection.execute('DELETE FROM usage_stats WHERE scope_key = ?', [`group:${id}`])
      await connection.execute('DELETE FROM user_settings WHERE user_id = ?', [id])
      const [result] = await connection.execute<ResultSetHeader>('DELETE FROM `groups` WHERE id = ?', [id])
      await connection.commit()
      return result.affectedRows > 0
    } catch (error) {
      await connection.rollback()
      throw error
    } finally {
      connection.release()
    }
  },
  getMeta: async (id: string): Promise<Record<string, unknown>> => {
    const [rows] = await pool.execute<RowDataPacket[]>(
      'SELECT meta FROM `groups` WHERE id = ?', [id]
    )
    return parseMeta(rows[0]?.meta)
  },
  updateMeta: async (id: string, meta: Record<string, unknown>): Promise<void> => {
    await pool.execute('UPDATE `groups` SET meta = ? WHERE id = ?', [JSON.stringify(meta), id])
  },
}

export const groupMemberData = {
  add: async (groupId: string, userId: string, role: string): Promise<void> => {
    await pool.execute(
      'INSERT INTO group_members (group_id, user_id, role) VALUES (?, ?, ?)',
      [groupId, userId, role]
    )
  },
  remove: async (groupId: string, userId: string): Promise<boolean> => {
    const [result] = await pool.execute<ResultSetHeader>(
      'DELETE FROM group_members WHERE group_id = ? AND user_id = ?',
      [groupId, userId]
    )
    return result.affectedRows > 0
  },
  getMembership: async (groupId: string, userId: string): Promise<GroupMember | null> => {
    const [rows] = await pool.execute<GroupMember[]>(
      'SELECT * FROM group_members WHERE group_id = ? AND user_id = ?',
      [groupId, userId]
    )
    return rows[0] ?? null
  },
  listMembers: async (groupId: string): Promise<GroupMember[]> => {
    const [rows] = await pool.execute<GroupMember[]>(
      `SELECT gm.*, u.name AS user_name, u.email AS user_email, u.meta AS user_meta
       FROM group_members gm INNER JOIN users u ON gm.user_id = u.id
       WHERE gm.group_id = ? ORDER BY FIELD(gm.role,'owner','admin','editor','viewer'), gm.joined_at`,
      [groupId]
    )
    return rows.map(r => ({ ...r, user_meta: parseMeta((r as any).user_meta) }))
  },
  updateRole: async (groupId: string, userId: string, role: string): Promise<boolean> => {
    const [result] = await pool.execute<ResultSetHeader>(
      'UPDATE group_members SET role = ? WHERE group_id = ? AND user_id = ?',
      [role, groupId, userId]
    )
    return result.affectedRows > 0
  },
  transferOwnership: async (groupId: string, currentOwnerId: string, newOwnerId: string): Promise<void> => {
    const connection = await pool.getConnection()
    try {
      await connection.beginTransaction()
      await connection.execute<ResultSetHeader>(
        'UPDATE group_members SET role = ? WHERE group_id = ? AND user_id = ?',
        ['owner', groupId, newOwnerId]
      )
      await connection.execute<ResultSetHeader>(
        'UPDATE group_members SET role = ? WHERE group_id = ? AND user_id = ?',
        ['admin', groupId, currentOwnerId]
      )
      await connection.commit()
    } catch (error) {
      await connection.rollback()
      throw error
    } finally {
      connection.release()
    }
  },
}

export interface GroupChatMessageRow extends RowDataPacket {
  id: string
  group_id: string
  user_id: string
  content: string
  created_at: Date
  user_name?: string
  user_meta?: unknown
}

export type GroupChatMessageWithAvatar = {
  id: string
  group_id: string
  user_id: string
  content: string
  created_at: Date
  user_name?: string
  user_avatar: string
}

function chatRowWithAvatar(raw: GroupChatMessageRow): GroupChatMessageWithAvatar {
  const meta = parseMeta(raw.user_meta)
  const av = meta.avatar
  const user_avatar = typeof av === 'string' ? av : ''
  return {
    id: raw.id,
    group_id: raw.group_id,
    user_id: raw.user_id,
    content: raw.content,
    created_at: raw.created_at,
    user_name: raw.user_name,
    user_avatar,
  }
}

export const groupChatData = {
  insert: async (id: string, groupId: string, userId: string, content: string): Promise<GroupChatMessageWithAvatar> => {
    await pool.execute<ResultSetHeader>(
      'INSERT INTO group_chat_messages (id, group_id, user_id, content) VALUES (?, ?, ?, ?)',
      [id, groupId, userId, content]
    )
    const [rows] = await pool.execute<GroupChatMessageRow[]>(
      `SELECT m.*, u.name AS user_name, u.meta AS user_meta FROM group_chat_messages m
       INNER JOIN users u ON m.user_id = u.id WHERE m.id = ?`,
      [id]
    )
    return chatRowWithAvatar(rows[0])
  },
  list: async (groupId: string, opts: { beforeId: string | null; limit: number }): Promise<GroupChatMessageWithAvatar[]> => {
    const limit = Math.min(Math.max(opts.limit, 1), 100)
    if (opts.beforeId) {
      const [cursorRows] = await pool.execute<RowDataPacket[]>(
        'SELECT created_at, id FROM group_chat_messages WHERE id = ? AND group_id = ? LIMIT 1',
        [opts.beforeId, groupId]
      )
      if (!cursorRows[0]) return []
      const cursorCreatedAt = cursorRows[0].created_at
      const cursorId = String(cursorRows[0].id)
      const [rows] = await pool.execute<GroupChatMessageRow[]>(
        `SELECT m.*, u.name AS user_name, u.meta AS user_meta FROM group_chat_messages m
         INNER JOIN users u ON m.user_id = u.id
         WHERE m.group_id = ?
           AND (m.created_at < ? OR (m.created_at = ? AND m.id < ?))
         ORDER BY m.created_at DESC, m.id DESC LIMIT ?`,
        [groupId, cursorCreatedAt, cursorCreatedAt, cursorId, limit]
      )
      return rows.reverse().map(chatRowWithAvatar)
    }
    const [rows] = await pool.execute<GroupChatMessageRow[]>(
      `SELECT m.*, u.name AS user_name, u.meta AS user_meta FROM group_chat_messages m
       INNER JOIN users u ON m.user_id = u.id
       WHERE m.group_id = ?
       ORDER BY m.created_at DESC, m.id DESC LIMIT ?`,
      [groupId, limit]
    )
    return rows.reverse().map(chatRowWithAvatar)
  },
}

export const groupInviteData = {
  createLinkInvite: async (
    id: string, groupId: string, inviteCode: string, role: string, createdBy: string, expiresAt: Date | null
  ): Promise<GroupInvite> => {
    await pool.execute<ResultSetHeader>(
      'INSERT INTO group_invites (id, group_id, invite_code, role, created_by, expires_at) VALUES (?, ?, ?, ?, ?, ?)',
      [id, groupId, inviteCode, role, createdBy, expiresAt]
    )
    const [rows] = await pool.execute<GroupInvite[]>('SELECT * FROM group_invites WHERE id = ?', [id])
    return rows[0]
  },
  createDirectInvite: async (
    id: string, groupId: string, invitedUserId: string, role: string, createdBy: string
  ): Promise<GroupInvite> => {
    await pool.execute<ResultSetHeader>(
      'INSERT INTO group_invites (id, group_id, invited_user_id, role, created_by) VALUES (?, ?, ?, ?, ?)',
      [id, groupId, invitedUserId, role, createdBy]
    )
    const [rows] = await pool.execute<GroupInvite[]>('SELECT * FROM group_invites WHERE id = ?', [id])
    return rows[0]
  },
  getByCode: async (code: string): Promise<GroupInvite | null> => {
    const [rows] = await pool.execute<GroupInvite[]>(
      'SELECT * FROM group_invites WHERE invite_code = ? AND used_at IS NULL',
      [code]
    )
    return rows[0] ?? null
  },
  getDirectInvite: async (groupId: string, userId: string): Promise<GroupInvite | null> => {
    const [rows] = await pool.execute<GroupInvite[]>(
      'SELECT * FROM group_invites WHERE group_id = ? AND invited_user_id = ? AND used_at IS NULL',
      [groupId, userId]
    )
    return rows[0] ?? null
  },
  getDirectInviteById: async (id: string, userId: string): Promise<GroupInvite | null> => {
    const [rows] = await pool.execute<GroupInvite[]>(
      'SELECT * FROM group_invites WHERE id = ? AND invited_user_id = ? AND used_at IS NULL',
      [id, userId]
    )
    return rows[0] ?? null
  },
  markUsed: async (id: string): Promise<void> => {
    await pool.execute('UPDATE group_invites SET used_at = NOW() WHERE id = ?', [id])
  },
  listPending: async (groupId: string): Promise<GroupInvite[]> => {
    const [rows] = await pool.execute<GroupInvite[]>(
      'SELECT * FROM group_invites WHERE group_id = ? AND used_at IS NULL ORDER BY created_at DESC',
      [groupId]
    )
    return rows
  },
  listForUser: async (userId: string): Promise<(GroupInvite & { group_name: string })[]> => {
    const [rows] = await pool.execute<(GroupInvite & { group_name: string } & RowDataPacket)[]>(
      `SELECT gi.*, g.name AS group_name FROM group_invites gi
       INNER JOIN \`groups\` g ON gi.group_id = g.id
       WHERE gi.invited_user_id = ? AND gi.used_at IS NULL ORDER BY gi.created_at DESC`,
      [userId]
    )
    return rows
  },
  listLinkInvites: async (groupId: string): Promise<GroupInvite[]> => {
    const [rows] = await pool.execute<GroupInvite[]>(
      'SELECT * FROM group_invites WHERE group_id = ? AND invite_code IS NOT NULL ORDER BY created_at DESC',
      [groupId]
    )
    return rows
  },
  getById: async (id: string): Promise<GroupInvite | null> => {
    const [rows] = await pool.execute<GroupInvite[]>('SELECT * FROM group_invites WHERE id = ?', [id])
    return rows[0] ?? null
  },
  remove: async (id: string): Promise<boolean> => {
    const [result] = await pool.execute<ResultSetHeader>('DELETE FROM group_invites WHERE id = ?', [id])
    return result.affectedRows > 0
  },
}

// ─── Todo helpers ───

export interface TodoList extends RowDataPacket {
  id: string
  name: string
  color: string
  user_id: string
  group_id: string | null
  sort_order: number
  created_at: Date
  updated_at: Date
}

export interface TodoItem extends RowDataPacket {
  id: string
  list_id: string
  title: string
  description: string
  done: number
  color: string | null
  refs: unknown
  sort_order: number
  created_at: Date
  updated_at: Date
}

export const todoListData = {
  list: async (userId: string, groupId: string | null): Promise<TodoList[]> => {
    const ow = ownerWhere(userId, groupId)
    const [rows] = await pool.execute<TodoList[]>(
      `SELECT * FROM todo_lists WHERE ${ow.sql} ORDER BY sort_order, created_at`,
      ow.params
    )
    return rows
  },
  getById: async (id: string, userId: string, groupId: string | null): Promise<TodoList | null> => {
    const ow = ownerWhere(userId, groupId)
    const [rows] = await pool.execute<TodoList[]>(
      `SELECT * FROM todo_lists WHERE id = ? AND ${ow.sql}`,
      [id, ...ow.params]
    )
    return rows[0] ?? null
  },
  create: async (name: string, color: string, userId: string, groupId: string | null): Promise<TodoList> => {
    const id = crypto.randomUUID()
    await pool.execute<ResultSetHeader>(
      'INSERT INTO todo_lists (id, name, color, user_id, group_id) VALUES (?, ?, ?, ?, ?)',
      [id, name, color, userId, groupId]
    )
    const [rows] = await pool.execute<TodoList[]>('SELECT * FROM todo_lists WHERE id = ?', [id])
    return rows[0]
  },
  update: async (id: string, fields: { name?: string; color?: string; sort_order?: number }, userId: string, groupId: string | null): Promise<boolean> => {
    const ow = ownerWhere(userId, groupId)
    const sets: string[] = []
    const params: (string | number)[] = []
    if (fields.name !== undefined) { sets.push('name = ?'); params.push(fields.name) }
    if (fields.color !== undefined) { sets.push('color = ?'); params.push(fields.color) }
    if (fields.sort_order !== undefined) { sets.push('sort_order = ?'); params.push(fields.sort_order) }
    if (sets.length === 0) return false
    params.push(id, ...ow.params)
    const [result] = await pool.execute<ResultSetHeader>(
      `UPDATE todo_lists SET ${sets.join(', ')} WHERE id = ? AND ${ow.sql}`,
      params
    )
    return result.affectedRows > 0
  },
  remove: async (id: string, userId: string, groupId: string | null): Promise<boolean> => {
    const ow = ownerWhere(userId, groupId)
    const [result] = await pool.execute<ResultSetHeader>(
      `DELETE FROM todo_lists WHERE id = ? AND ${ow.sql}`,
      [id, ...ow.params]
    )
    return result.affectedRows > 0
  },
}

export const todoItemData = {
  listByListId: async (listId: string): Promise<(Omit<TodoItem, 'refs'> & { refs: TodoRef[] })[]> => {
    const [items] = await pool.execute<TodoItem[]>(
      'SELECT * FROM todo_items WHERE list_id = ? ORDER BY sort_order, created_at',
      [listId]
    )
    return items.map(({ refs, ...item }) => ({ ...item, refs: parseTodoRefs(refs) }))
  },
  getById: async (id: string): Promise<(Omit<TodoItem, 'refs'> & { refs: TodoRef[] }) | null> => {
    const [rows] = await pool.execute<TodoItem[]>('SELECT * FROM todo_items WHERE id = ?', [id])
    if (!rows[0]) return null
    const { refs, ...item } = rows[0]
    return { ...item, refs: parseTodoRefs(refs) }
  },
  create: async (listId: string, title: string, description: string, color: string | null, refs: TodoRef[]): Promise<Omit<TodoItem, 'refs'> & { refs: TodoRef[] }> => {
    const id = crypto.randomUUID()
    await pool.execute<ResultSetHeader>(
      'INSERT INTO todo_items (id, list_id, title, description, color, refs) VALUES (?, ?, ?, ?, ?, ?)',
      [id, listId, title, description, color, JSON.stringify(refs)]
    )
    return await todoItemData.getById(id) as Omit<TodoItem, 'refs'> & { refs: TodoRef[] }
  },
  update: async (id: string, fields: { title?: string; description?: string; done?: number; color?: string | null; refs?: TodoRef[]; sort_order?: number }): Promise<boolean> => {
    const sets: string[] = []
    const params: (string | number | null)[] = []
    if (fields.title !== undefined) { sets.push('title = ?'); params.push(fields.title) }
    if (fields.description !== undefined) { sets.push('description = ?'); params.push(fields.description) }
    if (fields.done !== undefined) { sets.push('done = ?'); params.push(fields.done) }
    if (fields.color !== undefined) { sets.push('color = ?'); params.push(fields.color) }
    if (fields.refs !== undefined) { sets.push('refs = ?'); params.push(JSON.stringify(fields.refs)) }
    if (fields.sort_order !== undefined) { sets.push('sort_order = ?'); params.push(fields.sort_order) }
    if (sets.length === 0) return false
    params.push(id)
    const [result] = await pool.execute<ResultSetHeader>(
      `UPDATE todo_items SET ${sets.join(', ')} WHERE id = ?`,
      params
    )
    return result.affectedRows > 0
  },
  remove: async (id: string): Promise<boolean> => {
    const [result] = await pool.execute<ResultSetHeader>('DELETE FROM todo_items WHERE id = ?', [id])
    return result.affectedRows > 0
  },
  listActiveByWorkspace: async (
    userId: string,
    groupId: string | null,
    limit: number = 20,
    listId: string | null = null
  ): Promise<{
    totalActive: number
    lists: Array<{ id: string; name: string; color: string; activeCount: number }>
    items: Array<Omit<TodoItem, 'refs'> & { refs: TodoRef[]; list_name: string; list_color: string }>
  }> => {
    const safeLimit = Math.min(Math.max(Math.floor(limit), 1), 100)
    const owTl = ownerWhereAliased('tl', userId, groupId)
    const itemParams: (string | number)[] = [...owTl.params]
    let itemWhere = `${owTl.sql} AND ti.done = 0`
    if (listId) {
      itemWhere += ' AND ti.list_id = ?'
      itemParams.push(listId)
    }

    const [[listRows], [itemRows]] = await Promise.all([
      pool.execute<(RowDataPacket & { id: string; name: string; color: string; active_count: number })[]>(
        `SELECT tl.id, tl.name, tl.color, COUNT(ti.id) AS active_count
         FROM todo_lists tl
         LEFT JOIN todo_items ti ON ti.list_id = tl.id AND ti.done = 0
         WHERE ${owTl.sql}
         GROUP BY tl.id, tl.name, tl.color, tl.sort_order, tl.created_at
         ORDER BY tl.sort_order ASC, tl.created_at ASC`,
        owTl.params
      ),
      pool.execute<(TodoItem & { list_name: string; list_color: string })[]>(
        `SELECT ti.*, tl.name AS list_name, tl.color AS list_color
         FROM todo_items ti
         INNER JOIN todo_lists tl ON ti.list_id = tl.id
         WHERE ${itemWhere}
         ORDER BY tl.sort_order ASC, ti.sort_order ASC, ti.created_at DESC
         LIMIT ${safeLimit}`,
        itemParams
      ),
    ])

    const lists = listRows.map((row) => ({
      id: row.id,
      name: row.name,
      color: row.color,
      activeCount: Number(row.active_count || 0),
    }))
    const totalActive = lists.reduce((sum, l) => sum + l.activeCount, 0)
    const items = itemRows.map(({ refs, ...item }) => ({
      ...item,
      refs: parseTodoRefs(refs),
    }))

    return { totalActive, lists, items }
  },
}
