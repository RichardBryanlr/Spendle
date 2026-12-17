-- Testes da migração 0028 (quem pagou o que passou de um vale da casa).
-- Rode com supabase/tests/run_tests.sh.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = warning;
\o /dev/null

-- Roda de novo: a migração pode rodar duas vezes.
\i supabase/migrations/0028_quem_pagou_o_vale.sql
set client_min_messages = warning;

insert into auth.users (id, email) values
  ('a2800000-0000-0000-0000-000000000001', 'filho@x'),
  ('a2800000-0000-0000-0000-000000000002', 'mae@x');

-- O filho cria a casa e o vale; a mãe entra.
select set_config('request.jwt.claim.sub', 'a2800000-0000-0000-0000-000000000001', false);
set role authenticated;
select public.create_household('Casa', 'Filho') as h \gset
insert into public.vouchers (id, name, amount_cents, household_id)
  values ('b2800000-0000-0000-0000-000000000001', 'VA', 60000, :'h');
reset role;
select invite_code as code from public.households where id = :'h' \gset
select set_config('request.jwt.claim.sub', 'a2800000-0000-0000-0000-000000000002', false);
set role authenticated;
select public.join_household(:'code', 'Mãe');
reset role;

do $$
declare
  v uuid := 'b2800000-0000-0000-0000-000000000001';
  filho text := 'a2800000-0000-0000-0000-000000000001';
  mae text := 'a2800000-0000-0000-0000-000000000002';
  p jsonb;
begin
  -- Vale novo: ninguém pagou nada.
  select paid_by into p from public.vouchers where id = v;
  if p <> '{}'::jsonb then raise exception 'FALHOU: paid_by deveria começar vazio'; end if;

  -- A mãe marca que pagou dezembro.
  perform set_config('request.jwt.claim.sub', mae, true);
  set local role authenticated;
  update public.vouchers set paid_by = jsonb_build_object('2026-12', mae) where id = v;
  reset role;
  select paid_by into p from public.vouchers where id = v;
  if p <> jsonb_build_object('2026-12', mae) then
    raise exception 'FALHOU: a marca da mãe não salvou: %', p;
  end if;

  -- O filho não troca o nome dela pelo dele, nem apaga a marca dela, mas
  -- o resto do que ele mudou salva.
  perform set_config('request.jwt.claim.sub', filho, true);
  set local role authenticated;
  update public.vouchers set paid_by = jsonb_build_object('2026-12', filho) where id = v;
  update public.vouchers set paid_by = '{}'::jsonb, name = 'VA casa' where id = v;
  -- Também não marca em nome dela.
  update public.vouchers set paid_by = paid_by || jsonb_build_object('2027-01', mae) where id = v;
  reset role;
  select paid_by into p from public.vouchers where id = v;
  if p <> jsonb_build_object('2026-12', mae) then
    raise exception 'FALHOU: o filho mudou a marca da mãe: %', p;
  end if;
  if (select name from public.vouchers where id = v) <> 'VA casa' then
    raise exception 'FALHOU: o nome deveria ter salvo';
  end if;

  -- O filho marca janeiro no nome dele.
  perform set_config('request.jwt.claim.sub', filho, true);
  set local role authenticated;
  update public.vouchers set paid_by = paid_by || jsonb_build_object('2027-01', filho) where id = v;
  reset role;
  select paid_by into p from public.vouchers where id = v;
  if p <> jsonb_build_object('2026-12', mae, '2027-01', filho) then
    raise exception 'FALHOU: a marca do filho em janeiro não salvou: %', p;
  end if;

  -- A mãe desmarca a dela.
  perform set_config('request.jwt.claim.sub', mae, true);
  set local role authenticated;
  update public.vouchers set paid_by = paid_by - '2026-12' where id = v;
  reset role;
  select paid_by into p from public.vouchers where id = v;
  if p <> jsonb_build_object('2027-01', filho) then
    raise exception 'FALHOU: a mãe não conseguiu desmarcar: %', p;
  end if;

  -- Só um objeto.
  begin
    perform set_config('request.jwt.claim.sub', '', true);
    update public.vouchers set paid_by = '[]'::jsonb where id = v;
    raise exception 'FALHOU: paid_by que não é objeto deveria dar erro';
  exception when check_violation then null;
  end;
end $$;
select set_config('request.jwt.claim.sub', '', false);
\o
\echo quem_pagou_o_vale_test: ok
