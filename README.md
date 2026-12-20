<p align="center">
  <img src="docs/images/busybridge_hero.png" alt="BusyBridge ERP Hero Banner" width="100%"/>
</p>

<h1 align="center">BusyBridge ERP — Real-Time BUSY SQL Bridge, Encrypted Ledgers &amp; Universal Barcode Label Maker</h1>

<p align="center">
  <strong>Turn Legacy On-Premise BUSY Accounting Databases into a Blazing-Fast, Apple-Glass ERP &amp; Universal Barcode Label Suite</strong><br/>
  <em>Windows Desktop + System Tray • Android &amp; iOS Handhelds • Zero-Lock <code>WITH (NOLOCK)</code> SQL Bridge • All Sticker Sheets &amp; Thermal/POS Printers • AES-256 Cloud Ledger Sync • Kiosk Scanner</em>
</p>

<p align="center">
  <a href="https://github.com/shubDani/busy_bridge_erp/actions/workflows/pr_check.yml"><img src="https://github.com/shubDani/busy_bridge_erp/actions/workflows/pr_check.yml/badge.svg?branch=main" alt="PR Quality Check"/></a>
  <a href="https://github.com/shubDani/busy_bridge_erp/stargazers"><img src="https://img.shields.io/github/stars/shubDani/busy_bridge_erp?style=flat&color=F59E0B&label=Stars" alt="GitHub Stars"/></a>
  <a href="https://github.com/shubDani/busy_bridge_erp/network/members"><img src="https://img.shields.io/github/forks/shubDani/busy_bridge_erp?style=flat&color=0EA5E9&label=Forks" alt="GitHub Forks"/></a>
  <img src="https://img.shields.io/badge/Tests-185%20Passing-16A34A?style=flat" alt="185 Passing Tests"/>
  <img src="https://img.shields.io/badge/Flutter-3.13%2B-02569B?style=flat&logo=flutter&logoColor=white" alt="Flutter"/>
  <img src="https://img.shields.io/badge/BUSY%20SQL-Read--Only%20NOLOCK-CC292B?style=flat&logo=microsoftsqlserver&logoColor=white" alt="SQL Server Read Only"/>
  <img src="https://img.shields.io/badge/Cloud-Supabase%20Realtime-3ECF8E?style=flat&logo=supabase&logoColor=white" alt="Supabase"/>
  <img src="https://img.shields.io/badge/Security-AES--256%20Client%20Vault-0F766E?style=flat" alt="AES-256"/>
  <img src="https://img.shields.io/badge/License-Source--Available%20(Self--Use)-2563EB?style=flat" alt="Source-Available License"/>
</p>

<p align="center">
  <a href="#-product-showcase">Preview</a> •
  <a href="#-why-busybridge-erp">Why BusyBridge?</a> •
  <a href="#-universal-barcode-label-maker-pro">Label Maker Pro</a> •
  <a href="#-standout-features">Features</a> •
  <a href="#-architecture">Architecture</a> •
  <a href="#-3-minute-quick-start">Quick Start</a> •
  <a href="#-security--zero-lock-guarantees">Security</a> •
  <a href="#-automated-builds">Builds</a>
</p>

> [!TIP]
> **Running BUSY Accounting or building offline-first Flutter ERPs?** ⭐ **Star this repository** to bookmark updates, Windows/Android release builds, and zero-lock SQL integration patterns!

---

## 📱 Product Showcase

<p align="center">
  <img src="docs/images/busybridge_showcase.jpg" alt="BusyBridge ERP Multi-Device Showcase — Windows Ledger, Mobile AES-256 Companion, A4 ST-21 Barcode Labels, and AI Invoice OCR" width="100%"/>
</p>

<p align="center">
  <em>100% synthetic sample data shown above. Modern Apple Glass Windows app, AES-256 Mobile Companion, Universal Barcode &amp; Sticker PDFs (A4 / Thermal / POS), and AI Invoice OCR work together seamlessly.</em>
</p>

---

## ⚡ Why BusyBridge ERP?

Thousands of wholesalers, distributors, and industrial suppliers run **BUSY Accounting** on Windows SQL Server — yet still face daily friction when scaling beyond a single billing counter:

