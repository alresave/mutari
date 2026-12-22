-- Public, read-only demonstration using only explicitly marked synthetic fixtures.
-- No customer rows, user IDs, email addresses, or individual answers are exposed.
create or replace function public.get_public_demo()
returns jsonb
language sql stable security definer
set search_path = public, extensions, pg_temp
as $$
  with demo_team as (
    select t.id, t.name, t.company_id
    from public.teams t join public.companies c on c.id = t.company_id
    where c.name = 'NovaTech' and c.website = 'https://novatech.dev'
      and t.name = 'Backend Team'
    order by t.id limit 1
  ), fixtures as (
    select p.id, p.name, p.photo_url, up.effective_vector
    from public.profiles p
    join auth.users u on u.id = p.id
    join public.user_mcp_profiles up on up.user_id = p.id
    join demo_team t on t.company_id = p.company_id
    where u.email like '%@demo.example.invalid'
      and u.raw_user_meta_data @> '{"demo_fixture":true}'::jsonb
      and (select count(*) from public.user_mcp_answers a where a.user_id = p.id) = 64
  ), members as (
    select f.* from fixtures f join public.team_members tm on tm.user_id = f.id
    join demo_team t on t.id = tm.team_id
  ), dimensions as (
    select idx, avg(value::double precision) as value
    from members m,
      unnest(string_to_array(trim(both '[]' from m.effective_vector::text), ',')::double precision[])
        with ordinality x(value, idx)
    group by idx
  ), team_vector as (
    select ('[' || string_agg(value::text, ',' order by idx) || ']')::extensions.vector as value
    from dimensions
  ), blocks as (
    select q.block_id, avg(a.value) as value
    from members m join public.user_mcp_answers a on a.user_id = m.id
    join public.mcp_questions q on q.id = a.question_id
    group by q.block_id
  ), best as (
    select f.name, f.photo_url,
      round((1 - (f.effective_vector <=> tv.value)) * 100)::integer as score
    from fixtures f cross join team_vector tv
    where tv.value is not null and extensions.vector_norm(tv.value) > 0
      and extensions.vector_norm(f.effective_vector) > 0
      and not exists (select 1 from members m where m.id = f.id)
    order by f.effective_vector <=> tv.value, f.id limit 1
  )
  select jsonb_build_object(
    'team_name', t.name,
    'member_count', (select count(*) from members),
    'block_averages', (select jsonb_object_agg(b.name, round((v.value * 100)::numeric, 1) order by b.id)
                       from blocks v join public.mcp_blocks b on b.id = v.block_id),
    'candidate', (select jsonb_build_object('name', name, 'photo', photo_url, 'score', score) from best)
  ) from demo_team t;
$$;
revoke all on function public.get_public_demo() from public;
grant execute on function public.get_public_demo() to anon, authenticated;
