-- Spendle: várias receitas extras no mesmo mês, cada uma com o seu nome.
-- Rode depois das outras. Pode rodar de novo sem problema.
--
-- Antes, a receita extra era um valor só por mês (uma linha por mês, com o
-- id fixo). Agora cada receita é uma linha: 200 de presente da mãe e, depois,
-- 50 de um amigo ficam separadas, e o mês soma todas. A tabela já aceitava
-- várias linhas por mês; esta migração só acrescenta o nome e a data.
--
-- Os valores que já existem não mudam: a linha antiga de cada mês continua
-- valendo e aparece como a primeira receita daquele mês, sem nome.
-- As regras de acesso (cada um vê só as próprias linhas) continuam as mesmas.

alter table public.extra_incomes
  add column if not exists name text not null default '';

alter table public.extra_incomes
  add column if not exists created_at timestamptz not null default now();

-- Nomes curtos: o app corta em 60 letras, e o banco recusa textos enormes.
alter table public.extra_incomes
  drop constraint if exists extra_incomes_name_length;
alter table public.extra_incomes
  add constraint extra_incomes_name_length check (char_length(name) <= 60);
