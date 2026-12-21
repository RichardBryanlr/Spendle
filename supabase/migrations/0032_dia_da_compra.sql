-- Spendle: o dia em que cada item da lista foi pego.
--
-- Até aqui a lista só sabia o mês e o mercado de cada preço. Com o dia, a
-- previsão de preço consegue achar o dia da semana e a parte do mês em que
-- um produto costuma ficar mais barato (ex.: a terça da carne de um
-- mercado). O app grava o dia ao marcar o check (ou a data da nota fiscal)
-- e apaga ao desmarcar.
--
-- Os itens já marcados ganham o dia da última alteração, quando ela caiu no
-- mês do item (é o melhor palpite que existe; os outros ficam sem dia).
--
-- Rode depois da 0030. Não depende da 0031 (financiamento na casa). Pode
-- rodar de novo sem problema. Antes desta migração o app funciona igual,
-- só sem o dia na previsão.

alter table public.shopping_items
  add column if not exists bought_on date;

update public.shopping_items
   set bought_on = (updated_at at time zone 'America/Sao_Paulo')::date
 where checked
   and bought_on is null
   and to_char(updated_at at time zone 'America/Sao_Paulo', 'YYYY-MM') = month;
