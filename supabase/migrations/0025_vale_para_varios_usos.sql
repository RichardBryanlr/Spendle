-- Spendle: um vale pode servir para mais de um tipo de gasto.
--
-- Tem vale que serve para o mercado e também para abastecer o carro, ou
-- para o restaurante e a farmácia. Esta coluna guarda os tipos de gasto
-- (os mesmos do campo "Tipo" dos gastos com vale: Mercado, Gasolina,
-- Restaurante...) em que o vale pode ser usado.
--
-- Lista vazia quer dizer "serve para tudo", que é como os vales sempre
-- funcionaram. Por isso os vales que já existem continuam iguais.
--
-- Rode depois da 0023 (a ordem com as outras não importa). Pode rodar de
-- novo sem problema. Antes desta migração o app continua funcionando; só
-- não dá para escolher para que o vale serve.

alter table public.vouchers
  add column if not exists uses text[] not null default '{}';

-- Até 30 tipos por vale, cada um com até 100 letras (mesmo limite do tipo
-- dos gastos, ver 0013).
alter table public.vouchers drop constraint if exists vouchers_uses_size;
alter table public.vouchers add constraint vouchers_uses_size
  check (cardinality(uses) <= 30
         and octet_length(array_to_string(uses, ',')) <= 3000) not valid;
