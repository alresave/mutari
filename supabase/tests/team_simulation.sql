-- Run transactionally; fixture changes roll back.
begin;

insert into auth.users (id, email, raw_user_meta_data) values
 ('00000000-0000-4000-8000-000000000111', 'sim-111@example.invalid', '{}'),
 ('00000000-0000-4000-8000-000000000222', 'sim-222@example.invalid', '{}'),
 ('00000000-0000-4000-8000-000000000333', 'sim-333@example.invalid', '{}'),
 ('00000000-0000-4000-8000-000000000444', 'sim-444@example.invalid', '{}'),
 ('00000000-0000-4000-8000-000000000555', 'sim-555@example.invalid', '{}');
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000111',true);
select public.submit_mcp_answers(jsonb_agg(jsonb_build_object('question_id',id,'value',0.8))) from public.mcp_questions;
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000222',true);
select public.submit_mcp_answers(jsonb_agg(jsonb_build_object('question_id',id,'value',0.8))) from public.mcp_questions;
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000333',true);
select public.submit_mcp_answers(jsonb_agg(jsonb_build_object('question_id',id,'value',0.2))) from public.mcp_questions;
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000444',true);
select public.submit_mcp_answers(jsonb_agg(jsonb_build_object('question_id',id,'value',0.5))) from public.mcp_questions;
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000111',true);
select set_config('app.allow_company_join','true',true);
do $$ declare company bigint; team bigint; empty_team bigint; r jsonb; denied boolean := false; begin
 insert into public.companies(name) values ('temporary simulation') returning id into company;
 update public.profiles set company_id=company where id in ('00000000-0000-4000-8000-000000000111','00000000-0000-4000-8000-000000000222','00000000-0000-4000-8000-000000000333','00000000-0000-4000-8000-000000000444');
 insert into public.teams(name,company_id) values ('temporary',company) returning id into team;
 insert into public.teams(name,company_id) values ('empty',company) returning id into empty_team;
 insert into public.team_members(team_id,user_id) values (team,'00000000-0000-4000-8000-000000000111'),(team,'00000000-0000-4000-8000-000000000222');
 r := public.simulate_team_membership(team,'00000000-0000-4000-8000-000000000333');
 if (r->'block_similarities'->>'Execution Drive')::numeric <> -100 then raise exception 'block similarity incorrect: %', r; end if;
 if (r->>'current_similarity')::numeric <> 100 or (r->>'simulated_similarity')::numeric <> -33.3 or (r->>'difference')::numeric <> -133.3 then raise exception 'pair averages incorrect: %', r; end if;
 r := public.simulate_team_membership(team,'00000000-0000-4000-8000-000000000444');
 if r->>'simulated_similarity' is not null or (r->>'candidate_comparable')::boolean then raise exception 'neutral candidate incorrect: %',r; end if;
 if not exists (select 1 from public.get_team_matches(empty_team) where user_id = '00000000-0000-4000-8000-000000000333' and score is null) then raise exception 'empty team candidate missing'; end if;
 update public.profiles set company_id=null where id='00000000-0000-4000-8000-000000000222';
 r := public.simulate_team_membership(team,'00000000-0000-4000-8000-000000000333');
 if (r->>'comparable_members')::integer <> 1 then raise exception 'external member was included: %', r; end if;
 r := public.simulate_team_membership(empty_team,'00000000-0000-4000-8000-000000000333');
 if r->>'simulated_similarity' is not null or (r->>'total_members')::integer <> 0 then raise exception 'empty team incorrect: %',r; end if;
 begin perform public.simulate_team_membership(team,'00000000-0000-4000-8000-000000000222'); exception when others then denied := true; end;
 if not denied then raise exception 'existing member allowed'; end if;
 perform set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000555',true); denied:=false;
 begin perform public.simulate_team_membership(team,'00000000-0000-4000-8000-000000000333'); exception when others then denied:=true; end;
 if not denied then raise exception 'outsider allowed'; end if;
 if has_function_privilege('anon','public.simulate_team_membership(bigint,uuid)','execute') then raise exception 'anonymous execute allowed'; end if;
end $$;

rollback;
