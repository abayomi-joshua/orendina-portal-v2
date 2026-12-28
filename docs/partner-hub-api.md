# Orendina Partner Hub API and deployment notes

Updated: 28 December 2026

This document describes the branch implementation. It is not a statement that the functions or migration are deployed to Project A.

## Authentication and server secrets

Authenticated endpoints require the caller's Supabase access token in the Authorization bearer header. Administrator endpoints also check `public.profiles.is_admin` from the database. They do not trust user-editable metadata.

The Edge Functions use the server-side service key only. Never place it in the browser bundle.

Required Edge Function secrets/configuration:
- `PAYSTACK_SECRET_KEY`: Paystack secret key for event checkout and webhook verification.
- `PAYSTACK_CALLBACK_URL`: HTTPS return URL in the public event checkout application.
- `PARTNER_AGREEMENT_VERSION`: exact current partner agreement version accepted by the onboarding endpoint.
- Supabase runtime credentials: `SUPABASE_URL`, `SUPABASE_ANON_KEY` (or publishable key), and `SUPABASE_SERVICE_ROLE_KEY` (or the supported secret-key environment variable).

The project must also have a published partner agreement document matching `PARTNER_AGREEMENT_VERSION`. The Edge Function intentionally returns 503 until that version is configured.

Configure the Paystack webhook to call:
`https://vumoubhczqauqtmhnmjx.supabase.co/functions/v1/paystack-event-webhook`

The webhook is the only endpoint configured without JWT verification. It verifies Paystack's HMAC SHA-512 signature over the raw body and independently verifies the transaction with Paystack before calling the database confirmation routine.

## Partner identity and lead attribution

### `partner-onboard`
POST, signed-in user.

```json
{ "agreement_version": "configured-version", "accepted_agreement": true }
```

Creates a pending partner profile linked to the user's existing investor account. It does not create a second login or activate the partner automatically.

### `partner-lead-submit`
POST, active partner.

```json
{
  "full_name": "Prospect name",
  "email": "prospect@example.com",
  "phone": "+2348000000000",
  "location": "Ibadan",
  "opportunity_id": "existing-opportunity-uuid",
  "consent_confirmed": true
}
```

Requires an existing active property opportunity and contact consent. Duplicate phone numbers are rejected for review instead of silently creating a second lead.

### `admin-review-lead`
POST, administrator. Status can move through the defined lead pipeline. When accepting a lead, the administrator must supply `attribution_days` (1–365). This sets the explicit attribution window. A converted/closed lead outside that window cannot generate commission.

### `admin-attribute-payment`
POST, administrator.

```json
{
  "payment_id": "existing-confirmed-payment-uuid",
  "lead_id": "converted-lead-uuid",
  "commission_rule_id": "active-rule-uuid"
}
```

The database routine verifies the existing payment is `Confirmed`, checks the buyer's email/phone against the lead, checks the property name against the selected opportunity, checks the approved attribution window and active commission rule, and calculates commission server-side. The resulting commission starts in `pending_review`.

Important: the legacy investor portal currently has an administrator action that manually changes a payment to `Confirmed`. This attribution endpoint does not independently verify the payment provider for those legacy payments. Use it only after the payment has been independently reconciled. The new event-sales checkout has its own Paystack webhook verification path.

## Commission administration

### `admin-manage-commission-rule`
Creates a versioned rule. Rule types are `percentage` or `fixed`; percentage rules are capped at 100%. Rules are tied to a specific opportunity or a null opportunity for later use, but the legacy payment attribution routine requires an exact opportunity match.

### `admin-review-commission`
Actions:
- `approve`: pending review to approved unpaid.
- `reject`: pending review to rejected.
- `reapprove`: adjusted to approved unpaid.
- `pay`: approved unpaid to paid, with a payout reference.

The endpoint records the administrator and timestamps for approval/payment.

### `admin-adjust-commission`
Appends an adjustment record and updates the current amount in one database transaction. Only approved unpaid or previously adjusted entries can be adjusted. Paid entries are not silently rewritten.

