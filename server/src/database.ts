import mysql from 'mysql2/promise'
import dotenv from 'dotenv'
import { getDbConfig } from './utils/configHelper.js'

// 加载环境变量
dotenv.config()

const rawDbConfig = getDbConfig()

// 数据库基础连接配置（不绑定特定 database，用于建库和连通性检测）
const serverDbConfig = {
  host: rawDbConfig.host,
  port: rawDbConfig.port,
  user: rawDbConfig.user,
  password: rawDbConfig.password,
  charset: 'utf8mb4',
  timezone: '+08:00'
}

// 数据库配置
const dbConfig = {
  ...serverDbConfig,
  database: rawDbConfig.database,
}

// 创建数据库连接池
export const pool = mysql.createPool({
  ...dbConfig,
  waitForConnections: true,
  connectionLimit: 10,
  queueLimit: 0
})

function isMysqlError(error: unknown, codes: string[], errnos: number[] = []): boolean {
  const err = error as { code?: string; errno?: number }
  return codes.includes(err.code || '') || errnos.includes(err.errno || -1)
}

async function ensureDatabaseExists() {
  const connection = await mysql.createConnection(serverDbConfig)
  try {
    await connection.query(
      `CREATE DATABASE IF NOT EXISTS ${mysql.escapeId(dbConfig.database)} CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci`
    )
  } finally {
    await connection.end()
  }
}

async function ensureSchemaConstraints(connection: mysql.PoolConnection) {
  // 兼容已有数据库：为 bookmarks 补齐 scope_key 并迁移唯一索引以隔离个人/群组空间
  try {
    await connection.execute(
      "ALTER TABLE bookmarks ADD COLUMN scope_key VARCHAR(80) NOT NULL DEFAULT ''"
    )
  } catch (error) {
    if (!isMysqlError(error, ['ER_DUP_FIELDNAME'], [1060])) throw error
  }

  await connection.execute(
    "UPDATE bookmarks SET scope_key = CASE WHEN group_id IS NULL THEN CONCAT('user:', user_id) ELSE CONCAT('group:', group_id) END WHERE scope_key = ''"
  )

  try {
    await connection.execute('ALTER TABLE bookmarks DROP INDEX uk_user_ref')
  } catch (error) {
    if (!isMysqlError(error, ['ER_CANT_DROP_FIELD_OR_KEY'], [1091])) throw error
  }

  try {
    await connection.execute('ALTER TABLE bookmarks ADD UNIQUE KEY uk_scope_ref (scope_key, type, ref_id(90))')
  } catch (error) {
    if (isMysqlError(error, ['ER_DUP_KEYNAME'], [1061])) {
      // already exists
    } else if (isMysqlError(error, ['ER_DUP_ENTRY'], [1062])) {
      console.warn('[db] bookmarks 存在同作用域重复引用，跳过 uk_scope_ref 唯一索引创建')
    } else {
      throw error
    }
  }

  // 兼容已有数据库：为 users.email 补齐唯一索引（前缀 191 兼容旧版 MySQL utf8mb4 767 字节索引限制）
  try {
    await connection.execute('ALTER TABLE users ADD UNIQUE KEY uk_email (email(191))')
  } catch (error) {
    if (isMysqlError(error, ['ER_DUP_KEYNAME'], [1061])) {
      // already exists
    } else if (isMysqlError(error, ['ER_DUP_ENTRY'], [1062])) {
      console.warn('[db] users 表存在重复邮箱，跳过 uk_email 唯一索引创建')
    } else {
      throw error
    }
  }
}

