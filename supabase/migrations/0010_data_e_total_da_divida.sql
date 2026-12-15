-- Spendle: dia de cada gasto avulso e total da dívida das parceladas.
-- Rode depois de 0001 a 0004; não depende das outras. Pode rodar de novo.

-- Dia do gasto avulso, para o calendário do topo mostrar o que foi gasto em
-- cada dia. Os que já existem ficam sem dia (aparecem só no mês); os novos
-- ganham sozinhos o dia em que foram lançados, no horário de Brasília. O
-- app só lê essa coluna.
alter table public.one_off_expenses
  add column if not exists spent_on date;

alter table public.one_off_expenses
  alter column spent_on set default (now() at time zone 'America/Sao_Paulo')::date;

-- Total da dívida de uma parcelada lançada pelo total. A última parcela
-- fica com os centavos que sobram da divisão, para a soma bater com o
-- total. Vazio nas despesas lançadas pelo valor da parcela.
alter table public.expenses
  add column if not exists total_cents bigint
    check (total_cents is null or total_cents >= 0);
