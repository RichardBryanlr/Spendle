-- Spendle: quem pagou no mercado o que passou de um vale da casa.
--
-- Quando duas pessoas usam o mesmo vale (um vale levado para uma casa) e as
-- compras passam do valor dele, o resto vai no cartão de alguém. Enquanto
-- não se sabe quem, o que passou aparece nos gastos avulsos de todos da
-- casa. Quando se sabe (o Spendle acha a compra nas notificações do banco
-- de quem pagou, ou alguém escolhe na lista), fica só na lista dessa pessoa.
--
-- overflow_payer guarda, para cada mês ("2026-12"), o id de quem pagou no
-- mercado. Isso não é o "Pago": quem paga no crédito marca Pago (paid_months,
-- 0017) só quando paga a fatura.
--
-- Regra: só entra quem faz parte da casa do vale. Um id de fora é ignorado
-- (fica o que já estava), sem dar erro, para o resto da alteração salvar.
--
-- Rode depois da 0027 (e das outras que já rodou). Pode rodar de novo sem
-- problema. Antes desta migração o app funciona, mas quem pagou não fica
-- salvo: o que passou segue aparecendo para todos da casa.

alter table public.vouchers
  add column if not exists overflow_payer jsonb not null default '{}'::jsonb;

-- Um objeto pequeno: no máximo uns 100 anos de meses.
alter table public.vouchers drop constraint if exists vouchers_overflow_payer_shape;
alter table public.vouchers add constraint vouchers_overflow_payer_shape
  check (jsonb_typeof(overflow_payer) = 'object'
         and octet_length(overflow_payer::text) <= 60000) not valid;

create or replace function public.vouchers_guard_overflow_payer()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_old jsonb := case when tg_op = 'UPDATE' then coalesce(old.overflow_payer, '{}'::jsonb) else '{}'::jsonb end;
  v_new jsonb := coalesce(new.overflow_payer, '{}'::jsonb);
  v_out jsonb := '{}'::jsonb;
  v_key text;
  v_now text;
begin
  if jsonb_typeof(v_new) <> 'object' then
    return new; -- a regra de formato (check) recusa
  end if;
  for v_key in select jsonb_object_keys(v_new)
  loop
    v_now := case when jsonb_typeof(v_new -> v_key) = 'string' then v_new ->> v_key end;
    if v_now is not null
       and new.household_id is not null
       and exists (select 1 from public.household_members m
                    where m.household_id = new.household_id
                      and m.user_id::text = v_now) then
      v_out := v_out || jsonb_build_object(v_key, v_now);
    elsif v_old ? v_key then
      -- Id de fora da casa: fica o que já estava.
      v_out := v_out || jsonb_build_object(v_key, v_old -> v_key);
    end if;
  end loop;
  new.overflow_payer := v_out;
  return new;
end $$;

drop trigger if exists vouchers_guard_overflow_payer on public.vouchers;
create trigger vouchers_guard_overflow_payer
  before insert or update of overflow_payer on public.vouchers
  for each row execute function public.vouchers_guard_overflow_payer();

-- Atualiza o cache do PostgREST para o app achar a coluna nova na hora.
notify pgrst, 'reload schema';
