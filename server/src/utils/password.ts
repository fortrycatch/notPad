import crypto from 'node:crypto'

const SCRYPT_KEYLEN = 64
const SCRYPT_PARAMS: crypto.ScryptOptions = { N: 16384, r: 8, p: 1 }
const LEGACY_SALT = 'yuanshen'
const HEX_RE = /^[0-9a-f]+$/i

function scryptDerive(password: string, salt: string, keylen: number): Promise<Buffer> {
  return new Promise((resolve, reject) => {
    crypto.scrypt(password, salt, keylen, SCRYPT_PARAMS, (err, derivedKey) => {
      if (err) reject(err)
      else resolve(derivedKey)
    })
  })
}

function timingSafeEqualHex(a: string, b: string): boolean {
  if (a.length !== b.length || a.length % 2 !== 0) return false
  if (!HEX_RE.test(a) || !HEX_RE.test(b)) return false
  const bufA = Buffer.from(a, 'hex')
  const bufB = Buffer.from(b, 'hex')
  if (bufA.length !== bufB.length) return false
  return crypto.timingSafeEqual(bufA, bufB)
}

export async function hashPassword(password: string): Promise<string> {
  const salt = crypto.randomBytes(16).toString('hex')
  const derived = await scryptDerive(password, salt, SCRYPT_KEYLEN)
  return `scrypt$${salt}$${derived.toString('hex')}`
}

export async function verifyPassword(
  password: string,
  storedHash: string
): Promise<{ valid: boolean; needsUpgrade: boolean }> {
  if (!storedHash) return { valid: false, needsUpgrade: false }

  if (storedHash.startsWith('scrypt$')) {
    const parts = storedHash.split('$')
    if (parts.length !== 3) return { valid: false, needsUpgrade: false }
    const [, salt, expectedHex] = parts
    if (!salt || !expectedHex || expectedHex.length % 2 !== 0 || !HEX_RE.test(expectedHex)) {
      return { valid: false, needsUpgrade: false }
    }
    const derived = await scryptDerive(password, salt, expectedHex.length / 2)
    return {
      valid: timingSafeEqualHex(derived.toString('hex'), expectedHex),
      needsUpgrade: false,
    }
  }

  // 兼容旧版 SHA256 哈希；验证通过后由登录流程自动升级为 scrypt
  const legacyHash = crypto.createHash('sha256').update(password).update(LEGACY_SALT).digest('hex')
  const valid = timingSafeEqualHex(legacyHash, storedHash)
  return { valid, needsUpgrade: valid }
}
