#!/usr/bin/env python3
"""
Script untuk populate test data ke Supabase
Pastikan sudah install: pip install supabase python-dotenv
"""

import os
import uuid
from datetime import datetime, timedelta
from dotenv import load_dotenv
from supabase import create_client, Client

# Load .env file
load_dotenv()

SUPABASE_URL = os.getenv('SUPABASE_URL')
SUPABASE_ANON_KEY = os.getenv('SUPABASE_ANON_KEY')

if not SUPABASE_URL or not SUPABASE_ANON_KEY:
    print("❌ Error: SUPABASE_URL dan SUPABASE_ANON_KEY harus diset di file .env")
    exit(1)

# Initialize Supabase client
supabase: Client = create_client(SUPABASE_URL, SUPABASE_ANON_KEY)

print("🔗 Connected to Supabase")
print(f"   URL: {SUPABASE_URL}\n")

# Target user ID
USER_ID = "00b68120-2427-41bd-b4a4-ede7ef414cad"
USER_EMAIL = "triankaputama@gmail.com"

print(f"👤 Populating data for user:")
print(f"   ID: {USER_ID}")
print(f"   Email: {USER_EMAIL}\n")

# Confirm
confirm = input("Lanjutkan? (y/n): ")
if confirm.lower() != 'y':
    print("❌ Cancelled")
    exit(0)

now = datetime.now()

# 1. Insert accounts
print("\n📊 Inserting accounts...")
account_kas_id = str(uuid.uuid4())
account_bca_id = str(uuid.uuid4())

accounts = [
    {
        'id': account_kas_id,
        'name': 'Kas',
        'balance': 1000000,
        'type': 'cash',
        'user_id': USER_ID,
        'created_at': now.isoformat(),
        'updated_at': now.isoformat(),
    },
    {
        'id': account_bca_id,
        'name': 'BCA',
        'balance': 5000000,
        'type': 'bank',
        'user_id': USER_ID,
        'created_at': now.isoformat(),
        'updated_at': now.isoformat(),
    },
]

try:
    supabase.table('accounts').upsert(accounts).execute()
    print(f"   ✅ Inserted {len(accounts)} accounts")
except Exception as e:
    print(f"   ❌ Error: {e}")

# 2. Insert categories
print("\n📊 Inserting categories...")
categories_data = [
    {'name': 'Gaji', 'type': 'income'},
    {'name': 'Bonus', 'type': 'income'},
    {'name': 'Makanan', 'type': 'expense'},
    {'name': 'Transport', 'type': 'expense'},
    {'name': 'Belanja', 'type': 'expense'},
    {'name': 'Listrik', 'type': 'expense'},
    {'name': 'Internet', 'type': 'expense'},
    {'name': 'Hiburan', 'type': 'expense'},
    {'name': 'Kesehatan', 'type': 'expense'},
    {'name': 'Pendidikan', 'type': 'expense'},
]

categories = [
    {
        'id': str(uuid.uuid4()),
        'name': cat['name'],
        'type': cat['type'],
        'keywords': '',
        'user_id': USER_ID,
        'created_at': now.isoformat(),
        'updated_at': now.isoformat(),
    }
    for cat in categories_data
]

try:
    supabase.table('categories').upsert(categories).execute()
    print(f"   ✅ Inserted {len(categories)} categories")
except Exception as e:
    print(f"   ❌ Error: {e}")

# 3. Insert goals
print("\n📊 Inserting goals...")
goal_emergency_id = str(uuid.uuid4())
goal_vacation_id = str(uuid.uuid4())

goals = [
    {
        'id': goal_emergency_id,
        'name': 'Dana Darurat',
        'description': 'Dana untuk keperluan darurat',
        'target_amount': 10000000,
        'current_amount': 2000000,
        'target_date': (now + timedelta(days=180)).isoformat(),
        'is_active': True,
        'user_id': USER_ID,
        'created_at': now.isoformat(),
        'updated_at': now.isoformat(),
    },
    {
        'id': goal_vacation_id,
        'name': 'Liburan Bali',
        'description': 'Tabungan untuk liburan keluarga',
        'target_amount': 5000000,
        'current_amount': 1500000,
        'target_date': (now + timedelta(days=90)).isoformat(),
        'is_active': True,
        'user_id': USER_ID,
        'created_at': now.isoformat(),
        'updated_at': now.isoformat(),
    },
]

try:
    supabase.table('goals').upsert(goals).execute()
    print(f"   ✅ Inserted {len(goals)} goals")
except Exception as e:
    print(f"   ❌ Error: {e}")

# 4. Insert transactions
print("\n📊 Inserting transactions...")
transactions_data = [
    {
        'amount': 5000000,
        'category': 'Gaji',
        'description': 'Gaji Februari',
        'is_income': True,
        'type': 'income',
        'account_id': account_bca_id,
        'days_ago': 5,
    },
    {
        'amount': 150000,
        'category': 'Makanan',
        'description': 'Makan siang di restoran',
        'is_income': False,
        'type': 'expense',
        'account_id': account_kas_id,
        'days_ago': 3,
    },
    {
        'amount': 50000,
        'category': 'Transport',
        'description': 'Isi bensin',
        'is_income': False,
        'type': 'expense',
        'account_id': account_kas_id,
        'days_ago': 2,
    },
    {
        'amount': 500000,
        'category': 'Belanja',
        'description': 'Belanja bulanan',
        'is_income': False,
        'type': 'expense',
        'account_id': account_bca_id,
        'days_ago': 1,
    },
    {
        'amount': 200000,
        'category': 'Listrik',
        'description': 'Bayar listrik',
        'is_income': False,
        'type': 'expense',
        'account_id': account_bca_id,
        'days_ago': 0,
    },
]

transactions = [
    {
        'id': str(uuid.uuid4()),
        'amount': tx['amount'],
        'category': tx['category'],
        'description': tx['description'],
        'is_income': tx['is_income'],
        'type': tx['type'],
        'scope': 'personal',
        'account_id': tx['account_id'],
        'user_id': USER_ID,
        'date': (now - timedelta(days=tx['days_ago'])).isoformat(),
        'created_at': (now - timedelta(days=tx['days_ago'])).isoformat(),
        'updated_at': (now - timedelta(days=tx['days_ago'])).isoformat(),
    }
    for tx in transactions_data
]

try:
    supabase.table('transactions').upsert(transactions).execute()
    print(f"   ✅ Inserted {len(transactions)} transactions")
except Exception as e:
    print(f"   ❌ Error: {e}")

print("\n" + "=" * 60)
print("✅ Test data berhasil dibuat!")
print("=" * 60)
print(f"\n📊 Summary:")
print(f"   ✅ {len(accounts)} Accounts")
print(f"   ✅ {len(categories)} Categories")
print(f"   ✅ {len(goals)} Goals")
print(f"   ✅ {len(transactions)} Transactions")
print(f"\nSekarang coba sync di aplikasi untuk download data ke local.")
