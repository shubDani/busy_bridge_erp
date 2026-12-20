# Real-Time BUSY SQL Server Bridge & Multi-PC Synchronization

## 📌 Overview

The **BUSY SQL Server Bridge** in **BusyBridge ERP** provides seamless, non-intrusive, read-only live synchronization between **BUSY 21 Accounting Software** (running on Microsoft SQL Server 2017) and **BusyBridge ERP**.

It enables real-time synchronization of:
- **New Inventory Items / SKUs** created in BUSY Master1.
- **Item Master Updates** (MRP, sale price, landed purchase price including freight/transport, alias, group, unit, and an HSN-named field when available in the BUSY `Master1` schema).
- **Delivery Challans / Material Issues to Parties** (`VchType = 9`).
- **Sales Invoices / Bills** (`VchType = 11` & `1`).
- **Purchase Inward Bills** (`VchType = 2`).
- **Sales Returns / Credit Notes** (`VchType = 3`).
- **Purchase Returns / Debit Notes** (`VchType = 10` & `4`).
- **Stock Journals** (`VchType = 8`, using the signed `Tran2.D1` quantity).
- **Multi-day Challan-to-Bill Conversion Tracking** with **Zero Double-Deduction Guarantee**.

## 🖥️ Windows Sync Controls & Activity

- Closing the Windows window asks whether to hide the app in the notification area, quit, or cancel. The tray icon opens the app on click and provides **Open** and **Quit** actions. Hiding keeps configured periodic sync running; **Quit** stops the process.
- **Sync All from BUSY** asks for confirmation before reading the full item catalog and voucher history. It merges BUSY-linked data into the app, keeps app-only items, and does not write to BUSY.
- **Wipe Data** deletes inventory items, stock history, duplicate-dismissal/reconciliation state, and recent BUSY sync activity from local storage and Supabase. After a successful wipe, the app asks whether to import the full current BUSY catalog and voucher history as a fresh baseline. Choosing **Don't sync** leaves the app empty and disables scheduled BUSY sync so the data is not repopulated in the background. A successful fresh sync restores scheduled sync if it had been enabled before the wipe.
- BUSY sync progress shows local-save and cloud-upload phases with processed record counts. Cloud uploads are sent in batches of 500 with a 30-second timeout per batch, and failed batches are reported instead of appearing successful. A running sync can be stopped from the sync dialog or from the wipe confirmation; stopping takes effect between batches. A stopped sync can have already-saved batches, so rerun sync to complete it; a wipe continues by clearing them.
- Scheduled BUSY sync applies individual stock-moving voucher changes while keeping app-only edits and movements intact. A confirmed full BUSY sync also reconciles each BUSY-linked item's quantity against BUSY's read-only calculated on-hand balance and records any correction in the item audit trail; app-only stock adjustments are added on top of the BUSY balance.
- Item purchase prices can be edited directly from the purchase-price badge or from the item editor. BUSY master sync refreshes changed pricing and supported item metadata on each sync. HSN is detected by column name so schema variants without an HSN field remain compatible.
- Cloud item uploads retry without an optional item-metadata field when an older Supabase `items` schema does not expose it; required item identity, name, stock, and HSN fields are never omitted, and other cloud errors still fail visibly. The HSN value is sent in the canonical `hsn_code` column. Apply `supabase/migrations/20261017112000_add_items_hsn_code.sql` in the Supabase SQL editor to create that column; otherwise item uploads will report the missing required HSN column. Other missing optional fields are logged for schema repair.
- Stock-history uploads require the `inventory_logs.affects_stock` column and preserve unit, party, voucher, and challan-reference metadata. Apply `supabase/migrations/20261017113000_add_inventory_log_metadata.sql` in the Supabase SQL editor to add these fields; the app reports cloud errors rather than omitting stock-affecting state.
- Voucher history displays the associated buyer/supplier party name when BUSY provides it.
- Reorder intelligence uses BUSY challan, stock-deducting invoice, and sales-return history from 1 April 2022 onward. It blends recent dispatches with the item's long-term average and, when at least two prior seasons exist, comparable calendar-month demand. Converted invoices that do not affect stock, purchases, non-sales adjustments, and entries before the start date are excluded from historical demand. These records influence forecasts only and are never replayed as current stock movements by the forecasting calculation.
- Cloud audit-log history is fetched in pages instead of being truncated to the most recent 1,000 rows, so older BUSY sales history is available to reorder analysis on other signed-in devices too.
- The first full import loads the BUSY catalog and voucher history into the app ledger. Subsequent syncs reconcile voucher lines against existing BUSY ledger entries, correcting changed quantities without resetting app stock or duplicating unchanged movements.
- This BUSY database leaves `CreationTime` and `ModificationTime` at their 1900 sentinel. After the first voucher-code watermark is saved, sync scans supported voucher history to detect edits to old vouchers as well as new/backdated entries; only changed ledger entries are applied. Repeated item lines in a voucher are aggregated before stock is applied.
- The BUSY activity tab is pinned to the bottom across screen sizes and shows fetched or changed item and voucher details from the last two hours. The activity history is stored locally and expired entries are removed.
- Item audit history entries can be deleted after confirmation. Stock-affecting entries reverse their quantity from current stock and adjust later running balances; deleted BUSY entries keep a hidden cloud-synced marker so later syncs do not re-import them.
- Scheduled background sync remains silent so it can run unattended. The manual full sync requires an explicit Yes/No confirmation.

