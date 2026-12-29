-- OGA hides a course until its owner approves it. This is your own database, so
-- approve everything in it, then list what the app can now see.
update public.courses set approved_at = now() where approved_at is null;
select c.name, count(h.id) as holes, count(h.pin_lat) as holes_on_map
  from public.courses c left join public.holes h on h.course_id = c.id group by c.id, c.name order by c.name;
