-- Projetos novos do Supabase não dão acesso automático às tabelas criadas por SQL.
-- Libera as tabelas só para usuários logados; as regras RLS ("own rows")
-- continuam garantindo que cada pessoa veja apenas os próprios dados.

grant usage on schema public to authenticated;

grant select, insert, update, delete on
  public.user_settings,
  public.expenses,
  public.one_off_expenses,
  public.vouchers,
  public.voucher_expenses,
  public.shopping_items,
  public.extra_incomes
to authenticated;

grant usage, select on all sequences in schema public to authenticated;