## Dedicated Events module

The catalogue distinguishes `property_sales`, `partner_webinar`, `workshop`, `expert_spotlight`, and `recording`.

### Property sales

1. `event-register` requires a signed-in investor account. It records the buyer's account, event details, terms acceptance and optional active partner referral code. Self-referral is rejected.
2. `event-reserve-paystack` requires a signed-in investor and an `X-Idempotency-Key` header. It validates the buyer details against the registration, reserves inventory for ten minutes, computes the amount from the stored offer price, creates an order and initializes Paystack.
3. `paystack-event-webhook` verifies the signed webhook and then calls Paystack's verification API. It compares currency and exact amount before confirming the order.
4. The database confirmation routine locks the opportunity and offer, confirms the reservation, updates canonical opportunity units sold, creates the existing investor `properties` holding and `payments` row, links the allocation to the holding, and creates an eligible partner commission entry in pending review.
5. If the reservation expired or the canonical inventory no longer reconciles, the paid order goes to `manual_review`. It is never silently allocated after its hold expired.
6. `event-order-status` lets the buyer check the result using the payment reference and registered phone number.

Sales inventory is protected at both the offer and underlying opportunity levels, including across multiple offers for the same opportunity. The reservation snapshots the price, percentage, commission rule and property details so later admin edits cannot silently change an active checkout. The current implementation maps event fractions to the existing investor portal's integer `properties.units` field; an offer/quantity combination that does not produce a whole percentage or exceeds 100% is rejected.

### Partner learning events

- `partner-learning-register`: active partner registration for webinars, workshops and Expert Spotlight sessions.
- `admin-verify-learning-attendance`: administrator-verified attendance and points are committed atomically. Property sales events are rejected by this routine.
- `admin-manage-event`, `admin-manage-event-offer`, `admin-manage-event-session`, and `admin-manage-event-recording`: administrator tools for the event catalogue and its content.

Sales event attendance is not a learning attendance record and cannot earn learning points.

## Learn, assessments and missions

- `admin-manage-learning-resource`: manages books, courses, videos, documentaries, audio and templates. Resources currently use HTTPS external destinations because Project A has no confirmed Storage bucket setup.
- `partner-learning-progress`: stores progress and playback position for an active partner. Self-reported progress alone does not award points.
- `admin-award-learning-completion`: awards resource-completion points only after an administrator verifies the partner's completed progress.
- `admin-create-assessment`: creates assessment questions and keeps answer keys server-side. It can publish after all questions have been saved.
- `partner-assessment-get`: returns question text and options, never the answer key.
- `partner-assessment-submit`: grades answers in the database and enforces the attempt limit. A passing assessment awards points only once.
- `partner-mission-submit`: accepts text submissions from active partners.
- `admin-manage-mission` and `admin-review-mission`: manage missions and award points only when an administrator approves a submission.

Points are a separate ledger. They are not commission, cash or a payout balance.

## Current limitations before launch

- No Edge Functions have been deployed to Project A.
- The SQL migration has not been applied to Project A.
- Paystack secrets, callback URL and webhook registration have not been configured.
- The current public Partner Hub interface is a static UI preview and is not wired to these endpoints.
- The partner agreement content/version still needs to be finalized.
- Partner phone OTP verification is not integrated.
- Event learning capacity/waitlist enforcement is not yet implemented.
- Mission submissions currently accept text only; file uploads await a confirmed Storage bucket and policy.
- The legacy payment-to-commission workflow is administrator initiated and depends on prior independent payment reconciliation.
- The current event checkout links confirmed event purchases to existing investor holdings. Refunds, chargebacks, and reversals require a separate audited workflow before launch.

## Test coverage

The branch includes a CI workflow that:
1. Type-checks the Edge Function entrypoints with Deno.
2. Runs the full migration against an isolated PostgreSQL fixture with representative existing Orendina tables.

The isolated migration test does not modify the production Supabase project.
