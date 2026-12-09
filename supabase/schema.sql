-- GelloRide database. Paste into Supabase > SQL Editor > Run (once).

create table public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  full_name text not null default '',
  role text not null default 'customer'
    check (role in ('customer', 'driver', 'admin'))
);

create table public.bookings (
  id uuid primary key default gen_random_uuid(),
  customer_id uuid not null default auth.uid() references public.profiles (id),
  customer_name text not null,
  customer_mobile text not null,
  service text not null check (service in ('sakay', 'pabili', 'padala')),
  pickup text not null,
  pickup_lat double precision not null,
  pickup_lng double precision not null,
  dropoff text not null,
  dropoff_lat double precision not null,
  dropoff_lng double precision not null,
  details text not null default '',
  km double precision not null check (km >= 0),
  fare integer not null check (fare >= 0),
  payment text not null check (payment in ('cash', 'gcash', 'maya')),
  status text not null default 'pending'
    check (status in ('pending', 'accepted', 'completed', 'cancelled')),
  driver_id uuid references public.profiles (id),
  created_at timestamptz not null default now()
);

-- Every new sign-up starts as a customer.
create function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.profiles (id, full_name)
  values (new.id, coalesce(new.raw_user_meta_data ->> 'full_name',
                           new.raw_user_meta_data ->> 'name', ''));
  return new;
end $$;

create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

create function public.my_role() returns text
language sql stable security definer set search_path = '' as $$
  select role from public.profiles where id = auth.uid()
$$;

alter table public.profiles enable row level security;
alter table public.bookings enable row level security;

-- No insert or update policy: users cannot change their own role.
create policy "read own profile" on public.profiles for select to authenticated
  using (id = auth.uid() or public.my_role() = 'admin');

create policy "read bookings" on public.bookings for select to authenticated
  using (
    customer_id = auth.uid()
    or public.my_role() = 'admin'
    or (public.my_role() = 'driver'
        and (status = 'pending' or driver_id = auth.uid()))
  );

create policy "create own booking" on public.bookings for insert to authenticated
  with check (customer_id = auth.uid() and status = 'pending'
              and driver_id is null);

-- Status changes only happen through these functions.
create function public.accept_booking(booking_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if public.my_role() is distinct from 'driver' then
    raise exception 'Drivers only';
  end if;
  update public.bookings set status = 'accepted', driver_id = auth.uid()
    where id = booking_id and status = 'pending';
  if not found then raise exception 'Booking is no longer available'; end if;
end $$;

create function public.complete_booking(booking_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  update public.bookings set status = 'completed'
    where id = booking_id and status = 'accepted' and driver_id = auth.uid();
  if not found then raise exception 'Not your active booking'; end if;
end $$;

create function public.cancel_booking(booking_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  update public.bookings set status = 'cancelled'
    where id = booking_id
      and ((customer_id = auth.uid() and status = 'pending')
           or (public.my_role() = 'admin'
               and status in ('pending', 'accepted')));
  if not found then raise exception 'This booking cannot be cancelled'; end if;
end $$;

revoke execute on function public.accept_booking(uuid),
  public.complete_booking(uuid), public.cancel_booking(uuid) from public, anon;
grant execute on function public.accept_booking(uuid),
  public.complete_booking(uuid), public.cancel_booking(uuid) to authenticated;
