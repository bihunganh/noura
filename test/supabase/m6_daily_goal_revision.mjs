import { PGlite } from '@electric-sql/pglite';
import { readFileSync, readdirSync } from 'node:fs';
import assert from 'node:assert/strict';

// Run a copy beside a local PGlite installation from the repository root.
// Only in-memory, synthetic users. No service configuration or network.
const db = new PGlite();
const A = '00000000-0000-4000-a000-000000000001';
const B = A.slice(0, -1) + '2';
const rows = async (sql, params = []) => (await db.query(sql, params)).rows;
const login = id => db.exec("reset role; set role authenticated; set test.uid='" + id + "'");
const today = "(clock_timestamp() at time zone 'Asia/Ho_Chi_Minh')::date";
const current = async () => (await rows(
  'select recorded_at::text as rev, daily_calories as kcal, protein_grams as protein ' +
  'from public.noura_daily_goals where effective_on <= ' + today +
  ' order by effective_on desc limit 1'
))[0];
const save = async (rev, kcal, id = A, offset = 0) => (await rows(
  'select public.noura_save_daily_goal($1,' + today + '+$2::int,$3,$4) as receipt',
  [id, offset, kcal, rev]
))[0].receipt;
const onboard = () => rows(`select public.complete_nutrition_onboarding(
  'weight_management','maintain_weight',null,'male',30::smallint,170,70,null,
  'sedentary',null,'noura-daily-plan-v2',1619.2,1943.04,1940,218,121,65,false,false)`);
const conflict = { code: '40001', message: 'Goal revision changed' };
const denied = { code: '42501' };
try {
  await db.exec(`create role anon; create role authenticated; create role service_role;
    create schema auth; create table auth.users(id uuid primary key);
    create function auth.uid() returns uuid language sql stable as
      $$select nullif(current_setting('test.uid',true),'')::uuid$$;
    grant usage on schema auth to authenticated;`);
  const dir = 'supabase/migrations/';
  for (const id of ['20260816000100', '20260821000100', '20260822000100',
                    '20260912000100', '20261214155000', '20261217001000', '20261217010354']) {
    const file = readdirSync(dir).find(x => x.startsWith(id));
    const migration = readFileSync(dir + file, 'utf8');
    await db.exec(id.startsWith('202612') ? 'begin;' + migration + 'commit;' : migration);
  }
  await db.exec(`insert into auth.users values ('${A}'),('${B}')`);
  await login(A);
  await onboard();
  const before = await current();
  assert.equal(before.kcal, 1940);
  const direct = () => rows(`insert into public.nutrition_daily_choices
    (user_id, effective_on, daily_calories) values ('${A}',${today},1680)
    on conflict (user_id, effective_on) do update set daily_calories=excluded.daily_calories`);
  await assert.rejects(direct(), denied);
  await assert.rejects(save(null, 1810), conflict);
  await assert.rejects(save(before.rev, 1810, B), denied);
  await assert.rejects(save(before.rev, 1810, A, -1), denied);
  await assert.rejects(save(before.rev, 1810, A, 1), denied);
  await assert.rejects(save(before.rev, 1200), {message: 'Invalid daily target'});
  assert.deepEqual(await current(), before);
  console.log('PASS first insert guard, null, owner, wrong days, bounds, rollback');

  // Same snapshot on both clients. Release the older request only after R2.
  const late = () => save(before.rev, 1680);
  const confirmed = await save(before.rev, 1810);
  assert.equal(confirmed.user_id, A);
  assert.equal(confirmed.daily_calories, 1810);
  assert.match(confirmed.effective_on, /^\d{4}-\d{2}-\d{2}$/);
  const after = await current();
  assert.equal(after.kcal, 1810);
  assert.equal(after.protein, 113);
  await assert.rejects(late(), conflict);
  await assert.rejects(save(before.rev, 1810), conflict);
  await assert.rejects(direct(), denied);
  await assert.rejects(rows('update public.nutrition_daily_choices set daily_calories=1680'), denied);
  assert.deepEqual(await current(), after);
  console.log('PASS R2=1810 then late R1=1680, replay and direct updates rejected, still 1810');

  await login(B);
  assert.equal(await current(), undefined);
  await assert.rejects(save(after.rev, 1800, B), denied);
  await onboard();
  assert.equal((await current()).kcal, 1940);
  await assert.rejects(save(after.rev, 1800, A), denied);
  await db.exec('reset role;set role anon');
  await assert.rejects(save(after.rev, 1800), denied);
  await login(A);
  const reset = await save(confirmed.recorded_at, 1940);
  assert.equal(reset.daily_calories, 1940);
  await assert.rejects(save(before.rev, 1680), conflict);
  await assert.rejects(save(after.rev, 1800), conflict);
  assert.equal((await current()).kcal, 1940);
  assert.equal((await rows('select count(*)::int n from nutrition_daily_choices'))[0].n, 1);
  console.log('PASS incomplete B, A/B isolation, anonymous, receipt roundtrip, reset, ABA');
  // Synthetic backdated plan only in this disposable fixture. No clock change.
  await db.exec(`reset role;
    update public.nutrition_goal_versions
    set recorded_at = clock_timestamp() - interval '1 day',
        effective_on = ${today}
    where user_id = '${B}'`);
  await login(B);
  const carried = await current();
  assert.equal(carried.kcal, 1940);
  const next = await save(carried.rev, 1830, B);
  assert.equal(next.daily_calories, 1830);
  await assert.rejects(save(carried.rev, 1850, B), conflict);
  assert.equal((await current()).kcal, 1830);
  await login(A);
  assert.equal((await current()).kcal, 1940);
  console.log('PASS previous-day revision accepted once, A still isolated');
} finally {
  await db.close();
}
