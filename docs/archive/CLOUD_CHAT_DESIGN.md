# 💬 Cloud Chat Design (WhatsApp-Style)

## 📋 Requirements

> "Chat seperti WhatsApp: pesan disimpan di cloud sampai user menerima, lalu hapus dari cloud. Hanya data transaksi yang disimpan permanen di local."

## 🎯 Design Goals

1. **Ephemeral Messages:** Pesan chat di-delete dari cloud setelah diterima semua member
2. **Persistent Transactions:** Data transaksi tetap tersimpan (local & cloud)
3. **Realtime Delivery:** User langsung terima pesan saat online
4. **Offline Support:** Pesan di-queue jika user offline, delivered saat online
5. **Storage Efficiency:** Minimal storage di cloud (auto-cleanup)

---

## 🏗️ Architecture Design

### Current vs Proposed

**Current (Persistent Chat):**
```
User A -> Message -> Supabase messages table (permanent)
                  -> Sync to all users' local DB (permanent)
                  -> Displayed in chat UI
```

**Proposed (Ephemeral Chat):**
```
User A -> Message -> Supabase pending_messages (temporary)
                  -> Realtime push to online users
                  -> Mark as delivered per user
                  -> Auto-delete when all users received
                 
         -> If transaction parsed:
                  -> Save to transactions table (permanent)
                  -> Show in transaction history
```

---

## 📊 Database Schema

### 1. New Table: `pending_messages`

```sql
CREATE TABLE pending_messages (
  id TEXT PRIMARY KEY,
  group_id TEXT NOT NULL REFERENCES groups(id) ON DELETE CASCADE,
  sender_id TEXT NOT NULL REFERENCES users(id),
  text TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  expires_at TIMESTAMPTZ NOT NULL,  -- Auto-delete after 7 days
  
  -- Transaction data (if parsed)
  parsed_transaction JSONB,  -- {amount, category, type, ...}
  transaction_saved BOOLEAN DEFAULT FALSE,
  
  CONSTRAINT pending_messages_group_fk FOREIGN KEY (group_id) 
    REFERENCES groups(id) ON DELETE CASCADE
);

-- Index for efficient queries
CREATE INDEX idx_pending_messages_group ON pending_messages(group_id, created_at DESC);
CREATE INDEX idx_pending_messages_expires ON pending_messages(expires_at) WHERE expires_at IS NOT NULL;
```

### 2. New Table: `message_delivery_status`

```sql
CREATE TABLE message_delivery_status (
  id TEXT PRIMARY KEY,
  message_id TEXT NOT NULL REFERENCES pending_messages(id) ON DELETE CASCADE,
  group_id TEXT NOT NULL,
  user_id TEXT NOT NULL REFERENCES users(id),
  delivered_at TIMESTAMPTZ,
  read_at TIMESTAMPTZ,
  
  CONSTRAINT delivery_unique UNIQUE(message_id, user_id)
);

CREATE INDEX idx_delivery_message ON message_delivery_status(message_id);
CREATE INDEX idx_delivery_pending ON message_delivery_status(message_id) 
  WHERE delivered_at IS NULL;
```

### 3. Update `transactions` table (No changes needed)

Transactions tetap disimpan permanen seperti sekarang.

---

## 🔄 Message Flow

### A. Sending Message

```dart
// lib/services/chat_service.dart (NEW)
class ChatService {
  Future<void> sendMessage({
    required String groupId,
    required String text,
    TransactionModel? parsedTransaction,
  }) async {
    final client = Supabase.instance.client;
    final userId = AuthService.instance.userId;
    final messageId = 'msg_${DateTime.now().millisecondsSinceEpoch}_${Random().nextInt(9999)}';
    
    // 1. Get all group members
    final members = await GroupService.instance.getMembers(groupId);
    final memberIds = members.map((m) => m.userId).where((id) => id != userId).toList();
    
    // 2. Insert to pending_messages
    await client.from('pending_messages').insert({
      'id': messageId,
      'group_id': groupId,
      'sender_id': userId,
      'text': text,
      'created_at': DateTime.now().toIso8601String(),
      'expires_at': DateTime.now().add(Duration(days: 7)).toIso8601String(),
      'parsed_transaction': parsedTransaction?.toJson(),
      'transaction_saved': false,
    });
    
    // 3. Create delivery status for each member
    for (final memberId in memberIds) {
      await client.from('message_delivery_status').insert({
        'id': 'del_${messageId}_$memberId',
        'message_id': messageId,
        'group_id': groupId,
        'user_id': memberId,
      });
    }
    
    // 4. Sender marks own message as delivered immediately
    await markMessageDelivered(messageId, userId);
    
    // 5. If transaction parsed, save to transactions table
    if (parsedTransaction != null) {
      await DBService.instance.insertTransaction(parsedTransaction);
      await client.from('pending_messages')
        .update({'transaction_saved': true})
        .eq('id', messageId);
    }
  }
}
```

