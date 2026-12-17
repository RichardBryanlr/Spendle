-- Testes da migração 0025 (as duas cores de cada mercado).
-- Rode com supabase/tests/run_tests.sh.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = warning;
\o /dev/null

create function public.t_ok(cond boolean, what text) returns void
language plpgsql as $$
begin
  if cond is not true then raise exception 'FALHOU: %', what; end if;
end $$;

create function public.t_fails(who uuid, cmd text, what text, pattern text default '%') returns void
language plpgsql as $$
begin
  perform set_config('request.jwt.claim.sub', coalesce(who::text, ''), true);
  begin
    execute 'set local role authenticated';
    execute cmd;
  exception when others then
    execute 'reset role';
    if sqlerrm not ilike pattern then
      raise exception 'FALHOU (erro diferente do esperado): % -> %', what, sqlerrm;
    end if;
    return;
  end;
  raise exception 'FALHOU (deveria dar erro): %', what;
end $$;

create function public.t_as(who uuid, cmd text) returns text
language plpgsql as $$
declare r text;
begin
  perform set_config('request.jwt.claim.sub', who::text, true);
  execute 'set local role authenticated';
  execute cmd into r;
  execute 'reset role';
  return r;
end $$;

insert into auth.users values
  ('db000000-0000-0000-0000-0000000000b3', 'ana-cores@x');
\set ana '''db000000-0000-0000-0000-0000000000b3'''

-- Ana cadastra o Assaí em azul e amarelo.
select public.t_as(:ana, $$insert into public.markets (id, name, color, accent_color)
  values ('db000000-0000-0000-0000-0000000000c1', 'Assaí', '15428E', 'F6A800')
  returning id$$);
select public.t_ok(
  (select color = '15428E' and accent_color = 'F6A800' from public.markets
    where id = 'db000000-0000-0000-0000-0000000000c1'),
  'o mercado guarda as duas cores');

-- Mercado sem cor continua valendo (o app usa uma combinação pronta).
select public.t_as(:ana, $$insert into public.markets (id, name)
  values ('db000000-0000-0000-0000-0000000000c2', 'Cestto') returning id$$);
select public.t_ok(
  (select color is null and accent_color is null from public.markets
    where id = 'db000000-0000-0000-0000-0000000000c2'),
  'mercado sem cor fica sem cor');

-- Só seis dígitos hexadecimais.
select public.t_fails(:ana,
  $$update public.markets set color = 'azul' where id = 'db000000-0000-0000-0000-0000000000c2'$$,
  'cor que não é hexadecimal', '%markets_color_format%');
select public.t_fails(:ana,
  $$update public.markets set accent_color = '#F6A800' where id = 'db000000-0000-0000-0000-0000000000c2'$$,
  'cor de destaque com #', '%markets_accent_color_format%');

delete from auth.users where id = :ana::uuid;

drop function public.t_ok(boolean, text);
drop function public.t_fails(uuid, text, text, text);
drop function public.t_as(uuid, text);
\o
\echo cores_dos_mercados_test: ok
