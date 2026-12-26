-- Spendle: preço por quantidade (atacarejo) nos itens da lista de compras.
--
-- Etiquetas de atacarejo trazem o preço de varejo e o preço "a partir de 3
-- un", às vezes também o da caixa fechada. O item guarda o preço normal em
-- price_cents, como sempre, e as faixas aqui, em ordem de quantidade:
--   [{"min": 3, "cents": 349}, {"min": 24, "cents": 339}]
-- O app usa a faixa quando a quantidade da lista chega nela.
--
-- Pode rodar de novo sem problema. Antes desta migração o app funciona, só
-- não guarda as faixas.

alter table public.shopping_items
  add column if not exists price_tiers jsonb not null default '[]'::jsonb;

-- Sempre uma lista, e curta: uma etiqueta não tem mais que umas poucas
-- faixas.
alter table public.shopping_items
  drop constraint if exists shopping_items_price_tiers_check;
alter table public.shopping_items
  add constraint shopping_items_price_tiers_check
  check (
    jsonb_typeof(price_tiers) = 'array'
    and jsonb_array_length(price_tiers) <= 10
  );
