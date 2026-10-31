# Testing Realtime Worker & Sender Names

## Issue 1: Sender Names Not Displaying

### Root Cause
- Was querying `auth_users` table (doesn't exist) instead of `users` table
- `getSenderName()` function was being called before it was defined (scope issue)

### Status: FIXED ✅
Changes made:
- Changed `from('auth_users')` → `from('users')` in 2 places
- Moved `getSenderName()` function earlier in code (before it's called)
- Added caching to prevent repeated failed queries
- Fallback to first 8 chars of userId if lookup fails

### Testing
1. Run app on 2 different devices/emulators
2. Send a message from Device A
3. View on Device B - should show sender's email prefix (e.g., "ali", "budi") above message

---

## Issue 2: Edge Function 401 JWT Error

### Root Cause
```
FunctionException(status: 401, details: {code: 401, message: Invalid JWT})
```

This means **SUPABASE_SERVICE_ROLE_KEY environment variable is NOT SET** in Supabase Edge Functions.

### How to Fix: Set Environment Variable in Supabase Dashboard

1. Go to: **Supabase Dashboard** > Your Project
2. Navigate to: **Settings** > **Edge Functions** (or **Functions**)
3. Look for **Environment Variables** section
4. Add new variable:
   - **Name**: `SUPABASE_SERVICE_ROLE_KEY`
   - **Value**: Your service role key (find in **Settings** > **API** > **Service role key**)
5. Save/Deploy

### Verify It Works
Look at logs:
- ❌ **BAD** (SERVICE_ROLE not set):
  ```
  🚀 Edge Function initialized
     SUPABASE_URL: ✓
     SUPABASE_SERVICE_ROLE_KEY: ✗ NOT SET
  ❌ Missing SUPABASE_SERVICE_ROLE_KEY env
  ```

- ✅ **GOOD** (SERVICE_ROLE is set):
  ```
  🚀 Edge Function initialized
     SUPABASE_URL: ✓
     SUPABASE_SERVICE_ROLE_KEY: ✓ SET
  
  📨 [2026-02-14T14:51:00.000Z] Realtime worker invoked
     Method: POST
     ✅ Result: {"success":true,"processed":5}
  ```

---

## Issue 3: Message Positioning (Left/Right)

### Root Cause
Was checking `!msg.isSystem` to determine if message is "mine" - wrong logic!

### Status: FIXED ✅
Changed to:
```dart
final isMe = msg.userId == AuthService.instance.userId;
```

Now correctly shows:
- ✅ **Your messages** → RIGHT side, teal color, no sender name
- ✅ **Others' messages** → LEFT side, white/gray color, with sender name

---

## Complete Testing Checklist

### Step 1: Verify Sender Names Work
```
On Device A:
- Send message: "test message from device A"

On Device B:
- Should see message on LEFT side
- Should see sender name (email prefix) above message
- Should say something like "ali" or "budi"
```

### Step 2: Verify Realtime Worker Timing
Watch console logs during testing:

```
First check (0 sec after app start):
⏳ [2026-02-14T14:51:00.123Z] Invoking realtime worker...
✅ [2026-02-14T14:51:01.456Z] Realtime worker completed successfully

Next checks (every 2 minutes):
⏳ [2026-02-14T14:53:00.789Z] Invoking realtime worker...
✅ [2026-02-14T14:53:01.234Z] Realtime worker completed successfully
```

**Expected behavior:**
- First invocation happens immediately on app startup
- Subsequent invocations every 2 minutes
- Should show "completed successfully" (not 401 error)

### Step 3: Verify Message Delivery
1. Send message on Device A in group chat
2. Check Device B:
   - Message appears on LEFT side (others' messages)
   - Sender name shown above message
   - Timestamp shown below message
3. Send message on Device B
4. Check Device A:
   - Message appears on RIGHT side (own messages)
   - No sender name (it's your message)
   - Timestamp shown below message

---

## Troubleshooting

### Problem: Still Getting "Could not find table 'auth_users'"
**Solution:** 
- Run `flutter clean`
- Run `flutter pub get`
- Hot restart or full recompile

### Problem: Still Getting 401 Error on Worker
**Solution:**
1. Go to Supabase Dashboard
2. Copy your **Service Role Key** from Settings > API
3. Go to Settings > Edge Functions > Environment Variables
4. Add `SUPABASE_SERVICE_ROLE_KEY = <paste-key-here>`
5. Redeploy the function (or just save)
6. Wait 30 seconds and test again

### Problem: Workers Logs Not Showing
**Solution:**
1. Go to Supabase Dashboard
2. Click Functions > realtime-outbox-worker
3. Click the **Logs** tab
4. Trigger the worker from your app
5. Refresh logs - should see the messages printed

### Problem: Sender Name Still Shows "Unknown"
**Solution:**
- Check if `users` table has the sender's ID
- Try querying with `supabase.from('users').select('id, email').limit(5)`
- Make sure RLS policies allow reading the `users` table

---

## Key Files Modified

| File | Change |
|------|--------|
| [lib/screens/chat_screen.dart](lib/screens/chat_screen.dart#L115-L140) | Fixed getSenderName(), moved earlier, added caching |
| [lib/services/db_service.dart](lib/services/db_service.dart#L1527-L1547) | Fixed auth_users → users, added error handling |
| [lib/main.dart](lib/main.dart#L165-L195) | Added detailed logging for worker invocations |
| [supabase/functions/realtime-outbox-worker/index.ts](supabase/functions/realtime-outbox-worker/index.ts) | Added env var validation and detailed logs |

---

## Expected Final Result

**Before fix:**
- ❌ Both messages on RIGHT side
- ❌ No sender names
- ❌ 401 JWT errors in logs
- ❌ Worker not working

**After fix:**
- ✅ Own messages on RIGHT
- ✅ Others' messages on LEFT with sender name
- ✅ Worker running successfully every 2 minutes
- ✅ Sender names populated from `users` table

