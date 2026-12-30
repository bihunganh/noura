-- Deploy with the matching client. The 8042 direct write path must stop
-- at cutover, otherwise an old client could undo a confirmed revision.
set local lock_timeout = '3s';
set local statement_timeout = '12s';

revoke insert, update on public.nutrition_daily_choices from public, anon, authenticated;
revoke insert (user_id, effective_on, daily_calories),
       update (user_id, effective_on, daily_calories)
  on public.nutrition_daily_choices from public, anon, authenticated;

create function public.noura_save_daily_goal(
  p_owner uuid,
  p_day date,
  p_kcal integer,
  p_expected_recorded_at timestamptz
) returns jsonb
language plpgsql volatile security definer
set search_path = ''
as $$
declare
  actor uuid := auth.uid();
  revision timestamptz;
  saved public.nutrition_daily_choices%rowtype;
begin
  if actor is null or p_owner is distinct from actor or
     p_day is distinct from (clock_timestamp() at time zone 'Asia/Ho_Chi_Minh')::date then
    raise exception 'Invalid goal scope' using errcode = '42501';
  end if;

  -- Serialize even the first choice of a day. Onboarding updates the same
  -- parent row. The subsequent SELECT needs a fresh READ COMMITTED snapshot.
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'Goal write requires read committed' using errcode = '25000';
  end if;
  perform 1 from public.nutrition_targets where user_id = actor for update;
  if not found or p_day <> (clock_timestamp() at time zone 'Asia/Ho_Chi_Minh')::date then
    raise exception 'Invalid goal scope' using errcode = '42501';
  end if;

  select g.recorded_at into revision
    from public.noura_daily_goals g
   where g.user_id = actor and g.effective_on <= p_day
   order by g.effective_on desc limit 1;
  if revision is null or revision is distinct from p_expected_recorded_at then
    raise exception 'Goal revision changed' using errcode = '40001';
  end if;

  -- Existing trigger verifies scope, computes macros, and stamps the write.
  insert into public.nutrition_daily_choices (user_id, effective_on, daily_calories)
  values (actor, p_day, p_kcal)
  on conflict (user_id, effective_on) do update
     set daily_calories = excluded.daily_calories
  returning * into strict saved;

  -- A clock collision or backward jump must not reuse a revision.
  if saved.recorded_at <= revision then
    raise exception 'Goal revision changed' using errcode = '40001';
  end if;
  return jsonb_build_object('user_id', saved.user_id,
                            'effective_on', saved.effective_on,
                            'daily_calories', saved.daily_calories,
                            'recorded_at', saved.recorded_at);
end;
$$;

revoke all on function public.noura_save_daily_goal(uuid,date,integer,timestamptz)
  from public, anon, authenticated, service_role;
grant execute on function public.noura_save_daily_goal(uuid,date,integer,timestamptz)
  to authenticated;
