import { TRPCError } from '@trpc/server'

interface Bucket {
  count: number
  resetAt: number
}

export class RateLimiter {
  private readonly buckets = new Map<string, Bucket>()
  private readonly maxHits: number
  private readonly windowMs: number

  constructor(opts: { maxHits: number; windowMs: number }) {
    this.maxHits = opts.maxHits
    this.windowMs = opts.windowMs
    const timer = setInterval(() => this.prune(), Math.min(opts.windowMs, 60_000))
    timer.unref()
  }

  private prune() {
    const now = Date.now()
    for (const [k, b] of this.buckets) {
      if (b.resetAt <= now) this.buckets.delete(k)
    }
  }

  consume(key: string, message = '操作过于频繁，请稍后再试'): void {
    const now = Date.now()
    const existing = this.buckets.get(key)
    if (!existing || existing.resetAt <= now) {
      this.buckets.set(key, { count: 1, resetAt: now + this.windowMs })
      return
    }
    if (existing.count >= this.maxHits) {
      throw new TRPCError({ code: 'TOO_MANY_REQUESTS', message })
    }
    existing.count++
  }

  assertAllowed(key: string, message = '尝试次数过多，请稍后再试'): void {
    const now = Date.now()
    const existing = this.buckets.get(key)
    if (existing && existing.resetAt > now && existing.count >= this.maxHits) {
      throw new TRPCError({ code: 'TOO_MANY_REQUESTS', message })
    }
  }

  recordHit(key: string): void {
    const now = Date.now()
    const existing = this.buckets.get(key)
    if (!existing || existing.resetAt <= now) {
      this.buckets.set(key, { count: 1, resetAt: now + this.windowMs })
      return
    }
    existing.count++
  }

  reset(key: string): void {
    this.buckets.delete(key)
  }
}
