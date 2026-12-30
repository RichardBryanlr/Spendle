-- Spendle: reserva da volta das férias.
--
-- As férias são pagas antes de começar, então o valor dos dias de descanso
-- do mês seguinte (janeiro, em férias de fim de ano) cai no mês do
-- pagamento. A pessoa guarda parte dele numa meta, e esta coluna liga as
-- férias a essa meta. O app tira do Saldo o que foi guardado antes da volta
-- e põe sozinho no Saldo do mês da volta, sem precisar lançar uma retirada.
--
-- A ligação fica nas férias (pessoais), não na meta: numa meta conjunta, só
-- quem ligou as próprias férias a ela vê a reserva entrar no Saldo.
--
-- Rode depois da 0034 (e das outras que já rodou); não depende da 0035.
-- Pode rodar de novo sem problema. Antes desta migração o app funciona, só
-- não liga as férias a uma meta.

alter table public.salary_benefits
  add column if not exists reserve_goal_id uuid
    references public.goals on delete set null;

create index if not exists salary_benefits_reserve_goal_idx
  on public.salary_benefits (reserve_goal_id)
  where reserve_goal_id is not null;

-- Só uma meta de que a própria pessoa participa.
create or replace function public.salary_benefits_check_reserve_goal()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.reserve_goal_id is null then
    return new;
  end if;
  -- Mudar outra coluna de umas férias já ligadas (a pessoa saiu da meta
  -- depois) não pede a meta de novo.
  if tg_op = 'UPDATE' then
    if new.reserve_goal_id is not distinct from old.reserve_goal_id then
      return new;
    end if;
  end if;
  if not exists (
    select 1 from public.goal_members m
    where m.goal_id = new.reserve_goal_id and m.user_id = new.user_id
  ) then
    raise exception 'Escolha uma meta de que você participa';
  end if;
  return new;
end $$;

revoke all on function public.salary_benefits_check_reserve_goal() from public, anon, authenticated;

drop trigger if exists check_reserve_goal on public.salary_benefits;
create trigger check_reserve_goal
  before insert or update on public.salary_benefits
  for each row execute function public.salary_benefits_check_reserve_goal();
