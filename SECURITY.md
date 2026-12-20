# Security Policy

**BusyBridge ERP** is designed around strict read-only accounting safety and zero-trust cloud sync guarantees.

## Core Security Architecture

1. **Read-Only BUSY SQL Contract (`WITH (NOLOCK)`)**
   - The SQL bridge executes strictly `SELECT` queries under `READ UNCOMMITTED` isolation and `DEADLOCK_PRIORITY LOW`.
   - Zero write mutations (`INSERT`, `UPDATE`, `DELETE`, `DROP`, `ALTER`, `TRUNCATE`, `EXEC`) are ever executed against your BUSY SQL Server database.
2. **Client-Side AES-256-CBC Encryption**
   - Financial ledgers and account statements synced via Supabase are compressed with Gzip and encrypted client-side with AES-256-CBC + a random 16-byte IV (`AppCryptoService`) before leaving the desktop node.
3. **Salted PIN Authentication & Role-Based Access**
   - Admin, Warehouse Staff, and View-Only Kiosk access roles are guarded by 5,000-round salted SHA-256 PIN hashes.
4. **No Hardcoded Secrets**
   - Supabase endpoints, keys, Gemini API keys, and AES encryption seeds are injected strictly at build/runtime via `--dart-define` or local ignored configuration files.

## Reporting a Vulnerability

If you discover a security vulnerability, credential leak vector, or unsafe SQL query path:

- **Do not** open a public GitHub Issue with exploit details or sensitive logs.
- Use GitHub **Security Advisories** (**Security → Advisories → Report a vulnerability**) on [`shubDani/busy_bridge_erp`](https://github.com/shubDani/busy_bridge_erp/security), or contact `@shubDani` directly with reproduction steps.
- We aim to acknowledge reports promptly and review fixes via private advisory or owner-reviewed Pull Request.
