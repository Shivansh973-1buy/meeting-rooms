# Meeting Rooms

Book the office meeting rooms (Pitch, Conference, Rainmaker, Connect, Dial) and see who's in them. Works in any browser and installs on phones and laptops like an app.

- **Sign-in:** an emailed 6-digit code or link, only for `@1buy.ai` addresses
- **Live:** every open copy of the app updates as soon as anyone books or cancels
- **No double bookings:** the database itself refuses two bookings that overlap in the same room
- **Cancel rules:** only the person who booked, or an admin, can change or cancel a booking (enforced by the database)
- **Admin page:** all bookings with filters, change/cancel/bulk-cancel anyone's booking, room settings, admin list
- **Installable:** add it to the home screen on Android and iPhone; it opens instantly, even on a weak connection

## What's in this repo

| Path | What it is |
|---|---|
| `public/` | The app: one page, the Supabase library, icons, the install manifest and service worker |
| `supabase/schema.sql` | The whole database setup: tables, rules, double-booking protection, live updates |
| `scripts/build.mjs` | Vercel build step: copies `public/` to `dist/` and writes your Supabase keys into `config.js` |
| `vercel.json` | Tells Vercel how to build and serve it |

## Setup (about 20 minutes)

1. **Create the Supabase project**
   supabase.com → **New project** → name it `meeting-rooms` → pick the region **Mumbai (ap-south-1)** → set a database password → **Create**.

2. **Run the database setup**
   Open `supabase/schema.sql` and change the first admin's email on the last line (`your.name@1buy.ai`) to your own work email.
   Supabase → **SQL Editor** → **New query** → paste the whole file → **Run**. You should see "Success. No rows returned".

3. **Turn on email sign-in with a code**
   Supabase → **Authentication** → **Sign In / Providers** → **Email**: make sure it's enabled, and that the email code length is **6**.
   Then **Authentication** → **Emails** → **Templates**. In both **Magic Link** and **Confirm signup**, replace the message with:

   ```html
   <h2>Your Meeting Rooms sign-in code</h2>
   <p>Your code is <strong style="font-size:24px;letter-spacing:4px">{{ .Token }}</strong></p>
   <p>Or <a href="{{ .ConfirmationURL }}">tap here to sign in</a>.</p>
   <p>If you didn't ask for this, you can ignore this email.</p>
   ```

   The code matters on iPhones: links open in Safari, not in the installed app.

4. **Connect an email sender (needed for the whole company)**
   Supabase's built-in sender is for testing only: it is heavily rate-limited and only delivers to people on your Supabase team.
   **Authentication** → **Emails** → **SMTP Settings** → enable custom SMTP and enter your provider's details (for example Resend, Brevo, Amazon SES, or your Google Workspace / Microsoft 365 SMTP). Use a sender such as `rooms@1buy.ai`.

5. **Copy the two keys**
   **Project Settings** → **API** (or **API Keys**): copy the **Project URL** and the **anon / publishable** key.
   Never use the `service_role` / secret key in the app.

6. **Deploy on Vercel**
   vercel.com → **Add New…** → **Project** → import this GitHub repo. Leave the framework as **Other**.
   Under **Environment Variables** add:

   ```
   SUPABASE_URL       = https://YOUR-PROJECT.supabase.co
   SUPABASE_ANON_KEY  = your anon / publishable key
   ALLOWED_DOMAIN     = 1buy.ai
   ```

   → **Deploy**. Note the address Vercel gives you, e.g. `https://meeting-rooms-1buy.vercel.app`.

7. **Tell Supabase the app's address**
   Supabase → **Authentication** → **URL Configuration**:
   - **Site URL:** your Vercel address
   - **Redirect URLs:** add `https://YOUR-APP.vercel.app/**`

   (If you add a custom domain later, add it here too.)

8. **Sign in and check**
   Open the Vercel address → enter your work email → type the code from the email. You should see the rooms and an **Admin** tab.

9. **Install it on your phone**
   - **Android (Chrome):** open the address → menu **⋮** → **Install app** (or tap the **Install app** button in the app).
   - **iPhone (Safari):** open the address → **Share** → **Add to Home Screen** → **Add**. Open it from the home screen and sign in with the code.
   - **Laptop (Chrome / Edge):** the install icon in the address bar, or the **Install app** button.

## Everyday admin

- **Add or remove admins:** Admin tab → **Admins** → add a work email. You can't remove yourself, so there's always at least one admin.
- **Room capacities, longest booking, opening hours:** Admin tab → **Room settings**.
- **Change or cancel anyone's booking:** Admin tab → filter → **Change** / **Cancel**, or tick several → **Cancel selected**.

## Updating the app

Push a change to the GitHub repo and Vercel redeploys it automatically. Installed apps pick up the new version the next time they're opened.

## Trying it on your computer

```
SUPABASE_URL=https://YOUR-PROJECT.supabase.co SUPABASE_ANON_KEY=your-key npm run build
npx serve dist
```

Then open the address it prints (use `localhost`, which counts as secure, so installing works too). Add `http://localhost:3000/**` to Supabase's Redirect URLs if you want email links to work locally.

## Checklist

- [ ] Supabase project created (Mumbai region)
- [ ] `schema.sql` run with your email as the first admin
- [ ] Email templates show `{{ .Token }}` (Magic Link and Confirm signup)
- [ ] Custom SMTP connected so everyone gets their codes
- [ ] Vercel project imported with `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `ALLOWED_DOMAIN`
- [ ] Supabase Site URL and Redirect URLs set to the Vercel address
- [ ] Signed in, Admin tab visible
- [ ] Installed on an Android phone and an iPhone
