# Subscription billing rules

Scope: what Sebetsa's owner (Auris Nexus) bills subscribing organisations. Platform-owner data only; tenants never see it.
No payment gateway is connected. Money is recorded by the platform administrator. Nothing here sends or collects money.

## Model

- **Invoice** (`subscription_invoices`): one per organisation per month. `amount_due` is fixed when it is created, from the
  plan price at that time, and is never recalculated if the price changes later.
- **Transaction** (`subscription_transactions`): append-only history against an invoice. Rows are never updated or deleted
  (a database trigger enforces this, even for the platform administrator). Mistakes are corrected by a new row.

| Kind | Effect | Rules |
|---|---|---|
| `payment` | adds to what was received | any positive amount; more than owed is allowed (overpayment) |
| `refund` | subtracts | cannot exceed what has been received |
| `reversal` | subtracts the full original payment | must refer to a payment on the same invoice; a payment can be reversed once; reversals cannot be reversed |
| `waiver` | reduces what is owed | cannot exceed the outstanding balance |
| `failed` | none | records a failed attempt for the audit trail |

```
net_received = payments − refunds − reversals
balance      = amount_due − waived − net_received        (negative = overpaid)
```

## Invoice status (derived, never stored)

| Status | When |
|---|---|
| `unpaid` | balance > 0 and net_received ≤ 0 |
| `partial` | balance > 0 and net_received > 0 |
| `paid` | balance = 0 |
| `overpaid` | balance < 0 |

A month with no invoice has had nothing recorded and counts as unpaid.

## Access rules (explicit)

Recording money **never** changes access by itself.

- Organisation `status` (`active`, `suspended`, ...) and subscription `status` (`trialing`, `active`, `past_due`, `cancelled`)
  are changed only by a deliberate platform-owner action.
- A `suspended` organisation is blocked by the tenant gate. `past_due` does not block access.
- Receiving a payment for a suspended organisation does not reactivate it; the owner reactivates it.
- Organisations with billing history cannot be hard-deleted (financial records are retained).

## Idempotency and future gateways

`platform_record_transaction` accepts `provider` and `provider_event_id`. A second call with the same pair returns the
original transaction and records nothing, so a repeated webhook cannot double-count. No gateway is integrated; when one is,
its webhook handler should call this function with the event id.

## Legacy table

`subscription_payments` (one row per month, overwritten by upsert) is kept only so an application release that still writes to
it keeps working. Writes are mirrored into the ledger by trigger: an overwrite becomes a delta payment or refund, so history
is preserved. Read balances from `subscription_invoice_balances`.

## Evidence

`supabase/rls-tests/live_billing_ledger.sql` (runs in CI): no payment, partial, multiple partials, full, overpayment, refund,
reversal, duplicate provider event, failed attempt, waiver, immutability, authorisation, legacy mirroring, fixed invoice
amount, suspended organisation, command-centre figures.

## Not built yet

Reversal, refund and waiver have no screen; the service layer (`platformBilling.recordTransaction`) supports them. Invoices
are created when the first transaction is recorded, not by a monthly job. Provider reconciliation has no data source until a
gateway exists.
