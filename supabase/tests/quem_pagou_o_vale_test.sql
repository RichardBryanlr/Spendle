-- Testes da migração 0028 (quem pagou no mercado o que passou de um vale da
-- casa).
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

insert into auth.users (id, email) values
  ('a2800000-0000-0000-0000-000000000003', 'vizinho@x');

do $$
declare
  v uuid := 'b2800000-0000-0000-0000-000000000001';
  filho text := 'a2800000-0000-0000-0000-000000000001';
  mae text := 'a2800000-0000-0000-0000-000000000002';
  vizinho text := 'a2800000-0000-0000-0000-000000000003';
  p jsonb;
begin
  -- Vale novo: ainda não se sabe quem pagou.
  select overflow_payer into p from public.vouchers where id = v;
  if p <> '{}'::jsonb then raise exception 'FALHOU: overflow_payer deveria começar vazio'; end if;

  -- O celular da mãe achou a compra dela: dezembro fica com ela.
  perform set_config('request.jwt.claim.sub', mae, true);
  set local role authenticated;
  update public.vouchers set overflow_payer = jsonb_build_object('2026-12', mae) where id = v;
  reset role;
  select overflow_payer into p from public.vouchers where id = v;
  if p <> jsonb_build_object('2026-12', mae) then
    raise exception 'FALHOU: quem pagou não salvou: %', p;
  end if;

  -- O filho pode escolher na lista (corrigir para ele mesmo, por exemplo).
  perform set_config('request.jwt.claim.sub', filho, true);
  set local role authenticated;
  update public.vouchers set overflow_payer = jsonb_build_object('2026-12', filho, '2027-01', mae) where id = v;
  reset role;
  select overflow_payer into p from public.vouchers where id = v;
  if p <> jsonb_build_object('2026-12', filho, '2027-01', mae) then
    raise exception 'FALHOU: a escolha do filho não salvou: %', p;
  end if;

  -- Alguém de fora da casa não entra; o resto da alteração salva.
  perform set_config('request.jwt.claim.sub', filho, true);
  set local role authenticated;
  update public.vouchers
     set overflow_payer = jsonb_build_object('2026-12', vizinho, '2027-01', mae, '2027-02', vizinho),
         name = 'VA casa'
   where id = v;
  reset role;
  select overflow_payer into p from public.vouchers where id = v;
  if p <> jsonb_build_object('2026-12', filho, '2027-01', mae) then
    raise exception 'FALHOU: entrou alguém de fora da casa: %', p;
  end if;
  if (select name from public.vouchers where id = v) <> 'VA casa' then
    raise exception 'FALHOU: o nome deveria ter salvo';
  end if;

  -- Voltar para "ainda não sei".
  perform set_config('request.jwt.claim.sub', mae, true);
  set local role authenticated;
  update public.vouchers set overflow_payer = overflow_payer - '2026-12' where id = v;
  reset role;
  select overflow_payer into p from public.vouchers where id = v;
  if p <> jsonb_build_object('2027-01', mae) then
    raise exception 'FALHOU: não voltou para ainda não sei: %', p;
  end if;

  -- Só um objeto.
  begin
    update public.vouchers set overflow_payer = '[]'::jsonb where id = v;
    raise exception 'FALHOU: overflow_payer que não é objeto deveria dar erro';
  exception when check_violation then null;
  end;
end $$;
select set_config('request.jwt.claim.sub', '', false);
\o
\echo quem_pagou_o_vale_test: ok
