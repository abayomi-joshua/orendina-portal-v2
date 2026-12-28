# Orendina Partner Hub and Events: backend implementation contract

Status: design contract for the isolated `partner-hub-events-foundation` branch. This document does not apply database changes or alter production data.

## Product boundaries

The Partner Hub is a business platform, not a course/reward site. Commission is the primary partner value. Points are a separate participation and learning reward. Never convert points to money or display them as commission unless a separately approved redemption policy explicitly defines that conversion.

The existing investor portal remains intact. Partner identity and permissions extend the existing authenticated account model; partners must not inherit investor or admin permissions by default.

## Modules

- Home: commission overview, pipeline, next events and partner activity.
- Business: property opportunities, marketing assets, lead registration, attribution, inspections and transaction progress.
- Events: dedicated event centre with separate property-sales and partner-learning journeys.
- Learn: resource library, progress, assessments and bookmarks.
- Missions: assigned activities and verified submissions.
- Wallet: commission ledger/payouts and points ledger displayed separately.
- Profile: partner identity, verification, agreement and preferences.
- Admin: partner review, property/campaign configuration, lead disputes, commission approvals, event operations, content, points rules, rewards and audit history.

## Events are a first-class module

Use one event catalogue and shared event identity, but branch the operational workflow by event type. Do not treat every event as the same kind of attendance record.

### Event types

1. `property_sales`: public sales presentation, launch or livestream.
2. `partner_webinar`: partner training or educational live session.
3. `workshop`: practical training with optional tasks or assessment.
4. `expert_spotlight`: expert interview, Q&A or recorded session.
5. `recording`: on-demand replay of an eligible learning event.

### Shared event fields

- title, slug, description, cover/media references
- event_type, visibility, status
- starts_at, ends_at, timezone
- venue or livestream provider/reference
- registration_open_at, registration_close_at
- capacity and registration rules where applicable
- host/speaker, organiser, created_by, published_at
- metadata and created/updated timestamps

### Property sales event workflow

Draft -> scheduled -> published -> registration_open -> live -> completed; allow cancelled/archived terminal states.

The event may attach one or more properties and sale options. Each sale option must reference the canonical property/opportunity and define the available purchase unit/percentage, price, inventory quantity, commission policy reference (if relevant to partner attribution), and sale terms. Never invent or silently infer a commission rate.

Buyer flow:
1. Open public event page.
2. Select a property and an available purchase option.
3. Create a short-lived inventory reservation using a database transaction/locking strategy.
4. Capture buyer details and required terms acceptance.
5. Create a pending order/payment attempt with a unique idempotency key.
6. Verify payment server-side using Paystack verification/webhook; browser redirects are not proof of payment.
7. On verified payment, atomically confirm the order and inventory allocation.
8. On expiry, failed payment or cancellation, release the reservation safely.
9. Generate the buyer's transaction/allocation record and surface the appropriate documents in the investor portal.

Controls:
- Prevent overselling through row locking or an equivalent atomic reservation operation.
- Enforce unique payment references and idempotent webhook processing.
- Never allow the client to set payment status, allocation status, sold inventory, or commission status.
- A sales-event registration or attendance does not automatically create learning points.
- Preserve the existing Tally/Paystack registration route until a tested replacement is approved.

### Partner learning event workflow

Draft -> scheduled -> published -> registration_open -> live -> completed; recordings can subsequently become on-demand resources.

Partner flow:
1. Eligible partner registers.
2. Partner receives event details and access instructions.
3. Attendance is recorded using a configured verification method: authenticated check-in, time-limited code, provider attendance import, or admin verification.
4. If a recording is published, playback/read progress may be tracked.
5. Where points are offered, the partner completes the specified assessment or verification activity.
6. Server-side rules determine eligibility and create a points-ledger entry once only.

Attendance by itself should award points only when the event's published rules explicitly say so. Points are never commission.

### Suggested event tables

- `events`: shared event metadata and lifecycle.
- `event_registrations`: user/partner/buyer registration, attendance state and timestamps.
- `event_sessions`: agenda, speakers, stream details and session-level timings.
- `event_recordings`: protected recording/resource references and publication state.
- `event_attendance`: auditable check-ins/imports with verification source.
- `event_property_offers`: properties/options attached to property-sales events.
- `event_inventory_reservations`: expiring, concurrency-safe holds.
- `event_orders`: buyer order and payment state.
- `event_allocations`: confirmed purchased interests/units, linked to existing investment/holding records where compatible.

Do not duplicate the canonical property, investor, payment or holding records. Exact foreign keys must be selected after rechecking the live Project A schema and current production code.

## Commission and attribution

Commission is earned from a qualifying, verified transaction under an approved, versioned commission rule. Link commission to partner, lead/referral, transaction, property, rule version and approval history.

Suggested lifecycle: pending_review -> approved_unpaid -> paid; with disputed, rejected, adjusted and reversed states. Corrections must append adjustments/reversals; never silently overwrite historical amounts.

Lead attribution must handle duplicate leads, existing customers, attribution windows, reassignment, disputes and admin review. Sharing a link alone is not a commission event.

## Points and learning

Keep a separate append-only points ledger. A points award references the partner, rule, verified source activity and (where applicable) assessment attempt or mission submission. Enforce idempotency so repeated callbacks cannot award points twice.

Learning progress is evidence, not a guaranteed claim that a user consumed every second/page. Use resource-specific checks such as chapter progress, playback progress, timed/randomised assessment, pass mark and limited attempts.

## Security and operational requirements

- Reconfirm Project A's current schema, RLS policies and private admin helper before writing migrations.
- Use least-privilege RLS: partners can read/update only their own permitted profile and records; admins use explicit role checks.
- Do not grant admin based on client-side metadata or a mutable public profile field.
- Commission, points, payment verification, inventory reservation and allocation must be server-side.
- Record actor, action, entity, before/after values, reason and timestamp for sensitive admin changes.
- Add indexes for foreign keys and frequent status/date filters.
- Store event recordings and private buyer documents in private storage with signed, short-lived access.
- Verify Paystack webhook signatures and idempotency.
- Test partner-to-partner isolation, investor/partner role separation, admin permissions, duplicate webhook delivery, concurrent inventory reservation, expired reservations, disputed attribution and ledger reversals.

## Implementation order

1. Confirm exact live source/deployment and production schema.
2. Partner identity and role model; no change to existing investor access.
3. Lead registration, attribution and business pipeline.
4. Commission rules, ledger, approvals and payout history.
5. Shared events catalogue and partner learning event workflow.
6. Public property-sales event workflow with inventory reservation and verified payments.
7. Learning resources, assessments, points ledger and missions.
8. Admin operations, audit trail, notifications and reports.
9. Security, regression and mobile acceptance tests.

## Preview disclaimer

The current `partner-hub.html` is a front-end interaction/design foundation with illustrative values only. It is not connected to Supabase, Paystack, live events, production partner records or real commission/points. Do not deploy it as a live portal until the backend and access controls above are implemented and tested.
