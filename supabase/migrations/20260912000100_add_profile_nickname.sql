begin;

alter table public.profiles
add column nickname text null,
add constraint profiles_nickname_valid
check (
  nickname is null
  or pg_catalog.char_length(
    pg_catalog.regexp_replace(
      nickname,
      '^[[:space:]]+|[[:space:]]+$',
      '',
      'g'
    )
  ) between 2 and 24
);

create function public.set_profile_nickname(p_nickname text)
returns text
language plpgsql
volatile
parallel unsafe
called on null input
security definer
not leakproof
set search_path = ''
as $function$
declare
  v_user_id uuid := auth.uid();
  v_nickname text := pg_catalog.regexp_replace(
    p_nickname,
    '^[[:space:]]+|[[:space:]]+$',
    '',
    'g'
  );
begin
  if v_user_id is null then
    raise exception using
      errcode = '28000',
      message = 'authentication required';
  end if;

  if p_nickname is null
    or pg_catalog.char_length(v_nickname) not between 2 and 24
  then
    raise exception using
      errcode = '22023',
      message = 'invalid nickname';
  end if;

  update public.profiles as profile
  set nickname = v_nickname
  where profile.id = v_user_id
    and profile.nickname is distinct from v_nickname;

  if not found and not exists (
    select 1
    from public.profiles as profile
    where profile.id = v_user_id
  ) then
    raise exception using
      errcode = '23503',
      message = 'profile unavailable';
  end if;

  return v_nickname;
end;
$function$;

alter function public.set_profile_nickname(text) owner to postgres;

revoke all privileges on function public.set_profile_nickname(text)
from public;
revoke all privileges on function public.set_profile_nickname(text)
from anon;
revoke all privileges on function public.set_profile_nickname(text)
from authenticated;
revoke all privileges on function public.set_profile_nickname(text)
from service_role;
grant execute on function public.set_profile_nickname(text)
to authenticated;
grant execute on function public.set_profile_nickname(text)
to service_role;

commit;
