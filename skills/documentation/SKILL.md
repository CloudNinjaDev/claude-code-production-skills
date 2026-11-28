---
name: documentation
description: Technical documentation patterns for production projects — README, ADRs, API docs, runbooks, onboarding guides, and CHANGELOG. Use when writing or improving any project documentation.
---

# Documentation — Production Skill

## README Structure

```markdown
# Project Name

One-sentence description of what this project does and who it's for.

## Quick Start

```bash
git clone https://github.com/org/project
cd project
cp .env.example .env.local
npm install
npm run dev
```

Open http://localhost:3000

## Features

- Feature 1: brief description
- Feature 2: brief description

## Tech Stack

| Layer | Technology |
|---|---|
| Frontend | Next.js 14, TypeScript, Tailwind CSS |
| Backend | FastAPI, Python 3.12 |
| Database | PostgreSQL 16, Redis |
| Infrastructure | AWS ECS, Terraform |

## Development

### Prerequisites

- Node.js 22+
- Python 3.12+
- Docker (for local PostgreSQL/Redis)
- AWS CLI (for deployment)

### Environment Variables

See `.env.example` for required variables. Key variables:

| Variable | Description |
|---|---|
| `DATABASE_URL` | PostgreSQL connection string |
| `NEXTAUTH_SECRET` | Random string for session signing |
| `STRIPE_SECRET_KEY` | Stripe API secret key |

### Running Locally

```bash
# Start dependencies
docker-compose up -d postgres redis

# Database setup
npm run db:migrate

# Start development servers
npm run dev          # Next.js on :3000
npm run dev:api      # FastAPI on :8000
```

### Running Tests

```bash
npm test             # Unit tests
npm run test:e2e     # E2E tests (requires running app)
pytest               # Python tests
```

## Deployment

See [docs/deployment.md](docs/deployment.md) for full deployment guide.

Quick deploy to production:
```bash
./scripts/deploy.sh prod
```

## Architecture

See [docs/architecture.md](docs/architecture.md) for system design overview.

## Contributing

1. Fork and clone
2. Create feature branch from `main`
3. Make changes with tests
4. Open PR against `main`

See [CONTRIBUTING.md](CONTRIBUTING.md) for detailed guidelines.

## License

MIT
```

## Architecture Decision Records (ADRs)

```markdown
# ADR-001: Use PostgreSQL over MongoDB

Date: 2024-01-15
Status: Accepted
Deciders: Engineering team

## Context

We need a database for our e-commerce platform. The primary data is:
- User accounts with profiles
- Product catalog (structured, consistent schema)
- Orders with line items
- Payment records with strict consistency requirements

## Decision

We will use PostgreSQL.

## Reasoning

**Why PostgreSQL:**
- ACID transactions are required for payment and inventory operations
- Our data has clear relational structure (users → orders → line items)
- Strong tooling ecosystem (Prisma, Drizzle, SQLAlchemy)
- Row-level security for multi-tenant isolation
- JSONB support for flexible product attributes without schema compromise

**Why not MongoDB:**
- Payment and inventory require strict consistency (ACID)
- Our data model is relational — MongoDB would require manual joins in application code
- Schema flexibility would complicate validation and type safety

## Consequences

- Migrations required for schema changes (mitigated by Flyway/Alembic)
- Horizontal write scaling more complex (mitigated by read replicas for query load)
- Team has strong PostgreSQL expertise — low learning curve
```

## API Documentation (Inline Comments)

```typescript
/**
 * Calculates the shipping cost for an order.
 *
 * Uses dimensional weight pricing for packages over 1kg.
 * Free shipping applies when order subtotal exceeds the free_shipping_threshold.
 *
 * @param items - Order line items with weights and dimensions
 * @param destination - Shipping destination (country code + postal code)
 * @param subtotal - Order subtotal in cents (before shipping)
 * @returns Shipping cost in cents, or 0 if free shipping applies
 *
 * @example
 * const cost = calculateShipping(items, { country: 'US', postal: '90210' }, 5000)
 * // Returns 895 ($8.95) for a standard domestic shipment
 */
export function calculateShipping(
  items: OrderItem[],
  destination: ShippingDestination,
  subtotal: number,
): number {
  if (subtotal >= FREE_SHIPPING_THRESHOLD) return 0
  // ... implementation
}
```

