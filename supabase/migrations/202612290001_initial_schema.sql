-- Xpulse Rides initial Supabase schema (100% original, RLS enabled)
-- Apply this migration in your own Supabase project SQL Editor or CLI.

create extension if not exists pgcrypto;

create table if not exists public.rider_routes (
    id uuid primary key,
    user_id uuid not null references auth.users(id) on delete cascade,
    payload jsonb not null,
    updated_at timestamptz not null default now(),
    created_at timestamptz not null default now()
);

create index if not exists rider_routes_user_updated_idx
    on public.rider_routes (user_id, updated_at desc);

create table if not exists public.rider_trips (
    id uuid primary key,
    user_id uuid not null references auth.users(id) on delete cascade,
    payload jsonb not null,
    started_at timestamptz not null default now(),
    created_at timestamptz not null default now()
);

create index if not exists rider_trips_user_started_idx
    on public.rider_trips (user_id, started_at desc);

alter table public.rider_routes enable row level security;
alter table public.rider_trips enable row level security;

create policy "Owners can manage their routes"
    on public.rider_routes
    for all
    using (auth.uid() = user_id)
    with check (auth.uid() = user_id);

create policy "Owners can manage their trips"
    on public.rider_trips
    for all
    using (auth.uid() = user_id)
    with check (auth.uid() = user_id);

create or replace function public.sync_rider_library(p_library jsonb)
returns jsonb
language plpgsql
security invoker
as $$
declare
    v_user_id uuid := auth.uid();
    v_item jsonb;
    v_routes jsonb;
    v_trips jsonb;
begin
    if v_user_id is null then
        raise exception 'Authentication required';
    end if;

    -- Upsert routes sent by the client (last-write-wins using updatedAt)
    for v_item in select value from jsonb_array_elements(coalesce(p_library->'routes', '[]'::jsonb))
    loop
        insert into public.rider_routes (id, user_id, payload, updated_at)
        values (
            (v_item->>'id')::uuid,
            v_user_id,
            jsonb_set(v_item, '{needsSync}', 'false'::jsonb, true),
            coalesce((v_item->>'updatedAt')::timestamptz, now())
        )
        on conflict (id) do update
        set payload = excluded.payload,
            updated_at = excluded.updated_at
        where public.rider_routes.user_id = v_user_id
          and excluded.updated_at >= public.rider_routes.updated_at;
    end loop;

    -- Upsert trips sent by the client
    for v_item in select value from jsonb_array_elements(coalesce(p_library->'trips', '[]'::jsonb))
    loop
        insert into public.rider_trips (id, user_id, payload, started_at)
        values (
            (v_item->>'id')::uuid,
            v_user_id,
            jsonb_set(v_item, '{needsSync}', 'false'::jsonb, true),
            coalesce((v_item->>'startedAt')::timestamptz, now())
        )
        on conflict (id) do update
        set payload = excluded.payload
        where public.rider_trips.user_id = v_user_id;
    end loop;

    select coalesce(jsonb_agg(r.payload order by r.updated_at desc), '[]'::jsonb)
      into v_routes
      from public.rider_routes r
     where r.user_id = v_user_id;

    select coalesce(jsonb_agg(t.payload order by t.started_at desc), '[]'::jsonb)
      into v_trips
      from public.rider_trips t
     where t.user_id = v_user_id;

    return jsonb_build_object(
        'routes', v_routes,
        'trips', v_trips
    );
end;
$$;

grant execute on function public.sync_rider_library(jsonb) to authenticated;
