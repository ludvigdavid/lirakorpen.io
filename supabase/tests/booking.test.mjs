// Runs the migration in PGlite (Postgres in WebAssembly) with a small stand-in
// for Supabase's auth schema, then checks the booking rules.
// Run: npm run test:db
import { PGlite } from "@electric-sql/pglite";
import { readFileSync, readdirSync } from "node:fs";
import { join as pathJoin, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import assert from "node:assert/strict";
import { test } from "node:test";

const here = dirname(fileURLToPath(import.meta.url));
const migrationsDir = pathJoin(here, "..", "migrations");

const SUPABASE_STUB = `
  create role anon nologin;
  create role authenticated nologin;
  create schema auth;
  create table auth.users (id uuid primary key, email text, raw_user_meta_data jsonb default '{}');
  create function auth.uid() returns uuid language sql stable as $$
    select nullif(current_setting('test.uid', true), '')::uuid
  $$;
  create publication supabase_realtime;
  grant usage on schema public to anon, authenticated;
  alter default privileges in schema public grant all on tables to anon, authenticated;
`;

const U = {
  org: "00000000-0000-0000-0000-000000000001",
  a: "00000000-0000-0000-0000-00000000000a",
  b: "00000000-0000-0000-0000-00000000000b",
  c: "00000000-0000-0000-0000-00000000000c",
  d: "00000000-0000-0000-0000-00000000000d",
};

async function setup() {
  const db = new PGlite();
  await db.exec(SUPABASE_STUB);
  for (const f of readdirSync(migrationsDir).sort()) {
    await db.exec(readFileSync(pathJoin(migrationsDir, f), "utf8"));
  }
  for (const [name, id] of Object.entries(U)) {
    await db.query(
      "insert into auth.users (id, email, raw_user_meta_data) values ($1, $2, $3)",
      [id, `${name}@example.com`, { full_name: `Player ${name.toUpperCase()}` }],
    );
  }
  return db;
}

const as = (db, uid) => db.query("select set_config('test.uid', $1, false)", [uid ?? ""]);

async function newGame(db, { capacity = 2, hoursAhead = 72, price = 100, freeCancel = 24 } = {}) {
  await as(db, U.org);
  const { rows } = await db.query(
    `insert into games (organiser_id, title, venue, starts_at, capacity, price_sek, pitch_cost_sek, free_cancel_hours)
     values ($1, 'Tuesday 7v7', 'Heden', now() + make_interval(hours => $2::int), $3::int, $4::int, $4::int * $3::int, $5::int)
     returning *`,
    [U.org, hoursAhead, capacity, price, freeCancel],
  );
  return rows[0];
}

async function join(db, uid, gameId, guest = null) {
  await as(db, uid);
  const { rows } = await db.query("select * from join_game($1, $2)", [gameId, guest]);
  return rows[0];
}

async function leave(db, uid, bookingId) {
  await as(db, uid);
  const { rows } = await db.query("select * from leave_game($1)", [bookingId]);
  return rows[0];
}

const statusOf = async (db, id) =>
  (await db.query("select status, owes_late_fee from bookings where id = $1", [id])).rows[0];

test("profile is created from the Google name", async () => {
  const db = await setup();
  const { rows } = await db.query("select display_name from profiles where id = $1", [U.a]);
  assert.equal(rows[0].display_name, "Player A");
});

test("join fills spots, then waitlist, and blocks double join", async () => {
  const db = await setup();
  const g = await newGame(db, { capacity: 2 });
  assert.equal((await join(db, U.a, g.id)).status, "confirmed");
  assert.equal((await join(db, U.b, g.id)).status, "confirmed");
  assert.equal((await join(db, U.c, g.id)).status, "waitlisted");
  await assert.rejects(join(db, U.a, g.id), /already_joined/);
});

test("signed-out users cannot join", async () => {
  const db = await setup();
  const g = await newGame(db);
  await assert.rejects(join(db, null, g.id), /not_signed_in/);
});

test("leaving early promotes the waitlist and costs nothing", async () => {
  const db = await setup();
  const g = await newGame(db, { capacity: 2, hoursAhead: 72 });
  const a = await join(db, U.a, g.id);
  await join(db, U.b, g.id);
  const c = await join(db, U.c, g.id);
  const left = await leave(db, U.a, a.id);
  assert.equal(left.status, "cancelled");
  assert.equal(left.owes_late_fee, false);
  assert.equal((await statusOf(db, c.id)).status, "confirmed");
});

test("late cancel owes a fee only when nobody takes the spot", async () => {
  const db = await setup();
  const g = await newGame(db, { capacity: 2, hoursAhead: 3, freeCancel: 24 });
  const a = await join(db, U.a, g.id);
  const b = await join(db, U.b, g.id);
  const c = await join(db, U.c, g.id); // waitlisted
  const aLeft = await leave(db, U.a, a.id); // c takes the spot
  assert.equal(aLeft.owes_late_fee, false);
  assert.equal((await statusOf(db, c.id)).status, "confirmed");
  const bLeft = await leave(db, U.b, b.id); // nobody left on the waitlist
  assert.equal(bLeft.owes_late_fee, true);
});

test("guests need a host in the game, and leave with the host", async () => {
  const db = await setup();
  const g = await newGame(db, { capacity: 3 });
  await assert.rejects(join(db, U.a, g.id, "Erik"), /join_before_guest/);
  const a = await join(db, U.a, g.id);
  const guest = await join(db, U.a, g.id, "Erik");
  assert.equal(guest.status, "confirmed");
  const d = await join(db, U.d, g.id);
  const waiting = await join(db, U.b, g.id);
  assert.equal(d.status, "confirmed");
  assert.equal(waiting.status, "waitlisted");
  await leave(db, U.a, a.id);
  assert.equal((await statusOf(db, guest.id)).status, "cancelled");
  assert.equal((await statusOf(db, waiting.id)).status, "confirmed");
});

test("only the player can leave their own booking", async () => {
  const db = await setup();
  const g = await newGame(db);
  const a = await join(db, U.a, g.id);
  await assert.rejects(leave(db, U.b, a.id), /booking_not_found/);
});

test("organiser marks paid, removes players and cancels; others cannot", async () => {
  const db = await setup();
  const g = await newGame(db, { capacity: 2 });
  const a = await join(db, U.a, g.id);
  await join(db, U.b, g.id);
  const c = await join(db, U.c, g.id); // waitlisted

  await as(db, U.b);
  await assert.rejects(db.query("select set_payment_status($1, 'paid')", [a.id]), /not_organiser/);

  await as(db, U.org);
  await db.query("select set_payment_status($1, 'paid')", [a.id]);
  const paid = await db.query("select payment_status from bookings where id = $1", [a.id]);
  assert.equal(paid.rows[0].payment_status, "paid");

  await db.query("select remove_player($1)", [a.id]);
  assert.equal((await statusOf(db, a.id)).status, "removed");
  assert.equal((await statusOf(db, c.id)).status, "confirmed");

  await db.query("select cancel_game($1)", [g.id]);
  await assert.rejects(join(db, U.d, g.id), /game_cancelled/);
});

test("raising capacity pulls players off the waitlist", async () => {
  const db = await setup();
  const g = await newGame(db, { capacity: 2 });
  await join(db, U.a, g.id);
  await join(db, U.b, g.id);
  const c = await join(db, U.c, g.id);
  assert.equal(c.status, "waitlisted");
  await as(db, U.org);
  await assert.rejects(db.query("select set_capacity($1, 2 - 1)", [g.id]), /capacity_below_confirmed|check/);
  await db.query("select set_capacity($1, 3)", [g.id]);
  assert.equal((await statusOf(db, c.id)).status, "confirmed");
});

test("chat is open to members only", async () => {
  const db = await setup();
  const g = await newGame(db);
  await join(db, U.a, g.id);
  await db.exec("set role authenticated");
  try {
    await as(db, U.a);
    await db.query("insert into messages (game_id, user_id, body) values ($1, $2, 'Hej!')", [g.id, U.a]);
    await as(db, U.c);
    await assert.rejects(
      db.query("insert into messages (game_id, user_id, body) values ($1, $2, 'spam')", [g.id, U.c]),
      /row-level security/,
    );
    const seen = await db.query("select count(*)::int as n from messages");
    assert.equal(seen.rows[0].n, 0);
    await as(db, U.org);
    const org = await db.query("select count(*)::int as n from messages");
    assert.equal(org.rows[0].n, 1);
  } finally {
    await db.exec("reset role");
  }
});

test("Swish numbers on profiles are private", async () => {
  const db = await setup();
  await as(db, U.org);
  await db.query("update profiles set swish_number = '0701234567' where id = $1", [U.org]);
  await db.exec("set role authenticated");
  try {
    await assert.rejects(db.query("select swish_number from profiles"), /permission denied/);
    const own = await db.query("select my_swish_number() as n");
    assert.equal(own.rows[0].n, "0701234567");
  } finally {
    await db.exec("reset role");
  }
});
