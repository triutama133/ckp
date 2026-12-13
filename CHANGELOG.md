# Changelog - CoinVlo (formerly Catatan Keuangan Pintar)

## [Unreleased] - 2026-11-01

### 🧰 Polish pass and the last features (1.0.39 – 1.0.42 and after)
- **Optional app lock:** a 6-digit PIN with fingerprint / Face ID, off by default. Five wrong tries make you wait (30 s, doubling to 15 min). Forgot it? Email accounts re-enter their password to turn the lock off.
- **Several currencies:** write an amount in USD, EUR, SGD and more and it is converted to your main currency with a rate you control ("kurs usd 16500"); "perbarui kurs" refreshes rates on request only. The original amount stays in the note.
- **Switching your main currency converts your money:** you type the rate, see a preview, get an automatic backup and a 7-day Undo. Group data is never touched.
- **Chat:** "tambah parkir 5rb" adds to the last entry, "servis motor 450rb tapi 150rb ditalangin Andi" records the whole bill plus what you owe Andi, "why so much spending" explains your biggest categories. "budi pinjam 200rb" is now money Budi owes you, "bayar hutang 100rb ke budi" pays a debt back (it used to create a new one), "top up ovo" is E-Wallet, "shopeefood" is food, "tambah cicilan hp" is named "hp".
- **Installments and IOUs stay on your phone:** typed in a group space they are saved in your Personal space and the chat says so (they are not synced to groups).
- **PDF reports** use an embedded font, so €, accents, Greek and Cyrillic print instead of disappearing.
- **Wording:** the manual-entry tour, quick paste, first-run setup and sync labels are translated, and English says "1 day" / "1 transaction" instead of "1 days".
- **Home reloads** right after a currency switch or undo (it showed the old amounts next to the new symbol).
- **Tests:** a 126-phrase parser corpus (`test/eval`) now guards the chat parser.

### 🔒 Group end-to-end encryption (in progress, branch feat/screens-and-e2ee)
- **Owners can lock a Group with one tap** (Group settings → "Turn on encryption"). Transactions, notes, goals, budgets, chat and the rest of that Group's content are sealed on the phone; the server keeps only unreadable data. Personal data was never uploaded and still is not.
- **New phone? Another member re-shares the key** the next time they open the app. Until then the new phone shows "Waiting for the key" and holds back uploads rather than sending anything readable.
- **Removing a member makes a new key** for everyone who stays. A "security key changed" notice and a safety number let members check each other.
- **Push text for encrypted Groups is generic.** The server still sees the Group name, members and timestamps (see docs/10-e2ee.md).
- **Found by testing on two emulators and fixed:** inviting someone right after creating a Group failed until the next sync (it now syncs first); a member's own chat messages from before encryption were still readable on the server (they are now sent again, sealed, when the key arrives); a phone removed from a Group forgot it was encrypted and one refused upload stopped its whole sync (it no longer does); "Turn on encryption" could say it failed and keep showing "Not encrypted" even though it had worked.
- Needs the SQL migrations `supabase/migrations/20261212000000_e2ee.sql` and `20261212010000_e2ee_guards.sql` applied first. The second one stops any Group admin from switching encryption off.