---

## ⚡ Live LAN Server Configuration

The system is configured and live-benchmarked on the local network:

| Setting | Value | Notes |
| :--- | :--- | :--- |
| **SQL Server Instance** | `SERVER\SQL2017` | Hosted on the main BUSY server machine |
| **Active Database** | `BusyComp0001_db1` | Financial Year database for your BUSY company |
| **Authentication** | SQL Server Authentication | `User Id=SA;Password=<your-sql-password>` |
| **Local Config Discovery** | `C:\BusyWin\SYSTEM\Server.Txt` | Auto-detects server name, user, password, and database |
| **Query Protocol** | PowerShell ADO.NET `System.Data.SqlClient` | Zero driver installation required on Windows |
| **Query Execution Time** | **<64 ms** | Sub-second zero-lock execution |

---

## 🛡️ Strict 100% Read-Only Safety Guarantee

BusyBridge ERP enforces a strict **Read-Only Contract** with BUSY SQL Server:
- **Zero Write Mutations**: The application **never** sends `INSERT`, `UPDATE`, `DELETE`, `DROP`, `ALTER`, `TRUNCATE`, or `EXEC` commands to the BUSY database.
- **Zero Counter Billing Impact (`WITH (NOLOCK)`)**: All queries use `WITH (NOLOCK)` (dirty read isolation). Counter operators creating sales bills and delivery challans in BUSY experience **zero table locks, zero freezes, and zero latency**.
- **Automated Verification (Rule 11)**: Every automated build verifies that all generated SQL strings start with `SELECT` and contain zero mutation commands.

---

## 📐 BUSY 21 Database Schema Mapping

### 1. Master Items (`Master1` where `MasterType = 6`)

| BUSY Column | Data Type | BusyBridge Mapping | Description |
| :--- | :--- | :--- | :--- |
| `Code` | `int` | `busy_code` / `id` | Unique internal BUSY item ID |
| `Name` | `nvarchar` | `item_name` | Full descriptive item name |
| `Alias` | `nvarchar` | `alias` | Part number / brand abbreviation |
| `ParentGrp` | `int` | `parent_group` | Foreign key to `Master1.Code` for parent category |
| `CM1` | `int` | `unit` | Foreign key to `Master1.Code` for UOM (`PCS`, `MTR`, etc.) |
| `D1` | `float` | `opening_stock` | Opening balance units |
| `D2` | `float` | `mrp` | Maximum Retail Price |
| `D3` | `float` | `salePrice` | Selling price |
| `D4` | `float` | `purchasePrice` | Landed purchase cost (Bill Rate + Transport) |
| `ModificationTime` | `datetime` | Reconciliation hint | May remain at the 1900 sentinel; voucher history is reconciled by code and ledger content |
| `CreationTime` | `datetime` | Incremental Filter | Timestamp of item creation |

### 2. Voucher Headers (`Tran1`)

| BUSY Column | Data Type | BusyBridge Mapping | Description |
| :--- | :--- | :--- | :--- |
| `VchCode` | `int` | `vch_code` | Unique voucher internal ID |
| `VchType` | `smallint` | `vch_type` | `11` = Sale Invoice, `9` = Challan, `2` = Purchase, `3` = Sales Return, `10` = Purchase Return |
| `VchNo` | `nvarchar` | `vch_no` | Formatted voucher number (trimmed) |
| `Date` | `datetime` | `vch_date` | Voucher posting date |
| `MasterCode1` | `int` | `party_name` | Foreign key to `Master1.Code` (Customer or Vendor name) |
| `ModificationTime` | `datetime` | Reconciliation hint | May remain at the 1900 sentinel on the configured BUSY database |

### 3. Voucher Items (`Tran2`)

