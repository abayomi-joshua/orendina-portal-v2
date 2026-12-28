# Orendina Partner Hub build status

Updated: 28 December 2026

## Current branch

- Repository: `abayomi-joshua/orendina-portal-v2`
- Working branch: `partner-hub-events-foundation`
- Base: `main`
- Production branch and live deployments have not been changed.

## Implemented in this branch

### Interface
- `partner-hub.html`: responsive, commission-first Partner Hub UI preview.
- Dedicated navigation item and page for Events, distinct from Business and Learn.
- Sales and partner-learning event journeys are visually separate.

### Database draft
- `supabase/migrations/20261228220000_partner_hub_core.sql`
- Additive partner identity linked to existing `profiles`.
- Leads, explicit attribution windows, commission rules, commission entries and append-only adjustments.
- Dedicated event catalogue, sessions, recordings, registrations, attendance, property offers, inventory reservations, orders and allocations.
- Partner points ledger and missions.
- Learning resources, progress, assessments, answer keys and attempts.
- Row-level security and owner/admin read policies.
- Server-only database routines for onboarding, inventory holds, payment confirmation, lead/payment attribution, commission adjustments, attendance/points, mission review and assessment grading.

### Edge Functions
Partner identity and lead attribution:
- `partner-onboard`
- `partner-lead-submit`
- `admin-review-partner`
- `admin-review-lead`
- `admin-attribute-payment`

Commission:
- `admin-manage-commission-rule`
- `admin-review-commission`
- `admin-adjust-commission`

Events and checkout:
- `admin-manage-event`
- `admin-manage-event-offer`
- `admin-manage-event-session`
- `admin-manage-event-recording`
- `event-register`
- `event-reserve-paystack`
- `paystack-event-webhook`
- `event-order-status`
- `partner-learning-register`
- `admin-verify-learning-attendance`

Learn, assessments and missions:
- `admin-manage-learning-resource`
- `partner-learning-progress`
- `admin-award-learning-completion`
- `admin-create-assessment`
- `partner-assessment-get`
- `partner-assessment-submit`
- `partner-mission-submit`
- `admin-manage-mission`
- `admin-review-mission`

Shared code and deployment config:
- `supabase/functions/_shared/http.ts`
- `supabase/config.toml`
- `docs/partner-hub-api.md`

### Important transaction behavior
- Property sales event checkout requires a signed-in investor account.
- A confirmed event payment creates a canonical row in existing `properties` and `payments`, and links the event allocation to that holding.
- Opportunity units, offer inventory and active reservations are checked/locked together to prevent cross-offer overselling.
- Paystack webhook signature and transaction are independently verified.
- Expired or unreconcilable paid holds enter manual review; no automatic over-allocation.
- Event referral commission starts pending review and is separate from the buyer's property allocation.
- Legacy investor payment attribution is an admin workflow requiring an already confirmed/reconciled payment, matching buyer contact, matching property/opportunity and an approved attribution window.
- Partner learning attendance and mission approvals award points separately from commission.
- Self-reported learning progress does not award points; assessment passing and admin-verified completion can.

## Verification performed

- Read-only inspection confirmed Project A's existing tables and columns used by the canonical event allocation path.
- Read-only inspection confirmed Project A currently has no deployed Edge Functions.
- GitHub Actions run `52392348523` completed successfully: all Edge Function entrypoints type-checked and the migration passed in isolated PostgreSQL.
- GitHub Actions run `52392472420` completed successfully on the latest schema/function code: Edge Function type-check, isolated PostgreSQL migration, and inventory/payment/commission integration tests all passed.
- The integration test verifies idempotent reservation, rejection of duplicate active holds, cross-offer inventory protection, canonical investor holding/payment creation, partner commission creation, and webhook retry idempotency.

## Not done

- Migration has **not** been applied to production Project A.
- No Edge Functions have been deployed to Project A.
- No Paystack secrets or callback/webhook configuration have been added.
- No investor data, payments, holdings, DNS, Vercel settings or live deployments have been changed.
- No PR has been opened or merged.

## Launch blockers
- Finalize and publish the partner agreement, then configure `PARTNER_AGREEMENT_VERSION`.
- Configure Paystack secret, callback URL and webhook in the Paystack account.
- Verify exact production grants, RLS, storage and live portal/Vercel mapping immediately before deployment.
- Implement/refine refund, chargeback and reversal operations.
- Decide whether partner phone OTP is required.
- Implement learning-event capacity/waitlist rules and mission file evidence after Storage is configured.
- Wire the static UI to the real endpoints and perform end-to-end tests.
- Review the exact migration and approve its application to Project A separately.
