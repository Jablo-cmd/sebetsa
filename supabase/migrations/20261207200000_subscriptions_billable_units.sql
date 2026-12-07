alter table public.subscriptions
  add column billable_units integer not null default 0 check (billable_units >= 0),
  add column unit_label text not null default 'units' check (char_length(unit_label) > 0);

comment on column public.subscriptions.billable_units is
  'Quantity the subscription is priced on (e.g. trucks), entered by the platform owner. Never derived from the organization''s own records.';
