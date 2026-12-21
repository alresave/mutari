-- Run in a disposable or transactional test environment; all fixture changes roll back.
begin;
insert into auth.users (id, email, raw_user_meta_data) values
 ('00000000-0000-4000-8000-000000000111', 'engine-111@example.invalid', '{}'),
 ('00000000-0000-4000-8000-000000000222', 'engine-222@example.invalid', '{}'),
 ('00000000-0000-4000-8000-000000000333', 'engine-333@example.invalid', '{}'),
 ('00000000-0000-4000-8000-000000000444', 'engine-444@example.invalid', '{}');
select set_config('request.jwt.claim.sub', '00000000-0000-4000-8000-000000000111', true);
select public.submit_mcp_answers(jsonb_agg(jsonb_build_object('question_id', id, 'value', 0.8))) from public.mcp_questions;
select set_config('request.jwt.claim.sub', '00000000-0000-4000-8000-000000000222', true);
select public.submit_mcp_answers(jsonb_agg(jsonb_build_object('question_id', id, 'value', 0.8))) from public.mcp_questions;
select set_config('request.jwt.claim.sub', '00000000-0000-4000-8000-000000000333', true);
select public.submit_mcp_answers(jsonb_agg(jsonb_build_object('question_id', id, 'value', 0.2))) from public.mcp_questions;
select set_config('request.jwt.claim.sub', '00000000-0000-4000-8000-000000000444', true);
select public.submit_mcp_answers(jsonb_agg(jsonb_build_object('question_id', id, 'value', 0.5))) from public.mcp_questions;
select set_config('request.jwt.claim.sub', '00000000-0000-4000-8000-000000000111', true);
do $$ declare r record; n integer; begin
 select * into r from public.get_mcp_matches() where user_id='00000000-0000-4000-8000-000000000222';
 if r.score <> 100 or (r.block_scores->>'Execution Drive')::integer <> 100 or r.top_block is null or r.secondary_alignment is null then raise exception 'matching vectors failed'; end if;
 select * into r from public.get_mcp_matches() where user_id='00000000-0000-4000-8000-000000000333';
 if r.score <> -100 or (r.block_scores->>'Execution Drive')::integer <> -100 then raise exception 'opposite vectors failed'; end if;
 select * into r from public.get_mcp_matches() where user_id='00000000-0000-4000-8000-000000000444';
 if r.score is not null or r.top_block is not null or r.block_scores->>'Execution Drive' is not null then raise exception 'neutral vector failed'; end if;
 select count(*) into n from jsonb_object_keys(r.block_scores);
 if n <> 8 then raise exception 'block count invalid'; end if;
 if has_function_privilege('anon','public.get_mcp_matches(integer)','execute') then raise exception 'anonymous execute allowed'; end if;
end $$;

rollback;
