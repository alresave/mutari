-- Answers are submitted atomically through the authenticated RPC.
revoke insert, update, delete on public.user_mcp_answers from public, anon, authenticated;

create or replace function public.submit_mcp_answers(answers jsonb)
returns void language plpgsql security definer set search_path = public as $$
declare
  expected_count integer;
  submitted_count integer;
  distinct_count integer;
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;
  if jsonb_typeof(answers) is distinct from 'array' then
    raise exception 'answers must be an array';
  end if;
  select count(*) into expected_count from public.mcp_questions;
  if expected_count <> 64 then raise exception 'questionnaire is not configured'; end if;
  select count(*), count(distinct item.question_id)
    into submitted_count, distinct_count
  from jsonb_to_recordset(answers) as item(question_id bigint, value double precision);
  if submitted_count <> expected_count or distinct_count <> expected_count then
    raise exception 'answer every question exactly once';
  end if;
  if exists (
    select 1 from jsonb_to_recordset(answers) as item(question_id bigint, value double precision)
    left join public.mcp_questions q on q.id = item.question_id
    where q.id is null or item.value is null or item.value < 0 or item.value > 1
       or item.value in ('NaN'::float8, 'Infinity'::float8, '-Infinity'::float8)
  ) then raise exception 'invalid question or answer'; end if;

  insert into public.user_mcp_answers (user_id, question_id, value, updated_at)
  select auth.uid(), item.question_id, item.value, now()
  from jsonb_to_recordset(answers) as item(question_id bigint, value double precision)
  on conflict (user_id, question_id) do update set value = excluded.value, updated_at = now();
  perform public.rebuild_mcp_profile(auth.uid());
end;
$$;

-- A neutral vector has no cosine similarity; represent it as unavailable.
create or replace function public.get_mcp_matches(match_limit integer default 50)
returns table(user_id uuid, name text, photo_url text, score integer)
language sql stable security definer set search_path = public, extensions as $$
  select candidate.user_id, profile.name, profile.photo_url,
    case when extensions.vector_norm(source.effective_vector) = 0
           or extensions.vector_norm(candidate.effective_vector) = 0 then null
         else round((1 - (candidate.effective_vector <=> source.effective_vector)) * 100)::integer end
  from public.user_mcp_profiles source
  join public.user_mcp_profiles candidate on candidate.user_id <> source.user_id
  join public.profiles profile on profile.id = candidate.user_id
  where source.user_id = auth.uid()
    and profile.company_id is not distinct from (select company_id from public.profiles where id = auth.uid())
    and (select count(*) from public.user_mcp_answers a where a.user_id = source.user_id) = 64
    and (select count(*) from public.user_mcp_answers a where a.user_id = candidate.user_id) = 64
  order by candidate.effective_vector <=> source.effective_vector nulls last
  limit greatest(1, least(match_limit, 100));
$$;

revoke execute on function public.submit_mcp_answers(jsonb) from public, anon;
revoke execute on function public.get_mcp_matches(integer) from public, anon;
grant execute on function public.submit_mcp_answers(jsonb), public.get_mcp_matches(integer) to authenticated;

create or replace function public.admin_get_company_candidates()
returns table(user_id uuid, name text, photo_url text, profile_complete boolean, team_count bigint)
language sql stable security definer set search_path = public as $$
  select p.id, p.name, p.photo_url,
    exists(select 1 from public.user_mcp_profiles up where up.user_id = p.id)
      and (select count(*) from public.user_mcp_answers a where a.user_id = p.id) = 64,
    count(tm.team_id)
  from public.profiles p
  left join public.team_members tm on tm.user_id = p.id
  where public.is_admin()
    and p.company_id = (select company_id from public.profiles where id = auth.uid())
  group by p.id, p.name, p.photo_url
  order by 4 desc, p.name;
$$;

create or replace function public.admin_get_team_members(target_team bigint)
returns table(user_id uuid, name text, photo_url text, member_role text, profile_complete boolean)
language sql stable security definer set search_path = public as $$
  select p.id, p.name, p.photo_url, tm.role,
    exists(select 1 from public.user_mcp_profiles up where up.user_id = p.id)
      and (select count(*) from public.user_mcp_answers a where a.user_id = p.id) = 64
  from public.team_members tm
  join public.profiles p on p.id = tm.user_id
  where public.is_admin() and tm.team_id = target_team
    and exists (
      select 1 from public.teams t
      join public.profiles caller on caller.id = auth.uid()
      where t.id = target_team and t.company_id = caller.company_id
    )
  order by p.name;
$$;
