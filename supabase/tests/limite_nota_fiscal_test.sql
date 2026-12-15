-- Testes da migração 0014 (limite da função da nota fiscal). Rode com
-- supabase/tests/run_tests.sh (vem com a migração 0013).
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = warning;
\o /dev/null

insert into auth.users values ('e0000000-0000-0000-0000-000000000005', 'eva@x');
select set_config('request.jwt.claim.sub', 'e0000000-0000-0000-0000-000000000005', false);
set role authenticated;
do $$
declare n int;
begin
  select count(*) filter (where public.nfce_allow()) into n from generate_series(1, 65);
  if n <> 60 then raise exception 'FALHOU: limite de 60 por hora (deu %)', n; end if;
  begin
    perform count(*) from public.nfce_requests;
    raise exception 'FALHOU: tabela de pedidos deveria ser privada';
  exception when insufficient_privilege then null;
  end;
end $$;
reset role;
-- Limite geral do app: 3000 por hora.
insert into public.nfce_requests (user_id) select gen_random_uuid() from generate_series(1, 2939);
insert into auth.users values ('f0000000-0000-0000-0000-000000000006', 'fabi@x');
select set_config('request.jwt.claim.sub', 'f0000000-0000-0000-0000-000000000006', false);
set role authenticated;
do $$
begin
  if not public.nfce_allow() then raise exception 'FALHOU: ainda havia espaço'; end if;
end $$;
reset role;
-- Agora são 60 (Eva) + 2939 + 1 = 3000.
set role authenticated;
do $$
begin
  if public.nfce_allow() then raise exception 'FALHOU: limite geral de 3000 por hora'; end if;
end $$;
reset role;
select set_config('request.jwt.claim.sub', '', false);
set role anon;
do $$
begin
  perform public.nfce_allow();
  raise exception 'FALHOU: quem não está logado não chama nfce_allow';
exception when insufficient_privilege then null;
end $$;
reset role;
\o
\echo limite_nota_fiscal_test: ok
