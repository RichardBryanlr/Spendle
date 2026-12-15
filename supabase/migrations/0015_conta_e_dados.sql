-- Spendle: excluir a conta e baixar os próprios dados (LGPD, art. 18).
-- Rode depois da 0013 (e da 0014, se usar a leitura de nota fiscal).
--
-- export_my_data(): devolve, num JSON só, tudo o que a conta lançou.
-- delete_my_account('EXCLUIR'): apaga a conta e os dados dela.
--
-- O que a pessoa lançou numa casa compartilhada continua na casa, com quem
-- cuida dela (regra da 0013). As contribuições em metas vão embora com a
-- conta. Por isso a exclusão só funciona com a 0013 rodada.

-- 1. Baixar os dados --------------------------------------------------------

create or replace function public.export_my_data()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_out jsonb;
  v_rows jsonb;
  t text;
begin
  if v_uid is null then
    raise exception 'Entre na conta para baixar os dados.' using errcode = '42501';
  end if;

  select jsonb_build_object(
           'formato', 'spendle-dados-v1',
           'gerado_em', now(),
           'conta', jsonb_build_object('id', u.id, 'email', u.email))
    into v_out
    from auth.users u
   where u.id = v_uid;

  -- Tabelas em que cada linha é de uma pessoa (coluna user_id). Só as linhas
  -- da própria conta; linhas de outras pessoas da casa ficam de fora.
  foreach t in array array[
    'user_settings', 'expenses', 'one_off_expenses', 'vouchers',
    'voucher_expenses', 'shopping_items', 'extra_incomes', 'cards',
    'products', 'financings', 'companies', 'markets', 'salary_benefits',
    'goal_contributions']
  loop
    if to_regclass('public.' || t) is null then
      continue;
    end if;
    execute format(
      'select coalesce(jsonb_agg(to_jsonb(x)), ''[]'') from public.%I x where x.user_id = $1',
      t)
      into v_rows
      using v_uid;
    v_out := v_out || jsonb_build_object(t, v_rows);
  end loop;

  -- Casas e metas: o nome e o apelido usado ali. O código de convite e os
  -- outros membros não entram, porque não são dados desta pessoa.
  v_out := v_out || jsonb_build_object('households', coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', h.id, 'name', h.name, 'display_name', m.display_name,
             'owner', h.created_by = v_uid))
      from public.household_members m
      join public.households h on h.id = m.household_id
     where m.user_id = v_uid), '[]'));

  if to_regclass('public.goal_members') is not null then
    v_out := v_out || jsonb_build_object('goals', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', g.id, 'name', g.name, 'display_name', m.display_name,
               'owner', g.created_by = v_uid))
        from public.goal_members m
        join public.goals g on g.id = m.goal_id
       where m.user_id = v_uid), '[]'));
  end if;

  return v_out;
end $$;

revoke all on function public.export_my_data() from public, anon;
grant execute on function public.export_my_data() to authenticated;

-- 2. Excluir a conta --------------------------------------------------------

create or replace function public.delete_my_account(p_confirm text)
returns void
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    raise exception 'Entre na conta para excluir.' using errcode = '42501';
  end if;
  -- A palavra evita que uma chamada por engano apague tudo.
  if p_confirm is distinct from 'EXCLUIR' then
    raise exception 'Confirmação inválida.' using errcode = '22023';
  end if;
  -- Sem a regra da 0013, excluir quem criou uma casa apagaria a casa inteira,
  -- com os dados dos outros membros.
  if not exists (
    select 1 from pg_trigger
     where tgname = 'spendle_keep_household_rows'
       and tgrelid = 'auth.users'::regclass) then
    raise exception 'Rode a migração 0013 antes de excluir contas.' using errcode = '55000';
  end if;

  delete from auth.users where id = v_uid;
end $$;

revoke all on function public.delete_my_account(text) from public, anon;
grant execute on function public.delete_my_account(text) to authenticated;
