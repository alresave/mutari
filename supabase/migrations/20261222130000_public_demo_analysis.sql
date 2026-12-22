-- Only the marked, fictional NovaTech fixtures may appear in this public demo.
create or replace function public.get_public_demo_analysis()
returns jsonb language sql stable security definer set search_path = public, extensions, pg_temp as $$
with team as (
  select t.id, t.name, t.company_id from public.teams t join public.companies c on c.id=t.company_id
  where c.name='NovaTech' and c.website='https://novatech.dev' and t.name='Backend Team' order by t.id limit 1
), fixtures as (
  select p.id, p.name, p.photo_url, up.effective_vector as vector
  from public.profiles p join auth.users u on u.id=p.id join public.user_mcp_profiles up on up.user_id=p.id
  join team t on t.company_id=p.company_id
  where u.email like '%@demo.example.invalid' and u.raw_user_meta_data @> '{"demo_fixture":true}'::jsonb
    and (select count(*) from public.user_mcp_answers a where a.user_id=p.id)=64
    and extensions.vector_norm(up.effective_vector)>0
), members as (
  select f.* from fixtures f join public.team_members tm on tm.user_id=f.id join team t on t.id=tm.team_id
), candidates as (
  select f.* from fixtures f where not exists(select 1 from members m where m.id=f.id)
), current_pairs as (
  select 1-(a.vector <=> b.vector) as similarity from members a join members b on a.id < b.id
), candidate_pairs as (
  select c.id, avg(1-(m.vector <=> c.vector)) as average, count(*) as n
  from candidates c cross join members m group by c.id
), scores as (
  select c.id, c.name, c.photo_url, cp.average, cp.n,
    (select avg(similarity) from current_pairs) as current,
    (select count(*) from current_pairs) as pair_count
  from candidates c join candidate_pairs cp on cp.id=c.id
), blocks as (
  select q.block_id, avg(a.value) as value from members m join public.user_mcp_answers a on a.user_id=m.id
  join public.mcp_questions q on q.id=a.question_id group by q.block_id
), ranked as (
  select *, (current * pair_count + average * n) / nullif(pair_count + n, 0) as simulated
  from scores order by average desc nulls last, id limit 5
)
select jsonb_build_object('team_name',t.name,'member_count',(select count(*) from members),
  'block_averages',(select jsonb_object_agg(b.name,round((v.value*100)::numeric,1) order by b.id) from blocks v join public.mcp_blocks b on b.id=v.block_id),
  'current_similarity',(select round((avg(similarity)*100)::numeric,1) from current_pairs),
  'candidates',coalesce((select jsonb_agg(jsonb_build_object('name',name,'photo',photo_url,
    'candidate_similarity',round((average*100)::numeric,1),'simulated_similarity',round((simulated*100)::numeric,1),
    'difference',round(((simulated-current)*100)::numeric,1)) order by average desc, id) from ranked),'[]'::jsonb))
from team t;
$$;
revoke all on function public.get_public_demo_analysis() from public;
grant execute on function public.get_public_demo_analysis() to anon, authenticated;
