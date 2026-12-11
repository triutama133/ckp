# ARCHIVED — do not deploy

This Node/Express scaffold was an early VPS prototype. **It has no authentication**
(anyone who can reach it can create invites or change group membership). The app
uses Supabase with row-level security and Edge Functions instead. Kept only as
reference for `docs/06-vps-migration-guide.md`; if you ever revive it, add JWT
checks to every route first.
