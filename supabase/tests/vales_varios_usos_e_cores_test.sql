-- Testes da migração 0025 (um vale pode servir para mais de um tipo de
-- gasto e tem as cores do cartão). Rode com supabase/tests/run_tests.sh.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = warning;
\o /dev/null

insert into auth.users values ('a2300000-0000-0000-0000-000000000023', 'vale-usos@x');
select set_config('request.jwt.claim.sub', 'a2300000-0000-0000-0000-000000000023', false);
set role authenticated;
do $$
declare u text[]; c text; a text;
begin
  -- Vale antigo, sem usos: lista vazia (serve para tudo).
  insert into public.vouchers (id, name) values ('b2300000-0000-0000-0000-000000000001', 'VA');
  select uses into u from public.vouchers where id = 'b2300000-0000-0000-0000-000000000001';
  if u <> '{}' then raise exception 'FALHOU: vale novo deveria servir para tudo'; end if;

  update public.vouchers set uses = array['Mercado', 'Gasolina']
   where id = 'b2300000-0000-0000-0000-000000000001';
  select uses into u from public.vouchers where id = 'b2300000-0000-0000-0000-000000000001';
  if u <> array['Mercado', 'Gasolina'] then raise exception 'FALHOU: usos não salvaram'; end if;

  begin
    update public.vouchers set uses = array(select 'tipo ' || g from generate_series(1, 31) g)
     where id = 'b2300000-0000-0000-0000-000000000001';
    raise exception 'FALHOU: mais de 30 tipos deveria dar erro';
  exception when check_violation then null;
  end;

  -- Cores: começam vazias e guardam o hexadecimal.
  select color, accent_color into c, a from public.vouchers
   where id = 'b2300000-0000-0000-0000-000000000001';
  if c is not null or a is not null then raise exception 'FALHOU: cores deveriam começar vazias'; end if;
  update public.vouchers set color = '1C1C1E', accent_color = '3FA110'
   where id = 'b2300000-0000-0000-0000-000000000001';
  select color, accent_color into c, a from public.vouchers
   where id = 'b2300000-0000-0000-0000-000000000001';
  if c <> '1C1C1E' or a <> '3FA110' then raise exception 'FALHOU: cores não salvaram'; end if;

  begin
    update public.vouchers set color = 'url(javascript:x)'
     where id = 'b2300000-0000-0000-0000-000000000001';
    raise exception 'FALHOU: cor que não é hexadecimal deveria dar erro';
  exception when check_violation then null;
  end;
end $$;
reset role;
select set_config('request.jwt.claim.sub', '', false);
\o
\echo vales_varios_usos_e_cores_test: ok
