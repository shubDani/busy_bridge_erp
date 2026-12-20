# Multi-PC LAN Setup & Windows Auto-Start Guide

## 📌 Architecture Overview

BusyBridge ERP is engineered to run seamlessly across multiple computers simultaneously:

1. **PC 1 (Host Server PC)**: Hosts the primary Microsoft SQL Server instance (`SERVER\SQL2017`) and active BUSY company database (`BusyComp0001_db1`).
2. **PC 2 (Workstation / Billing LAN PC)**: Connects to BUSY over the local area network (LAN) and runs BusyBridge ERP locally.
3. **Mobile Devices (iPhones / Android)**: Scan barcodes and view live catalog data via Supabase Cloud Realtime.

---

## 🔄 Multi-PC Concurrency & Safe Deduplication

A critical concern in multi-PC environments is: **What happens if both PCs keep the software open and sync simultaneously?**

```
┌────────────────────────────────┐         ┌────────────────────────────────┐
│   PC 1: BUSY SQL Host (Server) │         │    PC 2: Workstation LAN PC    │
│  - Runs BUSY 21                │         │  - Runs BUSY 21 (Client Node)  │
│  - Auto-starts on Windows Boot │         │  - Auto-starts on Windows Boot │
│  - Background Sync (60s timer) │         │  - Background Sync (60s timer) │
└───────────────┬────────────────┘         └───────────────┬────────────────┘
                │                                          │
                │        Reads SQL with WITH (NOLOCK)      │
                │   (Zero-lock, 64ms query, 0 billing lag) │
                ▼                                          ▼
   ┌─────────────────────────────────────────────────────────────┐
   │            Live BUSY SQL Server (SERVER\SQL2017)            │
   │  Database: BusyComp0001_db1 (Challans, Bills, Pur, Ret)     │
   └──────────────────────────────┬──────────────────────────────┘
                                  │
                                  ▼
   ┌─────────────────────────────────────────────────────────────┐
   │                    Supabase Cloud Database                  │
   │  - Idempotent deduplication (unique logId per voucher/item) │
   │  - Zero duplicate deductions if both PCs sync simultaneously │
   │  - Real-time instant sync to Mobile App & Web Dashboard     │
   └─────────────────────────────────────────────────────────────┘
```

### Deterministic Deduplication Guarantee:
1. **Unique Voucher-Item Log IDs**: Every transaction log uses the deterministic ID:
   ```
   logId = 'busy_${vchCode}_${busyItemCode}'
   ```
2. **Deterministic Item IDs**: Every item uses:
   ```
   id = 'busy_${busyCode}'
   ```
3. **Idempotency Guard**:
   - If PC 1 scans a voucher at 10:00:05 and posts it to Supabase, PC 2 scanning at 10:00:20 sees `currentLogs.any((l) => l.id == logId)`.
   - PC 2 **immediately skips** the transaction without creating a duplicate log or double-decrementing stock.
4. **Supabase Realtime Broadcast**:
   - As soon as either PC syncs a new voucher or price update, Supabase WebSockets push the updated item to all other running instances (<300ms latency).

---

## 🚀 Windows Auto-Start on PC Boot

The software includes built-in support for starting automatically on Windows boot so that background synchronization begins immediately without manual intervention.

### How It Works:
- Uses [`WindowsStartupService`](../lib/services/windows_startup_service.dart).
- Writes an entry to:
  ```
  HKCU\Software\Microsoft\Windows\CurrentVersion\Run
  ```
  - **Key**: `BusyBridgeERP`
  - **Value**: `"C:\Path\To\busy_bridge_erp.exe" --background`
- **Standard User Privileges**: Does not require Administrator elevation because it runs under `HKEY_CURRENT_USER`.

### How to Toggle Auto-Start:
1. Open **BusyBridge ERP**.
2. Click **BUSY SQL Live Sync Bridge** from the sidebar or Dashboard.
3. Toggle the **Auto-Start with Windows (Desktop)** switch to **ON**.
4. The status pill will display:
   ```
   Active in Windows Registry - Starts on PC boot automatically
   ```

---

## ⏱️ Background Live Sync Configuration

In the **BUSY SQL Live Sync Bridge** dialog:

1. **Background Auto-Sync Switch**:
   - Toggle **ON** to enable silent periodic background sync.
2. **Sync Interval Selector**:
   - `30s`: High-frequency billing counter mode.
   - `60s (Recommended)`: Balanced warehouse standard.
   - `2m` / `5m`: Lower frequency mode.
3. **Auto-Detect from Local BUSY Button**:
   - Click to automatically inspect `C:\BusyWin\SYSTEM\Server.Txt` and pre-fill server credentials:
     - **Server**: `SERVER\SQL2017`
     - **Database**: `BusyComp0001_db1`
     - **Authentication**: SQL Server Auth (`SA` / `<your-sql-password>`)

---

## 🛠️ Troubleshooting & Verification

### Test Connection Over LAN:
In the sync dialog, click **Test Connection**:
- Expected result:
  ```
  Connected to BusyComp0001_db1 on SERVER\SQL2017! Found 11,953 items in Master1.
  ```

### Manual Registry Verification (PowerShell):
To check the Windows startup registry entry from PowerShell:
```powershell
reg query "HKCU\Software\Microsoft\Windows\CurrentVersion\Run" /v "BusyBridgeERP"
```

