-- Spendle: a lista de compras vira gasto ao pagar.
--
-- Na lista, o botão "Paguei" lança os itens com check num vale (gasto com
-- vale, tipo Mercado) ou em Gastos Avulsos. A nota fiscal lida também lança
-- e marca os itens que achou. launched_expense_id guarda em que gasto o item
-- entrou, para ele não ser lançado de novo.
--
-- O gasto pode estar em voucher_expenses, one_off_expenses ou expenses, por
-- isso não há chave estrangeira: quando o gasto é apagado (por qualquer
-- pessoa da casa, em qualquer aparelho), um gatilho limpa a marca dos itens
-- e eles voltam a poder ser lançados.
--
-- Rode depois da 0028. Não depende da 0029 (13º), pode rodar antes ou depois dela. Pode rodar de novo sem
-- problema. Antes desta migração o app funciona, mas os itens não guardam
-- que já foram lançados.

alter table public.shopping_items
  add column if not exists launched_expense_id uuid;

create index if not exists shopping_items_launched_idx
  on public.shopping_items (launched_expense_id)
  where launched_expense_id is not null;

create or replace function public.shopping_items_clear_launched()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.shopping_items
     set launched_expense_id = null
   where launched_expense_id = old.id;
  return old;
end $$;

revoke all on function public.shopping_items_clear_launched() from public, anon, authenticated;

drop trigger if exists shopping_items_clear_launched on public.voucher_expenses;
create trigger shopping_items_clear_launched
  after delete on public.voucher_expenses
  for each row execute function public.shopping_items_clear_launched();

drop trigger if exists shopping_items_clear_launched on public.one_off_expenses;
create trigger shopping_items_clear_launched
  after delete on public.one_off_expenses
  for each row execute function public.shopping_items_clear_launched();

drop trigger if exists shopping_items_clear_launched on public.expenses;
create trigger shopping_items_clear_launched
  after delete on public.expenses
  for each row execute function public.shopping_items_clear_launched();

-- Atualiza o cache do PostgREST para o app achar a coluna nova na hora.
notify pgrst, 'reload schema';
