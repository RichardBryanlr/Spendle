-- Spendle: metas de economia, sozinho ou junto com outras pessoas (por
-- exemplo, um casal guardando para o apartamento). Rode depois de 0001 a 0004;
-- não depende de 0005, 0006 nem 0007.
--
-- Cada meta tem um código de convite, como as casas. Quem entra com o código
-- vira participante: vê a meta, todos os depósitos e quanto cada um guardou.
-- Cada pessoa só edita e exclui os próprios depósitos.
--
-- Pode rodar de novo sem problema: só cria o que ainda falta.

-- Tabelas ---------------------------------------------------------------------
create table if not exists public.goals (
  id            uuid primary key default gen_random_uuid(),
  name          text not null default 'Meta',
  target_cents  bigint not null default 0 check (target_cents >= 0),
  -- Mês em que a meta deve ser alcançada ("AAAA-MM"), ou null sem prazo.
  target_month  text check (target_month is null or target_month ~ '^\d{4}-\d{2}$'),
  invite_code   text not null unique,
  created_by    uuid not null default auth.uid() references auth.users on delete cascade,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);

create table if not exists public.goal_members (
  id            uuid primary key default gen_random_uuid(),
  goal_id       uuid not null references public.goals on delete cascade,
  user_id       uuid not null default auth.uid() references auth.users on delete cascade,
  display_name  text not null default '',
  updated_at    timestamptz not null default now(),
  unique (goal_id, user_id)
);

-- Depósitos (valor positivo) e retiradas (valor negativo).
create table if not exists public.goal_contributions (
  id              uuid primary key default gen_random_uuid(),
  goal_id         uuid not null references public.goals on delete cascade,
  user_id         uuid not null default auth.uid() references auth.users on delete cascade,
  amount_cents    bigint not null check (amount_cents <> 0),
  contributed_on  date not null default current_date,
  note            text not null default '',
  updated_at      timestamptz not null default now()
);

create index if not exists goal_members_user_idx        on public.goal_members (user_id);
create index if not exists goal_members_goal_idx        on public.goal_members (goal_id);
create index if not exists goal_contributions_goal_idx  on public.goal_contributions (goal_id);

-- "O usuário logado participa desta meta?" (security definer evita recursão
-- nas regras de goal_members, igual a is_household_member).
create or replace function public.is_goal_member(gid uuid)
returns boolean
language sql
security definer
stable
set search_path = ''
as $$
  select exists (
    select 1 from public.goal_members m
    where m.goal_id = gid and m.user_id = (select auth.uid())
  );
$$;

-- Ninguém troca o código, o criador, a meta de um participante nem o dono de
-- um depósito por uma edição comum.
create or replace function public.goals_keep_fixed()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.invite_code := old.invite_code;
  new.created_at  := old.created_at;
  -- Só leave_goal passa a meta adiante, quando quem criou sai.
  if coalesce(current_setting('spendle.goal_handover', true), '') <> 'on' then
    new.created_by := old.created_by;
  end if;
  return new;
end $$;

create or replace function public.goal_rows_keep_owner()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.goal_id := old.goal_id;
  new.user_id := old.user_id;
  return new;
end $$;

drop trigger if exists keep_fixed on public.goals;
create trigger keep_fixed before update on public.goals
  for each row execute function public.goals_keep_fixed();

drop trigger if exists keep_owner on public.goal_members;
create trigger keep_owner before update on public.goal_members
  for each row execute function public.goal_rows_keep_owner();

drop trigger if exists keep_owner on public.goal_contributions;
create trigger keep_owner before update on public.goal_contributions
  for each row execute function public.goal_rows_keep_owner();

-- Regras de acesso (RLS) --------------------------------------------------------
alter table public.goals enable row level security;
alter table public.goal_members enable row level security;
alter table public.goal_contributions enable row level security;

-- Metas: participantes veem e editam (nome, valor, prazo); só quem criou
-- exclui. Criar e entrar só pelas funções abaixo.
drop policy if exists "members read" on public.goals;
create policy "members read" on public.goals for select to authenticated
  using (public.is_goal_member(id));
drop policy if exists "members update" on public.goals;
create policy "members update" on public.goals for update to authenticated
  using (public.is_goal_member(id))
  with check (public.is_goal_member(id));
drop policy if exists "creator delete" on public.goals;
create policy "creator delete" on public.goals for delete to authenticated
  using (created_by = (select auth.uid()));

drop policy if exists "members read" on public.goal_members;
create policy "members read" on public.goal_members for select to authenticated
  using (public.is_goal_member(goal_id));
