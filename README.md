# Lirafotboll

A booking app for amateur football. An organiser creates a game, shares one link in a forum or group chat, and players join, pay with Swish and chat inside the game.

## What works (Phase 1)

- **Game page** from a short link (`/g/abc12345`): pitch, time, format, surface, level, price per player, spots left, waitlist, organiser, notes and the cancellation rule. Readable without an account.
- **Sign in** with Google or an email link (Supabase Auth). A profile is created from the Google name.
- **Join, cancel, waitlist.** Full games put you on the waitlist; when someone cancels, the first person on the waitlist moves up automatically.
- **Bring a friend:** up to three guests on your booking. Guests leave with you.
- **Cancellation policy:** free until N hours before kickoff. Cancel later and you still owe your share, unless the waitlist fills your spot.
- **Swish:** a prefilled payment (number, amount, message with the game code and your name). On a phone it opens the Swish app; on a computer it shows a QR code. The organiser ticks payments off.
- **Organiser tools:** mark paid or free, remove a player, change the number of spots, cancel the game, see who owes a late-cancel fee and who should get a refund.
- **Chat** inside each game, live, for the organiser and players.
- **Sharing:** copy link, copy a ready forum post, add to calendar (.ics with a 2-hour reminder), and a share image for forum and Messenger previews.
- **Profile:** name, level 1 to 5, position, Swish number, games played and late cancellations.
- **Swedish and English**, Swedish by default.

## Setup

### 1. Supabase

1. Create a project at [supabase.com](https://supabase.com) (the free tier is enough). Pick the Stockholm (eu-north-1) region.
2. In **SQL Editor**, paste and run `supabase/migrations/20261221000000_init.sql`. Or with the Supabase CLI: `supabase link` then `supabase db push`.
3. In **Project Settings > API**, copy the project URL and the publishable (anon) key.

### 2. Google sign-in

1. In [Google Cloud Console](https://console.cloud.google.com/apis/credentials), create an **OAuth client ID** of type *Web application*.
2. Add the redirect URI Supabase shows under **Authentication > Sign In / Providers > Google** (it looks like `https://<project>.supabase.co/auth/v1/callback`).
3. Paste the client ID and secret into that Supabase Google provider page and enable it.
4. Under **Authentication > URL Configuration**, set the Site URL to your site, and add `http://localhost:3000/**` and your production URL followed by `/**` as redirect URLs.

### 3. Run it

```bash
cp .env.example .env.local   # fill in the values from step 1
npm install
npm run dev
```

Open http://localhost:3000.

### 4. Deploy

Import the repository in [Vercel](https://vercel.com), add the three variables from `.env.example`, and deploy. Then add the Vercel URL to Supabase's redirect URLs.

## Tests

```bash
npm run test:db     # booking rules against Postgres (PGlite), no Supabase needed
npm run typecheck
npm run lint
```

## How it is built

- Next.js (App Router) with server actions, Tailwind CSS.
- Supabase: Postgres, Auth, Realtime (chat).
- Every booking change runs in a Postgres function (`join_game`, `leave_game`, `remove_player`, `set_capacity`, `set_payment_status`, `cancel_game`). Each locks the game row, so two players can never take the last spot at once, and the waitlist and late-cancel rules live in one place.
- Row level security: games, rosters and names are readable by anyone with the link. Only the organiser can change a game; chat is for the organiser and players; Swish numbers on profiles are private.

## Swish

The app uses prefilled payments to a private Swish number, so no company or merchant agreement is needed, and no money passes through the app. The cost is that the app can't see whether a payment went through, so the organiser marks it paid.

Automatic confirmation needs Swish Handel, which requires a company or association with an organisation number and a bank agreement. That is planned for a later phase.

**Test the Swish button and QR code on real phones before launch.** The link and QR formats in `src/lib/swish.ts` follow what the Swish app reads, but they are not part of a published API for private numbers.

## Not yet built

Reminders by email or push, recurring games, groups, minimum players with auto-cancel, goalkeeper slots, no-show strikes, peer level ratings, team balancer. See the product plan.