## Runbook Template

```markdown
# Runbook: Database CPU Spike

## Symptoms
- CloudWatch alarm: `RDS CPUUtilization > 80%`
- API response times > 2 seconds
- Error rate increased in Sentry

## Immediate Actions (First 5 minutes)

1. Check current query load:
```sql
SELECT pid, query, state, now() - query_start AS duration
FROM pg_stat_activity
WHERE state = 'active'
ORDER BY duration DESC
LIMIT 20;
```

2. Kill long-running queries (> 5 minutes):
```sql
SELECT pg_terminate_backend(pid) 
FROM pg_stat_activity
WHERE state = 'active' 
AND now() - query_start > interval '5 minutes';
```

3. Check if specific endpoint is flooding DB:
```bash
aws logs filter-log-events \
  --log-group-name /ecs/api \
  --start-time $(date -d "10 minutes ago" +%s000) \
  --filter-pattern "{ $.duration > 1000 }"
```

## Investigation

4. Find missing indexes (sequential scans on large tables):
```sql
SELECT relname, seq_scan, idx_scan
FROM pg_stat_user_tables
WHERE seq_scan > idx_scan AND n_live_tup > 10000
ORDER BY seq_scan DESC;
```

5. Check for lock contention:
```sql
SELECT blocked_locks.pid, blocking_locks.pid AS blocking_pid,
       blocked_activity.query AS blocked_statement
FROM pg_locks blocked_locks
JOIN pg_stat_activity blocked_activity ON blocked_locks.pid = blocked_activity.pid
JOIN pg_locks blocking_locks ON blocking_locks.granted AND blocking_locks.locktype = blocked_locks.locktype;
```

## Resolution

- **Missing index**: Add with `CREATE INDEX CONCURRENTLY`
- **Inefficient query**: Fix query, deploy hotfix
- **Sudden traffic spike**: Scale ECS service up, enable read replica
- **Lock contention**: Investigate application code for lock ordering

## Prevention
- [ ] Add EXPLAIN ANALYZE on all new queries before deploy
- [ ] Set `log_min_duration_statement = 1000` (already set)
- [ ] Alert when sequential scans detected on large tables
```

## CHANGELOG Format

```markdown
# Changelog

All notable changes are documented here.
Format: [Keep a Changelog](https://keepachangelog.com)

## [Unreleased]

## [2.1.0] - 2025-01-15

### Added
- Subscription management with Stripe Billing
- Customer portal for self-service billing
- Email notifications for subscription events

### Changed
- Upgraded to Next.js 15 (performance improvements)
- Pagination changed from offset to cursor-based for all list endpoints

### Fixed
- Race condition in order creation when concurrent requests hit same inventory
- Email notifications not sent when using social login

### Security
- Added rate limiting to authentication endpoints (5 req/15 min)
- Upgraded bcrypt rounds from 10 to 12

### Deprecated
- `/api/v1/billing` — use `/api/v2/subscriptions` instead (removed in v3.0)

## [2.0.0] - 2024-12-01

### Breaking Changes
- API v1 removed (sunset 2024-12-01 as announced)
- `user.name` renamed to `user.full_name` in all responses

[Unreleased]: https://github.com/org/project/compare/v2.1.0...HEAD
[2.1.0]: https://github.com/org/project/compare/v2.0.0...v2.1.0
```

## Documentation Checklist

### Project Setup
- [ ] README with quick start that works in < 5 minutes
- [ ] `.env.example` with all required variables (no real values)
- [ ] CONTRIBUTING.md with PR process
- [ ] Architecture overview diagram

### API
- [ ] OpenAPI/Swagger spec available at `/docs`
- [ ] Authentication documented with curl examples
- [ ] Error codes and their meanings documented
- [ ] Rate limits documented

### Operations
- [ ] Deployment guide (step by step)
- [ ] Runbooks for common incidents
- [ ] On-call guide with escalation path
- [ ] Backup and restore procedure

### Code
- [ ] Non-obvious logic has WHY comments (not WHAT)
- [ ] Complex algorithms have references
- [ ] Public functions have JSDoc/docstrings
- [ ] Configuration options documented
