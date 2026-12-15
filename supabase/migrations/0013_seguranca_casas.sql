-- Spendle: segurança das casas, das metas e dos convites, antes de abrir o
-- app ao público. Rode depois das anteriores (não depende da 0012). Pode
-- rodar de novo sem problema.
--
-- O que muda:
-- 1. Ninguém vira dono de uma casa por uma edição comum, nem troca o código.
-- 2. Ninguém troca a própria linha de membro de casa (era um jeito de entrar
--    numa casa sem convite).
-- 3. Códigos de convite com 10 caracteres aleatórios. Os códigos atuais
--    (6 caracteres) são trocados agora: quem já está na casa ou na meta
--    continua lá; só convites ainda não usados precisam do código novo.
-- 4. No máximo 10 códigos errados por hora por pessoa.
-- 5. Quem criou a casa ou a meta pode remover alguém e gerar um código novo.
-- 6. Quando quem criou a casa sai (ou exclui a conta), a casa passa para
--    outro membro, como já acontecia nas metas; casa ou meta sem ninguém é
--    apagada. Antes, excluir a conta de quem criou apagava a casa ou a meta
--    de todos.
-- 7. Despesas, avulsos, lista e mercados de uma casa: só quem está na casa
--    vê e mexe (como os vales desde a 0009). Quem sai deixa de ver, e
--    ninguém põe linhas numa casa da qual não faz parte.
-- 8. Limite de tamanho em textos e listas, para ninguém encher uma casa de
--    dados enormes. Só vale para o que for gravado daqui para a frente.

-- 0. Código de convite ---------------------------------------------------------
-- Alfabeto de 32 letras e números, sem os parecidos (0/O, 1/I): 32^10, mais
-- de 10^15 combinações. Os bytes vêm do gen_random_uuid(), que usa o gerador
-- seguro do Postgres (o md5(random()) antigo não é seguro).
create or replace function public.new_invite_code()
returns text
language plpgsql
volatile
set search_path = ''
as $$
declare
  v_alpha constant text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  v_bytes bytea := uuid_send(gen_random_uuid());
  -- Os bytes 6 e 8 do UUID têm bits fixos (versão e variante): ficam de fora.
  v_pos constant int[] := array[0, 1, 2, 3, 4, 5, 9, 10, 11, 12];
  v_code text := '';
  i int;
begin
  foreach i in array v_pos loop
    v_code := v_code || substr(v_alpha, (get_byte(v_bytes, i) % 32) + 1, 1);
  end loop;
  return v_code;
end $$;

-- Código digitado: maiúsculas, sem espaços nem traços.
create or replace function public.normalize_invite_code(p_code text)
returns text
language sql
immutable
set search_path = ''
as $$
  select upper(regexp_replace(coalesce(p_code, ''), '[^A-Za-z0-9]', '', 'g'));
$$;

revoke all on function public.new_invite_code() from public, anon, authenticated;
revoke all on function public.normalize_invite_code(text) from public, anon, authenticated;

-- 1. Limite de códigos errados ----------------------------------------------------
-- Só as funções de convite leem e gravam aqui; o app não tem acesso.
create table if not exists public.invite_attempts (
  id            bigint generated always as identity primary key,
  user_id       uuid not null references auth.users on delete cascade,
  attempted_at  timestamptz not null default now()
);
create index if not exists invite_attempts_user_time_idx
  on public.invite_attempts (user_id, attempted_at);
alter table public.invite_attempts enable row level security;
revoke all on public.invite_attempts from public, anon, authenticated;

create or replace function public.invite_attempts_exceeded()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select count(*) >= 10 from public.invite_attempts
  where user_id = (select auth.uid())
    and attempted_at > now() - interval '1 hour';
$$;

create or replace function public.record_invite_attempt()
returns void
language sql
security definer
set search_path = ''
as $$
  delete from public.invite_attempts where attempted_at < now() - interval '1 day';
  insert into public.invite_attempts (user_id) values ((select auth.uid()));
