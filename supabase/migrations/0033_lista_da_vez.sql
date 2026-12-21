-- Spendle: lista da vez e histórico da lista de compras.
--
-- A lista passa a ser a "lista da vez": só o que falta comprar nesta ida ao
-- mercado. No "Paguei", o que foi pego sai da lista (in_list = false) e fica
-- no histórico. Na próxima ida, a pessoa busca no histórico ou toca nos mais
-- comprados, e o item volta para a lista com o último preço. As linhas não
-- são apagadas: preços, idas ao mercado e previsão (0032) continuam usando.
--
-- Quem já pagou antes desta migração: o que já foi lançado num gasto vira
-- uma compra passada no histórico, separada do que ainda está na lista.
--
-- Apagar o gasto do Paguei desfaz a compra: o gatilho da 0030, que já limpa
-- launched_expense_id, agora também devolve os itens para a lista.
--
-- Rode depois da 0032. Pode rodar de novo sem problema. Antes desta migração
-- o app funciona, e o Paguei só marca os itens como lançados.

alter table public.shopping_items
  add column if not exists in_list boolean not null default true;

create index if not exists shopping_items_in_list_idx
  on public.shopping_items (in_list)
  where not in_list;

-- O que já foi pago antes desta migração sai da lista da vez.
update public.shopping_items
   set in_list = false
 where in_list
   and launched_expense_id is not null;

create or replace function public.shopping_items_clear_launched()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.shopping_items
     set launched_expense_id = null,
         in_list = true
   where launched_expense_id = old.id;
  return old;
end $$;

revoke all on function public.shopping_items_clear_launched() from public, anon, authenticated;

-- Atualiza o cache do PostgREST para o app achar a coluna nova na hora.
notify pgrst, 'reload schema';
