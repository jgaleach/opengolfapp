-- Fails if any table is open without row-level security, or the app can't read.
do $$
declare bad text;
begin
  select string_agg(relname, ', ') into bad from pg_class
   where relnamespace = 'public'::regnamespace and relkind in ('r','p') and not relrowsecurity;
  if bad is not null then raise exception 'tables without row-level security: %', bad; end if;
  if not has_table_privilege('authenticated', 'public.shots', 'insert')
     or not has_table_privilege('authenticated', 'public.rounds', 'update')
     or not has_table_privilege('authenticated', 'public.courses', 'select') then
    raise exception 'the app cannot reach its tables';
  end if;
end $$;
select (select count(*) from public.courses) as courses, (select count(*) from public.drills) as drills;
