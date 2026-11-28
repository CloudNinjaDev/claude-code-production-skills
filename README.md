# Claude Code Production Skills

**12 production-grade skills + 11 expert slash commands that make AI coding agents write full-stack code the way senior engineers do.**

[![Sponsor](https://img.shields.io/badge/Sponsor-%E2%9D%A4-ea4aaa?style=for-the-badge&logo=githubsponsors&logoColor=white)](https://github.com/sponsors/CloudNinjaDev)
[![GitHub Sponsors](https://img.shields.io/github/sponsors/CloudNinjaDev?style=for-the-badge&logo=githubsponsors&label=Sponsors)](https://github.com/sponsors/CloudNinjaDev)
[![Stars](https://img.shields.io/github/stars/CloudNinjaDev/claude-code-production-skills?style=for-the-badge)](https://github.com/CloudNinjaDev/claude-code-production-skills/stargazers)
[![validate](https://img.shields.io/github/actions/workflow/status/CloudNinjaDev/claude-code-production-skills/validate.yml?style=for-the-badge&label=validate)](https://github.com/CloudNinjaDev/claude-code-production-skills/actions/workflows/validate.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue?style=for-the-badge)](LICENSE)

Works with **Claude Code** (plugin or skills), **Codex CLI**, and any agent that reads the open `SKILL.md` format.

## Install

**Claude Code plugin (recommended):**

```
/plugin marketplace add CloudNinjaDev/claude-code-production-skills
/plugin install production-skills@production-skills
```

**Script (Claude Code, Codex, or a single project):**

```bash
curl -fsSL https://raw.githubusercontent.com/CloudNinjaDev/claude-code-production-skills/main/install.sh | bash
# options: --target codex | --target project | --only nextjs-typescript,python-backend | --force
```

The installer never overwrites a skill or command you already have unless you pass `--force`.

## What's inside

| Skill | Covers |
|---|---|
| `nextjs-typescript` | Next.js 14+ App Router, Server Components, Server Actions, Auth.js, strict TS |
| `python-backend` | FastAPI, SQLAlchemy 2.0 async, Pydantic v2, Celery, pytest |
| `java-backend` | Spring Boot 3, JPA/Hibernate, Spring Security, Testcontainers |
| `postgresql-database` | Schema design, indexing, query tuning, zero-downtime migrations, partitioning |
| `aws-infrastructure` | ECS Fargate, RDS, ElastiCache, CloudFront, S3, SQS, Lambda, VPC |
| `terraform-iac` | Modules, remote state, environments, CI/CD for Terraform |
| `security-best-practices` | OWASP Top 10, JWT, authn/authz, rate limiting, headers, secrets |
| `api-design` | REST, GraphQL, OpenAPI, versioning, pagination, errors, webhooks |
| `payment-gateway` | Stripe payments, subscriptions, webhooks, idempotency, PCI scope |
| `testing-strategy` | Vitest, Jest, pytest, Playwright, test pyramid, fixtures |
| `documentation` | READMEs, ADRs, runbooks, API docs, changelogs |
| `code-review` | Correctness, security, performance, maintainability checklists |

Skills load automatically when the agent sees a matching task, so you don't have to call them.

### Slash commands

`/frontend` `/backend-python` `/backend-java` `/database` `/aws` `/terraform` `/security` `/api` `/payments` `/tests` `/docs`

Each command switches the agent into that domain's expert mode, and any text after it is passed along as the task:

```
/security review the auth flow in app/api/login
```

(When installed as a plugin, commands are namespaced: `/production-skills:security`.)

## Why

Out of the box, coding agents often produce code that works on the happy path but skips the parts that matter in production: authorization checks, indexes, idempotent webhooks, error boundaries and migrations that don't lock tables. These skills write those defaults down so the agent applies them every time.

## Repo layout

```
.claude-plugin/   plugin + marketplace manifests
skills/<name>/    SKILL.md per skill
commands/         slash commands
install.sh        installer (Claude Code / Codex / project)
validate.py       frontmatter validator (runs in CI)
```

## Contributing

PRs for new skills are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md).

## Support

If these skills save you time, please ⭐ **star the repo** and consider [sponsoring](https://github.com/sponsors/CloudNinjaDev).

## License

[MIT](LICENSE)
