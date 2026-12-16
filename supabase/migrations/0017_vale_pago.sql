-- Spendle: círculo de "pago" no que passou do valor de um vale.
--
-- Quando os gastos de um vale passam do valor dele, o que sobra entra na
-- fatura e aparece em Gastos Avulsos. Esta coluna guarda os meses em que a
-- pessoa marcou esse valor como pago, do mesmo jeito que as despesas e os
-- financiamentos já guardam (paid_months, "2026-12"). Num vale de uma casa,
-- a marca vale para todos da casa, como o resto do vale.
--
-- Rode depois da 0016. Pode rodar de novo sem problema. Antes desta
-- migração o app mostra o círculo, mas a marca não fica salva.

alter table public.vouchers
  add column if not exists paid_months text[] not null default '{}';

-- Mesmo limite de tamanho das outras listas de meses pagos (ver 0013).
alter table public.vouchers drop constraint if exists vouchers_paid_months_size;
alter table public.vouchers add constraint vouchers_paid_months_size
  check (cardinality(paid_months) <= 1200
         and octet_length(array_to_string(paid_months, ',')) <= 12000) not valid;
