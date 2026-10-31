# Supabase Testing Tools

Script Python untuk testing dan populate data Supabase.

## Setup

Install dependencies:

```bash
pip install supabase python-dotenv
```

Pastikan file `.env` di root project sudah terisi:

```
SUPABASE_URL=https://your-project.supabase.co
SUPABASE_ANON_KEY=your-anon-key
```

## Scripts

### 1. Query Data (`test_supabase_query.py`)

Test query data dari Supabase untuk user tertentu.

```bash
python tools/test_supabase_query.py
```

Output:
- Summary total data di setiap tabel
- Data untuk user ID specific
- Detail transactions terakhir
- Detail categories

### 2. Populate Test Data (`populate_test_data.py`)

Insert test data ke Supabase (accounts, categories, goals, transactions).

```bash
python tools/populate_test_data.py
```

Data yang dibuat:
- 2 Accounts (Kas, BCA)
- 10 Categories (Gaji, Makanan, Transport, dll)
- 2 Goals (Dana Darurat, Liburan)
- 5 Transactions (termasuk pemasukan Gaji Rp 5jt)

## Edit User ID

Untuk test user berbeda, edit variable `USER_ID` di script:

```python
USER_ID = "your-user-id-here"
```

User ID bisa dicek dari:
1. Flutter app log saat sync
2. Supabase Dashboard → Authentication → Users
3. Run `test_supabase_query.py` untuk list semua users