// 初始化数据库表
export async function initDatabase() {
  await ensureDatabaseExists()
  const connection = await pool.getConnection()
  try {
    // 创建笔记表
    await connection.execute(`
      CREATE TABLE IF NOT EXISTS notes (
        id VARCHAR(36) PRIMARY KEY,
        title VARCHAR(255) NOT NULL,
        content MEDIUMTEXT NOT NULL,
        user_id VARCHAR(36) NOT NULL,
        group_id VARCHAR(36) NULL,
        created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
        updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        INDEX idx_user_id (user_id),
        INDEX idx_group_id (group_id),
        INDEX idx_created_at (created_at),
        INDEX idx_updated_at (updated_at)
      ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
    `);
    
    // 再创建images表
    await connection.execute(`
      CREATE TABLE IF NOT EXISTS images (
        id INT PRIMARY KEY AUTO_INCREMENT,
        name VARCHAR(255) NOT NULL,
        url VARCHAR(255) NOT NULL,
        size INT NOT NULL,
        user_id VARCHAR(36) NOT NULL,
        group_id VARCHAR(36) NULL,
        created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
        remark TEXT NOT NULL,
        INDEX idx_user_id (user_id),
        INDEX idx_group_id (group_id),
        INDEX idx_created_at (created_at),
        INDEX idx_name (name(191))
      ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
    `);

    await connection.execute(`
      CREATE TABLE IF NOT EXISTS drive_folders (
        id VARCHAR(36) PRIMARY KEY,
        name VARCHAR(255) NOT NULL,
        parent_id VARCHAR(36) NULL,
        user_id VARCHAR(36) NOT NULL,
        group_id VARCHAR(36) NULL,
        created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
        INDEX idx_user_id (user_id),
        INDEX idx_group_id (group_id),
        INDEX idx_parent_id (parent_id),
        INDEX idx_name (name(191)),
        INDEX idx_created_at (created_at)
      ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
    `);

    await connection.execute(`
      CREATE TABLE IF NOT EXISTS drive_files (
        id INT PRIMARY KEY AUTO_INCREMENT,
        name VARCHAR(255) NOT NULL,
        oss_key VARCHAR(255) NOT NULL,
        size BIGINT NOT NULL,
        mime_type VARCHAR(255) NOT NULL,
        folder_id VARCHAR(36) NULL,
        user_id VARCHAR(36) NOT NULL,
        group_id VARCHAR(36) NULL,
        created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
        INDEX idx_user_id (user_id),
        INDEX idx_group_id (group_id),
        INDEX idx_folder_id (folder_id),
        INDEX idx_name (name(191)),
        INDEX idx_created_at (created_at)
      ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
    `);

    await connection.execute(`
      CREATE TABLE IF NOT EXISTS image_tags (
        id INT PRIMARY KEY AUTO_INCREMENT,
        name VARCHAR(64) NOT NULL,
        user_id VARCHAR(36) NOT NULL,
        group_id VARCHAR(36) NULL,
        scope_key VARCHAR(80) NOT NULL,
        created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
        UNIQUE KEY uk_scope_name (scope_key, name),
        INDEX idx_user_id (user_id),
        INDEX idx_group_id (group_id)
      ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
    `);

    await connection.execute(`
      CREATE TABLE IF NOT EXISTS image_tag_map (
        image_id INT NOT NULL,
        tag_id INT NOT NULL,
        PRIMARY KEY (image_id, tag_id),
        INDEX idx_tag_id (tag_id)
      ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
    `);

    await connection.execute(`
      CREATE TABLE IF NOT EXISTS note_tags (
        id INT PRIMARY KEY AUTO_INCREMENT,
        name VARCHAR(64) NOT NULL,
        user_id VARCHAR(36) NOT NULL,
        group_id VARCHAR(36) NULL,
        scope_key VARCHAR(80) NOT NULL,
        created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
        UNIQUE KEY uk_scope_name (scope_key, name),
        INDEX idx_user_id (user_id),
        INDEX idx_group_id (group_id)
      ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
    `);

    await connection.execute(`
      CREATE TABLE IF NOT EXISTS note_tag_map (
        note_id VARCHAR(36) NOT NULL,
        tag_id INT NOT NULL,
        PRIMARY KEY (note_id, tag_id),
        INDEX idx_tag_id (tag_id)
      ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
    `);

    await connection.execute(`
      CREATE TABLE IF NOT EXISTS users (
        id VARCHAR(36) PRIMARY KEY,
        name VARCHAR(255) NOT NULL,
        email VARCHAR(255) NOT NULL,
        password VARCHAR(255) NOT NULL,
        meta TEXT NULL,
        created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
        updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        UNIQUE KEY uk_email (email(191))
      ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
    `)

    await connection.execute(`
      CREATE TABLE IF NOT EXISTS tokens (
        token VARCHAR(64) PRIMARY KEY,
        user_id VARCHAR(36) NOT NULL,
        created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
        used_at TIMESTAMP NULL DEFAULT NULL,
        user_agent VARCHAR(512) NULL DEFAULT NULL,
        alias VARCHAR(128) NULL DEFAULT NULL,
        INDEX idx_user_id (user_id)
      ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
    `)

    await connection.execute(`
      CREATE TABLE IF NOT EXISTS bookmarks (
        id INT PRIMARY KEY AUTO_INCREMENT,
        type VARCHAR(16) NOT NULL,
        title VARCHAR(255) NOT NULL,
        description TEXT NOT NULL,
        content MEDIUMTEXT NULL,
        url VARCHAR(1024) NOT NULL DEFAULT '',
        ref_id VARCHAR(128) NULL,
        user_id VARCHAR(36) NOT NULL,
        group_id VARCHAR(36) NULL,
        scope_key VARCHAR(80) NOT NULL DEFAULT '',
        created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
        UNIQUE KEY uk_scope_ref (scope_key, type, ref_id(90)),
        INDEX idx_user_id (user_id),
        INDEX idx_group_id (group_id),
        INDEX idx_type (type),
        INDEX idx_created_at (created_at)
      ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
    `);

    await connection.execute(`
      CREATE TABLE IF NOT EXISTS bookmark_tags (
        id INT PRIMARY KEY AUTO_INCREMENT,
        name VARCHAR(64) NOT NULL,
        user_id VARCHAR(36) NOT NULL,
        group_id VARCHAR(36) NULL,
        scope_key VARCHAR(80) NOT NULL,
        created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
        UNIQUE KEY uk_scope_name (scope_key, name),
        INDEX idx_user_id (user_id),
        INDEX idx_group_id (group_id)
      ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
    `);

    await connection.execute(`
      CREATE TABLE IF NOT EXISTS bookmark_tag_map (
        bookmark_id INT NOT NULL,
        tag_id INT NOT NULL,
        PRIMARY KEY (bookmark_id, tag_id),
        INDEX idx_tag_id (tag_id)
      ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
    `);

    await connection.execute(`
      CREATE TABLE IF NOT EXISTS user_settings (
        user_id VARCHAR(36) NOT NULL,
        k VARCHAR(128) NOT NULL,
        v TEXT NOT NULL,
        PRIMARY KEY (user_id, k)
      ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
    `);

    await connection.execute(`
      CREATE TABLE IF NOT EXISTS usage_stats (
        scope_key VARCHAR(80) PRIMARY KEY,
        notes_count INT NOT NULL DEFAULT 0,
        bookmarks_count INT NOT NULL DEFAULT 0,
        images_count INT NOT NULL DEFAULT 0,
        images_size BIGINT NOT NULL DEFAULT 0,
        files_count INT NOT NULL DEFAULT 0,
        files_size BIGINT NOT NULL DEFAULT 0,
        updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
      ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
    `);

    await connection.execute(`
      CREATE TABLE IF NOT EXISTS \`groups\` (
        id VARCHAR(36) PRIMARY KEY,
        name VARCHAR(255) NOT NULL,
        description TEXT NOT NULL,
        meta TEXT NULL,
        created_by VARCHAR(36) NOT NULL,
        created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
        updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        INDEX idx_created_by (created_by)
      ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
    `);

    await connection.execute(`
      CREATE TABLE IF NOT EXISTS group_members (
        group_id VARCHAR(36) NOT NULL,
        user_id VARCHAR(36) NOT NULL,
        role ENUM('owner','admin','editor','viewer') NOT NULL DEFAULT 'editor',
        joined_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
        PRIMARY KEY (group_id, user_id),
        INDEX idx_user_id (user_id)
      ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
    `);

    await connection.execute(`
      CREATE TABLE IF NOT EXISTS group_invites (
        id VARCHAR(36) PRIMARY KEY,
        group_id VARCHAR(36) NOT NULL,
        invite_code VARCHAR(64) NULL UNIQUE,
        invited_user_id VARCHAR(36) NULL,
        role ENUM('admin','editor','viewer') NOT NULL DEFAULT 'editor',
        created_by VARCHAR(36) NOT NULL,
        created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
        expires_at TIMESTAMP NULL,
        used_at TIMESTAMP NULL,
        INDEX idx_group_id (group_id),
        INDEX idx_invited_user_id (invited_user_id),
        INDEX idx_invite_code (invite_code)
      ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
    `);

    await connection.execute(`
      CREATE TABLE IF NOT EXISTS group_chat_messages (
        id VARCHAR(36) PRIMARY KEY,
        group_id VARCHAR(36) NOT NULL,
        user_id VARCHAR(36) NOT NULL,
        content TEXT NOT NULL,
        created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
        INDEX idx_group_created (group_id, created_at),
        INDEX idx_group_id (group_id)
      ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
    `);

    await connection.execute(`
      CREATE TABLE IF NOT EXISTS todo_lists (
        id VARCHAR(36) PRIMARY KEY,
        name VARCHAR(255) NOT NULL,
        color VARCHAR(32) NOT NULL DEFAULT '#9e9e9e',
        user_id VARCHAR(36) NOT NULL,
        group_id VARCHAR(36) NULL,
        sort_order INT NOT NULL DEFAULT 0,
        created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
        updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        INDEX idx_user_id (user_id),
        INDEX idx_group_id (group_id)
      ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
    `);

    await connection.execute(`
      CREATE TABLE IF NOT EXISTS todo_items (
        id VARCHAR(36) PRIMARY KEY,
        list_id VARCHAR(36) NOT NULL,
        title VARCHAR(512) NOT NULL,
        description TEXT NOT NULL,
        done TINYINT NOT NULL DEFAULT 0,
        color VARCHAR(32) NULL,
        refs TEXT NOT NULL,
        sort_order INT NOT NULL DEFAULT 0,
        created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
        updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        INDEX idx_list_id (list_id),
        CONSTRAINT fk_todo_items_list FOREIGN KEY (list_id) REFERENCES todo_lists(id) ON DELETE CASCADE
      ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
    `);

    await ensureSchemaConstraints(connection)
    console.log('数据库初始化完成')
  } catch (error) {
    console.error('数据库初始化失败:', error)
    throw error
  } finally {
    connection.release()
  }
}

// 测试数据库连接（不依赖目标库已存在）
export async function testConnection() {
  let connection: mysql.Connection | null = null
  try {
    connection = await mysql.createConnection(serverDbConfig)
    await connection.ping()
    console.log('数据库连接成功')
    return true
  } catch (error) {
    console.error('数据库连接失败:', error)
    return false
  } finally {
    if (connection) {
      await connection.end().catch(() => {})
    }
  }
}
