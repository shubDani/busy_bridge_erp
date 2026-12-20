# Viral Launch & GitHub Discovery Kit

Use these ready-to-share posts and GitHub repository settings to drive organic stars, shares, and downloads for **BusyBridge ERP**.

---

## 1. GitHub Repository Setup Checklist (Do Once)

1. Go to **`https://github.com/shubDani/busy_bridge_erp`** → click the **⚙️ Gear icon** next to **About** (top-right):
   - **Description**:
     `Real-time BUSY Accounting SQL Bridge, AES-256 Mobile/Desktop Ledgers & Universal Barcode Label Maker (ST-8..ST-65, Thermal Rolls, POS, Custom) in Flutter`
   - **Topics** *(paste one by one)*:
     `busy-accounting`, `flutter`, `erp`, `inventory-management`, `sql-server`, `supabase`, `barcode-scanner`, `aes-256`, `windows-desktop`, `gst-india`, `offline-first`, `pos`
2. Go to **Settings → General → Social preview → Edit → Upload an image**:
   - Upload `docs/images/busybridge_hero.png` so every X/Twitter, LinkedIn, WhatsApp, and Reddit link preview renders the crisp hero banner automatically.
3. Optional: Trigger **Automated Builds** by pushing a release tag (`git tag v1.0.0; git push origin v1.0.0`) so visitors can immediately download `.exe` and `.apk` binaries from the **Releases** sidebar.

---

## 2. LinkedIn Post (Indian MSMEs, Tech Founders & Developers)

> Most Indian wholesalers and distributors run **BUSY Accounting** on Windows SQL Server — and still spend hours taking photos of party ledgers on WhatsApp, dealing with double stock deductions between Challans and Invoices, or fighting expensive SaaS tools that freeze billing counters.
>
> So I built **BusyBridge ERP** — a cross-platform Windows + Android + iOS companion for BUSY built with Flutter:
>
> ✅ **Zero-Lock SQL Bridge** — Strict `SELECT ... WITH (NOLOCK)` queries (<64 ms). Never locks or modifies BUSY.
> ✅ **100% Mobile Party Ledger Parity** — Multi-year FY merging with client-side **Gzip + AES-256-CBC** encryption over Supabase Realtime.
> ✅ **Challan vs. Invoice Cross-Check (`Tran3`)** — Prevents double stock deductions automatically.
> ✅ **Universal Label Maker & Kiosk Scanner** — Supports ST-8 to ST-65 A4 sheets, Letter, Thermal Rolls (TSC/Zebra/TVS/Brother), POS 58/80mm & custom sizes with persistent defaults and visual dead-slot skipping across every format, straight from Purchase Bills (purchase rate auto-stripped).
> ✅ **185 Automated Tests** covering ledger parity, label sheets & slot skipping, onboarding & auth isolation, cryptography, PDF rendering, and SQL read-only safety.
>
> Check it out & drop a ⭐ if you build for Indian MSMEs or offline-first ERPs:
> 🔗 https://github.com/shubDani/busy_bridge_erp
>
> #Flutter #ERP #BusyAccounting #IndianMSME #Supabase #SQLServer #InventoryManagement #BuildInPublic

---

## 3. Reddit Post (`r/FlutterDev` / `r/IndianDevelopers`)

**Title**:
`I built BusyBridge ERP — Real-Time MS SQL Accounting Bridge, Encrypted Ledgers & Universal Barcode Label Maker (ST-8..ST-65, Thermal/POS, Slot Skipper) in Flutter [185 Tests]`

**Body**:
> Hey everyone! In Indian wholesale & distribution businesses, legacy Windows accounting software (like BUSY on MS SQL Server) is deeply entrenched, yet owners have no clean mobile ledger, warehouse barcode kiosk, or modern inventory workflow without paying for invasive third-party cloud connectors.
>
> **BusyBridge ERP** (`Windows` + `Android` + `iOS`) solves this cleanly:
>
> - **Strict Read-Only SQL Bridge**: Only runs `SELECT ... WITH (NOLOCK)` with `DEADLOCK_PRIORITY LOW` — tested to guarantee zero write queries and zero counter freezes.
> - **Client-Side AES-256-CBC Vault**: Ledgers are Gzip-compressed + AES-256 encrypted locally before syncing via 2KB PostgREST-safe chunks to Supabase Realtime.
> - **10ms Cold Start**: Offline-first local JSON index boots 12,000+ SKUs cleanly without waiting on network calls.
> - **Hardware-Ready Warehouse Tools**: Precision barcode & QR vector PDFs for A4 sheets (ST-8..ST-65), Thermal Rolls, POS 58/80mm & Custom sizes with adaptive dead-slot skipping and saved printer defaults, camera/USB scanner kiosk, multi-supplier WhatsApp RFQs, and optional AI Invoice OCR.
> - **185 Passing Tests**: Unit, cryptography, label geometry, visual skip editor, onboarding auth, PDF output, and SQL safety suites run on GitHub Actions CI.
>
> Repo (Source-Available for self-use, PRs welcome!): https://github.com/shubDani/busy_bridge_erp
>
> Would love architectural feedback on the SQL bridge / Flutter desktop-tray patterns!

---

## 4. X / Twitter Thread

**Tweet 1/4**:
> Legacy Windows accounting software runs thousands of wholesale businesses — yet checking a real-time party ledger from your phone or printing barcode labels still feels stuck in 2008.
>
> Meet **BusyBridge ERP** ⚡
> Real-Time Zero-Lock SQL Bridge + AES-256 Cloud Ledgers + Universal Barcode Label Maker Pro (A4 ST-8..ST-65, Thermal Rolls & POS Printers) — built in Flutter.
>
> Repo: https://github.com/shubDani/busy_bridge_erp 🧵👇

**Tweet 2/4**:
> 🔒 **Never freezes the billing counter**
> Every SQL query is read-only `SELECT` with `WITH (NOLOCK)` and `DEADLOCK_PRIORITY LOW`.
>
> Automated CI tests assert 0 write mutations (`INSERT`/`UPDATE`/`DELETE`) against your accounting database.

**Tweet 3/4**:
> 🛡️ **Zero-Trust Cloud Ledger Sync**
> Multi-year FY party statements are Gzip-compressed & encrypted with **AES-256-CBC + random IV** right on your PC before touching Supabase Realtime — then decrypted locally on Android/iOS.

**Tweet 4/4**:
> 📦 Plus:
> • Universal Barcode & QR PDF Generator (ST-8..ST-65, Thermal Rolls, POS & Custom + visual skip editor)
> • Purchase Bill → Label import (auto-strips purchase price)
> • Offline-first (~10ms startup for 12k+ SKUs)
> • 185 passing automated tests
>
> Star ⭐ the repo & share it with anyone running BUSY or building B2B Flutter apps:
> https://github.com/shubDani/busy_bridge_erp

---

## 5. WhatsApp Business / Trader Community Short Pitch

> *BusyBridge ERP — Free Desktop & Mobile Companion for BUSY Accounting* 🚀
>
> ✅ View exact BUSY Party Ledgers on Android/iOS (100% FY balance match)
> ✅ Print Barcode/QR labels on ST-21/A4 sheets, Thermal Rolls, or POS printers straight from Purchase Bills
> ✅ Zero-lock Read-Only connection (BUSY never hangs or gets modified)
> ✅ AES-256 encrypted cloud sync + WhatsApp Ledger & Bill PDF sharing
>
> Source & setup guide: https://github.com/shubDani/busy_bridge_erp
