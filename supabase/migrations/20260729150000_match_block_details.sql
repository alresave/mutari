-- Retain the global cosine score and expose the eight block similarities.
-- These describe answer-vector alignment; they are not validated predictions.
drop function public.get_mcp_matches(integer);

create function public.get_mcp_matches(match_limit integer default 50)
returns table(user_id uuid, name text, photo_url text, score integer,
              block_scores jsonb, top_block text, secondary_alignment text,
              lowest_alignment text)
language sql stable security definer set search_path = public, extensions as $$
  with eligible as (
    select candidate.user_id, p.name, p.photo_url,
      source.effective_vector as source_vector,
      candidate.effective_vector as candidate_vector
    from public.user_mcp_profiles source
    join public.user_mcp_profiles candidate on candidate.user_id <> source.user_id
    join public.profiles p on p.id = candidate.user_id
    where source.user_id = auth.uid()
      and p.company_id is not distinct from (select company_id from public.profiles where id = auth.uid())
      and (select count(*) from public.user_mcp_answers a where a.user_id = source.user_id) = 64
      and (select count(*) from public.user_mcp_answers a where a.user_id = candidate.user_id) = 64
  ), scored as (
    select e.*,
      case when extensions.vector_norm(e.source_vector) = 0 or extensions.vector_norm(e.candidate_vector) = 0 then null
           else round((1 - (e.candidate_vector <=> e.source_vector)) * 100)::integer end as overall,
      string_to_array(trim(both '[]' from e.source_vector::text), ',')::double precision[] as source_values,
      string_to_array(trim(both '[]' from e.candidate_vector::text), ',')::double precision[] as candidate_values
    from eligible e
  )
  select s.user_id, s.name, s.photo_url, s.overall,
    details.scores, details.best, details.second_best, details.worst
  from scored s
  cross join lateral (
    with components as (
      select b.id, b.name,
        sum(s.source_values[i] * s.candidate_values[i]) as dot,
        sum(s.source_values[i] * s.source_values[i]) as source_norm,
        sum(s.candidate_values[i] * s.candidate_values[i]) as candidate_norm
      from public.mcp_blocks b
      cross join lateral generate_series((b.id - 1) * 8 + 1, b.id * 8) i
      group by b.id, b.name
    ), blocks as (
      select id, name, case when source_norm = 0 or candidate_norm = 0 then null
        else round((greatest(-1.0, least(1.0, dot / sqrt(source_norm * candidate_norm))) * 100)::numeric)::integer end as similarity
      from components
    )
    select jsonb_object_agg(name, similarity order by id) as scores,
      (array_agg(name order by similarity desc nulls last, id) filter (where similarity is not null))[1] as best,
      (array_agg(name order by similarity desc nulls last, id) filter (where similarity is not null))[2] as second_best,
      (array_agg(name order by similarity asc nulls last, id) filter (where similarity is not null))[1] as worst
    from blocks
  ) details
  order by s.overall desc nulls last, s.user_id
  limit greatest(1, least(coalesce(match_limit, 50), 100));
$$;

revoke execute on function public.get_mcp_matches(integer) from public, anon;
grant execute on function public.get_mcp_matches(integer) to authenticated;
