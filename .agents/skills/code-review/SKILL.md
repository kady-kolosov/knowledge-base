---
name: code-review
description: Performs a deep code review of files, modules, a diff, or a branch - finding security vulnerabilities (mapped to OWASP Top 10:2025), correctness bugs, performance problems, and maintainability issues - and returns severity-ranked findings with evidence and concrete fixes. Use when the user asks to review, audit, or sanity-check code, asks "is this safe", "what's wrong with this", "find bugs", or wants a security or performance pass before shipping. For posting line comments on a GitHub pull request, use git-pr-reviewer.
---

# Code Review

Find the problems that matter, prove each one, and show the fix. A short list of real issues beats a long list of maybes.

## Workflow

1. **Set the scope.** Decide what is under review: a pasted snippet, specific files, the working-tree diff (`git diff`, `git diff --staged`), or a branch against its base (`git diff main...HEAD`). For a diff, review the changed lines but read enough surrounding code to know how they are called.

2. **Learn the context before judging.** Identify language, framework and version (check `package.json`, `pyproject.toml`, `go.mod`, and so on), how the code is reached (HTTP handler, job, CLI, library), what input is untrusted, and any repo conventions (linters, `CLAUDE.md`, existing patterns). A pattern that is a bug in one framework can be safe in another; for example, React escapes JSX text, so XSS lives in `dangerouslySetInnerHTML`, `href` values, and raw HTML sinks.

3. **Review in priority order**, using the checklist below:
   1. Security
   2. Correctness and edge cases
   3. Performance
   4. Maintainability and conventions

4. **Verify every finding before reporting it.** For each candidate, trace the data flow: where does the input come from, can an attacker or real user control it, and does anything upstream already validate or escape it? Check whether a test covers it. If you can run code, reproduce the bug with a small test or script. Drop findings you cannot support; mark the rest with a confidence level.

5. **Rank and write the report** in the format below. Lead with the highest severity. Group repeated instances of one problem into a single finding with all locations.

## Review checklist

Use this as a prompt for what to look for, not a form to fill. Skip categories that cannot apply to the code under review.

### Security (OWASP Top 10:2025)

| ID | Category | What to look for in code |
|----|----------|--------------------------|
| A01 | Broken Access Control | Handlers that load a record by ID without checking the caller owns it (IDOR); admin routes guarded only in the UI; missing row-level security; SSRF via user-supplied URLs |
| A02 | Security Misconfiguration | Debug mode or verbose errors in production, permissive CORS (`*` with credentials), default credentials, missing security headers |
| A03 | Software Supply Chain Failures | Unpinned or abandoned dependencies, install scripts, lockfile drift, packages pulled from untrusted registries, CI steps that run unreviewed code |
| A04 | Cryptographic Failures | MD5/SHA-1 for passwords, homemade crypto, hard-coded keys, `Math.random()` for tokens; passwords should use Argon2id, scrypt, or bcrypt |
| A05 | Injection | String-built SQL, shell commands (`exec`, `subprocess(shell=True)`), template injection, NoSQL operator injection, XSS via raw HTML sinks, prompt injection where untrusted text reaches an LLM with tool access |
| A06 | Insecure Design | No rate limiting on login or expensive endpoints, trust in client-side checks, business logic that can be replayed or reordered |
| A07 | Authentication Failures | Session tokens in URLs or localStorage without need, missing expiry or rotation, JWT `alg: none` or unverified signatures, weak password reset flows |
| A08 | Software or Data Integrity Failures | Unsafe deserialization (`pickle`, `yaml.load`, Java serialization), unsigned webhooks, auto-updates without verification |
| A09 | Security Logging and Alerting Failures | No audit trail for sensitive actions, secrets or PII written to logs |
| A10 | Mishandling of Exceptional Conditions | Swallowed exceptions, fail-open on error (auth check throws and request proceeds), error messages that leak internals |

Also check: secrets committed to the repo (keys, tokens, `.env` contents), path traversal on file operations, and CSRF on cookie-authenticated state-changing routes.

### Correctness and edge cases

