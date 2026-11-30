-- السماح بإدراج البلاغات الحية العامة
drop policy if exists "Public insert map_points" on public.map_points;
create policy "Public insert map_points"
  on public.map_points for insert
  with check (true);

-- دالة إضافة بلاغ حي جديد بالإحداثيات
create or replace function public.add_live_point(
  p_title text,
  p_category text,
  p_lat double precision,
  p_lng double precision
)
returns uuid
language plpgsql
security definer
as $$
declare
  new_id uuid;
begin
  insert into public.map_points (title, category, source, location)
  values (
    p_title,
    p_category,
    'driver_report',
    st_setsrid(st_makepoint(p_lng, p_lat), 4326)::geography
  )
  returning id into new_id;
  return new_id;
end;
$$;