drop policy if exists "self update" on public.goal_members;
create policy "self update" on public.goal_members for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

-- Depósitos: todos os participantes veem; cada um mexe só nos seus.
drop policy if exists "members read" on public.goal_contributions;
create policy "members read" on public.goal_contributions for select to authenticated
  using (public.is_goal_member(goal_id));
drop policy if exists "own insert" on public.goal_contributions;
create policy "own insert" on public.goal_contributions for insert to authenticated
  with check (user_id = (select auth.uid()) and public.is_goal_member(goal_id));
drop policy if exists "own update" on public.goal_contributions;
create policy "own update" on public.goal_contributions for update to authenticated
  using (user_id = (select auth.uid()) and public.is_goal_member(goal_id))
  with check (user_id = (select auth.uid()) and public.is_goal_member(goal_id));
drop policy if exists "own delete" on public.goal_contributions;
create policy "own delete" on public.goal_contributions for delete to authenticated
  using (user_id = (select auth.uid()) and public.is_goal_member(goal_id));

-- Funções para criar, entrar com código e sair ----------------------------------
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
    v_code := upper(substr(md5(random()::text || clock_timestamp()::text), 1, 6));
    exit when not exists (select 1 from public.goals where invite_code = v_code);
  end loop;
  insert into public.goals (name, target_cents, target_month, invite_code, created_by)
    values (
      coalesce(nullif(trim(p_name), ''), 'Meta'),
      greatest(coalesce(p_target_cents, 0), 0),
      nullif(trim(coalesce(p_target_month, '')), ''),
      v_code,
      (select auth.uid())
    )
    returning id into v_id;
  insert into public.goal_members (goal_id, user_id, display_name)
    values (v_id, (select auth.uid()), coalesce(trim(p_display_name), ''));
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
  select id into v_id from public.goals
    where invite_code = upper(trim(p_code));
  if v_id is null then
    raise exception 'Código de convite inválido';
  end if;
  insert into public.goal_members (goal_id, user_id, display_name)
    values (v_id, (select auth.uid()), coalesce(trim(p_display_name), ''))
    on conflict (goal_id, user_id) do nothing;
  return v_id;
end $$;

-- Sair: os depósitos de quem saiu continuam na meta. Se quem criou sair, a
-- meta passa para outro participante; se ninguém sobrar, a meta é apagada.
create or replace function public.leave_goal(p_goal_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_next uuid;
begin
  if (select auth.uid()) is null then
    raise exception 'Faça login primeiro';
  end if;
  delete from public.goal_members
    where goal_id = p_goal_id and user_id = (select auth.uid());
  select user_id into v_next from public.goal_members
    where goal_id = p_goal_id order by id limit 1;
  if v_next is null then
    delete from public.goals where id = p_goal_id;
  else
    -- O gatilho keep_fixed só deixa trocar o criador com esta marca, que
    -- vale até o fim desta chamada.
    perform set_config('spendle.goal_handover', 'on', true);
    update public.goals set created_by = v_next
      where id = p_goal_id and created_by = (select auth.uid());
    perform set_config('spendle.goal_handover', 'off', true);
  end if;
end $$;

revoke all on function public.create_goal(text, bigint, text, text) from public, anon;
revoke all on function public.join_goal(text, text) from public, anon;
revoke all on function public.leave_goal(uuid) from public, anon;
revoke all on function public.is_goal_member(uuid) from public, anon;
grant execute on function public.create_goal(text, bigint, text, text) to authenticated;
grant execute on function public.join_goal(text, text) to authenticated;
grant execute on function public.leave_goal(uuid) to authenticated;
grant execute on function public.is_goal_member(uuid) to authenticated;

-- updated_at, realtime e permissões ----------------------------------------------
do $$
declare t text;
begin
  foreach t in array array['goals','goal_members','goal_contributions']
  loop
    execute format('drop trigger if exists touch_updated_at on public.%I', t);
    execute format('create trigger touch_updated_at before update on public.%I
                    for each row execute function public.touch_updated_at()', t);
    execute format('alter table public.%I replica identity full', t);
    if not exists (
      select 1 from pg_publication_tables
      where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t
    ) then
      execute format('alter publication supabase_realtime add table public.%I', t);
    end if;
  end loop;
end $$;

grant select, update, delete on public.goals to authenticated;
grant select, update on public.goal_members to authenticated;
grant select, insert, update, delete on public.goal_contributions to authenticated;
