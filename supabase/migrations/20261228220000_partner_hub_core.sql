-- Orendina Partner Hub core schema
-- Draft migration for review only. NOT applied to Supabase Project A.
-- Additive by design: existing investor tables and records are not altered.
-- All financial, payment, inventory, points and allocation writes must go through
-- trusted server-side code using the service role. Never expose the service key.

begin;

create table if not exists public.partner_profiles (
  id uuid primary key references public.profiles(id) on delete cascade,
  partner_code text not null unique,
  status text not null default 'pending'
    check (status in ('pending','active','suspended','rejected')),
  phone_verified_at timestamptz,
  agreement_version text,
  agreement_accepted_at timestamptz,
  reviewed_by uuid references auth.users(id),
  reviewed_at timestamptz,
  review_note text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.partner_leads (
  id uuid primary key default gen_random_uuid(),
  partner_id uuid not null references public.partner_profiles(id),
  full_name text not null,
  email text,
  phone text not null,
  normalized_phone text not null,
  location text,
  opportunity_id uuid references public.opportunities(id),
  source text not null default 'partner_referral',
  status text not null default 'new'
    check (status in ('new','under_review','accepted','contacted','qualified',
      'inspection_booked','negotiation','converted','closed','unqualified','disputed')),
  consent_at timestamptz,
  attribution_started_at timestamptz not null default now(),
  attribution_expires_at timestamptz,
  duplicate_of uuid references public.partner_leads(id),
  reviewed_by uuid references auth.users(id),
  reviewed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.commission_rules (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  version integer not null default 1 check (version > 0),
  opportunity_id uuid references public.opportunities(id),
  calculation_type text not null check (calculation_type in ('percentage','fixed')),
  calculation_value numeric(14,4) not null check (calculation_value >= 0),
  check (calculation_type <> 'percentage' or calculation_value <= 100),
  currency text not null default 'NGN',
  effective_from timestamptz not null default now(),
  effective_until timestamptz,
  is_active boolean not null default false,
  created_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  unique(name, version),
  check (effective_until is null or effective_until > effective_from)
);

create table if not exists public.commission_entries (
  id uuid primary key default gen_random_uuid(),
  partner_id uuid not null references public.partner_profiles(id),
  lead_id uuid references public.partner_leads(id),
  payment_id uuid references public.payments(id),
  rule_id uuid not null references public.commission_rules(id),
  gross_basis numeric(14,2) not null default 0 check (gross_basis >= 0),
  amount numeric(14,2) not null check (amount >= 0),
  currency text not null default 'NGN',
  status text not null default 'pending_review'
    check (status in ('pending_review','approved_unpaid','paid','disputed','rejected','adjusted','reversed')),
  approved_by uuid references auth.users(id),
  approved_at timestamptz,
  paid_at timestamptz,
  payout_reference text,
  created_at timestamptz not null default now()
);

create unique index if not exists commission_entries_payment_rule_partner_uq
  on public.commission_entries(payment_id, rule_id, partner_id)
  where payment_id is not null;

create table if not exists public.commission_adjustments (
  id uuid primary key default gen_random_uuid(),
  commission_entry_id uuid not null references public.commission_entries(id),
  amount_delta numeric(14,2) not null check (amount_delta <> 0),
  reason text not null,
  created_by uuid references auth.users(id),
  created_at timestamptz not null default now()
);

create table if not exists public.events (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  slug text not null unique,
  description text,
  event_type text not null
    check (event_type in ('property_sales','partner_webinar','workshop','expert_spotlight','recording')),
  visibility text not null default 'public'
    check (visibility in ('public','partners','private')),
  status text not null default 'draft'
    check (status in ('draft','scheduled','published','registration_open','live','completed','cancelled','archived')),
  starts_at timestamptz,
  ends_at timestamptz,
  timezone text not null default 'Africa/Lagos',
  registration_open_at timestamptz,
  registration_close_at timestamptz,
  capacity integer check (capacity is null or capacity >= 0),
  venue text,
  livestream_url text,
  host_name text,
  created_by uuid references auth.users(id),
  published_at timestamptz,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (ends_at is null or starts_at is null or ends_at > starts_at)
);

create table if not exists public.event_registrations (
  id uuid primary key default gen_random_uuid(),
  event_id uuid not null references public.events(id) on delete cascade,
  user_id uuid references auth.users(id),
  partner_id uuid references public.partner_profiles(id),
  buyer_name text,
  buyer_email text,
  buyer_phone text,
  status text not null default 'registered'
    check (status in ('registered','cancelled','attended','no_show','waitlisted')),
  terms_accepted_at timestamptz,
  registered_at timestamptz not null default now(),
  cancelled_at timestamptz,
  check (user_id is not null or buyer_phone is not null or buyer_email is not null)
);

create unique index if not exists event_registrations_event_user_uq
  on public.event_registrations(event_id,user_id) where user_id is not null;
create index if not exists event_registrations_event_status_idx
  on public.event_registrations(event_id,status);

create table if not exists public.event_sessions (
  id uuid primary key default gen_random_uuid(),
  event_id uuid not null references public.events(id) on delete cascade,
  title text not null,
  description text,
  speaker_name text,
  starts_at timestamptz,
  ends_at timestamptz,
  stream_reference text,
  sort_order integer not null default 0,
  created_at timestamptz not null default now()
);

create table if not exists public.event_recordings (
  id uuid primary key default gen_random_uuid(),
  event_id uuid not null references public.events(id) on delete cascade,
  title text not null,
  storage_path text,
  external_url text,
  is_published boolean not null default false,
  duration_seconds integer check (duration_seconds is null or duration_seconds >= 0),
  published_at timestamptz,
  created_at timestamptz not null default now(),
  check (storage_path is not null or external_url is not null)
);

create table if not exists public.event_attendance (
  id uuid primary key default gen_random_uuid(),
  event_id uuid not null references public.events(id) on delete cascade,
  registration_id uuid not null references public.event_registrations(id) on delete cascade,
  partner_id uuid references public.partner_profiles(id),
  verification_method text not null
    check (verification_method in ('authenticated_checkin','time_code','provider_import','admin_verified')),
  verified_by uuid references auth.users(id),
  verified_at timestamptz not null default now(),
  evidence jsonb not null default '{}'::jsonb,
  unique(registration_id)
);

create table if not exists public.event_property_offers (
  id uuid primary key default gen_random_uuid(),
  event_id uuid not null references public.events(id) on delete cascade,
  opportunity_id uuid not null references public.opportunities(id),
  option_name text not null,
  purchase_percentage numeric(7,4) not null check (purchase_percentage > 0 and purchase_percentage <= 100),
  price numeric(14,2) not null check (price > 0),
  inventory_total integer not null check (inventory_total >= 0),
  inventory_sold integer not null default 0 check (inventory_sold >= 0 and inventory_sold <= inventory_total),
  commission_rule_id uuid references public.commission_rules(id),
  terms text,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  unique(event_id,opportunity_id,option_name)
);

create table if not exists public.event_inventory_reservations (
  id uuid primary key default gen_random_uuid(),
  offer_id uuid not null references public.event_property_offers(id),
  registration_id uuid not null references public.event_registrations(id),
  quantity integer not null default 1 check (quantity > 0),
  purchase_percentage numeric(7,4) not null check (purchase_percentage > 0 and purchase_percentage <= 100),
  unit_price numeric(14,2) not null check (unit_price > 0),
  commission_rule_id uuid references public.commission_rules(id),
  opportunity_name text not null,
  opportunity_location text,
  plot_price numeric(14,2),
  status text not null default 'held'
    check (status in ('held','confirmed','expired','released')),
  idempotency_key text not null unique,
  expires_at timestamptz not null,
  created_at timestamptz not null default now(),
  confirmed_at timestamptz
);

create table if not exists public.event_orders (
  id uuid primary key default gen_random_uuid(),
  event_id uuid not null references public.events(id),
  offer_id uuid not null references public.event_property_offers(id),
  registration_id uuid not null references public.event_registrations(id),
  reservation_id uuid not null unique references public.event_inventory_reservations(id),
  user_id uuid not null references auth.users(id),
  buyer_name text not null,
  buyer_email text,
  buyer_phone text not null,
  amount numeric(14,2) not null check (amount > 0),
  currency text not null default 'NGN',
  payment_status text not null default 'pending'
    check (payment_status in ('pending','verified','failed','refunded','manual_review')),
  paystack_reference text unique,
  checkout_url text,
  payment_id uuid references public.payments(id),
  verified_at timestamptz,
  created_at timestamptz not null default now()
);

create table if not exists public.event_allocations (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null unique references public.event_orders(id),
  holding_id uuid not null references public.properties(id),
  quantity integer not null default 1 check (quantity > 0),
  purchase_percentage numeric(7,4) not null check (purchase_percentage > 0 and purchase_percentage <= 100),
  allocated_at timestamptz not null default now(),
  allocation_reference text unique
);

-- A commission may originate from a verified event order as well as a canonical
-- investor payment. This link makes webhook retries idempotent.
alter table public.commission_entries
  add column if not exists event_order_id uuid unique
  references public.event_orders(id);


create table if not exists public.partner_points_ledger (
  id uuid primary key default gen_random_uuid(),
  partner_id uuid not null references public.partner_profiles(id),
  points_delta integer not null check (points_delta <> 0),
  activity_type text not null
    check (activity_type in ('learning','event_attendance','assessment','mission','admin_adjustment','reversal')),
  source_id uuid,
  idempotency_key text not null unique,
  note text,
  created_by uuid references auth.users(id),
  created_at timestamptz not null default now()
);

create table if not exists public.partner_learning_resources (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  description text,
  resource_type text not null
    check (resource_type in ('book','course','video','documentary','audio','template')),
  external_url text,
  cover_url text,
  author text,
  duration_minutes integer check (duration_minutes is null or duration_minutes >= 0),
  visibility text not null default 'partners' check (visibility in ('public','partners')),
  status text not null default 'draft' check (status in ('draft','published','archived')),
  points_reward integer not null default 0 check (points_reward >= 0 and points_reward <= 10000),
  sort_order integer not null default 0,
  created_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (external_url is null or external_url like 'https://%')
);

create table if not exists public.partner_learning_progress (
  id uuid primary key default gen_random_uuid(),
  resource_id uuid not null references public.partner_learning_resources(id) on delete cascade,
  partner_id uuid not null references public.partner_profiles(id) on delete cascade,
  progress_percent numeric(5,2) not null default 0 check (progress_percent >= 0 and progress_percent <= 100),
  last_position_seconds integer not null default 0 check (last_position_seconds >= 0),
  status text not null default 'in_progress' check (status in ('in_progress','completed')),
  started_at timestamptz not null default now(),
  completed_at timestamptz,
  updated_at timestamptz not null default now(),
  unique(resource_id,partner_id)
);

create table if not exists public.partner_learning_assessments (
  id uuid primary key default gen_random_uuid(),
  resource_id uuid references public.partner_learning_resources(id) on delete set null,
  title text not null,
  instructions text,
  pass_score integer not null default 70 check (pass_score between 1 and 100),
  points_reward integer not null default 0 check (points_reward >= 0 and points_reward <= 10000),
  attempts_allowed integer not null default 3 check (attempts_allowed between 1 and 20),
  status text not null default 'draft' check (status in ('draft','published','archived')),
  created_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.partner_assessment_questions (
  id uuid primary key default gen_random_uuid(),
  assessment_id uuid not null references public.partner_learning_assessments(id) on delete cascade,
  question_text text not null,
  options jsonb not null,
  correct_answer text not null,
  explanation text,
  sort_order integer not null default 0,
  created_at timestamptz not null default now(),
  check (jsonb_typeof(options) = 'array')
);

create table if not exists public.partner_assessment_attempts (
  id uuid primary key default gen_random_uuid(),
  assessment_id uuid not null references public.partner_learning_assessments(id),
  partner_id uuid not null references public.partner_profiles(id),
  answers jsonb not null,
  score integer not null check (score between 0 and 100),
  passed boolean not null,
  points_awarded integer not null default 0 check (points_awarded >= 0),
  submitted_at timestamptz not null default now(),
  check (jsonb_typeof(answers) = 'object')
);

create index if not exists learning_resources_status_visibility_idx
  on public.partner_learning_resources(status,visibility,sort_order);
create index if not exists learning_progress_partner_updated_idx
  on public.partner_learning_progress(partner_id,updated_at desc);
create index if not exists learning_assessments_status_idx
  on public.partner_learning_assessments(status);
create index if not exists assessment_questions_assessment_order_idx
  on public.partner_assessment_questions(assessment_id,sort_order);
create index if not exists assessment_attempts_partner_assessment_idx
  on public.partner_assessment_attempts(partner_id,assessment_id,submitted_at desc);

create table if not exists public.partner_missions (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  description text,
  points_reward integer not null default 0 check (points_reward >= 0),
  starts_at timestamptz,
  ends_at timestamptz,
  status text not null default 'draft' check (status in ('draft','active','completed','cancelled')),
  verification_required boolean not null default true,
  created_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  check (ends_at is null or starts_at is null or ends_at > starts_at)
);

create table if not exists public.partner_mission_submissions (
  id uuid primary key default gen_random_uuid(),
  mission_id uuid not null references public.partner_missions(id),
  partner_id uuid not null references public.partner_profiles(id),
  submission_text text,
  evidence_path text,
  status text not null default 'submitted'
    check (status in ('submitted','under_review','approved','rejected')),
  reviewed_by uuid references auth.users(id),
  reviewed_at timestamptz,
  review_note text,
  created_at timestamptz not null default now(),
  check (submission_text is not null or evidence_path is not null)
);

create index if not exists partner_leads_partner_status_created_idx
  on public.partner_leads(partner_id,status,created_at desc);
create index if not exists partner_leads_normalized_phone_idx
  on public.partner_leads(normalized_phone);
create index if not exists commission_entries_partner_status_created_idx
  on public.commission_entries(partner_id,status,created_at desc);
create index if not exists events_status_start_idx
  on public.events(status,starts_at);
create index if not exists event_offers_event_active_idx
  on public.event_property_offers(event_id,is_active);
create index if not exists event_reservations_offer_status_expiry_idx
  on public.event_inventory_reservations(offer_id,status,expires_at);
create unique index if not exists event_reservations_one_active_per_registration_uq
  on public.event_inventory_reservations(offer_id,registration_id)
  where status = 'held';

create index if not exists event_orders_registration_created_idx
  on public.event_orders(registration_id,created_at desc);
create index if not exists points_ledger_partner_created_idx
  on public.partner_points_ledger(partner_id,created_at desc);
create index if not exists mission_submissions_partner_status_idx
  on public.partner_mission_submissions(partner_id,status);
create unique index if not exists mission_submissions_one_per_partner_uq
  on public.partner_mission_submissions(mission_id,partner_id);


-- Enable RLS on every new public table. The project's DDL event trigger also
-- hardens newly-created public tables; these statements make the intent explicit.
alter table public.partner_profiles enable row level security;
alter table public.partner_leads enable row level security;
alter table public.commission_rules enable row level security;
alter table public.commission_entries enable row level security;
alter table public.commission_adjustments enable row level security;
alter table public.events enable row level security;
alter table public.event_registrations enable row level security;
alter table public.event_sessions enable row level security;
alter table public.event_recordings enable row level security;
alter table public.event_attendance enable row level security;
alter table public.event_property_offers enable row level security;
alter table public.event_inventory_reservations enable row level security;
alter table public.event_orders enable row level security;
alter table public.event_allocations enable row level security;
alter table public.partner_points_ledger enable row level security;
alter table public.partner_learning_resources enable row level security;
alter table public.partner_learning_progress enable row level security;
alter table public.partner_learning_assessments enable row level security;
alter table public.partner_assessment_questions enable row level security;
alter table public.partner_assessment_attempts enable row level security;
alter table public.partner_missions enable row level security;
alter table public.partner_mission_submissions enable row level security;

-- Read access only. Sensitive writes are intentionally reserved for trusted
-- server-side operations until their RPC/webhook paths have been implemented.
grant select on public.partner_profiles, public.partner_leads,
  public.commission_rules, public.commission_entries, public.commission_adjustments,
  public.events, public.event_registrations, public.event_sessions,
  public.event_recordings, public.event_attendance, public.event_property_offers,
  public.event_inventory_reservations, public.event_orders, public.event_allocations,
  public.partner_points_ledger, public.partner_missions,
  public.partner_mission_submissions, public.partner_learning_resources,
  public.partner_learning_progress, public.partner_learning_assessments,
  public.partner_assessment_questions, public.partner_assessment_attempts to authenticated;

grant select on public.events, public.event_sessions, public.event_recordings,
  public.event_property_offers, public.partner_missions,
  public.partner_learning_resources to anon;

-- Partner-owned records are visible only to their owner.
create policy partner_profile_owner_select on public.partner_profiles
  for select to authenticated using (id = (select auth.uid()));
create policy partner_profile_admin_manage on public.partner_profiles
  for all to authenticated using ((select private.is_admin()))
  with check ((select private.is_admin()));

create policy partner_leads_owner_select on public.partner_leads
  for select to authenticated using (partner_id = (select auth.uid()));
create policy partner_leads_admin_select on public.partner_leads
  for select to authenticated using ((select private.is_admin()));

create policy commission_rules_admin_select on public.commission_rules
  for select to authenticated using ((select private.is_admin()));
create policy commission_entries_owner_select on public.commission_entries
  for select to authenticated using (partner_id = (select auth.uid()));
create policy commission_entries_admin_select on public.commission_entries
  for select to authenticated using ((select private.is_admin()));
create policy commission_adjustments_admin_select on public.commission_adjustments
  for select to authenticated using ((select private.is_admin()));

create policy events_published_select on public.events
  for select to anon, authenticated
  using (status in ('published','registration_open','live','completed')
    and visibility = 'public');
create policy events_admin_manage on public.events
  for all to authenticated using ((select private.is_admin()))
  with check ((select private.is_admin()));
create policy events_active_partner_select on public.events
  for select to authenticated using (
    status in ('published','registration_open','live','completed')
    and visibility = 'partners'
    and exists (select 1 from public.partner_profiles p
      where p.id = (select auth.uid()) and p.status = 'active'));

create policy event_registrations_owner_select on public.event_registrations
  for select to authenticated
  using (user_id = (select auth.uid()) or partner_id = (select auth.uid()));
create policy event_registrations_admin_select on public.event_registrations
  for select to authenticated using ((select private.is_admin()));

create policy event_sessions_published_select on public.event_sessions
  for select to anon, authenticated using (
    exists (select 1 from public.events e where e.id = event_id
      and e.status in ('published','registration_open','live','completed')
      and e.visibility = 'public'));
create policy event_sessions_admin_manage on public.event_sessions
  for all to authenticated using ((select private.is_admin()))
  with check ((select private.is_admin()));
create policy event_sessions_partner_select on public.event_sessions
  for select to authenticated using (
    exists (select 1 from public.events e
      where e.id = event_id
        and e.status in ('published','registration_open','live','completed')
        and e.visibility = 'partners')
    and exists (select 1 from public.partner_profiles p
      where p.id = (select auth.uid()) and p.status = 'active'));

create policy event_recordings_published_select on public.event_recordings
  for select to anon, authenticated using (
    is_published and exists (select 1 from public.events e where e.id = event_id
      and e.status in ('published','registration_open','live','completed')
      and e.visibility = 'public'));
create policy event_recordings_admin_manage on public.event_recordings
  for all to authenticated using ((select private.is_admin()))
  with check ((select private.is_admin()));
create policy event_recordings_partner_select on public.event_recordings
  for select to authenticated using (
    is_published and exists (select 1 from public.events e
      where e.id = event_id
        and e.status in ('published','registration_open','live','completed')
        and e.visibility = 'partners')
    and exists (select 1 from public.partner_profiles p
      where p.id = (select auth.uid()) and p.status = 'active'));

create policy event_attendance_owner_select on public.event_attendance
  for select to authenticated using (partner_id = (select auth.uid()));
create policy event_attendance_admin_select on public.event_attendance
  for select to authenticated using ((select private.is_admin()));

create policy event_offers_published_select on public.event_property_offers
  for select to anon, authenticated using (
    is_active and exists (select 1 from public.events e where e.id = event_id
      and e.event_type = 'property_sales'
      and e.status in ('published','registration_open','live')
      and e.visibility = 'public'));
create policy event_offers_admin_manage on public.event_property_offers
  for all to authenticated using ((select private.is_admin()))
  with check ((select private.is_admin()));

create policy event_reservations_owner_select on public.event_inventory_reservations
  for select to authenticated using (
    exists (select 1 from public.event_registrations r
      where r.id = registration_id and
        (r.user_id = (select auth.uid()) or r.partner_id = (select auth.uid()))));
create policy event_reservations_admin_select on public.event_inventory_reservations
  for select to authenticated using ((select private.is_admin()));

create policy event_orders_owner_select on public.event_orders
  for select to authenticated using (
    user_id = (select auth.uid()) or exists (
      select 1 from public.event_registrations r
      where r.id = registration_id
        and (r.user_id = (select auth.uid()) or r.partner_id = (select auth.uid()))));
create policy event_orders_admin_select on public.event_orders
  for select to authenticated using ((select private.is_admin()));

create policy event_allocations_owner_select on public.event_allocations
  for select to authenticated using (
    exists (select 1 from public.event_orders o
      join public.event_registrations r on r.id = o.registration_id
      where o.id = order_id
        and (o.user_id = (select auth.uid()) or r.user_id = (select auth.uid())
          or r.partner_id = (select auth.uid()))));
create policy event_allocations_admin_select on public.event_allocations
  for select to authenticated using ((select private.is_admin()));

create policy points_ledger_owner_select on public.partner_points_ledger
  for select to authenticated using (partner_id = (select auth.uid()));
create policy points_ledger_admin_select on public.partner_points_ledger
  for select to authenticated using ((select private.is_admin()));

create policy learning_resources_published_public on public.partner_learning_resources
  for select to anon, authenticated using (status = 'published' and visibility = 'public');
create policy learning_resources_published_partner on public.partner_learning_resources
  for select to authenticated using (
    status = 'published' and visibility = 'partners'
    and exists (select 1 from public.partner_profiles p
      where p.id = (select auth.uid()) and p.status = 'active'));
create policy learning_resources_admin_manage on public.partner_learning_resources
  for all to authenticated using ((select private.is_admin()))
  with check ((select private.is_admin()));

create policy learning_progress_owner_select on public.partner_learning_progress
  for select to authenticated using (partner_id = (select auth.uid()));
create policy learning_progress_admin_select on public.partner_learning_progress
  for select to authenticated using ((select private.is_admin()));

create policy learning_assessments_published_select on public.partner_learning_assessments
  for select to authenticated using (
    status = 'published'
    and exists (select 1 from public.partner_profiles p
      where p.id = (select auth.uid()) and p.status = 'active')
    and (resource_id is null or exists (
      select 1 from public.partner_learning_resources r
      where r.id = resource_id and r.status = 'published')));
create policy learning_assessments_admin_manage on public.partner_learning_assessments
  for all to authenticated using ((select private.is_admin()))
  with check ((select private.is_admin()));

create policy assessment_questions_admin_select on public.partner_assessment_questions
  for select to authenticated using ((select private.is_admin()));
create policy assessment_attempts_owner_select on public.partner_assessment_attempts
  for select to authenticated using (partner_id = (select auth.uid()));
create policy assessment_attempts_admin_select on public.partner_assessment_attempts
  for select to authenticated using ((select private.is_admin()));

create policy partner_missions_active_select on public.partner_missions
  for select to anon, authenticated using (status = 'active');
create policy partner_missions_admin_manage on public.partner_missions
  for all to authenticated using ((select private.is_admin()))
  with check ((select private.is_admin()));

create policy mission_submissions_owner_select on public.partner_mission_submissions
  for select to authenticated using (partner_id = (select auth.uid()));
create policy mission_submissions_admin_select on public.partner_mission_submissions
  for select to authenticated using ((select private.is_admin()));


-- Atomic short-lived inventory reservation. A trusted Edge Function calls this
-- only after validating the buyer request and event registration. The row lock
-- serializes competing reservations for the same offer.
create or replace function public.reserve_event_inventory(
  p_offer_id uuid,
  p_registration_id uuid,
  p_quantity integer,
  p_idempotency_key text,
  p_ttl_seconds integer default 600
) returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_offer public.event_property_offers%rowtype;
  v_opportunity public.opportunities%rowtype;
  v_opportunity_id uuid;
  v_existing public.event_inventory_reservations%rowtype;
  v_reserved integer;
  v_reserved_opportunity integer;
  v_reservation_id uuid;
begin
  if p_quantity is null or p_quantity < 1 then
    raise exception 'Quantity must be at least one' using errcode = '22023';
  end if;
  if p_ttl_seconds is null or p_ttl_seconds < 60 or p_ttl_seconds > 900 then
    raise exception 'Reservation lifetime must be between 60 and 900 seconds'
      using errcode = '22023';
  end if;
  if p_idempotency_key is null or length(trim(p_idempotency_key)) < 12 then
    raise exception 'A valid idempotency key is required' using errcode = '22023';
  end if;

  -- Serialize retries that reuse the same idempotency key, even if they
  -- target different offers and therefore would not share an offer-row lock.
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_idempotency_key, 0));

  select * into v_existing
  from public.event_inventory_reservations
  where idempotency_key = p_idempotency_key;

  if found then
    if v_existing.offer_id <> p_offer_id
       or v_existing.registration_id <> p_registration_id
       or v_existing.quantity <> p_quantity then
      raise exception 'Idempotency key was already used for a different reservation'
        using errcode = '23505';
    end if;
    if v_existing.status = 'held' and v_existing.expires_at <= now() then
      update public.event_inventory_reservations
      set status = 'expired'
      where id = v_existing.id and status = 'held';
      raise exception 'The previous reservation has expired' using errcode = 'P0001';
    end if;
    if v_existing.status in ('released','expired') then
      raise exception 'The previous reservation is no longer active' using errcode = 'P0001';
    end if;
    return v_existing.id;
  end if;

  select opportunity_id into v_opportunity_id
  from public.event_property_offers
  where id = p_offer_id and is_active = true;
  if not found then
    raise exception 'This event offer is not available' using errcode = 'P0001';
  end if;

  select * into v_opportunity
  from public.opportunities
  where id = v_opportunity_id
  for update;
  if not found or v_opportunity.status <> 'Active' or v_opportunity.total_units is null then
    raise exception 'The underlying property opportunity is not available' using errcode = 'P0001';
  end if;

  select o.* into v_offer
  from public.event_property_offers o
  join public.events e on e.id = o.event_id
  where o.id = p_offer_id
    and o.is_active = true
    and e.event_type = 'property_sales'
    and e.status in ('published','registration_open','live')
    and e.visibility = 'public'
  for update of o;

  if not found then
    raise exception 'This event offer is not available' using errcode = 'P0001';
  end if;

  if not exists (
    select 1 from public.event_registrations r
    where r.id = p_registration_id
      and r.event_id = v_offer.event_id
      and r.status = 'registered'
  ) then
    raise exception 'A valid registration for this sales event is required'
      using errcode = '23514';
  end if;
  if v_offer.purchase_percentage * p_quantity > 100 then
    raise exception 'Requested allocation exceeds the full property percentage'
      using errcode = '22023';
  end if;

  update public.event_inventory_reservations
  set status = 'expired'
  where offer_id = p_offer_id
    and status = 'held'
    and expires_at <= now();

  -- One active hold per buyer registration and offer prevents repeated unique
  -- requests from temporarily locking the entire event inventory.
  select * into v_existing
  from public.event_inventory_reservations
  where offer_id = p_offer_id
    and registration_id = p_registration_id
    and status = 'held'
    and expires_at > now();
  if found then
    raise exception 'An active reservation already exists for this registration'
      using errcode = '23505';
  end if;

  select coalesce(sum(r.quantity), 0)::integer into v_reserved
  from public.event_inventory_reservations r
  where r.offer_id = p_offer_id
    and r.status = 'held'
    and r.expires_at > now();

  select coalesce(sum(r.quantity), 0)::integer into v_reserved_opportunity
  from public.event_inventory_reservations r
  join public.event_property_offers o on o.id = r.offer_id
  where o.opportunity_id = v_opportunity_id
    and r.status = 'held'
    and r.expires_at > now();

  if v_offer.inventory_total - v_offer.inventory_sold - v_reserved < p_quantity
     or v_opportunity.total_units - coalesce(v_opportunity.units_sold,0) - v_reserved_opportunity < p_quantity then
    raise exception 'Not enough inventory remains for this property opportunity'
      using errcode = 'P0001';
  end if;
  if v_offer.purchase_percentage * p_quantity <> trunc(v_offer.purchase_percentage * p_quantity)
     or v_offer.purchase_percentage * p_quantity > 100 then
    raise exception 'The selected fraction must map to a whole percentage not exceeding the full property'
      using errcode = '22023';
  end if;

  insert into public.event_inventory_reservations
    (offer_id, registration_id, quantity, purchase_percentage, unit_price,
     commission_rule_id, opportunity_name, opportunity_location, plot_price,
     status, idempotency_key, expires_at)
  values
    (p_offer_id, p_registration_id, p_quantity, v_offer.purchase_percentage,
     v_offer.price, v_offer.commission_rule_id, v_opportunity.name,
     v_opportunity.location, v_opportunity.price_per_unit, 'held',
     p_idempotency_key, now() + make_interval(secs => p_ttl_seconds))
  returning id into v_reservation_id;

  return v_reservation_id;
end;
$function$;

revoke all on function public.reserve_event_inventory(uuid,uuid,integer,text,integer)
  from public, anon, authenticated;
grant execute on function public.reserve_event_inventory(uuid,uuid,integer,text,integer)
  to service_role;



-- Partner onboarding is deliberately pending by default. A signed-in user can
-- create only their own pending partner profile; activation remains admin-only.
create or replace function public.request_partner_onboarding(
  p_user_id uuid,
  p_agreement_version text,
  p_agreement_accepted boolean
) returns public.partner_profiles
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_code text;
  v_profile public.partner_profiles%rowtype;
begin
  if p_user_id is null then
    raise exception 'A verified user id is required' using errcode = '28000';
  end if;
  if p_agreement_accepted is distinct from true
     or nullif(trim(p_agreement_version), '') is null then
    raise exception 'Agreement acceptance is required' using errcode = '22023';
  end if;

  select * into v_profile
  from public.partner_profiles where id = p_user_id;
  if found then return v_profile; end if;

  v_code := 'ORP-' || upper(substr(replace(gen_random_uuid()::text,'-',''),1,10));
  insert into public.partner_profiles
    (id, partner_code, status, agreement_version, agreement_accepted_at)
  values
    (p_user_id, v_code, 'pending', p_agreement_version, now())
  returning * into v_profile;
  return v_profile;
end;
$function$;

revoke all on function public.request_partner_onboarding(uuid,text,boolean)
  from public, anon, authenticated;
grant execute on function public.request_partner_onboarding(uuid,text,boolean)
  to service_role;

-- Payment confirmation is atomic and idempotent. Expired holds are routed to
-- manual review, never allocated automatically after their inventory was freed.
create or replace function public.confirm_event_order_payment(
  p_order_id uuid,
  p_paystack_reference text
) returns text
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_order public.event_orders%rowtype;
  v_reservation public.event_inventory_reservations%rowtype;
  v_offer public.event_property_offers%rowtype;
  v_opportunity public.opportunities%rowtype;
  v_event public.events%rowtype;
  v_registration public.event_registrations%rowtype;
  v_rule public.commission_rules%rowtype;
  v_commission numeric(14,2);
  v_reserved_other_offer integer;
  v_reserved_other_opportunity integer;
  v_payment_id uuid;
  v_holding_id uuid;
  v_units integer;
begin
  select * into v_order
  from public.event_orders where id = p_order_id
  for update;
  if not found then raise exception 'Order not found' using errcode = 'P0002'; end if;
  if v_order.paystack_reference is distinct from p_paystack_reference then
    raise exception 'Payment reference mismatch' using errcode = '23514';
  end if;
  if v_order.payment_status = 'verified' then return 'already_verified'; end if;
  if v_order.payment_status not in ('pending','manual_review') then
    raise exception 'Order is not awaiting payment confirmation' using errcode = '23514';
  end if;

  -- Lock the canonical opportunity before the offer. Reservation creation uses
  -- the same lock order so competing offers cannot oversell the same opportunity.
  select * into v_opportunity
  from public.opportunities
  where id = (select opportunity_id from public.event_property_offers where id = v_order.offer_id)
  for update;
  select * into v_offer from public.event_property_offers
  where id = v_order.offer_id for update;
  select * into v_event from public.events where id = v_offer.event_id;
  select * into v_reservation from public.event_inventory_reservations
  where id = v_order.reservation_id for update;
  select * into v_registration from public.event_registrations
  where id = v_order.registration_id;

  v_units := (v_reservation.purchase_percentage * v_reservation.quantity)::integer;
  select coalesce(sum(r.quantity),0)::integer into v_reserved_other_offer
  from public.event_inventory_reservations r
  where r.offer_id = v_offer.id and r.id <> v_reservation.id
    and r.status = 'held' and r.expires_at > now();
  select coalesce(sum(r.quantity),0)::integer into v_reserved_other_opportunity
  from public.event_inventory_reservations r
  join public.event_property_offers o on o.id = r.offer_id
  where o.opportunity_id = v_offer.opportunity_id
    and r.id <> v_reservation.id
    and r.status = 'held' and r.expires_at > now();

  if v_reservation.status <> 'held'
     or v_reservation.expires_at <= now()
     or v_offer.inventory_total - v_offer.inventory_sold - v_reserved_other_offer < v_reservation.quantity
     or v_opportunity.status <> 'Active'
     or v_event.status not in ('published','registration_open','live','completed')
     or v_opportunity.total_units is null
     or coalesce(v_opportunity.units_sold,0) + v_reservation.quantity + v_reserved_other_opportunity > v_opportunity.total_units
     or v_reservation.purchase_percentage * v_reservation.quantity <> v_units
     or v_reservation.purchase_percentage * v_reservation.quantity > 100
     or v_order.user_id is null
     or v_registration.user_id is distinct from v_order.user_id then
    update public.event_orders set payment_status = 'manual_review'
      where id = p_order_id;
    return 'manual_review';
  end if;

  update public.event_inventory_reservations
  set status = 'confirmed', confirmed_at = now()
  where id = v_reservation.id;
  update public.event_property_offers
  set inventory_sold = inventory_sold + v_reservation.quantity
  where id = v_offer.id;
  update public.opportunities
  set units_sold = coalesce(units_sold,0) + v_reservation.quantity
  where id = v_opportunity.id;

  -- Create the canonical investor holding and payment record used by the
  -- existing Orendina portal. All three writes share this database transaction.
  insert into public.properties
    (user_id, name, location, units, amount_paid, date_acquired, status, type, plot_price)
  values
    (v_order.user_id, v_reservation.opportunity_name, v_reservation.opportunity_location, v_units,
     v_order.amount, current_date, 'Active', 'investment', v_reservation.plot_price)
  returning id into v_holding_id;

  insert into public.payments
    (user_id, property_name, units, amount, reference, status, paid_at, investment_ref, method)
  values
    (v_order.user_id, v_reservation.opportunity_name, v_units, v_order.amount,
     v_order.paystack_reference, 'Confirmed', now(), v_holding_id, 'Paystack')
  returning id into v_payment_id;

  update public.event_orders
  set payment_status = 'verified', verified_at = now(), payment_id = v_payment_id
  where id = p_order_id;

  insert into public.event_allocations
    (order_id, holding_id, quantity, purchase_percentage, allocation_reference)
  values
    (p_order_id, v_holding_id, v_reservation.quantity,
     v_reservation.purchase_percentage * v_reservation.quantity,
     'ORDA-' || upper(substr(replace(gen_random_uuid()::text,'-',''),1,12)))
  on conflict (order_id) do nothing;

  -- Only an active, explicitly attributed partner and an active configured rule
  -- can produce a commission entry. It remains pending review.
  if v_registration.partner_id is not null and v_reservation.commission_rule_id is not null then
    select * into v_rule from public.commission_rules
    where id = v_reservation.commission_rule_id
      and is_active = true
      and effective_from <= now()
      and (effective_until is null or effective_until > now());
    if found and exists (select 1 from public.partner_profiles p
      where p.id = v_registration.partner_id and p.status = 'active') then
      v_commission := case
        when v_rule.calculation_type = 'percentage'
          then round(v_order.amount * v_rule.calculation_value / 100, 2)
        else round(v_rule.calculation_value * v_reservation.quantity, 2)
      end;
      if v_commission > 0 then
        insert into public.commission_entries
          (partner_id, event_order_id, payment_id, rule_id, gross_basis, amount, currency, status)
        values
          (v_registration.partner_id, p_order_id, v_payment_id, v_rule.id, v_order.amount,
           v_commission, v_order.currency, 'pending_review')
        on conflict (event_order_id) do nothing;
      end if;
    end if;
  end if;

  return 'verified';
end;
$function$;

revoke all on function public.confirm_event_order_payment(uuid,text)
  from public, anon, authenticated;
grant execute on function public.confirm_event_order_payment(uuid,text)
  to service_role;


-- Admin-verified learning attendance and points are committed together.
-- Sales-event registrations are explicitly rejected by this routine.
create or replace function public.verify_partner_learning_attendance(
  p_registration_id uuid,
  p_admin_id uuid,
  p_points integer,
  p_note text default null
) returns text
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_registration public.event_registrations%rowtype;
  v_event public.events%rowtype;
begin
  if p_admin_id is null or not exists (
    select 1 from public.profiles p where p.id = p_admin_id and p.is_admin = true
  ) then
    raise exception 'Administrator access required' using errcode = '42501';
  end if;
  if p_points is null or p_points < 0 or p_points > 1000 then
    raise exception 'Points must be between zero and one thousand'
      using errcode = '22023';
  end if;

  select * into v_registration from public.event_registrations
  where id = p_registration_id for update;
  if not found or v_registration.partner_id is null then
    raise exception 'Partner event registration not found' using errcode = 'P0002';
  end if;
  if not exists (select 1 from public.partner_profiles p
    where p.id = v_registration.partner_id and p.status = 'active') then
    raise exception 'Partner account is not active' using errcode = '42501';
  end if;
  select * into v_event from public.events where id = v_registration.event_id;
  if not found or v_event.event_type not in ('partner_webinar','workshop','expert_spotlight') then
    raise exception 'Property sales events do not qualify for learning points'
      using errcode = '23514';
  end if;
  if v_registration.status = 'cancelled' then
    raise exception 'Cancelled registrations cannot receive attendance' using errcode = '23514';
  end if;

  insert into public.event_attendance
    (event_id, registration_id, partner_id, verification_method, verified_by, evidence)
  values
    (v_registration.event_id, v_registration.id, v_registration.partner_id,
     'admin_verified', p_admin_id, jsonb_build_object('note', coalesce(p_note,'')))
  on conflict (registration_id) do nothing;

  update public.event_registrations set status = 'attended'
  where id = p_registration_id and status = 'registered';

  if p_points > 0 then
    insert into public.partner_points_ledger
      (partner_id, points_delta, activity_type, source_id, idempotency_key, note, created_by)
    values
      (v_registration.partner_id, p_points, 'event_attendance', p_registration_id,
       'event-attendance:' || p_registration_id::text,
       coalesce(p_note,'Verified learning event attendance'), p_admin_id)
    on conflict (idempotency_key) do nothing;
  end if;

  return 'verified';
end;
$function$;

revoke all on function public.verify_partner_learning_attendance(uuid,uuid,integer,text)
  from public, anon, authenticated;
grant execute on function public.verify_partner_learning_attendance(uuid,uuid,integer,text)
  to service_role;


-- Append an adjustment and update the current commission amount atomically.
create or replace function public.adjust_partner_commission(
  p_commission_entry_id uuid,
  p_admin_id uuid,
  p_amount_delta numeric,
  p_reason text
) returns numeric
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_entry public.commission_entries%rowtype;
  v_new_amount numeric(14,2);
begin
  if p_admin_id is null or not exists (
    select 1 from public.profiles p where p.id = p_admin_id and p.is_admin = true
  ) then
    raise exception 'Administrator access required' using errcode = '42501';
  end if;
  if p_amount_delta is null or p_amount_delta = 0
     or nullif(trim(p_reason),'') is null then
    raise exception 'A non-zero adjustment and reason are required' using errcode = '22023';
  end if;

  select * into v_entry from public.commission_entries
  where id = p_commission_entry_id for update;
  if not found or v_entry.status not in ('approved_unpaid','adjusted') then
    raise exception 'Only approved unpaid commission can be adjusted' using errcode = '23514';
  end if;
  v_new_amount := v_entry.amount + p_amount_delta;
  if v_new_amount < 0 then
    raise exception 'Adjustment cannot reduce commission below zero' using errcode = '22023';
  end if;

  insert into public.commission_adjustments
    (commission_entry_id, amount_delta, reason, created_by)
  values
    (p_commission_entry_id, p_amount_delta, trim(p_reason), p_admin_id);

  update public.commission_entries
  set amount = v_new_amount, status = 'adjusted'
  where id = p_commission_entry_id;
  return v_new_amount;
end;
$function$;

revoke all on function public.adjust_partner_commission(uuid,uuid,numeric,text)
  from public, anon, authenticated;
grant execute on function public.adjust_partner_commission(uuid,uuid,numeric,text)
  to service_role;


-- Attribute a canonical investor payment to a converted partner lead.
-- This is invoked by an authenticated admin workflow after the existing payment
-- record is confirmed. It never trusts client-supplied commission amounts.
create or replace function public.attribute_confirmed_payment_commission(
  p_payment_id uuid,
  p_lead_id uuid,
  p_rule_id uuid,
  p_admin_id uuid
) returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_payment public.payments%rowtype;
  v_lead public.partner_leads%rowtype;
  v_partner public.partner_profiles%rowtype;
  v_rule public.commission_rules%rowtype;
  v_profile public.profiles%rowtype;
  v_property_name text;
  v_amount numeric(14,2);
  v_entry_id uuid;
begin
  if p_admin_id is null or not exists (
    select 1 from public.profiles p where p.id = p_admin_id and p.is_admin = true
  ) then
    raise exception 'Administrator access required' using errcode = '42501';
  end if;

  select * into v_payment from public.payments
  where id = p_payment_id for update;
  if not found or v_payment.status is distinct from 'Confirmed' or v_payment.user_id is null
     or v_payment.amount is null or v_payment.amount <= 0 or v_payment.paid_at is null then
    raise exception 'A confirmed payment with an amount and payment date is required'
      using errcode = '23514';
  end if;

  select * into v_lead from public.partner_leads
  where id = p_lead_id for update;
  if not found or v_lead.status not in ('converted','closed')
     or v_lead.opportunity_id is null
     or v_lead.attribution_started_at > v_payment.paid_at
     or v_lead.attribution_expires_at is null
     or v_lead.attribution_expires_at < v_payment.paid_at then
    raise exception 'Lead is not converted or outside its approved attribution window'
      using errcode = '23514';
  end if;

  select * into v_partner from public.partner_profiles
  where id = v_lead.partner_id and status = 'active';
  if not found then raise exception 'Partner account is not active' using errcode = '42501'; end if;

  select * into v_profile from public.profiles where id = v_payment.user_id;
  if not found or not (
    (v_lead.email is not null and lower(trim(v_lead.email)) = lower(trim(coalesce(v_profile.email,''))))
    or (v_lead.normalized_phone is not null and
        regexp_replace(coalesce(v_profile.phone,''), '[^0-9]', '', 'g') = v_lead.normalized_phone)
  ) then
    raise exception 'Payment customer does not match the attributed lead'
      using errcode = '23514';
  end if;

  select coalesce(v_payment.property_name,
    (select pr.name from public.properties pr where pr.id = v_payment.investment_ref))
  into v_property_name;
  if not exists (
    select 1 from public.opportunities o
    where o.id = v_lead.opportunity_id
      and lower(trim(coalesce(o.name,''))) = lower(trim(coalesce(v_property_name,'')))
  ) then
    raise exception 'Payment property does not match the lead opportunity'
      using errcode = '23514';
  end if;

  select * into v_rule from public.commission_rules
  where id = p_rule_id
    and opportunity_id = v_lead.opportunity_id
    and is_active = true
    and effective_from <= v_payment.paid_at
    and (effective_until is null or effective_until >= v_payment.paid_at);
  if not found then raise exception 'Commission rule is not valid for this opportunity and payment date'
    using errcode = '23514'; end if;

  v_amount := case
    when v_rule.calculation_type = 'percentage'
      then round(v_payment.amount * v_rule.calculation_value / 100, 2)
    else round(v_rule.calculation_value, 2)
  end;
  if v_amount <= 0 then raise exception 'Calculated commission is zero' using errcode = '22023'; end if;

  insert into public.commission_entries
    (partner_id, lead_id, payment_id, rule_id, gross_basis, amount, currency, status)
  values
    (v_lead.partner_id, v_lead.id, v_payment.id, v_rule.id,
     v_payment.amount, v_amount, 'NGN', 'pending_review')
  on conflict (payment_id, rule_id, partner_id) where payment_id is not null
  do nothing
  returning id into v_entry_id;

  if v_entry_id is null then
    select id into v_entry_id from public.commission_entries
    where payment_id = p_payment_id and rule_id = p_rule_id and partner_id = v_lead.partner_id;
  end if;
  return v_entry_id;
end;
$function$;

revoke all on function public.attribute_confirmed_payment_commission(uuid,uuid,uuid,uuid)
  from public, anon, authenticated;
grant execute on function public.attribute_confirmed_payment_commission(uuid,uuid,uuid,uuid)
  to service_role;


-- Mission review and point award happen in one transaction and cannot award
-- twice if the administrator retries the review request.
create or replace function public.review_partner_mission_submission(
  p_submission_id uuid,
  p_admin_id uuid,
  p_decision text,
  p_review_note text default null
) returns text
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_submission public.partner_mission_submissions%rowtype;
  v_mission public.partner_missions%rowtype;
begin
  if p_admin_id is null or not exists (
    select 1 from public.profiles p where p.id = p_admin_id and p.is_admin = true
  ) then
    raise exception 'Administrator access required' using errcode = '42501';
  end if;
  if p_decision not in ('approved','rejected') then
    raise exception 'Decision must be approved or rejected' using errcode = '22023';
  end if;

  select * into v_submission from public.partner_mission_submissions
  where id = p_submission_id for update;
  if not found or v_submission.status not in ('submitted','under_review') then
    raise exception 'Mission submission is not awaiting review' using errcode = '23514';
  end if;
  select * into v_mission from public.partner_missions
  where id = v_submission.mission_id;
  if not found then raise exception 'Mission not found' using errcode = 'P0002'; end if;
  if not exists (select 1 from public.partner_profiles p
    where p.id = v_submission.partner_id and p.status = 'active') then
    raise exception 'Partner account is not active' using errcode = '42501';
  end if;

  update public.partner_mission_submissions
  set status = p_decision, reviewed_by = p_admin_id,
      reviewed_at = now(), review_note = nullif(trim(coalesce(p_review_note,'')),'')
  where id = p_submission_id;

  if p_decision = 'approved' and v_mission.points_reward > 0 then
    insert into public.partner_points_ledger
      (partner_id, points_delta, activity_type, source_id, idempotency_key, note, created_by)
    values
      (v_submission.partner_id, v_mission.points_reward, 'mission',
       p_submission_id, 'mission-submission:' || p_submission_id::text,
       'Approved mission: ' || v_mission.title, p_admin_id)
    on conflict (idempotency_key) do nothing;
  end if;
  return p_decision;
end;
$function$;

revoke all on function public.review_partner_mission_submission(uuid,uuid,text,text)
  from public, anon, authenticated;
grant execute on function public.review_partner_mission_submission(uuid,uuid,text,text)
  to service_role;


-- Learning progress and completion points are updated atomically.
create or replace function public.update_partner_learning_progress(
  p_partner_id uuid,
  p_resource_id uuid,
  p_progress_percent numeric,
  p_last_position_seconds integer
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_resource public.partner_learning_resources%rowtype;
  v_progress public.partner_learning_progress%rowtype;
begin
  if p_progress_percent is null or p_progress_percent < 0 or p_progress_percent > 100
     or p_last_position_seconds is null or p_last_position_seconds < 0 then
    raise exception 'Invalid learning progress' using errcode = '22023';
  end if;
  if not exists (select 1 from public.partner_profiles p
    where p.id = p_partner_id and p.status = 'active') then
    raise exception 'Active partner account required' using errcode = '42501';
  end if;
  select * into v_resource from public.partner_learning_resources
  where id = p_resource_id and status = 'published'
    and (visibility = 'public' or visibility = 'partners');
  if not found then raise exception 'Learning resource not available' using errcode = 'P0002'; end if;

  insert into public.partner_learning_progress
    (resource_id,partner_id,progress_percent,last_position_seconds,status,completed_at)
  values
    (p_resource_id,p_partner_id,p_progress_percent,p_last_position_seconds,
     case when p_progress_percent >= 100 then 'completed' else 'in_progress' end,
     case when p_progress_percent >= 100 then now() else null end)
  on conflict (resource_id,partner_id) do update set
    progress_percent = greatest(public.partner_learning_progress.progress_percent, excluded.progress_percent),
    last_position_seconds = excluded.last_position_seconds,
    status = case when public.partner_learning_progress.status = 'completed'
      or excluded.status = 'completed' then 'completed' else 'in_progress' end,
    completed_at = coalesce(public.partner_learning_progress.completed_at, excluded.completed_at),
    updated_at = now()
  returning * into v_progress;

  -- Progress is self-reported and does not award points. An administrator
  -- verifies completion before any resource-completion reward is credited.
  return jsonb_build_object('progress_id',v_progress.id,'status',v_progress.status,
    'progress_percent',v_progress.progress_percent,'points_awarded',0);
end;
$function$;

revoke all on function public.update_partner_learning_progress(uuid,uuid,numeric,integer)
  from public, anon, authenticated;
grant execute on function public.update_partner_learning_progress(uuid,uuid,numeric,integer)
  to service_role;

-- Assessments are graded server-side; answer keys never leave the database.
create or replace function public.submit_partner_learning_assessment(
  p_partner_id uuid,
  p_assessment_id uuid,
  p_answers jsonb
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_assessment public.partner_learning_assessments%rowtype;
  v_question record;
  v_total integer := 0;
  v_correct integer := 0;
  v_score integer;
  v_passed boolean;
  v_attempt_count integer;
  v_attempt_id uuid;
  v_points integer := 0;
  v_point_row uuid;
begin
  if jsonb_typeof(p_answers) <> 'object' then
    raise exception 'Answers must be an object' using errcode = '22023';
  end if;
  if not exists (select 1 from public.partner_profiles p
    where p.id = p_partner_id and p.status = 'active') then
    raise exception 'Active partner account required' using errcode = '42501';
  end if;

  select * into v_assessment from public.partner_learning_assessments
  where id = p_assessment_id and status = 'published'
  for update;
  if not found then raise exception 'Assessment not available' using errcode = 'P0002'; end if;

  if v_assessment.resource_id is not null and not exists (
    select 1 from public.partner_learning_resources r
    where r.id = v_assessment.resource_id and r.status = 'published'
      and (r.visibility = 'public' or r.visibility = 'partners')
  ) then
    raise exception 'Assessment resource is not available' using errcode = 'P0002';
  end if;

  select count(*) into v_attempt_count from public.partner_assessment_attempts
  where assessment_id = p_assessment_id and partner_id = p_partner_id;
  if v_attempt_count >= v_assessment.attempts_allowed then
    raise exception 'Assessment attempt limit reached' using errcode = '23514';
  end if;

  for v_question in
    select id,correct_answer from public.partner_assessment_questions
    where assessment_id = p_assessment_id
  loop
    v_total := v_total + 1;
    if p_answers ->> v_question.id::text is null then
      raise exception 'Answer every question before submitting' using errcode = '22023';
    end if;
    if p_answers ->> v_question.id::text = v_question.correct_answer then
      v_correct := v_correct + 1;
    end if;
  end loop;
  if v_total = 0 then raise exception 'Assessment has no questions' using errcode = '23514'; end if;

  v_score := round(v_correct::numeric * 100 / v_total)::integer;
  v_passed := v_score >= v_assessment.pass_score;

  insert into public.partner_assessment_attempts
    (assessment_id,partner_id,answers,score,passed)
  values (p_assessment_id,p_partner_id,p_answers,v_score,v_passed)
  returning id into v_attempt_id;

  if v_passed and v_assessment.points_reward > 0 then
    insert into public.partner_points_ledger
      (partner_id,points_delta,activity_type,source_id,idempotency_key,note)
    values
      (p_partner_id,v_assessment.points_reward,'assessment',p_assessment_id,
       'assessment-pass:' || p_partner_id::text || ':' || p_assessment_id::text,
       'Passed assessment: ' || v_assessment.title)
    on conflict (idempotency_key) do nothing
    returning id into v_point_row;
    if v_point_row is not null then v_points := v_assessment.points_reward; end if;
  end if;

  return jsonb_build_object('attempt_id',v_attempt_id,'score',v_score,
    'passed',v_passed,'points_awarded',v_points,'attempts_used',v_attempt_count + 1,
    'attempts_allowed',v_assessment.attempts_allowed);
end;
$function$;

revoke all on function public.submit_partner_learning_assessment(uuid,uuid,jsonb)
  from public, anon, authenticated;
grant execute on function public.submit_partner_learning_assessment(uuid,uuid,jsonb)
  to service_role;


create or replace function public.award_verified_learning_completion(
  p_partner_id uuid,
  p_resource_id uuid,
  p_admin_id uuid
) returns integer
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_resource public.partner_learning_resources%rowtype;
  v_points integer := 0;
  v_inserted integer;
begin
  if p_admin_id is null or not exists (
    select 1 from public.profiles p where p.id = p_admin_id and p.is_admin = true
  ) then
    raise exception 'Administrator access required' using errcode = '42501';
  end if;
  if not exists (select 1 from public.partner_profiles p
    where p.id = p_partner_id and p.status = 'active') then
    raise exception 'Partner account is not active' using errcode = '42501';
  end if;
  select * into v_resource from public.partner_learning_resources
  where id = p_resource_id and status = 'published';
  if not found then raise exception 'Learning resource not found' using errcode = 'P0002'; end if;
  if not exists (select 1 from public.partner_learning_progress p
    where p.partner_id = p_partner_id and p.resource_id = p_resource_id
      and p.status = 'completed' and p.progress_percent >= 100) then
    raise exception 'Partner has not completed this resource' using errcode = '23514';
  end if;

  if v_resource.points_reward > 0 then
    insert into public.partner_points_ledger
      (partner_id,points_delta,activity_type,source_id,idempotency_key,note,created_by)
    values
      (p_partner_id,v_resource.points_reward,'learning',p_resource_id,
       'learning-resource:' || p_partner_id::text || ':' || p_resource_id::text,
       'Verified completion: ' || v_resource.title,p_admin_id)
    on conflict (idempotency_key) do nothing
    returning points_delta into v_points;
  end if;
  return coalesce(v_points,0);
end;
$function$;

revoke all on function public.award_verified_learning_completion(uuid,uuid,uuid)
  from public, anon, authenticated;
grant execute on function public.award_verified_learning_completion(uuid,uuid,uuid)
  to service_role;

commit;

-- Deployment gate:
-- 1. Review existing grants, policies, storage buckets and actual app routes.
-- 2. Implement trusted partner onboarding, lead intake, atomic inventory holds,
--    Paystack signature verification, payment reconciliation and ledger writes.
-- 3. Add regression tests for partner/investor separation and every RLS policy.
-- 4. Apply only after explicit approval for this exact production migration.
