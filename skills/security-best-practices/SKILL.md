---
name: security-best-practices
description: Security patterns for production web applications. Covers OWASP Top 10, authentication/authorization, JWT, input validation, secrets management, dependency scanning, HTTPS, CSP, and security headers. Use for any security concern in web apps.
---

# Security Best Practices — Production Skill

## Authentication

### Password Handling

```typescript
// NEVER store plaintext passwords — always bcrypt/argon2
import bcrypt from 'bcryptjs'
const ROUNDS = 12  // 12 is secure; 14+ for high-security

async function hashPassword(plain: string): Promise<string> {
  return bcrypt.hash(plain, ROUNDS)
}

async function verifyPassword(plain: string, hash: string): Promise<boolean> {
  return bcrypt.compare(plain, hash)
}

// Python equivalent
from passlib.context import CryptContext
pwd_context = CryptContext(schemes=["bcrypt"], deprecated="auto")
hashed = pwd_context.hash(plain_password)  # Always use rounds >= 12
valid = pwd_context.verify(plain_password, hashed)
```

### JWT Best Practices

```typescript
import { SignJWT, jwtVerify } from 'jose'

const SECRET = new TextEncoder().encode(process.env.JWT_SECRET)  // >=32 chars

// Short-lived access token + long-lived refresh token
async function createAccessToken(userId: string) {
  return new SignJWT({ sub: userId, type: 'access' })
    .setProtectedHeader({ alg: 'HS256' })
    .setIssuedAt()
    .setExpirationTime('15m')   // Short expiry
    .sign(SECRET)
}

async function createRefreshToken(userId: string) {
  return new SignJWT({ sub: userId, type: 'refresh' })
    .setProtectedHeader({ alg: 'HS256' })
    .setIssuedAt()
    .setExpirationTime('7d')
    .sign(SECRET)
}

async function verifyToken(token: string) {
  try {
    const { payload } = await jwtVerify(token, SECRET)
    return payload
  } catch {
    return null  // Expired or invalid
  }
}

// Store refresh tokens in DB to enable revocation
// Store access tokens in memory (never localStorage for sensitive apps)
// Refresh token rotation: issue new refresh token on each use
```

### Session Security

```typescript
// Cookie settings for session/refresh token
res.cookie('refresh_token', token, {
  httpOnly: true,     // No JS access (XSS protection)
  secure: true,       // HTTPS only
  sameSite: 'strict', // CSRF protection
  maxAge: 7 * 24 * 60 * 60 * 1000,  // 7 days
  path: '/api/auth',  // Restrict to auth endpoints
})
```

## Authorization

### Role-Based Access Control (RBAC)

```typescript
// Define permissions explicitly
const PERMISSIONS = {
  'posts:read': ['user', 'editor', 'admin'],
  'posts:write': ['editor', 'admin'],
  'posts:delete': ['admin'],
  'users:manage': ['admin'],
} as const

function hasPermission(userRole: string, permission: keyof typeof PERMISSIONS): boolean {
  return PERMISSIONS[permission].includes(userRole as any)
}

// Middleware
function requirePermission(permission: keyof typeof PERMISSIONS) {
  return (req: Request, res: Response, next: NextFunction) => {
    if (!hasPermission(req.user.role, permission)) {
      return res.status(403).json({ error: 'Forbidden' })
    }
    next()
  }
}

// Resource-level authorization — check ownership
async function getPost(req: Request) {
  const post = await db.post.findUnique({ where: { id: req.params.id } })
  if (!post) throw new NotFoundError()
  
  // Check ownership OR admin
  if (post.authorId !== req.user.id && req.user.role !== 'admin') {
    throw new ForbiddenError()
  }
  return post
}
```

## Input Validation & Sanitization

```typescript
// ALWAYS validate at the boundary with Zod (TypeScript) or Pydantic (Python)
import { z } from 'zod'

const CreatePostSchema = z.object({
  title: z.string().min(1).max(500).trim(),
  content: z.string().min(1).max(50000),
  tags: z.array(z.string().max(50)).max(10).default([]),
  // Never trust clientside IDs for ownership checks — use req.user.id
})

// Sanitize HTML if you allow it (use DOMPurify or sanitize-html)
import DOMPurify from 'isomorphic-dompurify'
const cleanHtml = DOMPurify.sanitize(userInput, {
  ALLOWED_TAGS: ['p', 'br', 'strong', 'em', 'a', 'ul', 'li'],
  ALLOWED_ATTR: ['href'],
})

// SQL injection prevention — ALWAYS use parameterized queries
// NEVER do:
const query = `SELECT * FROM users WHERE email = '${userInput}'`  // DANGER
// ALWAYS do:
const user = await db.query('SELECT * FROM users WHERE email = $1', [userInput])
// Or with ORM:
const user = await db.user.findUnique({ where: { email: userInput } })
```

## Security Headers

```typescript
// Next.js — next.config.ts
const securityHeaders = [
  { key: 'X-DNS-Prefetch-Control', value: 'on' },
  { key: 'Strict-Transport-Security', value: 'max-age=63072000; includeSubDomains; preload' },
  { key: 'X-Frame-Options', value: 'DENY' },
  { key: 'X-Content-Type-Options', value: 'nosniff' },
  { key: 'Referrer-Policy', value: 'strict-origin-when-cross-origin' },
  { key: 'Permissions-Policy', value: 'camera=(), microphone=(), geolocation=()' },
  {
    key: 'Content-Security-Policy',
    value: [
      "default-src 'self'",
      "script-src 'self' 'nonce-{nonce}'",  // Use nonces, not 'unsafe-inline'
      "style-src 'self' 'unsafe-inline'",    // Tailwind needs this
      "img-src 'self' data: blob: https:",
      "font-src 'self'",
      "connect-src 'self' https://api.stripe.com",
      "frame-src 'none'",
      "object-src 'none'",
      "base-uri 'self'",
      "form-action 'self'",
    ].join('; '),
  },
]

// FastAPI — add middleware
from fastapi.middleware.httpsredirect import HTTPSRedirectMiddleware
from starlette.middleware.sessions import SessionMiddleware

app.add_middleware(HTTPSRedirectMiddleware)
```

