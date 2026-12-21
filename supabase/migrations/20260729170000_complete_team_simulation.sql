-- Descriptive what-if comparison of existing and hypothetical team vectors.
create or replace function public.simulate_team_membership(target_team bigint, candidate uuid)
returns jsonb language plpgsql stable security definer set search_path = public, extensions as $$
declare
  candidate_vector extensions.vector(64);
  result jsonb;
begin
  if auth.uid() is null or not public.can_access_team(target_team) then
    raise exception 'team access denied';
  end if;
  if exists (select 1 from public.team_members where team_id = target_team and user_id = candidate) then
    raise exception 'candidate is already a team member';
  end if;
  select up.effective_vector into candidate_vector
  from public.user_mcp_profiles up
  join public.profiles p on p.id = up.user_id
  join public.teams t on t.id = target_team and p.company_id = t.company_id
  where up.user_id = candidate
    and (select count(*) from public.user_mcp_answers a where a.user_id = candidate) = 64;
  if candidate_vector is null then raise exception 'candidate unavailable or questionnaire incomplete'; end if;

  with members as (
    select tm.user_id, up.effective_vector as vector
    from public.team_members tm
    join public.user_mcp_profiles up on up.user_id = tm.user_id
    join public.profiles mp on mp.id = tm.user_id
    join public.teams mt on mt.id = tm.team_id and mt.company_id = mp.company_id
    where tm.team_id = target_team
      and (select count(*) from public.user_mcp_answers a where a.user_id = tm.user_id) = 64
      and extensions.vector_norm(up.effective_vector) > 0
  ), current_pairs as (
    select 1 - (a.vector <=> b.vector) as similarity
    from members a join members b on a.user_id < b.user_id
  ), candidate_pairs as (
    select 1 - (m.vector <=> candidate_vector) as similarity
    from members m where extensions.vector_norm(candidate_vector) > 0
  ), block_components as (
    select b.id, b.name, m.user_id,
      sum(m.values[i] * c.values[i]) as dot,
      sum(m.values[i] * m.values[i]) as member_norm,
      sum(c.values[i] * c.values[i]) as candidate_norm
    from public.mcp_blocks b
    cross join lateral generate_series((b.id - 1) * 8 + 1, b.id * 8) i
    cross join lateral (select string_to_array(trim(both '[]' from candidate_vector::text), ',')::double precision[] as values) c
    cross join lateral (select user_id, string_to_array(trim(both '[]' from vector::text), ',')::double precision[] as values from members) m
    group by b.id, b.name, m.user_id
  ), block_scores as (
    select id, name, round((100 * avg(case when member_norm > 0 and candidate_norm > 0
      then greatest(-1.0, least(1.0, dot / sqrt(member_norm * candidate_norm))) end))::numeric, 1) as score
    from block_components group by id, name
  ), averages as (
    select (select count(*) from public.team_members where team_id = target_team) as total_members,
      (select count(*) from members) as comparable_members,
      (select avg(similarity) from current_pairs) as before_value,
      (select avg(similarity) from candidate_pairs) as candidate_value,
      (select avg(similarity) from (select similarity from current_pairs union all select similarity from candidate_pairs) pairs) as after_value
  )
  select jsonb_build_object(
    'team_id', target_team, 'candidate_id', candidate,
    'total_members', total_members, 'comparable_members', comparable_members,
    'candidate_comparable', extensions.vector_norm(candidate_vector) > 0,
    'block_similarities', (select jsonb_object_agg(b.name, bs.score order by b.id) from public.mcp_blocks b left join block_scores bs on bs.id = b.id),
    'current_similarity', round((before_value * 100)::numeric, 1),
    'candidate_similarity', round((candidate_value * 100)::numeric, 1),
    'simulated_similarity', case when candidate_value is null then null else round((after_value * 100)::numeric, 1) end,
    'difference', case when candidate_value is null or before_value is null then null else round(((after_value - before_value) * 100)::numeric, 1) end
  ) into result from averages;
  return result;
end;
$$;
revoke execute on function public.simulate_team_membership(bigint, uuid) from public, anon;
grant execute on function public.simulate_team_membership(bigint, uuid) to authenticated;

-- Keep complete candidates selectable when no meaningful team vector exists.
create or replace function public.get_team_matches(target_team bigint, match_limit integer default 50)
returns table(user_id uuid, name text, photo text, score integer)
language sql stable security definer set search_path = public, extensions as $$
  with dimensions as (
    select idx, avg(value::double precision) as value
    from public.team_members tm
    join public.profiles member on member.id = tm.user_id
    join public.teams t on t.id = tm.team_id and t.company_id = member.company_id
    join public.user_mcp_profiles up on up.user_id = tm.user_id,
      unnest(string_to_array(trim(both '[]' from up.effective_vector::text), ',')::double precision[]) with ordinality x(value, idx)
    where tm.team_id = target_team
      and (select count(*) from public.user_mcp_answers a where a.user_id = tm.user_id) = 64
    group by idx
  ), team_vector as (
    select ('[' || string_agg(value::text, ',' order by idx) || ']')::extensions.vector as value from dimensions
  )
  select up.user_id, p.name, p.photo_url,
    case when tv.value is null or extensions.vector_norm(tv.value) = 0 or extensions.vector_norm(up.effective_vector) = 0 then null
      else round((1 - (up.effective_vector <=> tv.value)) * 100)::integer end
  from public.user_mcp_profiles up join public.profiles p on p.id = up.user_id cross join team_vector tv
  where public.can_access_team(target_team)
    and p.company_id = (select company_id from public.teams where id = target_team)
    and (select count(*) from public.user_mcp_answers a where a.user_id = up.user_id) = 64
    and not exists (select 1 from public.team_members tm where tm.team_id = target_team and tm.user_id = up.user_id)
  order by 4 desc nulls last, up.user_id
  limit greatest(1, least(coalesce(match_limit, 50), 100));
$$;
