-- Spendle: cada mercado da lista de compras com as suas duas cores.
-- Rode depois das outras. Pode rodar de novo sem problema.
--
-- O topo da lista de compras mostra o mercado aberto como um cartão, pintado
-- com uma cor principal e uma cor de destaque (por exemplo, azul e amarelo).
-- As cores ficam como texto hexadecimal (ex.: '1F4FA8'), como nos cartões.
-- Mercado sem cor usa uma combinação pronta no app.
-- As regras de acesso dos mercados continuam as mesmas.

alter table public.markets
  add column if not exists color text;

alter table public.markets
  add column if not exists accent_color text;

-- Só seis dígitos hexadecimais (ou vazio).
alter table public.markets
  drop constraint if exists markets_color_format;
alter table public.markets
  add constraint markets_color_format
  check (color is null or color ~ '^[0-9A-Fa-f]{6}$');

alter table public.markets
  drop constraint if exists markets_accent_color_format;
alter table public.markets
  add constraint markets_accent_color_format
  check (accent_color is null or accent_color ~ '^[0-9A-Fa-f]{6}$');
