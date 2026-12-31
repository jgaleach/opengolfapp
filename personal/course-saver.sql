-- Lets the app add a course, with its map and scorecard, to your own database.
-- Everything it writes is shared course data the app otherwise can't touch, so
-- only the accounts in course_importers may call it. Safe to run again.
begin;

create table if not exists public.course_importers (
  user_id uuid primary key references auth.users(id) on delete cascade
);
alter table public.course_importers enable row level security;
revoke all on public.course_importers from anon, authenticated;

-- The owner: whoever has the most rounds, else the first confirmed account.
insert into public.course_importers (user_id)
select u.id from auth.users u
 where u.email_confirmed_at is not null
   and not exists (select 1 from public.course_importers)
 order by (select count(*) from public.rounds r where r.user_id = u.id) desc, u.created_at
 limit 1;

create or replace function public.save_course(p jsonb)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_claims text := current_setting('request.jwt.claims', true);
  v_sub text := current_setting('request.jwt.claim.sub', true);
  v_role text := current_setting('request.jwt.claim.role', true);
  v_course uuid;
  v_hole uuid;
  v_tee uuid;
  v_new boolean := false;
  v_first boolean := true;
  h jsonb;
  t jsonb;
begin
  if auth.uid() is null or not exists (select 1 from public.course_importers i where i.user_id = auth.uid()) then
    raise exception 'This account can''t add courses.' using errcode = '42501';
  end if;
  if coalesce(btrim(p->>'name'), '') = '' or char_length(p->>'name') > 120 then
    raise exception 'The course needs a name.' using errcode = '22023';
  end if;
  if jsonb_array_length(coalesce(p->'holes', '[]')) not between 1 and 18
     or jsonb_array_length(coalesce(p->'tees', '[]')) > 20 then
    raise exception 'A course has 1 to 18 holes and at most 20 tees.' using errcode = '22023';
  end if;

  -- Checked above; from here the course tables' own guards see a trusted writer.
  perform set_config('request.jwt.claims', '{"role":"service_role"}', true);
  perform set_config('request.jwt.claim.sub', '', true);
  perform set_config('request.jwt.claim.role', 'service_role', true);

  select c.id into v_course from public.courses c where c.id = (p->>'course_id')::uuid;
  if v_course is null then
    -- created_by stays empty: a shared course, as the importer on GitHub makes.
    insert into public.courses (name, lat, lng, external_id, approved_at, created_by)
    values (btrim(p->>'name'), (p->>'lat')::float8, (p->>'lng')::float8, p->>'external_id', now(), null)
    returning id into v_course;
    v_new := true;
  else
    update public.courses c
       set name = case when c.name ~ ' Course [0-9]$' then btrim(p->>'name') else c.name end, -- its proper name, once known
           lat = coalesce((p->>'lat')::float8, c.lat),
           lng = coalesce((p->>'lng')::float8, c.lng),
           external_id = coalesce(c.external_id, p->>'external_id'),
           approved_at = coalesce(c.approved_at, now())
     where c.id = v_course;
  end if;

  for h in select * from jsonb_array_elements(p->'holes') loop
    insert into public.holes as x (course_id, number, par, stroke_index, yards, par_source, tee_lat, tee_lng, pin_lat, pin_lng, loop_of)
    values (v_course, (h->>'number')::int, (h->>'par')::int, (h->>'si')::int, (h->>'yards')::int, h->>'source',
            (h->>'tee_lat')::float8, (h->>'tee_lng')::float8, (h->>'pin_lat')::float8, (h->>'pin_lng')::float8, null)
    on conflict (course_id, number) do update set
      -- A par corrected by hand stays, unless this one was too.
      par = case when x.par_source = 'user' and excluded.par_source <> 'user' then x.par else excluded.par end,
      par_source = case when x.par_source = 'user' then 'user' else excluded.par_source end,
      stroke_index = coalesce(excluded.stroke_index, x.stroke_index),
      yards = coalesce(excluded.yards, x.yards),
      tee_lat = coalesce(excluded.tee_lat, x.tee_lat),
      tee_lng = coalesce(excluded.tee_lng, x.tee_lng),
      pin_lat = coalesce(excluded.pin_lat, x.pin_lat),
      pin_lng = coalesce(excluded.pin_lng, x.pin_lng),
      loop_of = null
    returning x.id into v_hole;

    if jsonb_typeof(h->'green') = 'object' then
      -- Never replaces a green that was drawn by hand.
      insert into public.green_maps as g (hole_id, outline, area_m2, outline_source, outline_score, outline_flagged, outline_flag_reason)
      values (v_hole, h#>>'{green,outline}', (h#>>'{green,area}')::real, 'osm', null, (h#>>'{green,flagged}')::boolean, h#>>'{green,reason}')
      on conflict (hole_id) do update set
        outline = excluded.outline, area_m2 = excluded.area_m2,
        outline_flagged = excluded.outline_flagged, outline_flag_reason = excluded.outline_flag_reason
      where g.outline_source = 'osm' and g.outline is distinct from excluded.outline;
    end if;
  end loop;

  if jsonb_array_length(coalesce(p->'tees', '[]')) > 0 then
    -- One tee per course may be the main one.
    update public.course_tees set is_primary = false where course_id = v_course and is_primary;
  end if;
  for t in select * from jsonb_array_elements(coalesce(p->'tees', '[]')) loop
    insert into public.course_tees (course_id, tee_color, tee_name, course_rating, slope_rating, total_yards, par, is_primary, created_by)
    values (v_course, lower(t->>'name'), t->>'name', (t->>'rating')::numeric, (t->>'slope')::int, (t->>'yards')::int, (t->>'par')::int, v_first, null)
    on conflict (course_id, tee_color) do update set
      tee_name = excluded.tee_name, course_rating = excluded.course_rating, slope_rating = excluded.slope_rating,
      total_yards = excluded.total_yards, par = excluded.par, is_primary = excluded.is_primary
    returning id into v_tee;
    v_first := false;
    insert into public.hole_tees (hole_id, course_tee_id, par, stroke_index, yards)
    select x.id, v_tee, (e->>'par')::int, (e->>'si')::int, (e->>'yards')::int
      from jsonb_array_elements(coalesce(t->'holes', '[]')) e
      join public.holes x on x.course_id = v_course and x.number = (e->>'number')::int
    on conflict (hole_id, course_tee_id) do update set
      par = excluded.par, stroke_index = excluded.stroke_index, yards = excluded.yards;
  end loop;

  -- Back to the player for anything later in the same request.
  perform set_config('request.jwt.claims', coalesce(v_claims, ''), true);
  perform set_config('request.jwt.claim.sub', coalesce(v_sub, ''), true);
  perform set_config('request.jwt.claim.role', coalesce(v_role, ''), true);
  return v_course;
end;
$$;
revoke all on function public.save_course(jsonb) from public, anon;
grant execute on function public.save_course(jsonb) to authenticated;

commit;
notify pgrst, 'reload schema';

-- Says how it went, without naming anyone: these logs are public.
select (select count(*) from public.course_importers) as accounts_that_can_add_courses,
       (select count(*) from auth.users) as accounts,
       to_regprocedure('public.save_course(jsonb)') is not null as ready;

-- "Short name" for a club ("7i"), shown while shots go in. Empty = read from
-- the club's name. Nothing already stored changes.
alter table public.user_clubs add column if not exists short_name text
  constraint user_clubs_short_name_len check (char_length(short_name) <= 12);
notify pgrst, 'reload schema';
select count(*) = 1 as short_names_ready from information_schema.columns
 where table_schema = 'public' and table_name = 'user_clubs' and column_name = 'short_name';

-- A club's distance as a range ("150 to 165"), typed in the bag: how the club
-- for a shot is guessed. Empty = only the single typical distance is known.
alter table public.user_clubs add column if not exists distance_min_yards integer
  constraint user_clubs_distance_min_ok check (distance_min_yards between 1 and 450);
alter table public.user_clubs add column if not exists distance_max_yards integer
  constraint user_clubs_distance_max_ok check (distance_max_yards between 1 and 450);
notify pgrst, 'reload schema';
select count(*) = 2 as club_ranges_ready from information_schema.columns
 where table_schema = 'public' and table_name = 'user_clubs' and column_name in ('distance_min_yards', 'distance_max_yards');
