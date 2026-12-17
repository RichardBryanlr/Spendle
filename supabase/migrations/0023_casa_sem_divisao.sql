-- Spendle: casa sem divisão.
-- Rode depois da 0022 (e das outras que já rodou). Pode rodar de novo sem
-- problema.
--
-- Nem toda casa divide as contas. Quem mora com a mãe pode pagar só o
-- apartamento e a internet e dividir os vales, sem "partes iguais" nem
-- "proporcional à renda". No modo 'none' (Sem divisão) cada pessoa paga as
-- contas que ela mesma lançou na casa; a casa serve para ver e usar juntos
-- os vales, as listas de compras e as contas que cada um ligou.
--
-- Casas novas passam a começar sem divisão. As que já existem ficam como
-- estão.

do $$
declare
  c record;
begin
  -- A checagem antiga (0004) não tem nome fixo: apaga a que olha split_mode.
  for c in
    select con.conname
    from pg_constraint con
    where con.conrelid = 'public.households'::regclass
      and con.contype = 'c'
      and pg_get_constraintdef(con.oid) like '%split_mode%'
  loop
    execute format('alter table public.households drop constraint %I', c.conname);
  end loop;
end
$$;

alter table public.households add constraint households_split_mode_check
  check (split_mode in ('none', 'equal', 'proportional', 'pooled'));

alter table public.households alter column split_mode set default 'none';
