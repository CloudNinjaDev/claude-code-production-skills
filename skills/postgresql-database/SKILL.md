---
name: postgresql-database
description: Production PostgreSQL schema design, indexing strategies, query optimization, migrations, partitioning, and operational best practices. Use for database design, slow query analysis, schema migrations, and PostgreSQL-specific features.
---

# PostgreSQL — Production Database Skill

## Schema Design Principles

### Data Types

```sql
-- Use appropriate types — don't use TEXT for everything
id              BIGSERIAL PRIMARY KEY           -- Auto-incrementing ID
uuid_id         UUID DEFAULT gen_random_uuid()  -- UUID primary key (distributed)
email           VARCHAR(255) NOT NULL           -- Bounded strings
description     TEXT                            -- Unbounded text
amount          NUMERIC(12, 2) NOT NULL         -- Money (never FLOAT)
quantity        INTEGER NOT NULL DEFAULT 0
is_active       BOOLEAN NOT NULL DEFAULT TRUE
status          TEXT CHECK (status IN ('active', 'inactive', 'pending'))
created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()  -- Always with timezone
metadata        JSONB                           -- Structured JSON data
tags            TEXT[]                          -- Arrays
```

### Standard Table Template

```sql
CREATE TABLE users (
    id          BIGSERIAL PRIMARY KEY,
    email       VARCHAR(255) NOT NULL,
    full_name   VARCHAR(255),
    role        TEXT NOT NULL DEFAULT 'user' CHECK (role IN ('user', 'admin', 'moderator')),
    is_active   BOOLEAN NOT NULL DEFAULT TRUE,
    created_at  TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at  TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Unique constraint
CREATE UNIQUE INDEX idx_users_email ON users (email);

-- Auto-update updated_at
CREATE OR REPLACE FUNCTION update_updated_at()
RETURNS TRIGGER AS $$
BEGIN
    NEW.updated_at = NOW();
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER users_updated_at
    BEFORE UPDATE ON users
    FOR EACH ROW EXECUTE FUNCTION update_updated_at();
```

### Relationships

```sql
-- One-to-Many
CREATE TABLE posts (
    id          BIGSERIAL PRIMARY KEY,
    user_id     BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    title       VARCHAR(500) NOT NULL,
    content     TEXT,
    published   BOOLEAN NOT NULL DEFAULT FALSE,
    created_at  TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_posts_user_id ON posts(user_id);
CREATE INDEX idx_posts_created_at ON posts(created_at DESC);

-- Many-to-Many
CREATE TABLE post_tags (
    post_id     BIGINT NOT NULL REFERENCES posts(id) ON DELETE CASCADE,
    tag_id      BIGINT NOT NULL REFERENCES tags(id) ON DELETE CASCADE,
    PRIMARY KEY (post_id, tag_id)
);

-- Soft deletes pattern
ALTER TABLE users ADD COLUMN deleted_at TIMESTAMPTZ;
CREATE INDEX idx_users_deleted_at ON users(deleted_at) WHERE deleted_at IS NULL;
-- Query: WHERE deleted_at IS NULL
```

## Indexing Strategy

```sql
-- Single column index
CREATE INDEX idx_orders_user_id ON orders(user_id);

-- Composite index (order matters — most selective first, or match query pattern)
CREATE INDEX idx_orders_user_status ON orders(user_id, status);
-- Covers: WHERE user_id = ? AND status = ?
-- Also covers: WHERE user_id = ?  (leftmost prefix)
-- Does NOT cover: WHERE status = ?

-- Partial index (index only relevant rows)
CREATE INDEX idx_orders_pending ON orders(created_at)
    WHERE status = 'pending';

-- Covering index (include non-key columns to avoid heap fetch)
CREATE INDEX idx_products_category ON products(category_id)
    INCLUDE (name, price, is_active);

-- Expression index
CREATE INDEX idx_users_email_lower ON users(LOWER(email));
-- Query: WHERE LOWER(email) = LOWER(?)

-- GIN index for JSONB and full-text search
CREATE INDEX idx_products_metadata ON products USING GIN(metadata);
CREATE INDEX idx_posts_search ON posts USING GIN(to_tsvector('english', title || ' ' || content));

-- BRIN index for append-only time-series (very small, fast)
CREATE INDEX idx_events_created_at ON events USING BRIN(created_at);
```

## Query Optimization

