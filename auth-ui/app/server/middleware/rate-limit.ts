import { InMemoryRateLimitStore, type RateLimitStore } from '@/server/middleware/rate-limit-store';
import { createRateLimit } from '@/server/net';

export interface RateLimitResult {
  allowed: boolean;
  retryAfterMs: number;
}

/**
 * Synchronous fixed-window limiter used by every auth middleware below. The COUNTING is
 * delegated to a pluggable `RateLimitStore`; the default (and the only synchronous) adapter is
 * the in-process `InMemoryRateLimitStore`, preserving the original observable behavior exactly.
 * A store may be injected for tests or for a future shared-store wiring (see rate-limit-store.ts
 * + `selectRateLimitStore`). The shared Redis adapter is async, so swapping it into this sync
 * path is intentionally a follow-up; the seam exists here and is unit-tested today.
 */
export class RateLimiter {
  // Typed to the RateLimitStore INTERFACE (not the concrete in-memory class) so the Redis adapter
  // is a real injection seam. `check` is synchronous, so it requires a synchronous store; an async
  // (Redis) store must be driven by an async middleware variant via selectRateLimitStore, not here.
  private store: RateLimitStore;

  constructor(
    private opts: { limit: number; windowMs: number },
    store: RateLimitStore = new InMemoryRateLimitStore()
  ) {
    this.store = store;
  }

  check(key: string, nowMs: number): RateLimitResult {
    const result = this.store.incr(key, this.opts.windowMs, nowMs);
    // Narrow the union return (sync result | Promise) instead of an unsafe cast: the sync limiter
    // requires a synchronous store. A Promise here means an async store was wrongly injected.
    if (result instanceof Promise) {
      throw new Error('RateLimiter.check requires a synchronous RateLimitStore (got async)');
    }
    const { count, resetAt } = result;
    if (count <= this.opts.limit) {
      return { allowed: true, retryAfterMs: 0 };
    }
    return { allowed: false, retryAfterMs: Math.max(0, resetAt - nowMs) };
  }
}


const limiter = (limit: number, windowMs: number, paths: string[]) => createRateLimit({
  limiter: new RateLimiter({ limit, windowMs }),
  match: (c, path) => c.req.method === 'POST' && paths.includes(path),
  key: (_c, ip) => ip,
});
export const loginPasswordRateLimit = limiter(10, 300_000, ['/id/login']);
export const signupRateLimit = limiter(10, 600_000, ['/id/signup']);
export const passwordResetRateLimit = limiter(5, 600_000, ['/id/password/reset']);
export const completionRateLimit = limiter(10, 300_000, ['/id/signup/complete', '/id/password/new']);
export const nicknameRateLimit = limiter(90, 300_000, ['/id/signup/check']);
