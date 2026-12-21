-- Descriptive what-if comparison of existing and hypothetical team vectors.
create function public.simulate_team_membership(target_team bigint, candidate uuid)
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
    where tm.team_id = target_team
      and (select count(*) from public.user_mcp_answers a where a.user_id = tm.user_id) = 64
      and extensions.vector_norm(up.effective_vector) > 0
  ), current_pairs as (
    select 1 - (a.vector <=> b.vector) as similarity
    from members a join members b on a.user_id < b.user_id
  ), candidate_pairs as (
    select 1 - (m.vector <=> candidate_vector) as similarity
    from members m where extensions.vector_norm(candidate_vector) > 0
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
