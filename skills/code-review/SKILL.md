---
name: code-review
description: Code review checklist and patterns for correctness, security, performance, and maintainability. Use when reviewing PRs, auditing code quality, or self-reviewing before committing.
---

# Code Review — Production Skill

## Review Checklist

### Correctness
- [ ] Logic is correct for all code paths
- [ ] Edge cases handled (empty inputs, null/undefined, boundary values)
- [ ] No off-by-one errors in loops/pagination
- [ ] Concurrent access considered (race conditions, deadlocks)
- [ ] Error handling is complete — no silent failures
- [ ] Business logic matches the requirements

### Security
- [ ] No hardcoded secrets or credentials
- [ ] Input validated and sanitized at boundaries
- [ ] Authorization checked on every protected operation
- [ ] No SQL injection (parameterized queries)
- [ ] No XSS (output escaped, CSP headers set)
- [ ] Sensitive data not logged
- [ ] File uploads validated by content type, not extension
- [ ] External URLs not fetched without validation (SSRF)

### Performance
- [ ] No N+1 database queries (check ORM-generated SQL)
- [ ] Expensive operations not in loops
- [ ] Database queries use indexes (check EXPLAIN for new queries)
- [ ] Large datasets paginated, not loaded entirely
- [ ] Caching used where appropriate
- [ ] No memory leaks (event listeners removed, connections closed)
- [ ] Images optimized and lazy loaded

### Maintainability
- [ ] Functions do one thing (single responsibility)
- [ ] Functions < 50 lines, files < 300 lines
- [ ] No magic numbers — use named constants
- [ ] Variable/function names are descriptive
- [ ] No dead code or commented-out code
- [ ] Tests cover the new logic
- [ ] No duplication that should be extracted

### API Changes
- [ ] Backwards compatible (or version bumped)
- [ ] New required fields don't break existing clients
- [ ] Deprecation strategy for removed fields

## Common Bugs to Look For

### JavaScript/TypeScript

```typescript
// BUG: Floating point comparison
if (price === 0.1 + 0.2) { ... }  // 0.1 + 0.2 = 0.30000000000000004
// FIX:
if (Math.abs(price - (0.1 + 0.2)) < Number.EPSILON) { ... }
// Or use integer cents for money

// BUG: Promise not awaited
function updateUser() {
  db.update(...)  // Missing await — fire and forget, errors swallowed
  return { success: true }
}
// FIX:
async function updateUser() {
  await db.update(...)
  return { success: true }
}

// BUG: Array mutation in React state
const addItem = (item) => {
  state.items.push(item)  // Mutates state directly
  setState(state)
}
// FIX:
const addItem = (item) => {
  setState(prev => ({ ...prev, items: [...prev.items, item] }))
}

// BUG: Stale closure in useEffect
useEffect(() => {
  const timer = setInterval(() => {
    console.log(count)  // Always logs initial value — stale closure
  }, 1000)
  return () => clearInterval(timer)
}, [])  // Missing count dependency
// FIX: Add count to deps array, or use useRef

// BUG: Type narrowing missed
function process(value: string | null) {
  return value.trim()  // TypeError if null
}
// FIX:
function process(value: string | null) {
  return value?.trim() ?? ''
}

// BUG: Object spread vs deep clone
const copy = { ...original }  // Shallow — nested objects still reference-shared
const deepCopy = structuredClone(original)  // Deep clone

// BUG: Event listener memory leak
useEffect(() => {
  window.addEventListener('resize', handler)
  // Missing cleanup!
}, [])
// FIX:
useEffect(() => {
  window.addEventListener('resize', handler)
  return () => window.removeEventListener('resize', handler)
}, [])
```

### Python