### B. Receiving Message (Realtime)

```dart
class ChatService {
  RealtimeChannel? _messageChannel;
  
  void subscribeToMessages(String groupId) {
    final userId = AuthService.instance.userId;
    
    _messageChannel = Supabase.instance.client.channel('chat:$groupId');
    
    // Listen for new messages
    _messageChannel!.onPostgresChanges(
      event: PostgresChangeEvent.insert,
      schema: 'public',
      table: 'pending_messages',
      filter: PostgresChangeFilter(
        type: PostgresChangeFilterType.eq,
        column: 'group_id',
        value: groupId,
      ),
      callback: (payload) async {
        final message = payload.newRecord;
        final messageId = message['id'] as String;
        
        // Mark as delivered for current user
        await markMessageDelivered(messageId, userId);
        
        // Update UI
        _onMessageReceived(message);
        
        // Save transaction if exists
        if (message['parsed_transaction'] != null && 
            message['sender_id'] != userId) {
          final tx = TransactionModel.fromJson(message['parsed_transaction']);
          await DBService.instance.insertTransaction(tx);
        }
      },
    );
    
    _messageChannel!.subscribe();
  }
  
  Future<void> markMessageDelivered(String messageId, String userId) async {
    final client = Supabase.instance.client;
    
    // Update delivery status
    await client.from('message_delivery_status')
      .update({
        'delivered_at': DateTime.now().toIso8601String(),
      })
      .eq('message_id', messageId)
      .eq('user_id', userId);
    
    // Check if all users have received
    final pending = await client
      .from('message_delivery_status')
      .select('id')
      .eq('message_id', messageId)
      .is_('delivered_at', null);
    
    // If all delivered, delete message from cloud
    if (pending.isEmpty) {
      await _deleteMessageFromCloud(messageId);
    }
  }
  
  Future<void> _deleteMessageFromCloud(String messageId) async {
    final client = Supabase.instance.client;
    
    // Delete delivery statuses
    await client.from('message_delivery_status')
      .delete()
      .eq('message_id', messageId);
    
    // Delete message
    await client.from('pending_messages')
      .delete()
      .eq('id', messageId);
    
    print('✅ Message $messageId deleted from cloud (all users received)');
  }
}
```

### C. Loading Messages (On App Start)

```dart
class ChatService {
  Future<List<Message>> loadPendingMessages(String groupId) async {
    final client = Supabase.instance.client;
    final userId = AuthService.instance.userId;
    
    // Get all pending messages for this group
    final messages = await client
      .from('pending_messages')
      .select('*')
      .eq('group_id', groupId)
      .order('created_at', ascending: true);
    
    final result = <Message>[];
    
    for (final msg in messages) {
      final messageId = msg['id'] as String;
      
      // Mark as delivered
      await markMessageDelivered(messageId, userId);
      
      // Add to result
      result.add(Message.fromMap(msg));
      
      // Save transaction if not saved yet
      if (msg['parsed_transaction'] != null && 
          msg['transaction_saved'] == false &&
          msg['sender_id'] != userId) {
        final tx = TransactionModel.fromJson(msg['parsed_transaction']);
        await DBService.instance.insertTransaction(tx);
      }
    }
    
    return result;
  }
}
```

---

## 🧹 Cleanup Strategy

### 1. Supabase Edge Function (Auto-Cleanup)

