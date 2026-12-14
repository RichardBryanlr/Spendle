-- Spendle: financiamentos (apartamento, carro...) com tabela SAC ou Price e
-- amortizações extras. Rode depois de 0001 a 0004.
--
-- A tabela de parcelas não é guardada: o app calcula tudo a partir destes
-- dados (lib/core/financing.dart).

create table if not exists public.financings (
  id               uuid primary key,
  user_id          uuid not null default auth.uid() references auth.users on delete cascade,
  name             text not null default '',
  -- Valor financiado, sem a entrada.
  principal_cents  bigint not null default 0 check (principal_cents >= 0),
  -- Taxa de juros em %, ao ano ('ano') ou ao mês ('mes').
  rate_percent     numeric(10, 6) not null default 0 check (rate_percent >= 0),
  rate_period      text not null default 'ano' check (rate_period in ('ano', 'mes')),
  -- price = parcela fixa; sac = amortização constante.
  system           text not null default 'price' check (system in ('price', 'sac')),
  term_months      integer not null default 12 check (term_months between 1 and 600),
  first_month      text not null check (first_month ~ '^\d{4}-\d{2}$'),
  paid_months      text[] not null default '{}',
  -- Lista de {"month": "AAAA-MM", "amount_cents": 0, "mode": "prazo" | "parcela"}.
  extra_payments   jsonb not null default '[]'::jsonb
                   check (jsonb_typeof(extra_payments) = 'array'),
  updated_at       timestamptz not null default now()
);

create index if not exists financings_user_idx on public.financings (user_id);

alter table public.financings enable row level security;

drop policy if exists "own rows" on public.financings;
create policy "own rows" on public.financings for all to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

drop trigger if exists touch_updated_at on public.financings;
create trigger touch_updated_at before update on public.financings
  for each row execute function public.touch_updated_at();

alter table public.financings replica identity full;

do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'financings'
  ) then
    alter publication supabase_realtime add table public.financings;
  end if;
end $$;

grant select, insert, update, delete on public.financings to authenticated;
