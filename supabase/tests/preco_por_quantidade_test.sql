-- Testes da migração 0034 (preço por quantidade).
-- Rode com supabase/tests/run_tests.sh.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = warning;
\o /dev/null

insert into auth.users (id, email) values
  ('a3400000-0000-0000-0000-000000000001', 'atacarejo@x');

-- Item de antes da 0034: fica com a lista vazia.
alter table public.shopping_items drop column if exists price_tiers;
do $$
begin
  perform set_config('request.jwt.claim.sub', 'a3400000-0000-0000-0000-000000000001', true);
  set local role authenticated;
  insert into public.shopping_items (id, month, name, price_cents)
    values ('d3400000-0000-0000-0000-000000000001', '2026-12', 'Creme de leite', 359);
end $$;

\i supabase/migrations/0034_preco_por_quantidade.sql
\i supabase/migrations/0034_preco_por_quantidade.sql

do $$
declare
  tiers jsonb;
begin
  select price_tiers into tiers from public.shopping_items
   where id = 'd3400000-0000-0000-0000-000000000001';
  if tiers <> '[]'::jsonb then
    raise exception 'item antigo deveria ficar sem faixas: %', tiers;
  end if;

  perform set_config('request.jwt.claim.sub', 'a3400000-0000-0000-0000-000000000001', true);
  set local role authenticated;
  update public.shopping_items
     set price_tiers = '[{"min": 3, "cents": 349}]'
   where id = 'd3400000-0000-0000-0000-000000000001';
  if not found then
    raise exception 'a dona do item deveria poder guardar as faixas';
  end if;

  begin
    update public.shopping_items
       set price_tiers = '{"min": 3}'
     where id = 'd3400000-0000-0000-0000-000000000001';
    raise exception 'faixas fora de uma lista deveriam ser recusadas';
  exception when check_violation then
    null;
  end;
end $$;

\o
\echo 'preço por quantidade: ok'
