---
name: api-design
description: REST API and GraphQL design patterns, OpenAPI specification, versioning, pagination, error handling, and API best practices. Use when designing or reviewing APIs for any backend service.
---

# API Design — Production Skill

## REST API Design Principles

### Resource Naming

```
# Use nouns, not verbs
GET    /api/v1/users              # List users
POST   /api/v1/users              # Create user
GET    /api/v1/users/{id}         # Get user
PATCH  /api/v1/users/{id}         # Update user (partial)
PUT    /api/v1/users/{id}         # Replace user (full)
DELETE /api/v1/users/{id}         # Delete user

# Nested resources (max 2 levels deep)
GET    /api/v1/users/{id}/posts   # User's posts
POST   /api/v1/users/{id}/posts   # Create post for user

# Actions as sub-resources
POST   /api/v1/users/{id}/activate
POST   /api/v1/orders/{id}/cancel
POST   /api/v1/payments/{id}/refund

# Search/filter as query params
GET    /api/v1/products?category=electronics&min_price=100&sort=price&order=asc&limit=20&page=2
```

### HTTP Methods & Status Codes

```
GET     → 200 OK / 404 Not Found
POST    → 201 Created (with Location header) / 400 Bad Request / 409 Conflict
PUT     → 200 OK / 204 No Content
PATCH   → 200 OK / 204 No Content
DELETE  → 204 No Content / 404 Not Found

Authentication errors:  401 Unauthorized (not authenticated)
Authorization errors:   403 Forbidden (authenticated but no permission)
Validation errors:      422 Unprocessable Entity
Rate limit:             429 Too Many Requests
Server error:           500 Internal Server Error
Service unavailable:    503 Service Unavailable
```

### Standard Error Response

```json
{
  "error": {
    "code": "VALIDATION_ERROR",
    "message": "Request validation failed",
    "details": [
      {
        "field": "email",
        "message": "Must be a valid email address"
      },
      {
        "field": "password",
        "message": "Must be at least 8 characters"
      }
    ],
    "request_id": "req_01HXYZ123"
  }
}
```

### Pagination

```typescript
// Cursor-based (recommended for large datasets)
GET /api/v1/posts?limit=20&cursor=eyJpZCI6MTAwfQ

Response:
{
  "data": [...],
  "pagination": {
    "limit": 20,
    "next_cursor": "eyJpZCI6MTIwfQ",    // null if no more
    "prev_cursor": "eyJpZCI6ODBfQ",
    "has_more": true
  }
}

// Page-based (simpler, good for small datasets)
GET /api/v1/posts?page=2&per_page=20

Response:
{
  "data": [...],
  "pagination": {
    "page": 2,
    "per_page": 20,
    "total": 450,
    "total_pages": 23
  }
}
```

### Filtering, Sorting, Field Selection

```
# Filtering
GET /api/v1/orders?status=pending&created_after=2024-01-01T00:00:00Z

# Sorting (multiple fields)
GET /api/v1/products?sort=price:asc,name:asc

# Field selection (reduces payload)
GET /api/v1/users?fields=id,email,name

# Embedding related resources
GET /api/v1/posts?include=author,tags
GET /api/v1/orders/{id}?include=items,shipping_address
```

## API Versioning

```typescript
// URL versioning (recommended — most explicit)
/api/v1/users
/api/v2/users

// Header versioning (alternative)
Accept: application/vnd.myapi.v2+json

// Versioning strategy
// v1 → v2 migration:
// 1. Deploy v2 alongside v1
// 2. Notify clients with deprecation headers
// 3. Set sunset date (6-12 months)
// 4. Remove v1 after sunset

// Add deprecation headers on old versions
res.set('Deprecation', 'true')
res.set('Sunset', 'Sat, 01 Jan 2026 00:00:00 GMT')
res.set('Link', '</api/v2/users>; rel="successor-version"')
```

## OpenAPI Specification

```yaml
# openapi.yml
openapi: "3.1.0"
info:
  title: My API
  version: "1.0.0"
  description: Production API documentation

servers:
  - url: https://api.example.com/v1
    description: Production
  - url: https://staging-api.example.com/v1
    description: Staging

components:
  securitySchemes:
    BearerAuth:
      type: http
      scheme: bearer
      bearerFormat: JWT

  schemas:
    User:
      type: object
      required: [id, email, created_at]
      properties:
        id:
          type: integer
          format: int64
          example: 123
        email:
          type: string
          format: email
          example: user@example.com
        full_name:
          type: string
          nullable: true
          maxLength: 255
        created_at:
          type: string
          format: date-time

    Error:
      type: object
      required: [error]
      properties:
        error:
          type: object
          required: [code, message]
          properties:
            code: { type: string }
            message: { type: string }
            details: { type: array, items: {} }

    PaginatedUsers:
      type: object
      properties:
        data:
          type: array
          items: { $ref: '#/components/schemas/User' }
        pagination:
          type: object
          properties:
            next_cursor: { type: string, nullable: true }
            has_more: { type: boolean }

  responses:
    Unauthorized:
      description: Authentication required
      content:
        application/json:
          schema: { $ref: '#/components/schemas/Error' }
    NotFound:
      description: Resource not found
      content:
        application/json:
          schema: { $ref: '#/components/schemas/Error' }

security:
  - BearerAuth: []

paths:
  /users:
    get:
      summary: List users
      operationId: listUsers
      tags: [Users]
      parameters:
        - name: limit
          in: query
          schema: { type: integer, default: 20, minimum: 1, maximum: 100 }
        - name: cursor
          in: query
          schema: { type: string }
      responses:
        '200':
          description: Success
          content:
            application/json:
              schema: { $ref: '#/components/schemas/PaginatedUsers' }
        '401':
          $ref: '#/components/responses/Unauthorized'

    post:
      summary: Create user
      operationId: createUser
      tags: [Users]
      security: []  # Public endpoint
      requestBody:
        required: true
        content:
          application/json:
            schema:
              type: object
              required: [email, password]
              properties:
                email: { type: string, format: email }
                password: { type: string, minLength: 8 }
                full_name: { type: string, maxLength: 255 }
      responses:
        '201':
          description: User created
          headers:
            Location:
              schema: { type: string }
              example: /api/v1/users/123
          content:
            application/json:
              schema: { $ref: '#/components/schemas/User' }
        '409':
          description: Email already exists
```