```typescript
// supabase/functions/cleanup-old-messages/index.ts
import { serve } from 'https://deno.land/std@0.168.0/http/server.ts'
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2'

serve(async (req) => {
  const supabase = createClient(
    Deno.env.get('SUPABASE_URL')!,
    Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!
  )
  
  // Delete messages older than 7 days
  const { data: deleted } = await supabase
    .from('pending_messages')
    .delete()
    .lt('expires_at', new Date().toISOString())
    .select('id')
  
  // Delete orphaned delivery statuses
  await supabase
    .from('message_delivery_status')
    .delete()
    .not('message_id', 'in', `(SELECT id FROM pending_messages)`)
  
  return new Response(
    JSON.stringify({ deleted: deleted?.length ?? 0 }),
    { headers: { 'Content-Type': 'application/json' } }
  )
})
```

### 2. Cron Job (Run Daily)

```sql
-- Supabase Dashboard -> Database -> Cron Jobs
SELECT cron.schedule(
  'cleanup-old-messages',
  '0 2 * * *',  -- Run at 2 AM daily
  $$ 
  DELETE FROM pending_messages 
  WHERE expires_at < NOW();
  $$
);
```

---

## 📱 UI Changes

### Chat Screen Updates

```dart
// lib/screens/chat_screen.dart
class ChatScreen extends StatefulWidget {
  final String groupId;
  const ChatScreen({required this.groupId});
}

class _ChatScreenState extends State<ChatScreen> {
  List<Message> _messages = [];
  bool _loading = true;
  
  @override
  void initState() {
    super.initState();
    _loadMessages();
    _subscribeRealtime();
  }
  
  Future<void> _loadMessages() async {
    // Load from local transactions first (persistent data)
    final transactions = await DBService.instance.getTransactions(
      groupId: widget.groupId,
    );
    
    // Load pending cloud messages (ephemeral)
    final cloudMessages = await ChatService.instance.loadPendingMessages(
      widget.groupId,
    );
    
    setState(() {
      _messages = [
        ...transactions.map((tx) => Message.fromTransaction(tx)),
        ...cloudMessages,
      ]..sort((a, b) => a.createdAt.compareTo(b.createdAt));
      _loading = false;
    });
  }
  
  void _subscribeRealtime() {
    ChatService.instance.subscribeToMessages(widget.groupId);
    ChatService.instance.onMessageReceived = (message) {
      setState(() {
        _messages.add(message);
      });
    };
  }
  
  // ... rest of implementation
}
```

---

## ⚡ Performance Optimization

### 1. Local Cache Strategy

```dart
// Temporary in-memory cache for current chat session
class ChatService {
  final Map<String, List<Message>> _sessionCache = {};
  
  List<Message> getCachedMessages(String groupId) {
    return _sessionCache[groupId] ?? [];
  }
  
  void clearCache(String groupId) {
    _sessionCache.remove(groupId);
  }
}
```

### 2. Pagination for Large Groups

```dart
Future<List<Message>> loadPendingMessages(
  String groupId, {
  int limit = 50,
  String? lastMessageId,
}) async {
  var query = client
    .from('pending_messages')
    .select('*')
    .eq('group_id', groupId)
    .order('created_at', ascending: false)
    .limit(limit);
  
  if (lastMessageId != null) {
    query = query.lt('id', lastMessageId);
  }
  
  final messages = await query;
  return messages.map((m) => Message.fromMap(m)).toList();
}
```

---

## 🔐 Security (RLS Policies)

```sql
-- pending_messages: Users can only read messages from their groups
CREATE POLICY "Users can read messages from their groups"
  ON pending_messages FOR SELECT
  USING (
    group_id IN (
      SELECT group_id FROM group_members 
      WHERE user_id = auth.uid() AND status = 'accepted'
    )
  );

-- pending_messages: Users can only send to their groups
CREATE POLICY "Users can send messages to their groups"
  ON pending_messages FOR INSERT
  WITH CHECK (
    group_id IN (
      SELECT group_id FROM group_members 
      WHERE user_id = auth.uid() AND status = 'accepted'
    )
    AND sender_id = auth.uid()
  );

-- message_delivery_status: Users can only update their own delivery status  
CREATE POLICY "Users can update their own delivery status"
  ON message_delivery_status FOR UPDATE
  USING (user_id = auth.uid())
  WITH CHECK (user_id = auth.uid());
```