```python
# BUG: Mutable default argument
def add_item(item, items=[]):  # Default list is shared across calls!
    items.append(item)
    return items
# FIX:
def add_item(item, items=None):
    if items is None:
        items = []
    items.append(item)
    return items

# BUG: Exception swallowed
try:
    result = risky_operation()
except Exception:
    pass  # Silent failure — very dangerous
# FIX:
try:
    result = risky_operation()
except SpecificException as e:
    logger.error("Operation failed", exc_info=True)
    raise  # Re-raise or handle explicitly

# BUG: Race condition with check-then-act
if not os.path.exists(path):
    os.makedirs(path)  # Another process may create it between check and create
# FIX:
os.makedirs(path, exist_ok=True)

# BUG: String formatting with %s (injection risk in some contexts)
query = "SELECT * FROM users WHERE name = '%s'" % user_input  # SQL injection
# FIX: Use parameterized queries

# BUG: Global variable modified in function without declaration
count = 0
def increment():
    count += 1  # UnboundLocalError — Python thinks it's local
# FIX:
def increment():
    global count
    count += 1
# Better: return new value instead of mutating global
```

### SQL

```sql
-- BUG: Missing WHERE clause on UPDATE/DELETE
UPDATE users SET is_active = FALSE;  -- Updates ALL users!
-- FIX: Always add WHERE clause, review without it

-- BUG: SELECT * in production code
SELECT * FROM users;  -- Fetches unneeded columns, breaks if schema changes
-- FIX:
SELECT id, email, full_name FROM users;

-- BUG: OFFSET pagination on large tables
SELECT * FROM posts ORDER BY id DESC OFFSET 50000 LIMIT 20;  -- Extremely slow
-- FIX: Use keyset pagination

-- BUG: N+1 in raw SQL loop
for user_id in user_ids:
    cursor.execute("SELECT * FROM posts WHERE user_id = %s", [user_id])
-- FIX:
cursor.execute("SELECT * FROM posts WHERE user_id = ANY(%s)", [user_ids])

-- BUG: Not using transaction for multi-step operations
UPDATE accounts SET balance = balance - 100 WHERE id = 1;
-- (crash here leaves inconsistent state)
UPDATE accounts SET balance = balance + 100 WHERE id = 2;
-- FIX: Wrap in transaction
BEGIN;
UPDATE accounts SET balance = balance - 100 WHERE id = 1;
UPDATE accounts SET balance = balance + 100 WHERE id = 2;
COMMIT;
```

## Performance Anti-Patterns

```typescript
// BUG: Loading all records then filtering in memory
const allUsers = await db.user.findMany()
const activeUsers = allUsers.filter(u => u.isActive)  // Loaded 1M rows for nothing
// FIX:
const activeUsers = await db.user.findMany({ where: { isActive: true } })

// BUG: Sequential awaits when parallel is possible
const user = await fetchUser(id)
const posts = await fetchPosts(id)    // Waits for user unnecessarily
const friends = await fetchFriends(id)
// FIX:
const [user, posts, friends] = await Promise.all([
  fetchUser(id),
  fetchPosts(id),
  fetchFriends(id),
])

// BUG: Re-computing expensive values in render
function Component({ items }) {
  const sorted = items.sort((a, b) => a.price - b.price)  // Re-sorts every render
  return sorted.map(...)
}
// FIX:
const sorted = useMemo(() => [...items].sort((a, b) => a.price - b.price), [items])
```

## Review Comment Templates

```
# Blocking issues (must fix before merge)
🚫 Security: This endpoint is missing authorization check — any authenticated user can access other users' data.

🚫 Bug: This will throw when `user` is null (line 42). We need a null check before accessing `user.id`.

🚫 N+1: This loop runs a DB query per item. Use `findMany` with an `in` clause outside the loop.

# Non-blocking suggestions (consider fixing)
💡 Consider: This can be simplified to `items.filter(Boolean)` instead of `items.filter(item => !!item)`

💡 Performance: This sort runs on every render. Wrap in `useMemo` to memoize.

# Questions
❓ Why is this value hardcoded here instead of reading from config? Is this intentional?

# Praise (positive reinforcement)
✅ Nice catch with the transaction wrapping here — easy to miss this edge case.
```

## Self-Review Checklist (Before Opening PR)

1. Run linter and type checker (`npm run typecheck`, `ruff check`)
2. Run tests (`npm test`, `pytest`)
3. Review diff yourself as if you're a new reviewer
4. Check for console.log / print statements left in
5. Verify no sensitive data in new files or env examples
6. Test the golden path manually
7. Test edge cases: empty, large, invalid input
8. Check mobile responsiveness (for UI changes)
9. Verify error messages are user-friendly (not stack traces)
10. Update API documentation if endpoints changed
