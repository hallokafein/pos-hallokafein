import {
  CanActivate,
  ExecutionContext,
  HttpException,
  Injectable,
} from '@nestjs/common';
import { Reflector } from '@nestjs/core';
import { createHash } from 'node:crypto';
import type { Request, Response } from 'express';

const AUTH_RATE_LIMIT = 'auth-rate-limit';
const WINDOW_MS = 15 * 60 * 1000;
const MAX_BUCKETS = 10_000;

type AuthScope = 'login' | 'bootstrap' | 'ownerUnlock';

interface RateLimitPolicy {
  key: string;
  limit: number;
  windowMs: number;
}

interface RateLimitBucket {
  count: number;
  expiresAt: number;
}

export const AuthRateLimit = (scope: AuthScope) =>
  Reflector.createDecorator<AuthScope>({ key: AUTH_RATE_LIMIT })(scope);

export class AuthRateLimiter {
  private readonly buckets = new Map<string, RateLimitBucket>();

  consume(policies: RateLimitPolicy[]): number | null {
    const now = Date.now();
    for (const [key, bucket] of this.buckets) {
      if (bucket.expiresAt <= now) this.buckets.delete(key);
    }

    let retryAfterMs = 0;
    for (const policy of policies) {
      const bucket = this.buckets.get(policy.key);
      if (bucket && bucket.count >= policy.limit) {
        retryAfterMs = Math.max(retryAfterMs, bucket.expiresAt - now);
      }
    }
    if (retryAfterMs > 0) return retryAfterMs;
    const newKeys = policies.filter((policy) => !this.buckets.has(policy.key));
    if (this.buckets.size + newKeys.length > MAX_BUCKETS) {
      return WINDOW_MS;
    }

    for (const policy of policies) {
      const bucket = this.buckets.get(policy.key);
      if (bucket) bucket.count += 1;
      else {
        this.buckets.set(policy.key, {
          count: 1,
          expiresAt: now + policy.windowMs,
        });
      }
    }
    return null;
  }
}

@Injectable()
export class AuthRateLimitGuard implements CanActivate {
  constructor(
    private readonly reflector: Reflector,
    private readonly limiter: AuthRateLimiter,
  ) {}

  canActivate(context: ExecutionContext): boolean {
    const scope = this.reflector.getAllAndOverride<AuthScope>(AUTH_RATE_LIMIT, [
      context.getHandler(),
      context.getClass(),
    ]);
    if (!scope) return true;

    const request = context.switchToHttp().getRequest<Request>();
    const response = context.switchToHttp().getResponse<Response>();
    const clientIp = request.ip || request.socket.remoteAddress || 'unknown';
    const policy = (key: string, limit: number): RateLimitPolicy => ({
      key,
      limit,
      windowMs: WINDOW_MS,
    });
    const policies: RateLimitPolicy[] = {
      ownerUnlock: [policy(`owner-unlock:ip:${clientIp}`, 5)],
      login: [
        policy(`login:ip:${clientIp}`, 20),
        policy(
          `login:account:${this.hashIdentifier(this.emailFromBody(request.body))}`,
          5,
        ),
      ],
      bootstrap: [
        policy(`bootstrap:ip:${clientIp}`, 5),
        policy('bootstrap:global', 20),
      ],
    }[scope];

    const retryAfterMs = this.limiter.consume(policies);
    if (retryAfterMs === null) return true;

    response.setHeader(
      'Retry-After',
      String(Math.max(1, Math.ceil(retryAfterMs / 1000))),
    );
    throw new HttpException('Too many authentication attempts', 429);
  }

  private emailFromBody(body: unknown): string {
    if (!body || typeof body !== 'object' || !('email' in body)) {
      return 'invalid';
    }
    const email = (body as { email?: unknown }).email;
    return typeof email === 'string' ? email.trim().toLowerCase() : 'invalid';
  }

  private hashIdentifier(value: string): string {
    return createHash('sha256').update(value).digest('hex');
  }
}
