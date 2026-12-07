# Password reset with a verification code

Users reset a forgotten password by typing a 6-digit code from an email. There
is no link to click, so no deep link or redirect URL is involved.

```
Lupa password? → email → "Kirim kode" → type the 6 digits → new password → login
```

The same screen is used from Settings → Keamanan → Reset password (email is
prefilled and the user stays logged in).

## Supabase setup (required, once)

The app calls `resetPasswordForEmail` and then `verifyOTP(type: recovery)`.
The code only reaches the user if the email template prints it.

1. Dashboard → **Authentication → Emails** (under NOTIFICATIONS) → **Reset
   Password** template (older dashboards: Authentication → Email Templates).
2. Set the subject and body so they contain `{{ .Token }}`:

   **Subject:** `Kode reset password Catatan Keuangan Pintar`

   **Body (HTML):**

   ```html
   <h2>Reset password</h2>
   <p>Masukkan kode ini di aplikasi untuk membuat password baru:</p>
   <p style="font-size:32px;font-weight:bold;letter-spacing:8px">{{ .Token }}</p>
   <p>Kode berlaku sebentar. Jika kamu tidak meminta ini, abaikan email ini.
   Jangan bagikan kode ke siapa pun.</p>
   ```

3. **Authentication → Sign In / Providers → Email** (click the Email row to
   expand it): set **Email OTP Expiration** to `600` (10 minutes) and
   **Email OTP Length** to `6`, then save. The app accepts exactly 6 digits.

Do not use `{{ .ConfirmationURL }}` in this template; that is the link flow.

## Sending email to real users (important)

Supabase's built-in email sender is meant for testing only: it has a very low
send limit and only delivers to addresses of your own project team. Anyone
else will never receive the code.

Before real users sign up, set up your own SMTP:
**Authentication → Emails → SMTP Settings**, with a provider such as Resend,
Brevo or SendGrid (all have free tiers), and verify your sender domain.

## How it behaves

- Typing the 6th digit verifies automatically.
- "Kirim ulang kode" is locked for 60 seconds (Supabase also rate-limits).
- Unknown emails get no error and no email (Supabase does this on purpose so
  nobody can discover which emails have accounts).
- Verifying a code opens a short Supabase session. After the new password is
  saved it is closed again and the user logs in normally, so the normal login
  steps (user switch check, first sync) always run. Leaving the screen halfway
  also closes it.

## Code map

- `lib/screens/forgot_password_screen.dart`: the three steps
- `lib/services/password_reset_api.dart`: backend interface (faked in tests)
- `lib/services/auth_service.dart`: `requestPasswordResetCode`,
  `verifyPasswordResetCode`, `updatePassword`, `endAuthSession`
- `lib/services/auth_errors.dart`: Indonesian error messages
- Tests: `test/screens/forgot_password_screen_test.dart`,
  `test/services/auth_errors_test.dart`

The older link screen (`reset_password_screen.dart`, `/reset-password` route and
the `ckp://` handler in `main.dart`) was unused by this flow and has been removed.