```sql
-- EXPLAIN ANALYZE to diagnose slow queries
EXPLAIN (ANALYZE, BUFFERS, FORMAT TEXT) 
SELECT * FROM orders WHERE user_id = 1 AND status = 'pending';

-- Common plan nodes to watch:
-- Seq Scan — full table scan (bad for large tables without filter)
-- Index Scan — single row or range via index
-- Index Only Scan — covers query from index alone (best)
-- Bitmap Heap Scan — multiple rows from index then heap
-- Hash Join / Merge Join — good for large joins
-- Nested Loop — good for small inner sets

-- N+1 prevention — use JOINs
-- BAD: SELECT * FROM posts; then loop SELECT * FROM users WHERE id = ?
-- GOOD:
SELECT p.*, u.email, u.full_name
FROM posts p
JOIN users u ON p.user_id = u.id
WHERE p.published = TRUE
ORDER BY p.created_at DESC
LIMIT 20;

-- Efficient pagination (keyset > OFFSET for large datasets)
-- OFFSET pagination (slow on large offsets)
SELECT * FROM posts ORDER BY id DESC OFFSET 10000 LIMIT 20;

-- Keyset pagination (O(log n) regardless of page)
SELECT * FROM posts 
WHERE id < :last_seen_id
ORDER BY id DESC 
LIMIT 20;

-- Aggregations with window functions
SELECT 
    user_id,
    COUNT(*) AS total_orders,
    SUM(amount) AS total_spent,
    AVG(amount) AS avg_order,
    RANK() OVER (ORDER BY SUM(amount) DESC) AS spending_rank
FROM orders
WHERE status = 'completed'
GROUP BY user_id;

-- CTE for readability
WITH monthly_revenue AS (
    SELECT 
        DATE_TRUNC('month', created_at) AS month,
        SUM(amount) AS revenue
    FROM orders
    WHERE status = 'completed'
    GROUP BY 1
),
growth AS (
    SELECT 
        month,
        revenue,
        LAG(revenue) OVER (ORDER BY month) AS prev_revenue
    FROM monthly_revenue
)
SELECT 
    month,
    revenue,
    ROUND(((revenue - prev_revenue) / prev_revenue * 100), 2) AS growth_pct
FROM growth;

-- Upsert pattern
INSERT INTO user_stats (user_id, login_count)
VALUES (:user_id, 1)
ON CONFLICT (user_id) 
DO UPDATE SET 
    login_count = user_stats.login_count + 1,
    last_login = NOW();
```

## Migrations (Flyway / Alembic pattern)

```sql
-- V1__create_users.sql
CREATE TABLE users (
    id          BIGSERIAL PRIMARY KEY,
    email       VARCHAR(255) NOT NULL,
    created_at  TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE UNIQUE INDEX idx_users_email ON users(email);

-- V2__add_user_profile.sql
-- SAFE: adding nullable column (no lock)
ALTER TABLE users ADD COLUMN full_name VARCHAR(255);
ALTER TABLE users ADD COLUMN avatar_url TEXT;

-- SAFE: adding column with default (Postgres 11+ instant)
ALTER TABLE users ADD COLUMN is_active BOOLEAN NOT NULL DEFAULT TRUE;

-- CAREFUL: adding NOT NULL without default requires table rewrite
-- Pattern: add nullable → backfill → add constraint
ALTER TABLE users ADD COLUMN phone VARCHAR(20);
UPDATE users SET phone = '' WHERE phone IS NULL;
ALTER TABLE users ALTER COLUMN phone SET NOT NULL;
ALTER TABLE users ALTER COLUMN phone SET DEFAULT '';

-- CAREFUL: adding index — use CONCURRENTLY to avoid lock
CREATE INDEX CONCURRENTLY idx_users_full_name ON users(full_name);
```

## Connection Pooling (PgBouncer)

```ini
# pgbouncer.ini
[databases]
mydb = host=localhost port=5432 dbname=mydb

[pgbouncer]
listen_port = 6432
pool_mode = transaction          # transaction pooling (most efficient)
max_client_conn = 1000           # max client connections
default_pool_size = 25           # connections per DB user
server_reset_query = DISCARD ALL # reset session state
```

## partitioning (for large tables)

