-- Spendle: salário bruto em Ajustes.
-- Rode depois das outras que já rodou. Pode rodar de novo sem problema.
--
-- O app passou a perguntar logo no início o nome, o salário bruto e o
-- líquido. O líquido já ficava em user_settings.salary_cents; o bruto (antes
-- de INSS e IR) fica ao lado, para as férias e o 13º não pedirem de novo.
-- A linha continua sendo só da pessoa (RLS da 0001).

alter table public.user_settings
  add column if not exists gross_salary_cents bigint not null default 0;

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conrelid = 'public.user_settings'::regclass
      and conname = 'user_settings_gross_salary_cents_check'
  ) then
    alter table public.user_settings
      add constraint user_settings_gross_salary_cents_check
      check (gross_salary_cents >= 0);
  end if;
end
$$;
