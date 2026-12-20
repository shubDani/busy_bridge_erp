# Complete Step-by-Step Guide: Connect Supabase, User ID Auth, BUSY Sync & iOS/Android Mobile Online

Follow these 4 steps to set up your own private cloud, create your personal authorized User ID, sync from BUSY Accounting, and make data live on Android & iOS.

---

## Step 1 — Create & Connect Your Own Free Supabase Cloud

1. Open [https://supabase.com](https://supabase.com), create a free account, and click **New Project** *(choose the nearest region, e.g., Mumbai `ap-south-1`)*.
2. Once the project is ready, open **Project Settings → API** and copy:
   - **Project URL** (`https://xxxxxxxx.supabase.co`)
   - **`anon` `public` Key** (`eyJ...`)
3. Open **SQL Editor → New Query** in Supabase:
   - Copy the setup SQL directly from **Step 1 ("Copy Setup SQL")** inside BusyBridge ERP (or run the migrations in [`supabase/migrations/`](../supabase/migrations/) in order, ending with [`20261220000000_user_auth_rls_and_setup.sql`](../supabase/migrations/20261220000000_user_auth_rls_and_setup.sql)).
   - Click **Run**. This creates `items`, `inventory_logs`, `owner_id`, Realtime WebSocket sync, and Row-Level Security (`auth.uid()` isolation).
4. Open **Authentication → Providers → Email**:
   - Turn **OFF "Confirm email"** for instant login *(or leave ON and click the confirmation email sent when you sign up in Step 2)*.
5. On BusyBridge ERP's Start Screen (**Step 1**):
   - Paste your **Supabase Project URL**, **Anon Key**, and generate/enter your **AES-256 Vault Encryption Passphrase**.
   - Click **Save & Connect Supabase**.

---

## Step 2 — Create Your User ID & Password (Authorized by Supabase)

- On **Step 2**, choose **Create New ID (Sign Up)**, enter your **Device/Business Name**, **Email (User ID)**, and **Password**, then click **Create User ID & Authorize**.
- Supabase creates and authorizes your account; BusyBridge ERP remembers your User ID on this device automatically for all future launches.
- Each person/business creates their own User ID and connects their own Supabase project — data never mixes between users.

---

## Step 3 — Sync Data from BUSY Accounting (Windows PC)

1. BusyBridge auto-detects `C:\BusyWin\SYSTEM\Server.Txt` if BUSY SQL Server is installed on your LAN/PC.
2. Verify Server / Instance & SQL Password, then click **Sync Data from BUSY Now**.
3. Your catalog and multi-year party ledgers are pulled via strict read-only `WITH (NOLOCK)` SQL queries, compressed, AES-256 encrypted locally, and synced to your Supabase account.

---

## Step 4 — Make Your Data Online on Android & iOS Phones

1. In BusyBridge on your **Windows Counter PC** (Step 3, Step 4, or Settings), click **Copy Mobile Pairing Code** (`BB-PAIR-1:...`).
2. Install BusyBridge ERP on your phone:
   - **Android**: Install `app-release.apk` from Releases.
   - **iOS**: Sideload `Runner.ipa` via **Sideloadly** or **AltStore**, trust your Apple ID in **Settings → General → VPN & Device Management**, and enable **Developer Mode** (iOS 16+).
3. Open BusyBridge on your phone:
   - **Step 1**: Expand **Paste Mobile Pairing Code**, paste `BB-PAIR-1:...`, tap **Import**, and click **Save & Connect Supabase**.
   - **Step 2**: Switch to **Sign In (Existing ID)** and sign in with the **same Email User ID & Password** from Step 2 on your PC.
   - **Step 3**: Tap **Pull Data from Cloud** — all items, stock counts, and AES-256 encrypted party ledgers load immediately and stay live via Supabase Realtime!