$$;

revoke all on function public.invite_attempts_exceeded() from public, anon, authenticated;
revoke all on function public.record_invite_attempt() from public, anon, authenticated;

-- 2. Casas: dono e código só mudam pelas funções ---------------------------------
-- Uma edição comum (nome, divisão) passa; dono e código voltam ao que eram.
-- Exceções: as funções abaixo ligam spendle.household_admin; e quando a
-- conta de quem criou é excluída, o próprio banco limpa o dono (vira null)
-- e a casa passa para outro membro.
create or replace function public.households_keep_fixed()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.id := old.id;
  if coalesce(current_setting('spendle.household_admin', true), '') = 'on' then
    return new;
  end if;
  new.invite_code := old.invite_code;
  if not (new.created_by is null and pg_trigger_depth() > 1) then
    new.created_by := old.created_by;
  end if;
  return new;
end $$;

drop trigger if exists keep_fixed on public.households;
create trigger keep_fixed before update on public.households
  for each row execute function public.households_keep_fixed();

-- A linha de membro não muda de casa nem de pessoa.
create or replace function public.household_members_keep_owner()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.id := old.id;
  new.household_id := old.household_id;
  new.user_id := old.user_id;
  return new;
end $$;

drop trigger if exists keep_owner on public.household_members;
create trigger keep_owner before update on public.household_members
  for each row execute function public.household_members_keep_owner();

-- Metas: o código agora pode ser trocado por rotate_goal_invite, e o dono
-- vira null quando a conta de quem criou é excluída (a meta passa adiante).
create or replace function public.goals_keep_fixed()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.created_at := old.created_at;
  if coalesce(current_setting('spendle.goal_admin', true), '') <> 'on' then
    new.invite_code := old.invite_code;
  end if;
  if coalesce(current_setting('spendle.goal_handover', true), '') <> 'on'
     and coalesce(current_setting('spendle.goal_admin', true), '') <> 'on'
     and not (new.created_by is null and pg_trigger_depth() > 1) then
    new.created_by := old.created_by;
  end if;
  return new;
end $$;

-- 3. Excluir a conta de quem criou não apaga mais a casa ou a meta ------------
-- O dono vira null e o gatilho de saída passa a casa para outro membro.
do $$
declare
  r record;