| BUSY Column | Data Type | BusyBridge Mapping | Description |
| :--- | :--- | :--- | :--- |
| `VchCode` | `int` | `vch_code` | Foreign key to `Tran1.VchCode` |
| `MasterCode1` | `int` | `busy_item_code` | Foreign key to `Master1.Code` (`MasterType = 6`) |
| `D1` | `float` | `qty` | Transaction quantity (Signed: negative for outward, positive for inward) |
| `D2` | `float` | `rate` | Transaction rate / unit price |
| `D3` | `float` | `amount` | Line item total value |

### 4. Reference Tracking (`Tran3`)

When a Sales Invoice (`VchType = 11`) is converted from one or more Delivery Challans (`VchType = 9`), BUSY records adjusted reference rows in `Tran3`:
- `Method = 2` (Adjusted reference)
- `No` = Referenced Challan number (e.g. `2026-27/214`)
- `MasterCode1` = Item Code

The bridge automatically performs a subquery on `Tran3` to extract the referenced challan number, preventing duplicate stock deductions.

---

## 🧠 Business Logic & Deduction Rules

```mermaid
flowchart TD
    Vch["Incoming BUSY Voucher"] --> Type{"Voucher Type?"}
    
    Type -- "VchType = 9<br/>(Material Issue / Challan)" --> Ch["Deduct Stock Immediately (-)"]
    Ch --> LogCh["Log: Challan #VchNo to PartyName<br/>affectsStock = true"]
    
    Type -- "VchType = 11 or 1<br/>(Sales Invoice / Bill)" --> Chk{"Billed from prior Challan(s)?<br/>(via Tran3 or Narration)"}
    Chk -- Yes --> NoDed["GUARD: Stock already deducted on Challan"]
    NoDed --> LogInvNoDed["Log: Invoice #VchNo to PartyName (Billed from Challan #No)<br/>change = 0.0, affectsStock = false"]
    Chk -- No (Direct Sale) --> DedInv["Deduct Stock (-)"]
    DedInv --> LogInvDed["Log: Invoice #VchNo to PartyName (Direct Sale)<br/>change = -qty, affectsStock = true"]
    
    Type -- "VchType = 2<br/>(Purchase Bill)" --> Pur["Add Stock (+)<br/>Capture Supplier Memory (Name, Rate, Date, Bill No)"]
    Pur --> LogPur["Log: Purchase #VchNo from PartyName<br/>affectsStock = true"]
    
    Type -- "VchType = 3<br/>(Sales Return)" --> SR["Add Stock Inward (+)"]
    SR --> LogSR["Log: Sales Return #VchNo from PartyName"]
    
    Type -- "VchType = 10 or 4<br/>(Purchase Return)" --> PR["Deduct Stock Outward (-)"]
    Type -- "VchType = 8<br/>(Stock Journal)" --> SJ["Apply signed Tran2.D1 stock movement"]
    PR --> LogPR["Log: Purchase Return #VchNo to PartyName"]
```

---

## 🧪 Automated Test Coverage

The named business rules and sync regressions are verified by automated tests in `test/busy_sql_sync_test.dart`:

1. **RULE 1**: Material Issue / Delivery Challan (`VchType = 9`) deducts stock immediately with party name.
2. **RULE 2**: Converted Invoice from Challans **does not deduct stock twice**.
3. **RULE 3**: Standalone Direct Sales Invoice (no prior challan) deducts stock normally.
4. **RULE 4**: Purchase Inward (`VchType = 2`) adds stock and captures Supplier Memory for PO preparation.
5. **RULE 5**: Newly created items in BUSY `Master1` are auto-discovered into the catalog.
6. **RULE 6**: Multiple-day hold challans (e.g. #50, #90, #101) combined into 1 invoice prevent double deduction.
7. **RULE 7**: Sales Return (`VchType = 3`) adds stock inward and records customer party name.
8. **RULE 8**: Purchase Return (`VchType = 4` or `10`) deducts stock outward and records vendor party name.
9. **RULE 9**: New item auto-discovery captures MRP, Sale Price, and Landed Purchase Price (Bill Rate + Transport).
10. **RULE 10**: Daily check detects price updates in BUSY Master1 and skips redundant writes when unchanged.
11. **RULE 11**: Strict Read-Only Guarantee: All queries to BUSY SQL Server are strictly `SELECT` with `WITH (NOLOCK)`.
12. **RULE 12**: Real-world BUSY 21 VchType schema (`11` for Sales Invoices, `10` for Purchase Returns).
13. **RULE 13**: Auto-detection from local `C:\BusyWin\SYSTEM\Server.Txt`.
14. **RULE 14**: Background sync periodic timer controls and Windows auto-start configuration serialization.
15. Stock Journals (`VchType = 8`) apply signed inbound/outbound quantity from `Tran2.D1`.
16. Changed BUSY masters update metadata and prices without replacing app-owned stock; reconciled BUSY transactions preserve app-only adjustments.
