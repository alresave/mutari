-- Run after the migrations and demo seed in a disposable database.
begin;
set local role anon;
do $$
declare demo jsonb; candidate jsonb;
begin
  demo := public.get_public_demo_analysis();
  if demo->>'team_name' <> 'Backend Team' or (demo->>'member_count')::integer <> 5 then
    raise exception 'unexpected demo team: %', demo;
  end if;
  if (select count(*) from jsonb_object_keys(demo->'block_averages')) <> 8 or jsonb_array_length(demo->'candidates') <> 5 then
    raise exception 'missing demo blocks or candidates: %', demo;
  end if;
  for candidate in select * from jsonb_array_elements(demo->'candidates') loop
    if candidate->>'candidate_similarity' is null or candidate->>'simulated_similarity' is null
       or candidate->>'difference' is null or candidate ? 'id' then
      raise exception 'invalid candidate: %', candidate;
    end if;
    if abs(((candidate->>'simulated_similarity')::numeric - (demo->>'current_similarity')::numeric) - (candidate->>'difference')::numeric) > 0.11 then
      raise exception 'invalid simulation difference: %', candidate;
    end if;
  end loop;
  if demo::text like '%@%' then raise exception 'email exposed in demo'; end if;
end $$;
rollback;
-- Compare the public simulation against the same production team RPC.
begin;
do $$
declare t bigint; member_id uuid; candidate_id uuid; expected jsonb; actual jsonb; candidate_name text;
begin
  select teams.id into t from public.teams teams join public.companies c on c.id=teams.company_id where teams.name='Backend Team' and c.website='https://novatech.dev';
  select tm.user_id into member_id from public.team_members tm where tm.team_id=t limit 1;
  perform set_config('request.jwt.claim.sub',member_id::text,true);
  actual := public.get_public_demo_analysis();
  candidate_name := actual->'candidates'->0->>'name';
  select p.id into candidate_id from public.profiles p join auth.users u on u.id=p.id where p.name=candidate_name and u.email like '%@demo.example.invalid';
  expected := public.simulate_team_membership(t,candidate_id);
  if expected->'current_similarity' <> actual->'current_similarity'
    or expected->'candidate_similarity' <> actual->'candidates'->0->'candidate_similarity'
    or expected->'simulated_similarity' <> actual->'candidates'->0->'simulated_similarity'
    or expected->'difference' <> actual->'candidates'->0->'difference' then
    raise exception 'public and private simulations differ: % vs %', actual, expected;
  end if;
end $$;
rollback;
-- A real account in the same company/team must never affect or appear in the demo.
begin;
do $$
declare before_data jsonb; after_data jsonb; fixture_company bigint; fixture_team bigint;
begin
  before_data := public.get_public_demo_analysis();
  select t.company_id, t.id into fixture_company, fixture_team from public.teams t
  join public.companies c on c.id=t.company_id where c.website='https://novatech.dev' and t.name='Backend Team';
  insert into auth.users(id,email,raw_user_meta_data) values ('00000000-0000-4000-8000-000000000777','actual-user@example.com','{"name":"Private Person", "demo_fixture":true}');
  perform set_config('app.allow_company_join','true',true);
  update public.profiles set company_id=fixture_company where id='00000000-0000-4000-8000-000000000777';
  insert into public.team_members(team_id,user_id) values(fixture_team,'00000000-0000-4000-8000-000000000777');
  perform set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000777',true);
  perform public.submit_mcp_answers(jsonb_agg(jsonb_build_object('question_id',id,'value',0.8))) from public.mcp_questions;
  after_data := public.get_public_demo_analysis();
  if before_data <> after_data then raise exception 'non-demo account changed or leaked in public demo'; end if;
end $$;
rollback;
