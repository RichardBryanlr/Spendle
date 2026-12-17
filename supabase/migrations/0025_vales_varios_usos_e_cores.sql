-- Spendle: um vale pode servir para mais de um tipo de gasto, e cada vale
-- vira um cartão com as cores que a pessoa escolher.
--
-- Tem vale que serve para o mercado e também para abastecer o carro, ou
-- para o restaurante e a farmácia. Esta coluna guarda os tipos de gasto
-- (os mesmos do campo "Tipo" dos gastos com vale: Mercado, Gasolina,
-- Restaurante...) em que o vale pode ser usado.
--
-- Lista vazia quer dizer "serve para tudo", que é como os vales sempre
-- funcionaram. Por isso os vales que já existem continuam iguais.
--
-- As cores (color e accent_color) ficam em hexadecimal, como nos cartões
-- de crédito ("1C1C1E"). Vazias, o cartão do vale usa uma cor padrão;
-- accent_color vazia quer dizer cartão de uma cor só.
--
-- Rode depois da 0023 (a ordem com as outras não importa). Pode rodar de
-- novo sem problema. Antes desta migração o app continua funcionando; só
-- não dá para escolher para que o vale serve nem as cores do cartão.

alter table public.vouchers
  add column if not exists uses text[] not null default '{}';

-- Até 30 tipos por vale, cada um com até 100 letras (mesmo limite do tipo
-- dos gastos, ver 0013).
alter table public.vouchers drop constraint if exists vouchers_uses_size;
alter table public.vouchers add constraint vouchers_uses_size
  check (cardinality(uses) <= 30
         and octet_length(array_to_string(uses, ',')) <= 3000) not valid;

alter table public.vouchers add column if not exists color text;
alter table public.vouchers add column if not exists accent_color text;

-- Só a cor em hexadecimal: 6 letras de 0 a 9 e de A a F.
alter table public.vouchers drop constraint if exists vouchers_color_hex;
alter table public.vouchers add constraint vouchers_color_hex
  check ((color is null or color ~ '^[0-9A-Fa-f]{6}$')
         and (accent_color is null or accent_color ~ '^[0-9A-Fa-f]{6}$'))
  not valid;
