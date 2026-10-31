#!/usr/bin/env python3
"""
Check updated_at timestamps in Supabase to compare with app's lastSync
"""

import os
from datetime import datetime
from dotenv import load_dotenv
from supabase import create_client, Client

load_dotenv()

SUPABASE_URL = os.getenv('SUPABASE_URL')
SUPABASE_ANON_KEY = os.getenv('SUPABASE_ANON_KEY')

supabase: Client = create_client(SUPABASE_URL, SUPABASE_ANON_KEY)

USER_ID = "00b68120-2427-41bd-b4a4-ede7ef414cad"
APP_LAST_SYNC = "2026-02-11 23:56:09.340"

print(f"🔍 Checking updated_at timestamps\n")
print(f"App lastSync: {APP_LAST_SYNC}")
print(f"ISO format: {datetime.strptime(APP_LAST_SYNC, '%Y-%m-%d %H:%M:%S.%f').isoformat()}\n")

# Check categories
try:
    cats = supabase.table('categories').select('id, name, created_at, updated_at').eq('user_id', USER_ID).limit(5).execute()
    
    if cats.data:
        print(f"📋 Sample categories (first 5):\n")
        for cat in cats.data:
            name = cat.get('name', 'N/A')
            created = cat.get('created_at', 'N/A')
            updated = cat.get('updated_at', 'N/A')
            print(f"   {name}")
            print(f"      created_at:  {created}")
            print(f"      updated_at:  {updated}")
            
            # Compare with app lastSync
            if updated:
                updated_dt = datetime.fromisoformat(updated.replace('Z', '+00:00'))
                last_sync_dt = datetime.strptime(APP_LAST_SYNC, '%Y-%m-%d %H:%M:%S.%f')
                
                if updated_dt >= last_sync_dt:
                    print(f"      ✅ Would be synced (updated_at >= lastSync)")
                else:
                    print(f"      ❌ SKIPPED (updated_at < lastSync)")
            print()
except Exception as e:
    print(f"❌ Error: {e}")

# Check accounts
try:
    accs = supabase.table('accounts').select('id, name, created_at, updated_at').eq('user_id', USER_ID).execute()
    
    if accs.data:
        print(f"📋 Accounts:\n")
        for acc in accs.data:
            name = acc.get('name', 'N/A')
            created = acc.get('created_at', 'N/A')
            updated = acc.get('updated_at', 'N/A')
            print(f"   {name}")
            print(f"      created_at:  {created}")
            print(f"      updated_at:  {updated}")
            
            if updated:
                updated_dt = datetime.fromisoformat(updated.replace('Z', '+00:00'))
                last_sync_dt = datetime.strptime(APP_LAST_SYNC, '%Y-%m-%d %H:%M:%S.%f')
                
                if updated_dt >= last_sync_dt:
                    print(f"      ✅ Would be synced (updated_at >= lastSync)")
                else:
                    print(f"      ❌ SKIPPED (updated_at < lastSync)")
            print()
except Exception as e:
    print(f"❌ Error: {e}")

print("\n" + "=" * 60)
print("💡 DIAGNOSIS:")
print("=" * 60)
print("Jika semua data menunjukkan '❌ SKIPPED', berarti:")
print("1. Data di-upload ke Supabase SEBELUM lastSync timestamp")
print("2. Query gte('updated_at', lastSync) tidak mengembalikan data lama")
print("3. Solusi: Reset lastSync ke 0 untuk full sync sekali")
print("=" * 60)
