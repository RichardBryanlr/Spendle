-- Spendle: preço anterior do item, para a comparação no mesmo mercado.
--
-- Quando o preço de um item da lista muda (a etiqueta lida de novo, por
-- exemplo), o app guarda aqui o preço que ele tinha. O selo de subiu/baixou
-- compara com ele, que é sempre do mesmo mercado do item; sem ele, compara
-- com a última compra naquele mercado. Outros mercados ficam à parte, no
-- painel de preços.
--
-- Pode rodar de novo sem problema. Antes desta migração o app funciona, só
-- não guarda o preço anterior.

alter table public.shopping_items
  add column if not exists prev_price_cents integer;

alter table public.shopping_items
  drop constraint if exists shopping_items_prev_price_cents_check;
alter table public.shopping_items
  add constraint shopping_items_prev_price_cents_check
  check (prev_price_cents is null or prev_price_cents >= 0);
