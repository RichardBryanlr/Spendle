-- Spendle: dia de cada gasto avulso, para o calendário do topo mostrar o que
-- foi gasto em cada dia. Rode depois de 0001 a 0004; não depende das outras.
--
-- Os gastos avulsos que já existem ficam sem dia (aparecem só no mês). Os
-- novos ganham sozinhos o dia em que foram lançados, no horário de Brasília.
-- O app só lê essa coluna: sem esta migração ele continua funcionando, só o
-- calendário fica sem os gastos avulsos.
--
-- Pode rodar de novo sem problema.

alter table public.one_off_expenses
  add column if not exists spent_on date;

alter table public.one_off_expenses
  alter column spent_on set default (now() at time zone 'America/Sao_Paulo')::date;