```sql
-- Range partitioning by time
CREATE TABLE events (
    id          BIGSERIAL,
    user_id     BIGINT NOT NULL,
    event_type  TEXT NOT NULL,
    payload     JSONB,
    created_at  TIMESTAMPTZ NOT NULL DEFAULT NOW()
) PARTITION BY RANGE (created_at);

-- Create partitions
CREATE TABLE events_2024_q1 PARTITION OF events
    FOR VALUES FROM ('2024-01-01') TO ('2024-04-01');
CREATE TABLE events_2024_q2 PARTITION OF events
    FOR VALUES FROM ('2024-04-01') TO ('2024-07-01');

-- Automate partition creation
-- Use pg_partman extension
SELECT partman.create_parent(
    p_parent_table => 'public.events',
    p_control => 'created_at',
    p_interval => 'monthly'
);
```

## JSONB Usage

```sql
-- Store flexible/nested data
CREATE TABLE products (
    id          BIGSERIAL PRIMARY KEY,
    name        TEXT NOT NULL,
    attributes  JSONB NOT NULL DEFAULT '{}'
);

-- Query JSONB
SELECT * FROM products 
WHERE attributes->>'color' = 'red';

SELECT * FROM products
WHERE attributes @> '{"color": "red", "size": "M"}';

-- Update JSONB
UPDATE products 
SET attributes = attributes || '{"weight": 0.5}'::jsonb
WHERE id = 1;

-- Remove key
UPDATE products
SET attributes = attributes - 'old_key'
WHERE id = 1;

-- Index JSONB paths
CREATE INDEX idx_products_color ON products ((attributes->>'color'));
```

## Row-Level Security (RLS)

```sql
-- Multi-tenant data isolation
ALTER TABLE posts ENABLE ROW LEVEL SECURITY;

CREATE POLICY posts_owner ON posts
    USING (user_id = current_setting('app.current_user_id')::BIGINT);

-- In application: SET LOCAL app.current_user_id = '123'
```

## Performance Settings (postgresql.conf)

```ini
# Memory (adjust to ~25% of RAM for shared_buffers)
shared_buffers = 4GB
effective_cache_size = 12GB     # ~75% of RAM
work_mem = 64MB                 # per sort operation
maintenance_work_mem = 1GB

# WAL
wal_level = replica
max_wal_size = 4GB
checkpoint_completion_target = 0.9

# Query planner
random_page_cost = 1.1          # For SSDs (default is 4.0 for HDDs)
effective_io_concurrency = 200  # For SSDs

# Connections
max_connections = 200           # Lower if using PgBouncer
```

## Monitoring Queries

```sql
-- Long-running queries
SELECT pid, now() - pg_stat_activity.query_start AS duration, query, state
FROM pg_stat_activity
WHERE (now() - pg_stat_activity.query_start) > interval '5 minutes';

-- Unused indexes
SELECT schemaname, tablename, indexname, idx_scan
FROM pg_stat_user_indexes
WHERE idx_scan = 0
ORDER BY schemaname, tablename;

-- Table bloat estimate
SELECT relname, n_dead_tup, n_live_tup, 
    ROUND(n_dead_tup::numeric / NULLIF(n_live_tup + n_dead_tup, 0) * 100, 2) AS dead_pct
FROM pg_stat_user_tables
WHERE n_dead_tup > 10000
ORDER BY n_dead_tup DESC;

-- Missing indexes (sequential scans on large tables)
SELECT relname, seq_scan, idx_scan
FROM pg_stat_user_tables
WHERE seq_scan > idx_scan AND n_live_tup > 10000
ORDER BY seq_scan DESC;
```

## Backup & Recovery

```bash
# Logical backup
pg_dump -Fc -Z 9 mydb > mydb_$(date +%Y%m%d).dump
pg_restore -d mydb_new mydb_20240101.dump

# WAL-based continuous backup (use Barman or pgBackRest)
# Point-in-time recovery
barman recover main 20240101T120000 /var/lib/postgresql/data

# Verify backup
pg_restore --list backup.dump | head -20
```

## Production Checklist

- [ ] Primary keys on all tables
- [ ] Foreign key constraints with appropriate ON DELETE behavior
- [ ] Indexes on all foreign keys and frequently filtered columns
- [ ] `TIMESTAMPTZ` not `TIMESTAMP` for time columns
- [ ] `NUMERIC` not `FLOAT` for money
- [ ] `CONCURRENTLY` for index creation on live tables
- [ ] Migrations are reversible (have down migration)
- [ ] Connection pooling configured (PgBouncer)
- [ ] Autovacuum not disabled
- [ ] Regular EXPLAIN ANALYZE on slow queries
- [ ] Automated backups with tested restore procedure
