create extension if not exists pgcrypto;
create role anon nologin;
create role authenticated nologin;
create role service_role nologin bypassrls;

create schema if not exists auth;
create schema if not exists private;
create table auth.users (id uuid primary key);
create or replace function auth.uid() returns uuid
language sql stable as $$ select null::uuid $$;

create table public.profiles (
  id uuid primary key references auth.users(id),
  is_admin boolean default false,
  email text,
  phone text
);
create table public.payments (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references public.profiles(id),
  property_name text,
  units integer,
  amount numeric,
  reference text,
  status text default 'Confirmed',
  paid_at timestamp without time zone default now(),
  investment_ref uuid,
  method text
);
create table public.properties (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references public.profiles(id),
  name text,
  location text,
  units integer,
  amount_paid numeric,
  date_acquired date,
  status text default 'Active',
  created_at timestamp without time zone default now(),
  type text default 'investment',
  plot_size text,
  plot_price numeric
);
create table public.opportunities (
  id uuid primary key default gen_random_uuid(),
  name text,
  location text,
  type text,
  price_per_unit numeric,
  total_units integer,
  units_sold integer,
  status text,
  paystack_link text,
  created_at timestamp without time zone default now()
);
create or replace function private.is_admin() returns boolean
language sql stable security definer set search_path = ''
as $$ select coalesce((select p.is_admin from public.profiles p where p.id = auth.uid()), false) $$;
