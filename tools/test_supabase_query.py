#!/usr/bin/env python3
"""
Test script untuk query data dari Supabase
Pastikan sudah install: pip install supabase python-dotenv
"""

import os
from datetime import datetime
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

# Target user ID (ganti dengan ID yang ingin di-test)
USER_ID = "00b68120-2427-41bd-b4a4-ede7ef414cad"
USER_EMAIL = "triankaputama@gmail.com"

print(f"👤 Testing for user:")
print(f"   ID: {USER_ID}")
print(f"   Email: {USER_EMAIL}\n")

# Tables to check
tables = [
    'accounts',
    'categories', 
    'goals',
    'transactions',
    'groups',
    'group_members',
    'messages',
    'gold_types',
    'gold_holdings',
    'gold_transactions',
]

print("=" * 60)
print("📊 DATA SUMMARY")
print("=" * 60)

total_rows = 0

for table in tables:
    try:
        # Count all rows
        response = supabase.table(table).select("*", count='exact').execute()
        all_count = response.count if response.count else 0
        
        # Count rows for specific user (if table has user_id)
        user_count = 0
        if table in ['accounts', 'categories', 'goals', 'transactions', 'messages', 'gold_types', 'gold_holdings', 'gold_transactions', 'group_members']:
            user_response = supabase.table(table).select("*", count='exact').eq('user_id', USER_ID).execute()
            user_count = user_response.count if user_response.count else 0
            total_rows += user_count
        
        print(f"\n📋 {table}:")
        print(f"   Total in DB: {all_count} rows")
        if table in ['accounts', 'categories', 'goals', 'transactions', 'messages', 'gold_types', 'gold_holdings', 'gold_transactions', 'group_members']:
            print(f"   For user {USER_ID}: {user_count} rows")
            
    except Exception as e:
        print(f"\n❌ {table}: Error - {e}")

print("\n" + "=" * 60)
print(f"📊 TOTAL DATA FOR USER: {total_rows} rows")
print("=" * 60)

# Detail check for transactions (if any)
print("\n" + "=" * 60)
print("💰 TRANSACTIONS DETAIL")
print("=" * 60)

try:
    tx_response = supabase.table('transactions').select("*").eq('user_id', USER_ID).order('date', desc=True).limit(10).execute()
    
    if tx_response.data and len(tx_response.data) > 0:
        print(f"\n📝 Last {len(tx_response.data)} transactions:\n")
        for tx in tx_response.data:
            amount = tx.get('amount', 0)
            category = tx.get('category', 'N/A')
            description = tx.get('description', '')
            is_income = tx.get('is_income', False)
            date_str = tx.get('date', '')
            
            icon = "💰" if is_income else "💸"
            type_str = "Income" if is_income else "Expense"
            
            # Parse date
            try:
                date_obj = datetime.fromisoformat(date_str.replace('Z', '+00:00'))
                date_display = date_obj.strftime('%Y-%m-%d %H:%M')
            except:
                date_display = date_str
            
            print(f"{icon} [{date_display}] {type_str}")
            print(f"   Amount: Rp {amount:,.0f}")
            print(f"   Category: {category}")
            print(f"   Description: {description}")
            print()
    else:
        print("\n⚠️  No transactions found for this user")
        
except Exception as e:
    print(f"\n❌ Error fetching transactions: {e}")

# Detail check for categories (if any)
print("=" * 60)
print("🏷️  CATEGORIES DETAIL")
print("=" * 60)

try:
    cat_response = supabase.table('categories').select("*").eq('user_id', USER_ID).limit(20).execute()
    
    if cat_response.data and len(cat_response.data) > 0:
        print(f"\n📝 Found {len(cat_response.data)} categories:\n")
        for cat in cat_response.data:
            name = cat.get('name', 'N/A')
            cat_type = cat.get('type', 'N/A')
            print(f"   - {name} ({cat_type})")
    else:
        print("\n⚠️  No categories found for this user")
        
except Exception as e:
    print(f"\n❌ Error fetching categories: {e}")

print("\n" + "=" * 60)
print("✅ Query complete!")
print("=" * 60)
