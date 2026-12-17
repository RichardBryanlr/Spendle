-- Spendle: quem pagou o que passou de um vale da casa.
--
-- Quando duas pessoas usam o mesmo vale (um vale levado para uma casa) e as
-- compras passam do valor dele, o que sobra aparece nos gastos avulsos de
-- todos da casa. Quem pagar marca o círculo: o valor fica só na lista dessa
-- pessoa e some da lista das outras.
--
-- paid_by guarda, para cada mês ("2026-12"), o id de quem pagou. Os vales
-- pessoais continuam usando paid_months (0017).
--
-- Regras (no banco, para valer em qualquer versão do app):
-- 1. Cada pessoa só marca o próprio nome, e só num mês que ninguém marcou.
-- 2. Só quem marcou desmarca.
-- Uma alteração fora dessas regras (de outra pessoa, ou de uma cópia antiga
-- do vale salva sem internet) não dá erro: a marca que já existia fica como
-- estava e o resto da alteração (nome, valor...) é salvo.
--
-- Rode depois da 0027 (e das outras que já rodou). Pode rodar de novo sem
-- problema. Antes desta migração o app mostra o círculo, mas a marca não
-- fica salva.

alter table public.vouchers
  add column if not exists paid_by jsonb not null default '{}'::jsonb;

-- Um objeto pequeno: no máximo 100 anos de meses, com ids curtos.
alter table public.vouchers drop constraint if exists vouchers_paid_by_shape;
alter table public.vouchers add constraint vouchers_paid_by_shape
  check (jsonb_typeof(paid_by) = 'object'
         and octet_length(paid_by::text) <= 60000) not valid;

create or replace function public.vouchers_guard_paid_by()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  v_uid text := (select auth.uid())::text;
  v_old jsonb := case when tg_op = 'UPDATE' then coalesce(old.paid_by, '{}'::jsonb) else '{}'::jsonb end;
  v_new jsonb := coalesce(new.paid_by, '{}'::jsonb);
  v_out jsonb := v_old;
  v_key text;
  v_was text;
  v_now text;
begin
  -- Sem usuário (tarefas do próprio banco): sem regra.
  if v_uid is null then
    return new;
  end if;
  if jsonb_typeof(v_new) <> 'object' then
    v_new := '{}'::jsonb;
  end if;
  for v_key in
    select k from jsonb_object_keys(v_old) k
    union
    select k from jsonb_object_keys(v_new) k
  loop
    v_was := v_old ->> v_key;
    v_now := case when jsonb_typeof(v_new -> v_key) = 'string' then v_new ->> v_key end;
    if v_was is not distinct from v_now then
      continue;
    end if;
    if v_was is null and v_now = v_uid then
      -- Marcou o próprio nome num mês sem dono.
      v_out := v_out || jsonb_build_object(v_key, v_uid);
    elsif v_was = v_uid and v_now is null then
      -- Desmarcou a própria marca.
      v_out := v_out - v_key;
    end if;
    -- Qualquer outra mudança é ignorada: fica o que já estava.
  end loop;
  new.paid_by := v_out;
  return new;
end $$;

drop trigger if exists vouchers_guard_paid_by on public.vouchers;
create trigger vouchers_guard_paid_by
  before insert or update of paid_by on public.vouchers
  for each row execute function public.vouchers_guard_paid_by();
