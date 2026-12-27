create extension if not exists btree_gist;

create table if not exists public.bookings (
  id uuid primary key default gen_random_uuid(),
  booking_code text not null unique default upper('MB-' || substr(replace(gen_random_uuid()::text, '-', ''), 1, 7)),
  customer_name text not null check (char_length(trim(customer_name)) between 2 and 100),
  customer_phone text not null check (char_length(trim(customer_phone)) between 7 and 30),
  customer_email text,
  service_id text not null check (service_id in ('cut', 'fade', 'beard', 'shave', 'combo', 'stache', 'kids')),
  barber_id text not null check (barber_id in ('dom', 'ray', 'teo')),
  booking_date date not null,
  start_time time not null,
  duration_minutes integer not null check (duration_minutes between 15 and 120),
  price numeric(8, 2) not null check (price >= 0),
  status text not null default 'pending' check (status in ('pending', 'confirmed', 'cancelled')),
  created_at timestamptz not null default now(),
  constraint bookings_no_overlap exclude using gist (
    barber_id with =,
    tsrange(
      booking_date + start_time,
      booking_date + start_time + duration_minutes * interval '1 minute',
      '[)'
    ) with &&
  ) where (status in ('pending', 'confirmed'))
);

alter table public.bookings add column if not exists customer_email text;

alter table public.bookings enable row level security;

revoke all on public.bookings from anon, authenticated;
grant select on public.bookings to authenticated;
grant update (status) on public.bookings to authenticated;

drop policy if exists "Shop owner can view bookings" on public.bookings;
create policy "Shop owner can view bookings"
  on public.bookings for select to authenticated
  using ((auth.jwt() ->> 'email') = 'arbieescalderon@gmail.com');

drop policy if exists "Shop owner can update booking status" on public.bookings;
create policy "Shop owner can update booking status"
  on public.bookings for update to authenticated
  using ((auth.jwt() ->> 'email') = 'arbieescalderon@gmail.com')
  with check ((auth.jwt() ->> 'email') = 'arbieescalderon@gmail.com');

create or replace function public.get_booked_slots(p_booking_date date)
returns table (barber_id text, start_time time, duration_minutes integer)
language sql
stable
security definer
set search_path = public
as $$
  select b.barber_id, b.start_time, b.duration_minutes
  from public.bookings b
  where b.booking_date = p_booking_date
    and b.status in ('pending', 'confirmed');
$$;

revoke all on function public.get_booked_slots(date) from public;
grant execute on function public.get_booked_slots(date) to anon, authenticated;

drop function if exists public.request_booking(text, text, text, text, date, time);

create or replace function public.request_booking(
  p_customer_name text,
  p_customer_phone text,
  p_customer_email text,
  p_service_id text,
  p_barber_id text,
  p_booking_date date,
  p_start_time time
)
returns table (
  booking_code text,
  barber_id text,
  booking_date date,
  start_time time,
  duration_minutes integer,
  price numeric,
  status text
)
language plpgsql
security definer
set search_path = public
as $$
declare
  v_duration integer;
  v_price numeric(8, 2);
  v_open time;
  v_close time;
  v_candidate text;
  v_candidates text[];
  v_code text;
begin
  if char_length(trim(coalesce(p_customer_name, ''))) not between 2 and 100 then
    raise exception 'Enter a name between 2 and 100 characters.';
  end if;
  if char_length(trim(coalesce(p_customer_phone, ''))) not between 7 and 30
     or length(regexp_replace(p_customer_phone, '[^0-9]', '', 'g')) < 7 then
    raise exception 'Enter a valid mobile number.';
  end if;
  if trim(coalesce(p_customer_email, '')) !~* '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' then
    raise exception 'Enter a valid email address.';
  end if;

  case p_service_id
    when 'cut' then v_duration := 30; v_price := 35;
    when 'fade' then v_duration := 45; v_price := 40;
    when 'beard' then v_duration := 30; v_price := 25;
    when 'shave' then v_duration := 40; v_price := 40;
    when 'combo' then v_duration := 60; v_price := 55;
    when 'stache' then v_duration := 15; v_price := 15;
    when 'kids' then v_duration := 30; v_price := 25;
    else raise exception 'Choose a valid service.';
  end case;

  case extract(dow from p_booking_date)::integer
    when 0 then v_open := time '10:00'; v_close := time '16:00';
    when 1 then raise exception 'The shop is closed on Mondays.';
    when 6 then v_open := time '08:00'; v_close := time '18:00';
    else v_open := time '09:00'; v_close := time '19:00';
  end case;

  if p_start_time < v_open
     or p_start_time + make_interval(mins => v_duration) > v_close
     or extract(minute from p_start_time)::integer % 30 <> 0
     or extract(second from p_start_time) <> 0 then
    raise exception 'That time is outside opening hours.';
  end if;

  if p_barber_id = 'any' then
    v_candidates := array['dom', 'ray', 'teo'];
  elsif p_barber_id in ('dom', 'ray', 'teo') then
    v_candidates := array[p_barber_id];
  else
    raise exception 'Choose a valid barber.';
  end if;

  foreach v_candidate in array v_candidates loop
    v_code := null;
    begin
      insert into public.bookings (
        customer_name, customer_phone, customer_email, service_id, barber_id,
        booking_date, start_time, duration_minutes, price
      ) values (
        trim(p_customer_name), trim(p_customer_phone), lower(trim(p_customer_email)), p_service_id, v_candidate,
        p_booking_date, p_start_time, v_duration, v_price
      )
      returning bookings.booking_code into v_code;
    exception when exclusion_violation then
      v_code := null;
    end;

    if v_code is not null then
      return query
        select v_code, v_candidate, p_booking_date, p_start_time,
               v_duration, v_price, 'pending'::text;
      return;
    end if;
  end loop;

  raise exception 'That time was just booked. Please choose another time.';
end;
$$;

revoke all on function public.request_booking(text, text, text, text, text, date, time) from public;
grant execute on function public.request_booking(text, text, text, text, text, date, time) to anon, authenticated;