begin
  for r in
    select c.conrelid::regclass as tbl, c.conname
    from pg_constraint c
    join pg_attribute a on a.attrelid = c.conrelid and a.attnum = any (c.conkey)
    where c.contype = 'f'
      and c.conrelid in ('public.households'::regclass, 'public.goals'::regclass)
      and a.attname = 'created_by'
      and c.confdeltype = 'c'
  loop
    execute format('alter table %s drop constraint %I', r.tbl, r.conname);
    execute format('alter table %s add constraint %I foreign key (created_by)
                    references auth.users on delete set null', r.tbl, r.conname);
  end loop;
end $$;

alter table public.households alter column created_by drop not null;
alter table public.goals alter column created_by drop not null;

-- Quando alguém sai da casa (por conta própria, removido ou porque excluiu a
-- conta): se era quem criou, a casa passa para outro membro; se ninguém
-- sobrou, a casa é apagada.
create or replace function public.household_member_left()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_owner uuid;
  v_next uuid;
begin
  select created_by into v_owner from public.households where id = old.household_id;
  if not found then
    return null; -- a casa inteira já está sendo apagada
  end if;
  select user_id into v_next from public.household_members
    where household_id = old.household_id
    order by updated_at, id
    limit 1;
  if v_next is null then
    delete from public.households where id = old.household_id;
  elsif v_owner is null or v_owner = old.user_id then
    perform set_config('spendle.household_admin', 'on', true);
    update public.households set created_by = v_next where id = old.household_id;
    perform set_config('spendle.household_admin', 'off', true);
  end if;
  return null;
end $$;

drop trigger if exists member_left on public.household_members;
create trigger member_left after delete on public.household_members
  for each row execute function public.household_member_left();

-- O mesmo para as metas (leave_goal já fazia isso; o gatilho cobre também a
-- remoção por quem criou e a exclusão da conta).
create or replace function public.goal_member_left()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_owner uuid;
  v_next uuid;
begin
  select created_by into v_owner from public.goals where id = old.goal_id;
  if not found then
    return null;
  end if;
  select user_id into v_next from public.goal_members
    where goal_id = old.goal_id
    order by updated_at, id
    limit 1;
  if v_next is null then
    delete from public.goals where id = old.goal_id;
  elsif v_owner is null or v_owner = old.user_id then
    perform set_config('spendle.goal_handover', 'on', true);
    update public.goals set created_by = v_next where id = old.goal_id;
    perform set_config('spendle.goal_handover', 'off', true);
  end if;
  return null;
end $$;

drop trigger if exists member_left on public.goal_members;
create trigger member_left after delete on public.goal_members
  for each row execute function public.goal_member_left();

revoke all on function public.household_member_left() from public, anon, authenticated;
revoke all on function public.goal_member_left() from public, anon, authenticated;

-- 4. Funções de convite --------------------------------------------------------
create or replace function public.create_household(p_name text, p_display_name text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id uuid;
  v_code text;
begin
  if (select auth.uid()) is null then
    raise exception 'Faça login primeiro';
  end if;
  loop
    v_code := public.new_invite_code();
    exit when not exists (select 1 from public.households where invite_code = v_code);
  end loop;
  insert into public.households (name, invite_code, created_by)
    values (left(coalesce(nullif(trim(p_name), ''), 'Casa'), 100), v_code, (select auth.uid()))
    returning id into v_id;
  insert into public.household_members (household_id, user_id, display_name)
    values (v_id, (select auth.uid()), left(coalesce(trim(p_display_name), ''), 100));
  return v_id;
end $$;

-- Código errado: devolve null (em vez de erro) para a tentativa ficar
-- registrada; o app mostra "Código de convite inválido".
create or replace function public.join_household(p_code text, p_display_name text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id uuid;
begin
  if (select auth.uid()) is null then
    raise exception 'Faça login primeiro';
  end if;
  if public.invite_attempts_exceeded() then
    raise exception 'Muitos códigos errados. Tente de novo daqui a uma hora.';
  end if;
  select id into v_id from public.households
    where invite_code = public.normalize_invite_code(p_code);
  if v_id is null then
    perform public.record_invite_attempt();
    return null;
  end if;
  insert into public.household_members (household_id, user_id, display_name)
    values (v_id, (select auth.uid()), left(coalesce(trim(p_display_name), ''), 100))
    on conflict (household_id, user_id) do nothing;
  return v_id;
end $$;

create or replace function public.rotate_household_invite(p_household_id uuid)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_code text;
begin
  if not exists (select 1 from public.households
                 where id = p_household_id and created_by = (select auth.uid())) then
    raise exception 'Só quem criou a casa pode trocar o código.';
  end if;
  loop
    v_code := public.new_invite_code();
    exit when not exists (select 1 from public.households where invite_code = v_code);
  end loop;
  perform set_config('spendle.household_admin', 'on', true);
  update public.households set invite_code = v_code where id = p_household_id;
  perform set_config('spendle.household_admin', 'off', true);
  return v_code;
end $$;

create or replace function public.remove_household_member(p_household_id uuid, p_user_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not exists (select 1 from public.households
                 where id = p_household_id and created_by = (select auth.uid())) then
    raise exception 'Só quem criou a casa pode remover alguém.';
  end if;
  if p_user_id = (select auth.uid()) then
    raise exception 'Para sair da casa, use "Sair da casa".';
  end if;
  delete from public.household_members
    where household_id = p_household_id and user_id = p_user_id;
end $$;

create or replace function public.create_goal(
  p_name text,
  p_target_cents bigint,
  p_target_month text,
  p_display_name text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id uuid;
  v_code text;
begin
  if (select auth.uid()) is null then
    raise exception 'Faça login primeiro';
  end if;
  loop
    v_code := public.new_invite_code();
    exit when not exists (select 1 from public.goals where invite_code = v_code);
  end loop;
  insert into public.goals (name, target_cents, target_month, invite_code, created_by)
    values (
      left(coalesce(nullif(trim(p_name), ''), 'Meta'), 200),
      greatest(coalesce(p_target_cents, 0), 0),
      nullif(trim(coalesce(p_target_month, '')), ''),
      v_code,
      (select auth.uid())
    )
    returning id into v_id;
  insert into public.goal_members (goal_id, user_id, display_name)
    values (v_id, (select auth.uid()), left(coalesce(trim(p_display_name), ''), 100));
  return v_id;
end $$;

create or replace function public.join_goal(p_code text, p_display_name text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id uuid;
begin
  if (select auth.uid()) is null then
    raise exception 'Faça login primeiro';
  end if;
  if public.invite_attempts_exceeded() then
    raise exception 'Muitos códigos errados. Tente de novo daqui a uma hora.';
  end if;
  select id into v_id from public.goals
    where invite_code = public.normalize_invite_code(p_code);
  if v_id is null then
    perform public.record_invite_attempt();
    return null;
  end if;
  insert into public.goal_members (goal_id, user_id, display_name)
    values (v_id, (select auth.uid()), left(coalesce(trim(p_display_name), ''), 100))
    on conflict (goal_id, user_id) do nothing;
  return v_id;
end $$;

create or replace function public.rotate_goal_invite(p_goal_id uuid)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_code text;
begin
  if not exists (select 1 from public.goals
                 where id = p_goal_id and created_by = (select auth.uid())) then
    raise exception 'Só quem criou a meta pode trocar o código.';
  end if;
  loop
    v_code := public.new_invite_code();
    exit when not exists (select 1 from public.goals where invite_code = v_code);
  end loop;
  perform set_config('spendle.goal_admin', 'on', true);
  update public.goals set invite_code = v_code where id = p_goal_id;
  perform set_config('spendle.goal_admin', 'off', true);
  return v_code;
end $$;

-- Os depósitos de quem foi removido continuam na meta, como ao sair.
create or replace function public.remove_goal_member(p_goal_id uuid, p_user_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not exists (select 1 from public.goals
                 where id = p_goal_id and created_by = (select auth.uid())) then
    raise exception 'Só quem criou a meta pode remover alguém.';
  end if;
  if p_user_id = (select auth.uid()) then
    raise exception 'Para sair da meta, use "Sair da meta".';
  end if;
  delete from public.goal_members where goal_id = p_goal_id and user_id = p_user_id;
end $$;

revoke all on function public.create_household(text, text) from public, anon;
revoke all on function public.join_household(text, text) from public, anon;
revoke all on function public.rotate_household_invite(uuid) from public, anon;
revoke all on function public.remove_household_member(uuid, uuid) from public, anon;
revoke all on function public.create_goal(text, bigint, text, text) from public, anon;
revoke all on function public.join_goal(text, text) from public, anon;
revoke all on function public.rotate_goal_invite(uuid) from public, anon;
revoke all on function public.remove_goal_member(uuid, uuid) from public, anon;
grant execute on function public.create_household(text, text) to authenticated;
grant execute on function public.join_household(text, text) to authenticated;
grant execute on function public.rotate_household_invite(uuid) to authenticated;
grant execute on function public.remove_household_member(uuid, uuid) to authenticated;
grant execute on function public.create_goal(text, bigint, text, text) to authenticated;
grant execute on function public.join_goal(text, text) to authenticated;
grant execute on function public.rotate_goal_invite(uuid) to authenticated;
grant execute on function public.remove_goal_member(uuid, uuid) to authenticated;

-- Troca os códigos curtos de agora pelos novos.
do $$
declare
  r record;
  v_code text;
begin
  perform set_config('spendle.household_admin', 'on', true);
  for r in select id from public.households where char_length(invite_code) < 10 loop
    loop
      v_code := public.new_invite_code();
      exit when not exists (select 1 from public.households where invite_code = v_code);
    end loop;
    update public.households set invite_code = v_code where id = r.id;
  end loop;
  perform set_config('spendle.household_admin', 'off', true);

  perform set_config('spendle.goal_admin', 'on', true);
  for r in select id from public.goals where char_length(invite_code) < 10 loop
    loop
      v_code := public.new_invite_code();
      exit when not exists (select 1 from public.goals where invite_code = v_code);
    end loop;
    update public.goals set invite_code = v_code where id = r.id;
  end loop;
  perform set_config('spendle.goal_admin', 'off', true);
end $$;

-- 5. Linhas de casa: só para quem está na casa -------------------------------
do $$
declare t text;
begin
  foreach t in array array['expenses','one_off_expenses','shopping_items','markets']
  loop
    if to_regclass('public.' || t) is null then
      continue; -- mercados só existem depois da 0007
    end if;
    execute format('drop policy if exists "own or household rows" on public.%I', t);
    execute format('create policy "own or household rows" on public.%I for all to authenticated
                    using ((household_id is null and user_id = (select auth.uid()))
                           or (household_id is not null and public.is_household_member(household_id)))
                    with check ((household_id is null and user_id = (select auth.uid()))
                           or (household_id is not null and public.is_household_member(household_id)))', t);
  end loop;
end $$;

-- 6. Limites de tamanho ----------------------------------------------------------
-- "not valid": vale para o que for gravado daqui para a frente, sem conferir
-- (nem recusar) o que já existe.
do $$
declare
  c record;
begin
  for c in
    select * from (values
      ('expenses', 'name', 'char_length(name) <= 200'),
      ('expenses', 'paid_months', 'cardinality(paid_months) <= 1200'),
      ('one_off_expenses', 'name', 'char_length(name) <= 200'),
      ('vouchers', 'name', 'char_length(name) <= 200'),
      ('voucher_expenses', 'name', 'char_length(name) <= 200'),
      ('voucher_expenses', 'category', 'char_length(category) <= 100'),
      ('shopping_items', 'name', 'char_length(name) <= 200'),
      ('shopping_items', 'barcode', 'char_length(barcode) <= 64'),
      ('cards', 'name', 'char_length(name) <= 100'),
      ('cards', 'color', 'char_length(color) <= 16'),
      ('households', 'name', 'char_length(name) <= 100'),
      ('household_members', 'display_name', 'char_length(display_name) <= 100'),
      ('products', 'name', 'char_length(name) <= 200'),
      ('products', 'barcode', 'char_length(barcode) <= 64'),
      ('financings', 'name', 'char_length(name) <= 200'),
      ('financings', 'paid_months', 'cardinality(paid_months) <= 1200'),
      ('financings', 'extra_payments', 'jsonb_array_length(extra_payments) <= 600'),
      ('companies', 'name', 'char_length(name) <= 200'),
      ('markets', 'name', 'char_length(name) <= 200'),
      ('goals', 'name', 'char_length(name) <= 200'),
      ('goal_members', 'display_name', 'char_length(display_name) <= 100'),
      ('goal_contributions', 'note', 'char_length(note) <= 500'),
      ('user_settings', 'theme', 'char_length(theme) <= 64')
    ) as v(tbl, col, expr)
  loop
    if to_regclass('public.' || c.tbl) is null then
      continue;
    end if;
    if not exists (
      select 1 from pg_constraint
      where conname = c.tbl || '_' || c.col || '_size'
        and conrelid = format('public.%I', c.tbl)::regclass
    ) then
      execute format('alter table public.%I add constraint %I check (%s) not valid',
                     c.tbl, c.tbl || '_' || c.col || '_size', c.expr);
    end if;
  end loop;
end $$;

-- 7. Aviso do verificador do Supabase: search_path fixo ------------------------
alter function public.touch_updated_at() set search_path = '';
