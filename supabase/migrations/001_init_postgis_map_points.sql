create extension if not exists postgis;

create table if not exists public.map_points (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  category text not null default 'landmark', -- 'speed_camera', 'landmark', 'hazard', 'bus_stop'
  country_code text,
  city text,
  source text not null default 'community',
  location geography(Point, 4326) not null,
  created_at timestamptz not null default now()
);

create index if not exists map_points_location_idx
  on public.map_points using gist (location);

alter table public.map_points enable row level security;

drop policy if exists "Public read map_points" on public.map_points;
create policy "Public read map_points"
  on public.map_points for select
  using (true);

create or replace function public.get_nearby_points(
  user_lat double precision,
  user_lng double precision,
  radius_m double precision default 5000
)
returns table (
  id uuid,
  title text,
  category text,
  country_code text,
  city text,
  lat double precision,
  lng double precision,
  distance_m double precision
)
language sql
stable
as $$
  select
    p.id,
    p.title,
    p.category,
    p.country_code,
    p.city,
    st_y(p.location::geometry) as lat,
    st_x(p.location::geometry) as lng,
    st_distance(
      p.location,
      st_setsrid(st_makepoint(user_lng, user_lat), 4326)::geography
    ) as distance_m
  from public.map_points p
  where st_dwithin(
    p.location,
    st_setsrid(st_makepoint(user_lng, user_lat), 4326)::geography,
    radius_m
  )
  order by distance_m asc;
$$;
