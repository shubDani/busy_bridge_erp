# Contributing to BusyBridge ERP

Thank you for using **BusyBridge ERP**! All source code and copyright in this repository are **solely owned by `@shubDani`** under the repository [LICENSE](LICENSE).

## Ownership & Approval Policy

- **Self-Use Allowed**: Anyone may clone, build, and use BusyBridge ERP for their own personal or internal business operations.
- **No Direct Writes to `main`**: External users cannot add, edit, or delete files directly on `main`.
- **Branch & Pull Request Review**: Any proposed addition, fix, or removal must be submitted from a separate branch (or fork) as a **Pull Request**.
- **Owner Approval Required**: Every Pull Request triggers automated CI checks ([`pr_check.yml`](.github/workflows/pr_check.yml)) and requires explicit inspection and approval by **`@shubDani`** ([`CODEOWNERS`](.github/CODEOWNERS)) before anything is merged or removed.

## How to Propose a Change

1. Fork this repository on GitHub and create a new branch:
   ```bash
   git checkout -b feat/your-improvement
   ```
2. Install dependencies and make your changes:
   ```bash
   flutter pub get
   ```
3. Verify code quality and tests pass locally:
   ```bash
   dart analyze lib test
   flutter test
   ```
4. Open a **Pull Request** describing what should be added, modified, or removed.

## Mandatory Technical Rules

- **Read-Only BUSY SQL Contract**: All BUSY SQL Server queries **must** remain strictly read-only (`SELECT` with `WITH (NOLOCK)`). Never submit SQL mutations (`INSERT`, `UPDATE`, `DELETE`, `DROP`, `ALTER`, `TRUNCATE`, `EXEC`).
- **No Secrets or Private Data**: Never include API keys, Supabase keys, SQL passwords, GSTINs, bank details, or private customer data.
- **No Resale / Redistribution**: By contributing, you acknowledge the source-available terms in [LICENSE](LICENSE).