| Pain Point in Legacy Desktop Setups | Paid Cloud Connectors | **BusyBridge ERP** |
| :--- | :--- | :--- |
| **Mobile & Remote Party Ledgers** | Extra per-user SaaS fee | **100% BUSY Account Parity** on Android, iOS & remote laptops with multi-year FY merging |
| **Billing Counter Freezes** | Heavy polling locks tables | Strict **Read-Only `WITH (NOLOCK)` + `DEADLOCK_PRIORITY LOW`** queries (<64 ms, 0 table locks) |
| **Cloud Data Privacy** | Plaintext ledger storage | **Client-Side AES-256-CBC + Gzip** encryption before any ledger leaves your workstation |
| **Challan → Invoice Double Counting** | Manual reconciliation | Automatic **`Tran3` token cross-referencing** separates pending vs. billed challans |
| **Barcodes, Kiosk & OCR** | Separate paid add-ons | Built-in **Universal Sticker &amp; Thermal Label Maker** (`ST-8`..`ST-65`, Rolls, POS, Custom), **Kiosk Scanner**, and **AI OCR** |
| **Internet Outages & Startup Speed** | Slow web dashboards | **Offline-First local JSON engine** — loads 12,000+ SKUs in ~10 ms with zero internet required |

---

## 🎯 Who Is This Built For?

1. **Wholesalers & B2B Distributors** running BUSY Accounting who want instant mobile/tablet party ledgers, WhatsApp statement PDFs, and live stock visibility on the road.
2. **Warehouse & Dispatch Teams** needing barcode stickers across A4 sheets, thermal barcode rolls, or POS printers straight from purchase bills — plus a fast camera/USB scanner kiosk with role-based PIN locks.
3. **Flutter & SQL Engineers** looking for a production-tested architecture combining Windows Desktop tray services, read-only MS SQL `NOLOCK` bridges, deterministic PostgREST chunking, and client-side AES-256 sync.

---

## 🏷️ Universal Barcode Label Maker Pro

**BusyBridge ERP** doubles as a production-grade industrial barcode &amp; MRP sticker workstation built for real counter &amp; warehouse printing:

- **Every Sticker Sheet &amp; Roll Supported**: Built-in precision templates for **A4** (`ST-8`, `ST-12`, `ST-16`, `ST-21`, `ST-24`, `ST-40`, `ST-48`, `ST-65`), **US Letter** (`Avery 5160`), **Thermal Rolls** (`50×25` 1-Up &amp; 2-Up, `50×38`, `75×50`, `4×6"` for TSC / Zebra / TVS / Rugtek / Brother), **POS Receipt Printers** (`58mm` / `80mm`), plus **Custom mm** layouts.
- **All Printer Types &amp; Direct OS Routing**: Switch cleanly between **Laser/Inkjet**, **Thermal Barcode**, and **POS Receipt** modes with optional cut-guide borders — save your preferred sheet, printer, and margins as **Default for Next Time**.
- **Adaptive Dead-Slot Visual Skipper**: Re-use partially peeled sticker sheets effortlessly — tap any slot `#1..N`, skip the first *N* labels or entire rows, or toggle whole-sheet skips with live item placement previews matched to the active sheet/roll format.
- **Purchase Invoice → Label Import (Price-Safe)**: Pull purchased items straight from BUSY Purchase Bills (`1 sticker/item` default, bulk QR/Barcode toggle) while automatically stripping purchase rates from stickers.
- **Random &amp; Savable Custom Secret Codes**: Generates clean 4-digit random codes out of the box, or configure &amp; save your own custom alphanumeric pattern/prefix across Label Maker, Inventory, and Purchase Imports.

---

## ✨ Standout Features