- Off-by-one, inclusive/exclusive range mistakes
- Null, undefined, empty collection, and zero handling
- Async mistakes: unawaited promises, `forEach` with async callbacks, missing error handling on rejected promises
- Races on shared state, check-then-act on files or DB rows without a transaction or lock
- Time: timezone assumptions, DST, storing local time instead of UTC, comparing dates as strings
- Money and precision: floating point for currency
- Encoding: byte length vs character length, Unicode normalization
- Resource cleanup: files, DB connections, subscriptions, timers

### Performance

- N+1 queries (a query inside a loop over query results)
- Unbounded queries or responses on user-facing paths (no `LIMIT`, no pagination)
- Missing indexes for the filter and sort columns actually used
- Work repeated per request that could be cached or computed once
- Blocking I/O on an event loop or UI thread
- Algorithmic blowups: nested loops over large inputs, repeated array scans where a map/set fits
- Frontend: oversized bundles, unnecessary client components or re-renders, images without dimensions

### Maintainability

- Duplication that will drift (the same rule in two places)
- Functions doing several unrelated things; unclear ownership of state
- Names that mislead about behavior
- Magic numbers and strings that encode business rules
- Dead code and commented-out blocks
- Missing tests for the risky path the change introduces

### Language and framework spot checks

- **TypeScript**: `any` leaking through public types, non-null assertions (`!`) hiding real nulls, unchecked `as` casts on external data (validate with a schema instead).
- **React**: effects that should be derived state or event handlers, missing `key`s, state updates on unmounted components, secrets shipped to the client bundle.
- **Next.js (App Router)**: server-only code or env vars imported into client components, Server Actions without authorization checks, caching that serves one user's data to another.
- **Python**: mutable default arguments, bare `except:`, `subprocess` with `shell=True`, missing timeouts on `requests` calls.
- **Go**: ignored errors, goroutine leaks, loop variable capture in pre-1.22 code.
- **SQL**: `SELECT *` in hot paths, implicit type casts that defeat indexes, missing transaction boundaries.

## Severity

- **Critical** - exploitable now or causes data loss/corruption: injection with user input, auth bypass, secrets in code, broken access control on real data.
- **High** - likely bug or vulnerability under realistic conditions: race on shared state, missing authorization check, unbounded query on a user-facing path, swallowed errors that hide failures.
- **Medium** - correct today but fragile: missing input validation behind a trusted caller, N+1 queries on small data, confusing ownership of state.
- **Low** - style, naming, small simplifications. Report at most a handful; skip anything a linter or formatter already enforces.

## Output format

````markdown
# Code Review: [scope]

**Verdict**: [Ship / Ship after fixes / Do not ship] - [one sentence why]
**Findings**: [n] critical, [n] high, [n] medium, [n] low

## Critical

### 1. SQL injection in user search (`src/api/users.ts:42`)
**Category**: A05:2025 Injection | **Confidence**: High
**Evidence**: `q` comes from `req.query` and is interpolated into the SQL string; no validation upstream.
**Impact**: Any caller can read or modify arbitrary tables.

Current:
```ts
const rows = await db.query(`SELECT * FROM users WHERE name LIKE '%${q}%'`);
```

Fix:
```ts
const rows = await db.query("SELECT * FROM users WHERE name LIKE $1", [`%${q}%`]);
```

## High
...

## Medium
...

## Low
- `utils/date.ts:10` - [one line]

## What is solid
[Two or three specific things done well, so the author knows what to keep.]

## Not reviewed
[Files, paths, or concerns outside scope or that could not be verified.]
````

## Traps that cause bad reviews

- **Reporting without reading the caller.** "Missing validation" is often validated one layer up. Look before flagging.
- **Generic advice.** "Consider adding error handling" is not a finding. Name the failure: which call throws, what the user sees, what state is left behind.
- **Style as severity.** Line length, bracket placement, or personal preference never rank above Low.
- **Outdated rules.** Check against the version in use: `useMemo`/`useCallback` advice changes when the React Compiler is enabled, and many Node APIs now ship built-ins (`fetch`, `crypto.randomUUID`, `node:test`).
- **Fixes that do not compile.** Every "Fix" block must be valid for the language and version in the repo. If unsure, say so.
- **Flooding.** More than about 15 findings buries the critical ones. Summarize the long tail in one line.

<!--
MIT License

Copyright (c) 2025 OneWave AI

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
-->
