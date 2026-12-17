-- Spendle: 2ª parcela do 13º realmente recebida.
--
-- A empresa pode pagar a 2ª parcela um pouco diferente da conta do app
-- (média de horas extras, adicionais, arredondamento da folha). Igual à
-- 1ª parcela (0011), a pessoa pode informar o valor do holerite; sem ele, o
-- app calcula com o INSS e o Imposto de Renda.
--
-- Rode depois da 0028 (e das outras que já rodou). Pode rodar de novo sem
-- problema. Antes desta migração o 13º segue salvando como antes; só um 13º
-- com a 2ª parcela preenchida não salva (o app avisa que falta ativar).

alter table public.salary_benefits
  add column if not exists second_installment_cents bigint;

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conrelid = 'public.salary_benefits'::regclass
      and conname = 'salary_benefits_second_installment_cents_check'
  ) then
    alter table public.salary_benefits
      add constraint salary_benefits_second_installment_cents_check
      check (second_installment_cents >= 0);
  end if;
end
$$;