<table>
  <tr>
    <td width="50%" valign="top">
      <h3>💼 Financial Ledger (100% BUSY Parity)</h3>
      <ul>
        <li><b>Multi-Year FY Merging</b>: Combines <code>BusyComp*_db1YYYY</code> databases seamlessly for continuous opening &amp; closing balances.</li>
        <li><b>5 Directory Tabs</b>: Customers, Suppliers, Expenses (Salary, Rent, Freight, Indirect), Transport &amp; Bank/Cash.</li>
        <li><b>E-Invoice &amp; E-Way Bill Native</b>: Displays 64-char IRN, Ack No/Date, EWB No, Transporter, Vehicle No &amp; GR/LR metadata.</li>
        <li><b>Instant Vector PDFs &amp; WhatsApp</b>: Offline GST invoices, challans, credit notes &amp; account statements with UPI QR &amp; Rupees-in-words.</li>
      </ul>
    </td>
    <td width="50%" valign="top">
      <h3>⚡ Zero-Lock BUSY SQL Bridge</h3>
      <ul>
        <li><b>Strict Read-Only Contract</b>: Only executes <code>SELECT</code> queries with <code>READ UNCOMMITTED</code> isolation. Never writes to BUSY.</li>
        <li><b>Targeted Delta Sync</b>: Updates only changed SKUs and affected parties when new vouchers are posted — no full-DB storms.</li>
        <li><b>Auto-Detection</b>: Discovers LAN SQL Server settings directly from <code>C:\BusyWin\SYSTEM\Server.Txt</code>.</li>
        <li><b>Windows Tray Daemon</b>: Runs silently in the background with optional auto-start on boot.</li>
      </ul>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <h3>🏷️ Universal Label Maker &amp; Kiosk Scanner</h3>
      <ul>
        <li><b>All Sheet &amp; Roll Presets + Custom</b>: Ships with <code>ST-8</code>, <code>ST-12</code>, <code>ST-16</code>, <code>ST-21</code>, <code>ST-24</code>, <code>ST-40</code>, <code>ST-48</code>, <code>ST-65</code>, US Letter 30-Up, Thermal Rolls (<code>50×25</code> 1-Up/2-Up, <code>50×38</code>, <code>75×50</code>, <code>4×6"</code>), POS <code>58mm/80mm</code> &amp; Custom sizes — with persistent <b>Set Default for Next Time</b>.</li>
        <li><b>All Printer Types &amp; Adaptive Slot-Skipping</b>: Laser/Inkjet, Thermal Label Printers (TSC, Zebra, TVS, Brother), POS Receipt Printers &amp; direct OS printer routing — tap any slot, skip first N labels or rows, or toggle page skips across any sheet/roll format, with optional cut borders.</li>
        <li><b>Purchase Invoice Import</b>: Import items straight from BUSY Purchase Bills — strictly strips purchase rates from stickers.</li>
        <li><b>Custom &amp; Random Secret Codes</b>: Auto-generates random 4-digit codes by default — or create your own custom alphanumeric/prefix secret code rule and save it for next time across Label Maker, Inventory, and Purchase Imports.</li>
        <li><b>High-Speed Kiosk Terminal &amp; RBAC</b>: Camera/barcode intake &amp; dispatch terminal with Admin, Warehouse &amp; View-Only PIN locks.</li>
      </ul>
    </td>
    <td width="50%" valign="top">
      <h3>🤖 3-in-1 AI Hub &amp; Smart Procurement</h3>
      <ul>
        <li><b>Ask My Warehouse</b>: Natural-language stock, dead-stock &amp; valuation Q&amp;A.</li>
        <li><b>Bill &amp; Challan Vision OCR</b>: Extract line items, quantities &amp; rates from paper vendor bills (optional Gemini API).</li>
        <li><b>Duplicate Hygiene Engine</b>: Phonetic matching with strict brand, dimension (<code>0.5"</code> vs <code>1/2"</code>) &amp; material-grade guards.</li>
        <li><b>Multi-Supplier RFQs</b>: Run-rate forecasting with 1-click WhatsApp enquiries &amp; PDF Purchase Orders.</li>
      </ul>
    </td>
  </tr>
</table>

---

## 🏗️ Architecture

```mermaid
flowchart LR
    subgraph Desktop["Workstation / Counter PC"]
        BUSY[("BUSY Accounting<br/>MS SQL Server")]
        Bridge["Read-Only SQL Bridge<br/>(WITH NOLOCK • <64ms)"]
        WinApp["BusyBridge Windows App<br/>+ Background Tray"]
    end

    subgraph Security["Zero-Trust Layer"]
        Crypto["Gzip + AES-256-CBC<br/>Client-Side Encryption"]
    end

    subgraph Cloud["Optional Cloud Sync"]
        Supabase[("Supabase PostgreSQL<br/>+ Realtime WebSockets")]
    end

    subgraph Handhelds["Mobile & Remote Nodes"]
        Mobile["Android & iOS App<br/>Offline Cache + Live Parity"]
    end

    BUSY -->|SELECT Only| Bridge --> WinApp
    WinApp <--> Crypto <--> Supabase <--> Mobile
```

---

## 🛡️ Security & Zero-Lock Guarantees

1. **Zero Write Mutations to BUSY**: Every SQL query is read-only (`SELECT` only). Automated CI tests assert zero `INSERT`, `UPDATE`, `DELETE`, `DROP`, `ALTER`, `TRUNCATE`, or `EXEC` statements.
2. **Client-Side AES-256 Vault**: Financial statements and party directories are Gzip-compressed and encrypted with AES-256-CBC + random 16-byte IV (`AppCryptoService`) **before** leaving your PC — Supabase never stores plaintext party ledgers.
3. **2KB PostgREST Chunking**: Large multi-year ledgers are split deterministically below PostgreSQL's 2,704-byte B-tree limit so even high-volume B2B accounts sync reliably.
4. **No Hardcoded Credentials & Per-User Isolation**: Every user enters their own Supabase URL/key and creates their own Supabase Auth **User ID & Password** directly inside the **First-Run Start Screen** (or via `--dart-define`), with PostgreSQL `auth.uid()` Row-Level Security. See [SECURITY.md](SECURITY.md).

---

## 🚀 3-Minute Quick Start

### Prerequisites
- [Flutter SDK](https://flutter.dev/docs/get-started/install) (`3.13+` / Dart `3.x`)
- Git
- *(Optional, Windows)* Local or LAN access to BUSY Microsoft SQL Server
- *(Optional, Cloud Sync)* Free [Supabase](https://supabase.com) project

### 1. Clone & Install
```bash
git clone https://github.com/shubDani/busy_bridge_erp.git
cd busy_bridge_erp
flutter pub get
```

### 2. Run Offline Immediately (Zero Setup)
```bash
flutter run -d windows   # Windows Desktop
flutter run -d android   # Android Device / Emulator
```

### 3. Guided First-Run Setup (Inside the App!)
On first launch, BusyBridge opens the **4-Step Setup Start Screen** — no manual recompiling required:
1. **Connect Supabase Cloud** *(paste URL, Anon Key & AES-256 Seed — or click **Copy Setup SQL** right inside the screen)*
2. **Create / Sign In Your User ID & Password** *(authorized by Supabase Auth & remembered per device)*
3. **Sync Data from BUSY (Windows) / Pull Cloud (Android & iOS)** *(copy a 1-paste `BB-PAIR-1:...` pairing code to link your phones in 10 seconds!)*
4. **Launch BusyBridge ERP** — read the full walkthrough in [**Cloud, Auth & iOS/Android Setup Guide**](docs/CLOUD_AND_MOBILE_SETUP_GUIDE.md).

<details>
<summary><strong>Optional: Build-Time --dart-define & Custom Company PDFs</strong></summary>

1. Alternatively, run the SQL migrations in [`supabase/migrations/`](supabase/migrations/) inside your Supabase SQL Editor (starting with [`20261001000000_initial_schema.sql`](supabase/migrations/20261001000000_initial_schema.sql) and ending with [`20261220000000_user_auth_rls_and_setup.sql`](supabase/migrations/20261220000000_user_auth_rls_and_setup.sql)).
2. Or pass build-time defaults via `--dart-define` (see [`.env.example`](.env.example)):
```bash
flutter run -d windows \
  --dart-define=SUPABASE_URL=https://your-project-id.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=your-supabase-anon-key \
  --dart-define=LEDGER_CRYPTO_SEED=your-strong-aes256-seed
```
3. Update default company placeholders (business name, address, GSTIN, bank details, UPI ID) inside [`lib/services/party_bill_pdf_service.dart`](lib/services/party_bill_pdf_service.dart) before building production binaries.

</details>

---

## 🧪 Automated Test Suite

**185 automated unit, parity, cryptography, PDF, label-sheet, onboarding, and SQL safety tests** run on every Pull Request and push to `main`:

```bash
dart analyze lib test
flutter test
```

<details>
<summary><strong>What the 185-test suite verifies</strong></summary>

- **Ledger Parity (`party_ledger_service_test.dart`, `party_closing_balance_parity_test.dart`, `party_ledger_mobile_loading_test.dart`)**: Exact opening/closing balance parity across multi-year FY merges and chunked cloud sync.
- **Zero-Write SQL Guard (`busy_sql_sync_test.dart`)**: Enforces strict read-only `SELECT` + `WITH (NOLOCK)` query patterns.
- **Client-Side Vault (`app_crypto_service_test.dart`, `auth_security_test.dart`)**: Verifies AES-256-CBC random-IV round-trips, corruption detection, and 5,000-round salted PIN hashing.
- **Universal Sheets, Slot Skipping & Privacy (`label_sheet_presets_test.dart`, `purchase_invoice_to_labels_test.dart`, `unit_conversion_test.dart`, `packaging_stock_service_test.dart`)**: Validates A4/Letter/Thermal/POS geometry, adaptive visual slot skipping, saved printer/sheet defaults, purchase-price privacy, and `MTR`/`FEET`/`KG`/`GRAMS` conversions.
- **AI OCR & Procurement (`ai_phase3_and_phase4_test.dart`, `catalog_intelligence_test.dart`, `procurement_multi_supplier_test.dart`)**: Brand/material mismatch protection, WhatsApp/PDF RFQ generation, and warehouse Q&A intents.

</details>

---

## 📂 Project Layout

```text
busy_bridge_erp/
├── .github/workflows/          # CI checks + Windows, Android & iOS release builds
├── android/ & ios/             # Mobile platform runners (com.busybridge.erp)
├── assets/images/              # Neutral app icon & emblem assets
├── docs/                       # Deep-dive SQL, LAN, Ledger & launch guides
├── lib/
│   ├── main.dart               # App bootstrap, desktop window & system tray
│   ├── models/                 # Immutable ERP models (Items, Ledger, Bills, AI)
│   ├── screens/                # Responsive Desktop / Tablet / Mobile screens
│   ├── services/               # SQL Bridge, AES-256 Crypto, PDF, Sync & AI
│   ├── utils/                  # Breakpoints, unit conversions & token search
│   └── widgets/                # Reusable glassmorphic UI & label components
├── supabase/migrations/        # Complete PostgreSQL schema & migrations
├── test/                       # 185 automated unit, parity, crypto, PDF & SQL tests
└── windows/                    # Windows runner & Inno Setup installer script
```

---

## 📦 Automated Builds

Push a tag (`v*`) or run workflows manually via GitHub Actions to generate installers:

| Platform | Artifact | Workflow |
| :--- | :--- | :--- |
| **Windows** | `BusyBridge_ERP_Setup.exe` + Portable `.zip` | [`.github/workflows/build_windows.yml`](.github/workflows/build_windows.yml) |
| **Android** | `app-release.apk` | [`.github/workflows/build_android.yml`](.github/workflows/build_android.yml) |
| **iOS** | Unsigned `Runner.ipa` | [`.github/workflows/build_ios.yml`](.github/workflows/build_ios.yml) |

<details>
<summary><strong>📱 How to Install on iOS (Unsigned / Unverified App)</strong></summary>

Because BusyBridge ERP is not signed for the Apple App Store, `Runner.ipa` must be sideloaded with your Apple ID and trusted once on the device:

1. **Sideload `Runner.ipa`**: Download `Runner.ipa` from [Releases](https://github.com/shubDani/busy_bridge_erp/releases) and install it to your iPhone/iPad using **Sideloadly** or **AltStore** (Windows/macOS) with your Apple ID — or run directly from macOS using Xcode (`ios/Runner.xcworkspace`).
2. **Trust the Developer Certificate**: Go to **Settings → General → VPN & Device Management** → tap your Apple ID under **Developer App** → **Trust**.
3. **Enable Developer Mode (iOS 16+)**: Go to **Settings → Privacy & Security → Developer Mode** → turn **On** (if prompted, restart once).
4. **7-Day Refresh (Free Apple IDs)**: Apps signed with a free Apple ID expire every 7 days (AltStore/SideStore refreshes automatically over Wi-Fi); paid Apple Developer accounts last 1 year.

</details>

---

## 📖 Deep-Dive Documentation

- [**Cloud, User Auth & iOS/Android Mobile Setup Guide**](docs/CLOUD_AND_MOBILE_SETUP_GUIDE.md)
- [**BUSY SQL Real-Time Sync Architecture**](docs/BUSY_SQL_REALTIME_SYNC.md)
- [**Party Ledger & Financial Accounts Guide**](docs/PARTY_LEDGER_ACCOUNTS_GUIDE.md)
- [**Multi-PC LAN & Auto-Start Setup**](docs/MULTI_PC_LAN_SETUP.md)
- [**Security Policy**](SECURITY.md) • [**Launch & Community Kit**](docs/LAUNCH_POSTS.md)

---

## 🤝 Ownership, Contributions & License

- **Exclusive Ownership**: All source code and assets in this repository are **owned solely by `@shubDani`** (`Copyright (c) 2026 shubDani. All Rights Reserved.`).
- **Permitted Use**: Free to download, compile, and run for **your own personal or internal business use**. Commercial resale or redistribution without permission is prohibited — see [LICENSE](LICENSE).
- **Proposing Changes (Branch + PR Only)**: Users may suggest additions, fixes, or removals via a separate branch / fork Pull Request. All Pull Requests require automated CI checks (`verify`) and explicit **owner review & approval** before being merged into `main` (enforced via [`CODEOWNERS`](.github/CODEOWNERS) and [CONTRIBUTING.md](CONTRIBUTING.md)).

<p align="center">
  <strong>⭐ If BusyBridge ERP saves you hours or inspires your architecture, star the repo and share it!</strong>
</p>