### ✨ Smarter, calmer (1.0.38)
- **New built-in categories:** about 35 clear, generic ones (Food & Drinks, Groceries, Transport, Fuel, Bills, Phone & Data, Rent & Home, Health, Education, Salary, Bonus, Savings…) in both languages, each with its own icon and colour. The old very personal Indonesian list ("Bonus Anak Sekolah", "Kontrakan"…) is no longer added; unused old ones are cleaned out, and anything you already used keeps working and now shows an icon and a translated name. Deleted categories no longer come back on the next launch.
- **Chat understands more:** "1,5jt" is one amount (it was split in two), "2 hari lalu" / "3 days ago" set the date (it used to read "2" as an amount), "isi gopay 100rb dari bca" becomes a transfer, "what is my balance" / "how much did I spend" work in English, "servis motor" is vehicle care (not a savings fund), "pendapatan freelance 2jt" is an entry, not a summary request, and "listrik" is no longer mistaken for the word "list". Many more English and Indonesian words are recognised.
- **No more junk accounts:** a stray word like "bioskop" or "kantor" no longer creates a bank account.
- **Any emoji as an icon:** account and goal icon pickers end with a "+" tile that opens a full emoji list (or lets you type or paste any emoji).
- **Group messages sent offline are no longer lost:** the waiting-to-upload queue is now saved on the phone, so closing the app before you are back online does not drop them. An expired session now sends you to Login instead of leaving you on a screen that cannot sync.
- **Every dropdown is searchable:** pickers with five or more choices open a sheet with a search box.
- **Guided tour redone:** four short steps with a step count, Skip and Next. It shows once (not on every launch), taps on the dark area no longer skip steps, and Back closes it instead of leaving the app.
- **Notification reader (Android):** the consent text now lists what is read, SMS is a separate switch (off by default), the original notification text is erased once you save or dismiss a suggestion, old suggestions are cleared automatically, lock-screen alerts no longer show amounts, and the background alert follows your language. "Hotpot" is no longer mistaken for an OTP.
- **Chat is smarter:** "john owes me 50", "i owe sara 20", "paid back john 20" and "bayar utang ke budi" create or settle the right IOU; "tarik tunai 500rb dari bca" moves money into Cash; "transfer ke ibu" goes to Kids & Family; "gas 30" is fuel in English and cooking gas in Indonesian. With only one account, entries go to it instead of "Unassigned".
- **Cleaner notes:** the note stored with an entry no longer contains the amount, date or account ("makan siang 25rb" becomes "makan siang"), so Quick repeat groups the same habit together.
- **No more pop-up tours on every screen:** the old Indonesian-only first-visit tours on Add Transaction, Categories, Accounts, Goals, Gold and Sync are off (each screen keeps its "?" help). Editing a History entry shows category icons instead of a person emoji.
- **Fixed on Android:** the notification reply box ("Chat cepat di notifikasi"), the Save / Dismiss buttons on suggestions from the notification reader, and the daily-insight reminder were silently dropped because the app never registered their receivers. They now work, and reminders survive a reboot.
- **More forgiving Chat:** "parkir 5rb tol 20rb" becomes two entries (it used to drop the second), "budi bayar utang 50rb" settles Budi's debt to you (it used to create a new debt), "delete last transaction" / "undo" work in English, "into <account>" is understood, and "nongkrong" is Food & Drinks. Loans accept the name after the amount ("pinjam 50rb dari Rudi", "talangin 30rb ke Budi"), and "edit terakhir jadi 30rb" / "harusnya 30rb" / "make it 30" correct the last entry instead of creating a new one.
- **Menu search ranks names first:** "emas" now finds Gold at the top instead of Categories (whose description contains "pemasukan").
- **Groups need an account:** a guest tapping Group is asked to sign in instead of creating a group that can never sync. Backups are now named "coinvlo-backup-…".
- **Widget quick add (Android):** the home-screen widget now has a "✏️ Ketik: kopi 20rb" bar. Tap it and a small popup opens over your home screen with the keyboard up; type a line, press send, and the same parser as Chat saves it (with Undo), without opening the app. Under it sit up to three one-tap buttons for what you log most ("Kopi 20rb"): one tap saves it. The Chat and form shortcuts are now small icon buttons beside the bar. The widget is taller (4×3).
- **Honest about sync:** without an account Chat no longer shows a cloud icon or a Sync button that said "Sync complete" (nothing of a guest's syncs). Debt entries in History read "Talangan untuk John" instead of repeating the whole sentence, and the quote above the input shows the category in your language. The Menu guest card and the logout warning now say what is true: personal records stay on the phone, only Groups need an account, and logging out no longer warns about "unsynced" personal entries that were never meant to upload.
- **English completeness:** the in-app guide, the Google sign-in button, the manual form's account and "add several items" labels, backup/restore messages and the receivables banner ("1 open receivable") are now translated. Selected chips no longer draw the check mark on top of their icon. The Settings guest card and the Sync menu entry no longer promise that personal data syncs. Also translated: the notification reply action, backup summary, delete-account and group-invite error messages, voice-unavailable message and the spending insight texts. The empty Budgets and Recurring screens show one button instead of two.
- **Goal deposits come from your accounts:** "Setor" on a goal now asks which account the money is taken from (you can split one deposit across several accounts). The account goes down and the goal goes up, and total money stays the same, instead of the deposit appearing out of nothing. Chat does the same ("nabung target liburan 500rb dari bca"; without a named account it uses the one with the most money and says so). With no account yet, it still records a plain deposit. Deleting a deposit puts the money back.
- **Group notifications in your language:** group activity ("Budi menambahkan transaksi…") is translated into English on the reader's side, in the Notifications list and in the banner while the app is open.
- **Categories:** "arisan" is Gifts & Giving and "kasih adik / ibu / bapak" is Kids & Family.
- **Widget Undo is complete:** Undo in the widget popup now also removes the typed line and the "Saved" card from Chat, not just the entry.
- **Smaller things:** "beli baju 250rb diskon 20%" and "sepatu 500rb diskon 50rb" now save the price you actually paid; "kemarin" / "3 hari lalu" keep the current time instead of 00:00; amounts in other currencies show their own symbol in History and Chat cards, and Quick repeat buttons show it too ("lunch · $25"); the "Unassigned" pseudo-account is no longer offered as a transfer source or destination; the account name on a Chat card no longer pops in late when you scroll back to it; the Menu search clears when you leave the tab. The text-recognition library (receipt scan) is upgraded to the 16 KB-aligned build.
- **iPhone:** the notification permission question is no longer the first thing a new user sees; it is asked after the welcome.
- **Chat: one account for a whole list:** "Pendapatan ke BRI: Gaji 10 juta, Bonus 5 juta, Tunjangan 5 juta" and "Gaji 10 juta, Bonus 5 juta, Tunjangan 5 juta. Semua masuk dalam BRI" now save three incomes, all in BRI (it used to put only one item in BRI, or none). A "Pengeluaran pakai BCA:" header works for spending, and "Pemasukan:" alone still marks every item as income. An account that does not exist yet is created once.
- **Installments / cicilan (new):** track PayLater and installment plans, pay a month from Chat ("bayar cicilan motor"), and import a bank or CSV statement. The account you pay with ("... pakai BCA") is no longer part of the plan's name. Deleting a payment steps the plan back; a payment typed for a plan that is not tracked is saved as a normal expense; several matching plans ask which one instead of guessing. A second "pay" within a few minutes (double tap, re-sent message) is not recorded twice. IOUs and installments are now included in backups and in the logout snapshot, and the logout question counts them.
- **English amounts:** "10 million", "20 thousand", "2 billion" are read as amounts (they used to become 10, 20 and 2), and the word no longer stays in the note.
- **Installments show their own currency:** a Rp plan is no longer shown as dollars when the app is set to another currency; plans in different currencies are listed side by side instead of being added together.
- **Statement import picks your main account:** the target account now defaults to the one you use most (not "Unassigned").
- **Fixed:** the app icon on the launch screen is centred; the History tab no longer disappears from the bottom bar; "[name] bank" in a sentence no longer creates a junk bank account.
- **Android 16 KB pages:** native libraries are rebuilt and aligned for 16 KB memory pages (needed for Android 15+ devices and Google Play).

### 👋 First-run clean-up (1.0.37)
- New users are no longer asked to "set up categories" and "set up accounts" (Indonesian-only, technical, and it created duplicates). Categories and the default accounts are simply there.
- The welcome dialog follows the app language and no longer claims that all data syncs to the cloud: personal records stay on the phone, only Group records sync.

### 🔧 Audit fixes (1.0.36)
- **Fixed on Android:** "Sync now" failed with a database error ("Cannot bind argument … 0 parameters") because of how chat messages were queried. Syncing now works; as a guest it tells you to sign in instead of showing an error.
- Chat understands "biggest expense this month" / "pengeluaran terbesar" and answers with your top categories.
- The starter Emergency Fund target now fits your currency (it was 18,000,000 in every currency).
- The "Dicatat ke / Record to" label and the Features card follow the app language and read clearly.

### 🧩 Icons, cash-flow and transaction detection (1.0.35)
- New CoinVlo icon set and badges (History, Chat, Home tiles), a new app and notification-bar icon.
- **Cash-flow:** a "safe to spend" card and proactive cash-flow alerts based on your payday window; reports can be asked for in Chat ("laporan PDF bulan lalu") and come back as a PDF/CSV card.
- **Swipe to reply** on a Chat message to quote it.
- **Android only, off by default:** a transaction reader that notices payment notifications from bank and e-wallet apps (and bank SMS) and suggests an entry to confirm. It keeps the text on the phone, skips OTP and promo messages, and needs your permission in Android's Notification access settings.
- Share a payment screenshot or text from another app to CoinVlo to turn it into an entry.

### 🏠 Guest Mode is remembered (1.0.34)
- Choosing "Continue without sign-in" is now remembered: the app opens straight to Home on the next start instead of asking again every time. Signing in or out resets it.
- New installs name the default accounts "Cash" / "Unassigned" when the app is in English.

### ⚙️ Settings for guests (1.0.33)
- Without signing in, **Settings** used to show only "Mode tamu". It now offers Theme, Language, Currency, Voice, Help and Backup/Restore; only the profile and delete-account parts need an account.
- Home's guest card, log-out dialogs and the favorites sheet follow the app language.

### 🌐 Language clean-up (1.0.32)
- Settings messages and delete-account dialog, the log-out data warning, recurring-schedule delete dialog, budget alerts, the voice panel and voice errors, History row labels and the manual-entry screen now follow the app language.
- Fixed: after tapping an account button in Chat, your own bubble ("lunch 15") turned into a copy of the saved card.

### 💳 Pick the account right after saving (1.0.31)
- When Chat saves an entry and no account was named, the buttons under the confirmation now include your accounts (most used first, up to four). One tap puts the entry in that account; ignore them and it stays as saved. Nothing is asked before saving.

### 🌐 Chat follows the app language (1.0.29, 1.0.30)
- Period names in summaries and lists ("bulan ini", "hari ini", ...) are shown in the app language too.
- Chat cards (saved entry, summary, lists, delete confirmation) and labels such as "Sistem"/"Anggota" now follow the app language instead of always showing Indonesian.

### ✏️ Move an entry between accounts (1.0.28)
- In **History**, editing an entry now has an **Akun / Dompet** picker, so an entry saved to the wrong account (or none) can be moved; balances are recalculated.
- Chat understands "summary this month", "recap" and "rekap" (it used to ask "How much was it?").

### 🏦 History per account (1.0.27)
- In **Accounts & Wallets**, tap an account to see only its entries (income and expenses), with its balance in the title. Savings envelopes show their goal's entries, and "not assigned" shows entries with no account.
- Edit, adjust balance and delete moved behind the ⋮ button on each account.
- **Reply from the notification** (Settings → Notifications → "Chat cepat di notifikasi", off by default): a WhatsApp-style reply box in the notification shade. Type "kopi 25rb" or "saldo bca?" and it is saved or answered without opening the app.
- **Ask Chat questions**: "sisa budget makan", "saldo bca", "target umroh kurang berapa", "bandingin bulan lalu", "habis berapa buat kopi".
- **Fix the last entry by typing**: "ubah jadi 35rb", "pakai BCA", "ganti kategori ke Transport", "kemarin", "catat lagi". Full new entries such as "ganti oli 50rb" or "dari pak joko 500rb" are never mistaken for a correction.
- Chat shows summary/budget/compare/goal chips when the box is empty; a saved card gets an "Ubah nominal" button and stays in step after edits and Undo.
- Parser: bank interest, dividends and selling gold or shares are income; "got paid" is income.
- Chat no longer files "uang bonus ke BRI" under the category Bank; the saved-entry card now shows which account was used.

### 📐 Compact Beranda tiles (1.0.26)
- The icon tiles on Beranda and Menu are smaller and four across, so more of the page is visible without scrolling.
- **Total aset** is now the first card on Beranda, under the Pribadi/group chooser; the tiles follow it.

### 🧠 Chat learns your habits (1.0.25)
- **Personal memory, on the phone only.** Every saved entry, whether typed in Chat or entered by hand, teaches which words go with which category and which account. "pak joko" becomes Kebun, "makan siang" is paid from Tunai. After two similar entries Chat fills the category in for you; the account after three. Recent choices weigh more, so it follows when a habit changes. Nothing is uploaded.
- On first start after the update it learns from the last 400 entries already on the phone.
- **Parser fixes** found by a new accuracy test (59 of 59 on the tuned set, 37 of 40 on sentences it was never tuned on): "bensin motor" and "cicilan motor" are no longer savings, "netflix" is no longer an investment, "arisan cair" no longer gets the water-bill category, "dapat transferan dari ibu" is income, and amounts written in words ("lima puluh ribu", "dua juta lima ratus ribu") are read.

### 🧹 Simpler start: features on demand (1.0.24)
- **New installs start small.** Beranda shows Riwayat, Akun, Pengaturan and "Lainnya"; Target, Anggaran, Tagihan & Rutin, Emas and Kategori are hidden until wanted. Chat and manual entry are reached through the bottom bar and the round "+", so they are no longer separate tiles.
- **Menu → Atur fitur:** one switch per extra feature, with a one-line explanation. Switching off only hides it; no data is deleted. Switching on adds its tile to Beranda when there is room. Searching the Menu also finds hidden features and offers to turn them on.
- **Phones that already have data keep everything on**, and restoring a backup switches everything on, so nothing disappears.
- Beranda sections for budgets, bills, goals and gold only show when that feature is on and has something to show. The empty-state text now says "Tekan tombol + untuk mencatat."
- The guided tour skips features that are hidden (the tour itself will be reworked in a later release).

### 🎨 CoinVlo look, new icon, English and currencies (1.0.23)
- **Colours:** the whole app now uses the colours of the new icon: emerald to ocean blue with a small gold accent (`lib/core/theme/brand.dart`).
- **Tiles:** Beranda and Menu icons are soft-gradient rounded squares with white icons and a faint shadow, in one matching set of colours.
- **New app icon** and a logo on the splash and login screens (Android, iOS, web, Windows).
- **English and other currencies:** Pengaturan → Tampilan & Bahasa lets you pick the language (Otomatis, Indonesia, English) and the currency. Chat entries understand `$12.50`, `1,250.50`, `1.250,50` and words like "lunch" or "salary". Indonesian wording keeps its old matching, so "diterima" and "pembayaran" still count.

### ✨ Rebrand to CoinVlo (1.0.22)
- The app is now called **CoinVlo**: launcher name on Android and iOS, splash and login screens, backup and report titles, the invite message, README and docs. The app ID `com.hanumapp.ckp`, invite links (`ckp://`) and all your data are unchanged.
- Outside the app, update by hand: the Supabase "Reset Password" email subject, the Google sign-in consent screen name, and the Firebase app nicknames.

### ➕ Round "+" button, account cards, recurring bills (1.0.21)
- **Bottom bar:** Beranda, Chat, a big round **+**, Riwayat, Menu. Tapping + asks "Mau catat apa?": Pengeluaran, Pemasukan, or Ketik/ucapkan (Chat). The form opens already on the right type. The + hides while the keyboard is open. Riwayat is now a tab; Manual is reached through the +.
- **Beranda** shows **Akun saya**: a row of coloured cards, one per account, with its balance. Budget rows say "Hampir habis" or "Terlampaui" next to the bar.
- **Tagihan & Rutin** (Menu → Uang): schedule bills, subscriptions and fixed income, record them in one tap, and get reminders on Beranda and in notifications. Bills marked automatic are recorded on launch.
- Each bill occurrence has a fixed id, so two phones recording the same bill produce one entry, not two.

### 🏠 Beranda, Menu and theme (1.0.20)
- **Beranda** (was Dashboard) starts with one card of six big icons: your five favourites and "Lainnya". The favourites start as Catat Chat, Catat Manual, Riwayat, Akun and Target.
- **Menu** (was Lainnya) has a search box, chips with counts (Semua, Catat, Uang, Pengaturan), your favourites with "Ubah" to pick up to five, and one list with a plain one-line description for every feature.
- **Tema:** Pengaturan → Tampilan lets you choose Otomatis (follow the phone), Terang or Gelap. It changes at once and is remembered.
- Also in this release: monthly category **Anggaran** with warnings, report export code, and a fix so a brand-new install creates the database correctly. Run the Supabase migrations `20261208010000_budgets_table.sql` and `20261208020000_recurring_rules_table.sql`.

### 🔄 Sync fix (1.0.19)
- Fixed: sync failed with "table accounts has no column named opening_balance". The cloud column for an account's starting balance was not mapped to the phone's `openingBalance`, in downloads, uploads and live updates.

### 🆔 New app ID (1.0.18)
- The app is now `com.hanumapp.ckp` on Android and iOS (it was `com.example.*`). Phones treat it as a different app: install it next to the old one, move personal data with Pengaturan → Simpan cadangan (JSON) → Pulihkan dari cadangan, then remove the old app.
- Firebase config files and `firebase_options.dart` point to the new app; the release key is unchanged.

### 🔧 Invite button fixed (1.0.17)
- "Undang" / "Buat Invite" did nothing: the cloud rejected the invite because the app used the wrong column names, and the error was swallowed. It now saves the invite, then opens the phone's share sheet with a link plus the code. If it fails, you see why.
- "Daftar Invite" now lists invites you created on this phone, and its share button uses the same share sheet.

### 🔐 Group reset and invite links (1.0.16)
- Only a group's owner or admin can reset the group wallet. Members now see a short explanation instead of the reset dialog.
- The server decides: the `group_reset` function checks the role first, and the phone no longer has a back-door that edits group tables directly. Deploy it with `supabase functions deploy group_reset`.
- Invite links (`ckp://invite?token=…`) now open the app on the Join-group screen with the code filled in. If you are not logged in yet, the code waits until you are. Shared text no longer includes a placeholder web link.
- Also in this release: delete account (Settings → Keamanan), restore from a JSON backup, faster lists (database indexes), authenticated realtime worker.

### 🧹 Clean-up
- Removed the old `ckp://reset-password` link handler and its screen. Password reset only uses the emailed 6-digit code, so that link could never be reached.

### 🎨 UI/UX
- Dashboard, History, Chat, Lainnya, Accounts, Goals, Gold, Group settings, Categories, Settings, Notifications, Sync, Pending changes and Accept invite share one look: tonal cards, filter pills with bottom sheets, skeleton loading and empty states with a next step. Works in light and dark.
- History groups transactions by day with daily totals; swipe to delete.
- Gold has one action button with a sheet instead of three stacked buttons.
- Sync settings separates everyday actions from advanced ones; Pending changes explains itself in plain language.

### 🕒 Times and shared chat
- Fixed: times were 7 hours off in Notifications and group data. The app sent local times without a time zone, so Supabase read them as UTC. Everything now goes out in UTC and is shown in the phone's own zone. Rows already saved keep their old wrong times; new ones are right.
- Fixed: group chat never reached the other phone. Sending a message was switched off, so nothing was uploaded. Group messages you type are now shared (the app's own questions and replies stay on your phone), messages from others show on the left with their name, and messages sent while the app was closed arrive on the next sync. Personal chat stays private.
- Group chat also shares the app's replies (e.g. the saved-transaction card), shown as "Sistem · name". Needs `supabase/migrations/20261107000000_chat_notify_skip_system.sql` so those replies do not trigger a "new message" notification.
- Chat catches up on messages missed while the app was closed or in the background (realtime is dropped by iOS in the background), when the chat opens and when the app returns to the foreground. A message that fails to upload is retried after 15 seconds instead of an hour. Deleting your own message also hides it for the group.
- The app's replies now carry their card (saved transaction, summary, tables), so the other member sees the same card instead of plain text, and your own cards no longer turn into plain text after a restart. Needs `supabase/migrations/20261107010000_messages_card.sql` (adds `messages.card`); without it others still get the plain text. Local database version 24 adds the same column.
- Fixed: after the chat loaded its history, the newest messages were at the top instead of the bottom (older history was also in the wrong order). The list is newest first and is no longer flipped when loaded.
- Voice: what you said now appears as your message, so the group sees it too.
- Realtime delivery of messages needs `messages` in the Supabase realtime publication (see SECURITY.md/DATABASE.md notes).

### 🧭 One place to record, one way to save
- "Dicatat ke: Pribadi / grup" is now one choice shared by Dashboard, Chat, Manual and Gold. Before, each tab kept its own and read it only at startup, so an entry could land in Pribadi while you were looking at the group dashboard, and the other member never saw it. Manual shows it as chips (no more "Ruang Catatan" dropdown); the chat input says "Catat ke <grup>: ..." while a group is selected. "Personal" is now "Pribadi" everywhere.
- Chat and Manual now save through the same routine. Chat entries used to ignore the account ("pakai BCA") and goal the app had understood, so they never moved that account's balance or goal progress; now they do, exactly like Manual.
- Fixed: Manual with **Tabungan** or **Investasi** plus a target was saved as a withdrawal, so the target went down. It is now a deposit; only Pengeluaran takes money out.
- Tests: the saved-card test no longer depends on today's date being near the fixed one it uses.

### 🔑 Forgot password uses a code
- Lupa password now emails a 6-digit code; the user types it in the app, then chooses a new password. No link to click. Also used by Settings → Reset password.
- Needs a one-time Supabase change: the "Reset Password" email template must contain `{{ .Token }}` (see docs/SUPABASE_RESET_PASSWORD_CONFIG.md).
- Fixed: the old flow could not work (the typed-code check omitted the email, and the email link had no redirect back into the app).

### 🎤 Voice input
- A listening panel appears whenever the microphone is open: a pulsing mic that grows with your voice, live level bars, your words as they are recognized, and **Selesai / Batal** buttons. Light haptic feedback on start and stop.
- Fixed: the mic stayed red as if still listening after recognition ended by itself (silence or final result), so it needed two taps.
- Fixed: the iOS microphone and speech prompts never appeared (Podfile permission flags were missing).

### 🔔 Group activity notifications
- A notification appears when another member records a transaction ("Budi mencatat pengeluaran Rp 35.000 · Makanan") or sends a chat message, while the app is running. Bot replies and the duplicate message that comes with a typed expense are skipped.
- Turn it on or off in Notifikasi → Aktivitas grup.
- Tapping a notification now opens the transaction list (or Notifikasi); before, the tap did nothing.
- Closed-app delivery on iPhone still needs push (Apple Developer Program), see SECURITY/PRD notes.

### 💬 Chat is now a conversation
- **Tap to answer.** Confirmations use buttons (**Ya, simpan / Ubah / Batal**) instead of typing "ya".
- **It asks when it's unsure.** No category: "Rp 35.000 untuk apa?" with your most-used categories as buttons. No amount: "Berapa jumlahnya?" with quick amounts. Batches have a **Ubah #N** button per item.
- **It learns your choices.** Pick or change a category once and the same words map to it next time.
- **Undo.** After saving, **Urungkan** and **Ganti kategori** buttons appear.
- **Shorter replies.** "✓ Tercatat: Pengeluaran Rp 35.000 · Makanan" plus a one-line month summary.
- **Tables in the chat.** Summary, transaction list, batch preview, delete preview and savings breakdown are cards, not emoji text. Tap a row in a list to change its category or amount, or delete it; batch rows have edit and remove buttons. After a restart the same message shows as plain text.
- **Saved transactions are a card** (big colored amount, category and date chips, month line).
- **Voice** no longer auto-saves unless "Auto-save voice" is on in Settings.

### 🐛 Fixes
- **Chat answers were matched by substring**: typing a new message such as "bayar listrik" or "token listrik" while a confirmation was pending was read as "ya"/"ok" and saved the old transaction, or confirmed a pending *delete*. Answers are now matched as whole words.
- History now shows group transactions (it queried personal only) and opens on the dashboard's pocket.
- Dashboard values group gold correctly (price lookup ignored group gold types).
- Group members who accepted an invite were labeled "Nonaktif".
- Categories ask for confirmation before deleting.
- Accepting or declining a group invite now reports failures instead of failing silently.

## [Unreleased] - 2026-10-31

### 🔐 Security
- App now bundles `.env.client` (public keys only) instead of `.env`, which held the service-role key and Firebase service account. **Rotate those keys.**
- `send_push` Edge Function now requires a valid JWT and only pushes to the caller or users who share a group with them.
- Release builds no longer print debug logs (user IDs/emails) to device logs.

### 🐛 Fixes (chat parsing)
- `beli 3 kopi 25000` no longer parses as Rp 3.000, and `2 mangga 30000` no longer as Rp 2.000.000. Suffixes `k`/`m`/`b` must end a word.
- With several plain numbers, the largest is taken as the amount (`beli 2 roti 15000` → Rp 15.000).
- Words like `satu`, `lemon`, `wedang` and `jajan` no longer shift the transaction date.
- A bare weekday (`makan senin`) now means the most recent one, not next week. Use `senin depan` for upcoming.

### 🎨 UI/UX
- Dark theme now has the same component styling as light (buttons, chips, nav bar, snackbars, list tiles, dividers).
- Manual entry screen is readable in dark mode (theme colors instead of hard-coded grays).
- Consistent `Rp 1.250.000` formatting in group push messages and insights (the emergency-fund insight was missing `Rp`).

### 🛠️ Workflow
- GitHub Actions CI: env guard, format check, analyze, tests.
- `scripts/check_client_env.sh` guards the bundled env.
- Tests: 2 → 32 (parser, formatter, theme).
- Repo root tidied: historical notes moved to `docs/archive/`. New docs: ARCHITECTURE, CODE_STYLE, DATABASE, DESIGN_SYSTEM, PRD, SECURITY, TESTING.

## [Unreleased] - 2026-02-08

### 🔐 Authentication System (NEW)

#### Complete Login & Register Features
- **Email/Password Authentication**
  - Register with email, password, and full name
  - Login with email and password
  - Form validation (email format, password length, etc.)
  - Password visibility toggle
  - Confirm password validation
  - Terms & conditions agreement

- **Google Sign-In Integration** 🎯
  - One-click Google authentication
  - Auto-register new users via Google
  - Seamless OAuth flow with Supabase
  - Automatic Google sign-out on logout

- **User Experience**
  - Splash screen with animated logo
  - Auto-redirect based on auth state
  - Guest mode support (continue without login)
  - Profile display in settings (name, email, avatar)
  - Logout with confirmation dialog
  - Secure session management

- **Error Handling**
  - User-friendly Indonesian error messages
  - Network error detection
  - Email verification prompts
  - Duplicate email detection

#### Files Created
- [lib/services/auth_service.dart](lib/services/auth_service.dart) - Complete auth service
- [lib/screens/login_screen.dart](lib/screens/login_screen.dart) - Login UI
- [lib/screens/register_screen.dart](lib/screens/register_screen.dart) - Register UI  
- [lib/screens/splash_screen.dart](lib/screens/splash_screen.dart) - Splash with auth check

#### Files Modified
- [lib/main.dart](lib/main.dart) - Updated routing to use SplashScreen
- [lib/screens/home_screen.dart](lib/screens/home_screen.dart) - Added logout & user profile section
- [pubspec.yaml](pubspec.yaml) - Added google_sign_in dependency

### 🎉 Major Fixes & Enhancements

#### ✅ All Compilation Errors Fixed (168 → 0)
- Fixed HookWidget function ordering issues across all screen files
- Updated Supabase API from v1 to v2 (removed deprecated `.execute()` calls)
- Fixed deprecated Flutter TextTheme properties (`subtitle1` → `titleMedium`, `caption` → `bodySmall`)
- Added missing Material imports to service files

#### 🎨 UI/UX Improvements
- Updated all color opacity calls from deprecated `.withOpacity()` to `.withValues(alpha:)` (15+ instances)
- Fixed deprecated Radio properties to use modern Flutter API
- Improved error handling with user-friendly SnackBar messages across all screens

#### 🚀 New Features

##### 1. QR Code Support for Group Invites
- Added `qr_flutter` dependency
- Implemented QR code generation for group invite tokens
- Users can now share invites via QR code scanning
- QR dialog shows deep link and token information
- Located in: [group_settings.dart](lib/screens/group_settings.dart)

##### 2. Enhanced Transaction Parser
- **Indonesian Number Format Support**: Recognizes "50rb", "2jt", "1.5juta", etc.
- **Merchant/Brand Detection**: Auto-categories transactions from 30+ popular brands:
  - E-commerce: Tokopedia, Shopee, Lazada, Blibli
  - Food: McDonald's, KFC, Starbucks
  - Transport: Grab, Gojek
  - Utilities: PLN, PDAM, Telkom, Indihome
  - Entertainment: Netflix, Spotify, Cinema chains
  - Health: Apotik, Kimia Farma, Guardian, Rumah Sakit
- **Smarter Keyword Detection**: Expanded income/expense/saving keyword lists
- **Better Amount Parsing**: Supports thousands (rb/ribu/k), millions (jt/juta/m), billions (miliar/b)
- Located in: [parser_service.dart](lib/services/parser_service.dart)

#### 🧹 Code Quality
- Removed 10+ unused variables and functions
- Removed unused imports (e.g., `dart:io` from ocr_service.dart)
- Fixed deprecated SpeechToText API (moved properties to `SpeechListenOptions`)
- Cleaned up duplicate function declarations

### 📊 Analyzer Results
- **Before**: 168 errors, 133 total issues
- **After**: 0 errors, 109 total issues (info/warnings only)
- **Improvement**: 100% error elimination, 18% overall issue reduction

### 🔧 Technical Details

#### Files Modified
- `lib/screens/`: accounts_screen, dashboard_screen, goals_screen, manual_transaction_screen, group_settings, settings_screen
- `lib/services/`: group_service, notification_service, parser_service, voice_service, db_service, ocr_service
- `lib/widgets/`: insights_widget
- `pubspec.yaml`: Added qr_flutter ^4.1.0

#### API Migrations
- **Supabase v1 → v2**: All queries now use direct async/await without `.execute()`
- **Flutter Color API**: `.withOpacity()` → `.withValues(alpha:)`
- **SpeechToText API**: Moved options to `SpeechListenOptions` class

### 🎯 Remaining Non-Critical Issues (109)
All remaining issues are stylistic/informational:
- Deprecated Radio API (requires Flutter 3.32+ RadioGroup, backward compat kept)
- `use_build_context_synchronously` warnings (acceptable for this use case)
- Code style suggestions (curly braces, string interpolation, etc.)
- Debug print statements (useful for development)

### 🚦 Status
✅ **Production Ready**: All blocking compilation errors resolved  
✅ **Enhanced Features**: QR sharing and smart transaction parsing  
✅ **Code Quality**: Major cleanup and modernization complete  

---

## Next Steps (Optional Enhancements)
- [ ] Implement proper logging instead of print statements
- [ ] Add comprehensive unit tests
- [ ] Add context-aware BuildContext handling
- [ ] Update to RadioGroup when targeting Flutter 3.32+
- [ ] Handle all `use_build_context_synchronously` warnings with mounted checks

### 💰 Account balances keep their starting balance
- Fixed: "Saldo Awal" and "Sesuaikan Saldo" could be wiped. The app recalculates every account balance from its transactions each time it opens (and after editing an amount), and that ignored what you typed as the starting balance or adjusted by hand. Each account now stores its starting balance and the balance is always starting balance + income - expense.
- Local database version 25 adds `accounts.openingBalance`. On upgrade each account is backfilled so it shows the same balance as before. For a group account, the starting balance is kept on the phone that set it (it is not uploaded yet), so another member's phone may still recalculate it without that amount.

### 🎯 Target and Akun follow the same switch
- Target Keuangan and Akun & Sumber Dana now show the same "Pribadi / grup" chips as the other tabs (before, it was a small drop-down that was disabled and looked like a label). Changing it on one tab changes it everywhere. A new account starts in the chosen space, and a target saved into another space switches the view to it so it does not seem to vanish.

### 🔁 Transfers are not income
- Fixed: moving money between your own accounts raised "Pemasukan" by the same amount (the "in" leg was counted as earnings). Transfers now count as neither income nor spending, in the dashboard, the chat summary and the history totals. Withdrawing from savings or investments is not counted as spending either (the helper row chat adds for it was).
- One rule in `lib/services/ledger_rules.dart` is shared by the database totals and the history screen, and tested against a real SQLite database. Totals for past months change on their own once you update: nothing stored was altered.
- Not changed: "Pengeluaran" still includes money put into savings or investments (the dashboard adds it back to "Total aset"), and deleting one half of a transfer does not delete the other.

### 🎯 Targets stay in their own space
- Fixed: the Dashboard's "Progress Tujuan" and the Target screen in Pribadi mode listed every target you can see, your own plus those of all your groups, so you saw several "Dana Darurat" (each space gets one) with no way to tell which was which. Both now show only the space chosen in "Dicatat ke". Deleted targets also no longer reappear under "Selesai".
- The automatic "Dana Darurat" is now added one at a time and only if the space has none (also not a finished one), so two screens loading at once cannot add it twice.

### 🛟 Logout asks whether to keep your personal data
- Your Pribadi entries (transactions, accounts, targets, personal chat) are never uploaded; only group data is. Logging out clears the phone's database, so they used to be deleted for good with a single "Are you sure?". Now, if you have any, Logout first says how many ("12 transaksi, 2 akun") and asks:
  - **Simpan & logout**: the personal data is kept in a file on this phone and put back automatically the next time you sign in with the same account (email or Google). If saving fails the logout stops and nothing is cleared. The copy is lost if the app is deleted.
  - **Hapus data & logout**: it is deleted, as before.
  - **Kirim file cadangan**: shares a JSON file of all your data (Files, Drive, AirDrop...) as an extra safe copy. Restoring from such a file inside the app is not built yet.
- Group data is not part of the saved copy; it comes back from the cloud when you sign in.
- Signing in with a different account (without logging out first) still clears the database without a warning.

### 🏠 A simpler Dashboard
- Top: the same "Lihat: Pribadi / grup" chips as the other tabs, then period chips (Hari ini, Minggu ini, Bulan ini, Tahun ini, Lainnya) instead of two drop-down pills.
- **Total aset kamu sekarang** is one big number that no longer changes with the period. It is Kas (all account balances, plus money recorded without an account) + Tabungan + Investasi + Emas. Before, "Kas" was the chosen period's income minus expenses, so the total jumped around when you switched between day and year. Goal money is not counted twice (a target linked to an account is already in that account).
- A single card for the chosen period: Pemasukan, Pengeluaran, Sisa, plus "Ditabung & diinvestasikan" when there is some.
- Fixed: **Pengeluaran** counted money you put into savings or investments as spending. It no longer does (the History screen already worked this way), so "Sisa" and the chat summary change too. The saved amount is shown on its own line.
- Latest entries come next. Then at most **two** tips (the ones needing attention first; the emergency-fund tip only in the monthly view) instead of up to ten. Month/year comparison shows only when you pick it. Then categories, up to three Targets (with "Lihat semua"), and Gold if you have any. The four-box grid (Saldo bersih / Tabungan / Investasi / Emas) is gone: the same facts are inside the Total aset card.

### ✍️ A simpler Manual form
- Top to bottom: "Dicatat ke" (Pribadi / grup), two big buttons **Pengeluaran** and **Pemasukan** (Tabungan, Investasi and Transfer are small chips under them), the amount with +10rb/+50rb/+100rb/+500rb shortcuts, **six category buttons**, and the date as **Hari ini / Kemarin / Pilih tanggal**. Then Simpan. The bottom button says what it will save ("Simpan pengeluaran · Rp 35.000").
- Categories: the six you use most in the space you are recording to come first; "Lainnya" opens the search for the rest. A category you pick stays visible.
- Everything else is under **Detail**, closed by default and showing the chosen account on its label ("Detail · BCA"): source account, note, target (for Tabungan and Investasi) and "Catat banyak item sekaligus" (batch, with a "Satu item saja" way back). Transfer shows its two accounts right away because both are needed.
- The form starts on the account you used last time in that space and keeps it after saving, so most entries need no account tap. Before, the account and category were reset after every save.
- Removed: the "Ringkasan" box (the Simpan button already says it) and the long dropdown for Kategori.

### 💬 A tidier Chat
- The two unlabeled icons (＋ and the arrow) at the left of the Pribadi/group row are now one button with a name, **Grup**, at the end of the row. It opens "Buat grup baru" and "Gabung dengan undangan". Pribadi is first, as on the other tabs. The group settings gear now says "Pengaturan grup" when held.
- A voice or receipt entry now confirms the same way a typed one does. Before, the 5-second auto-save wrote the entry but showed only plain text and left the old "Ya, simpan / Ubah / Batal" buttons on screen (tapping them did nothing). Now it shows the same saved card, the month line and the undo button, and says "Disimpan otomatis".
- The "Saya tangkap" question is one line ("Pengeluaran Rp 35.000 · Makanan · hari ini · BCA") instead of five bullets, and "Oke, tidak dicatat" / "tidak disimpan" are one wording.