---

## 📊 Comparison: Current vs Cloud Chat

| Aspek | Current (Persistent) | Cloud Chat (Ephemeral) |
|-------|---------------------|------------------------|
| **Storage** | Messages permanent di cloud & local | Messages temporary di cloud, transactions permanent |
| **Database Size** | Tumbuh terus (semua chat history) | Minimal (auto-cleanup setelah delivered) |
| **Sync Complexity** | Tinggi (sync semua messages) | Rendah (hanya pending messages) |
| **Offline Support** | Bagus (semua di local) | Bagus (transactions di local, messages ephemeral) |
| **Privacy** | Chat history permanen | Chat auto-delete setelah diterima |
| **Cost** | Supabase storage terus tumbuh | Storage efisien, cost rendah |

---

## 🚀 Implementation Plan

### Phase 1: Database Setup (1 jam)
- [ ] Create `pending_messages` table
- [ ] Create `message_delivery_status` table
- [ ] Setup RLS policies
- [ ] Create cleanup function

### Phase 2: Chat Service (2 jam)
- [ ] Create `lib/services/chat_service.dart`
- [ ] Implement `sendMessage()`
- [ ] Implement `loadPendingMessages()`
- [ ] Implement `markMessageDelivered()`
- [ ] Implement realtime subscription

### Phase 3: UI Integration (1 jam)
- [ ] Update `chat_screen.dart`
- [ ] Integrate ChatService
- [ ] Add delivery indicators
- [ ] Test message flow

### Phase 4: Cleanup & Monitoring (30 min)
- [ ] Deploy Edge Function
- [ ] Setup cron job
- [ ] Add monitoring & logs
- [ ] Test cleanup process

### Phase 5: Testing (30 min)
- [ ] Test multi-user message delivery
- [ ] Test offline -> online message sync
- [ ] Test auto-cleanup
- [ ] Test transaction persistence

**Total Estimasi:** 4-5 jam

---

## ✅ Migration Path (Dari Current ke Cloud Chat)

### Option A: Hard Migration (Recommended)
```dart
// Run once during app update
Future<void> migrateToCloudChat() async {
  // 1. Backup local messages as transactions
  final messages = await DBService.instance.getAllMessages();
  for (final msg in messages) {
    if (msg.parsedTransaction != null) {
      await DBService.instance.insertTransaction(msg.parsedTransaction!);
    }
  }
  
  // 2. Clear old messages table
  await DBService.instance.clearTable('messages');
  
  // 3. Start using new cloud chat
  print('✅ Migrated to cloud chat system');
}
```

### Option B: Gradual Migration
- Keep old `messages` table read-only
- New messages use cloud chat
- Display both in UI (old + new)
- Auto-cleanup old messages after 30 days

---

## 📝 Testing Scenarios

1. **Single User:**
   - ✅ Send message -> Appears immediately
   - ✅ Message marked delivered -> Deleted from cloud

2. **Two Users (Both Online):**
   - ✅ User A sends -> User B receives realtime
   - ✅ Both users mark delivered -> Message deleted

3. **Two Users (One Offline):**
   - ✅ User A sends -> User B offline
   - ✅ Message stays in cloud (pending delivery)
   - ✅ User B goes online -> Receives message -> Marks delivered
   - ✅ Message deleted from cloud

4. **Transaction Messages:**
   - ✅ Send "Beli makan 50000" -> Parsed as transaction
   - ✅ Transaction saved to DB (permanent)
   - ✅ Message chat deleted after delivered
   - ✅ Transaction remains in history

5. **Cleanup:**
   - ✅ Message expires after 7 days (if not delivered)
   - ✅ Cron job deletes old messages
   - ✅ No orphaned delivery statuses

---

## 🎯 Decision Point

**Apakah Anda setuju dengan design ini?**

**Jika YA:**
- Saya akan lanjutkan implementasi sesuai plan di atas
- Estimasi selesai: 4-5 jam

**Jika ADA PERUBAHAN:**
- Mohon review dan beri feedback
- Saya akan adjust design sesuai requirement

---

**Dibuat:** 2026-02-11
**Status:** 📋 Draft - Menunggu approval
**Estimasi:** 4-5 jam implementasi + testing