## Rate Limiting

```typescript
// Redis-based rate limiting (sliding window)
import { Ratelimit } from '@upstash/ratelimit'
import { Redis } from '@upstash/redis'

const ratelimit = new Ratelimit({
  redis: Redis.fromEnv(),
  limiter: Ratelimit.slidingWindow(10, '60 s'),  // 10 req per 60s
})

// In middleware
const ip = req.ip ?? '127.0.0.1'
const { success, limit, remaining } = await ratelimit.limit(ip)

if (!success) {
  return res.status(429).json({ error: 'Too many requests', retryAfter: 60 })
}

// Stricter limits for auth endpoints
const authRatelimit = new Ratelimit({
  redis: Redis.fromEnv(),
  limiter: Ratelimit.fixedWindow(5, '15 m'),  // 5 attempts per 15 min
})
```

## Secrets Management

```bash
# NEVER hardcode secrets — use environment variables
# NEVER commit .env files (add to .gitignore)
# NEVER log secrets

# Development: .env.local (git-ignored)
# Staging/Production: AWS Secrets Manager, Vault, or Doppler

# Scan for secrets in git history
git secrets --install
git secrets --register-aws
git secrets --scan-history

# Or use Trufflehog
trufflehog git file://. --since-commit HEAD~50
```

```typescript
// Validate required secrets at startup — fail fast if missing
const requiredEnvVars = ['DATABASE_URL', 'JWT_SECRET', 'STRIPE_SECRET_KEY']
for (const key of requiredEnvVars) {
  if (!process.env[key]) {
    throw new Error(`Missing required environment variable: ${key}`)
  }
}
```

## OWASP Top 10 Checklist

### A01 - Broken Access Control
- [ ] Enforce authorization on every server-side request
- [ ] Default deny — require explicit permission grants
- [ ] Validate resource ownership before operations
- [ ] Disable directory listing

### A02 - Cryptographic Failures  
- [ ] Use HTTPS everywhere (HSTS header)
- [ ] Encrypt sensitive data at rest (AES-256)
- [ ] Never use MD5/SHA1 for passwords — use bcrypt/argon2
- [ ] Rotate secrets regularly

### A03 - Injection
- [ ] Parameterized queries only
- [ ] Validate and sanitize all inputs
- [ ] Use an ORM (still validate!)
- [ ] Escape output in templates

### A04 - Insecure Design
- [ ] Threat model during design phase
- [ ] Limit data exposure — return minimum needed
- [ ] Rate limit all public endpoints

### A05 - Security Misconfiguration
- [ ] Remove default credentials
- [ ] Disable unnecessary features/endpoints
- [ ] Security headers on all responses
- [ ] Error messages don't expose internals

### A06 - Vulnerable Components
- [ ] `npm audit` / `pip-audit` in CI
- [ ] Dependabot or Renovate for auto-updates
- [ ] Pin dependency versions in production

### A07 - Authentication Failures
- [ ] Implement account lockout (5 failures → 15 min lockout)
- [ ] Multi-factor authentication for admin accounts
- [ ] Secure password reset (time-limited, single-use tokens)
- [ ] Session invalidation on logout

### A08 - Integrity Failures
- [ ] Sign JWTs, don't just encode
- [ ] Verify webhook signatures (Stripe, GitHub, etc.)
- [ ] Subresource Integrity (SRI) for external scripts

### A09 - Logging Failures
- [ ] Log auth events (success, failure, lockout)
- [ ] Never log passwords, tokens, PII
- [ ] Centralized log storage
- [ ] Alert on anomalies

### A10 - SSRF
- [ ] Validate URLs before fetching
- [ ] Allowlist external domains
- [ ] Block internal IP ranges (169.254.x.x, 10.x.x.x, etc.)

## Dependency Scanning

```bash
# Node.js
npm audit --audit-level=high
npx audit-ci --high

# Python
pip-audit
safety check

# Docker images
docker scout cves myimage:latest
trivy image myimage:latest

# CI integration
# GitHub Dependabot: .github/dependabot.yml
version: 2
updates:
  - package-ecosystem: "npm"
    directory: "/"
    schedule:
      interval: "weekly"
    open-pull-requests-limit: 10
```

## File Upload Security

```typescript
// Validate file type by content, not extension
import fileType from 'file-type'

async function validateUpload(buffer: Buffer, allowedMimes: string[]) {
  const type = await fileType.fromBuffer(buffer)
  if (!type || !allowedMimes.includes(type.mime)) {
    throw new Error('Invalid file type')
  }
  return type
}

// Constraints
const MAX_FILE_SIZE = 10 * 1024 * 1024  // 10MB
const ALLOWED_IMAGE_TYPES = ['image/jpeg', 'image/png', 'image/webp', 'image/gif']

// Store uploads outside webroot / in S3 with presigned URLs
// Never serve user uploads from same origin (use CDN subdomain)
// Scan for malware with ClamAV or cloud service
```
