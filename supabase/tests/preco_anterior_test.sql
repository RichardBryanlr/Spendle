-- Testes da migração 0035 (preço anterior do item).
-- Rode com supabase/tests/run_tests.sh.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = warning;
\o /dev/null

insert into auth.users (id, email) values
  ('a3500000-0000-0000-0000-000000000001', 'mesmo-mercado@x');

-- Item de antes da 0035: fica sem preço anterior.
alter table public.shopping_items drop column if exists prev_price_cents;
do $$
begin
  perform set_config('request.jwt.claim.sub', 'a3500000-0000-0000-0000-000000000001', true);
  set local role authenticated;
  insert into public.shopping_items (id, month, name, price_cents)
    values ('d3500000-0000-0000-0000-000000000001', '2026-12', 'Sabão em pó', 2790);
end $$;

\i supabase/migrations/0035_preco_anterior.sql
\i supabase/migrations/0035_preco_anterior.sql

do $$
declare
  prev integer;
begin
  select prev_price_cents into prev from public.shopping_items
   where id = 'd3500000-0000-0000-0000-000000000001';
  if prev is not null then
    raise exception 'item antigo deveria ficar sem preço anterior: %', prev;
  end if;

  perform set_config('request.jwt.claim.sub', 'a3500000-0000-0000-0000-000000000001', true);
  set local role authenticated;
  update public.shopping_items
     set prev_price_cents = 2790, price_cents = 1998
   where id = 'd3500000-0000-0000-0000-000000000001';
  if not found then
    raise exception 'a dona do item deveria poder guardar o preço anterior';
  end if;

  begin
    update public.shopping_items
       set prev_price_cents = -1
     where id = 'd3500000-0000-0000-0000-000000000001';
    raise exception 'preço anterior negativo deveria ser recusado';
  exception when check_violation then
    null;
  end;
end $$;

\o
\echo 'preço anterior: ok'