## GraphQL (When to Use)

```typescript
// Use GraphQL when:
// - Multiple clients need different data shapes (mobile vs web)
// - Deeply nested data with many relationship options
// - Rapid iteration on frontend without backend changes

// Schema
const typeDefs = gql`
  type User {
    id: ID!
    email: String!
    fullName: String
    posts(limit: Int = 10, cursor: String): PostConnection!
  }

  type Post {
    id: ID!
    title: String!
    content: String!
    author: User!
    tags: [Tag!]!
    createdAt: DateTime!
  }

  type PostConnection {
    edges: [PostEdge!]!
    pageInfo: PageInfo!
  }

  type PostEdge {
    cursor: String!
    node: Post!
  }

  type PageInfo {
    hasNextPage: Boolean!
    endCursor: String
  }

  type Query {
    me: User
    user(id: ID!): User
    posts(limit: Int, cursor: String): PostConnection!
  }

  type Mutation {
    createPost(input: CreatePostInput!): Post!
    updatePost(id: ID!, input: UpdatePostInput!): Post!
    deletePost(id: ID!): Boolean!
  }

  input CreatePostInput {
    title: String!
    content: String!
    tags: [String!]
  }
`

// DataLoader to prevent N+1
import DataLoader from 'dataloader'

const userLoader = new DataLoader(async (userIds: readonly string[]) => {
  const users = await db.user.findMany({ where: { id: { in: [...userIds] } } })
  return userIds.map(id => users.find(u => u.id === id) ?? null)
})

const resolvers = {
  Post: {
    author: (post, _, { loaders }) => loaders.user.load(post.authorId),
  },
}
```

## Webhooks Design

```typescript
// Outgoing webhooks (you → customer)
interface WebhookPayload {
  id: string           // Event ID (for deduplication)
  type: string         // Event type: 'payment.succeeded'
  created: number      // Unix timestamp
  data: {
    object: Record<string, unknown>
  }
}

// Sign webhooks (HMAC-SHA256)
import crypto from 'crypto'

function signWebhook(payload: string, secret: string, timestamp: number): string {
  const signed = `${timestamp}.${payload}`
  return `t=${timestamp},v1=${crypto.createHmac('sha256', secret).update(signed).digest('hex')}`
}

// Customer verifies signature:
function verifyWebhook(payload: string, signature: string, secret: string): boolean {
  const parts = Object.fromEntries(signature.split(',').map(s => s.split('=')))
  const timestamp = parseInt(parts.t)
  if (Date.now() / 1000 - timestamp > 300) return false  // 5 min tolerance
  const expected = crypto.createHmac('sha256', secret)
    .update(`${timestamp}.${payload}`)
    .digest('hex')
  return crypto.timingSafeEqual(Buffer.from(parts.v1), Buffer.from(expected))
}

// Retry strategy: exponential backoff
// Attempt 1: immediate
// Attempt 2: 5 minutes
// Attempt 3: 30 minutes
// Attempt 4: 2 hours
// Attempt 5: 24 hours → give up, notify user
```

## API Rate Limiting Headers

```
X-RateLimit-Limit: 1000        # Requests per window
X-RateLimit-Remaining: 999     # Remaining in window
X-RateLimit-Reset: 1704067200  # Unix timestamp when window resets
Retry-After: 60                # Seconds to wait (on 429)
```

## Response Standards

```typescript
// Always return consistent envelope for list endpoints
{
  "data": [],
  "meta": {
    "total": 100,
    "page": 1
  }
}

// Timestamps: always ISO 8601 with timezone
"created_at": "2024-01-15T10:30:00.000Z"

// IDs: string (not int) for public APIs — prevents enumeration
"id": "usr_01HXYZ123ABC"

// Money: integer cents, not float dollars
"amount": 1999  // $19.99

// Nulls: include nullable fields explicitly (don't omit)
{ "middle_name": null }  // Better than omitting

// Booleans: never use 0/1 — use true/false
"is_active": true
```

## API Documentation Checklist

- [ ] OpenAPI/Swagger spec generated and published
- [ ] Authentication documented with examples
- [ ] All error codes documented
- [ ] Request/response examples for every endpoint
- [ ] Rate limits documented
- [ ] Versioning and deprecation policy documented
- [ ] SDK/client library available (or code examples)
- [ ] Changelog maintained
- [ ] Postman/Insomnia collection published
