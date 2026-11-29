-- Security hardening: enforce account ownership when inserting or updating
-- finance_transactions so an authenticated user cannot attach transactions
-- to another user's finance_accounts.id (IDOR prevention).

drop policy if exists "transactions: owner can insert" on public.finance_transactions;
create policy "transactions: owner can insert" on public.finance_transactions
  for insert to authenticated
  with check (
    (select auth.uid()) = user_id
    and exists (
      select 1
      from public.finance_accounts a
      where a.id = account_id
        and a.user_id = (select auth.uid())
    )
  );

drop policy if exists "transactions: owner can update" on public.finance_transactions;
create policy "transactions: owner can update" on public.finance_transactions
  for update to authenticated
  using ((select auth.uid()) = user_id)
  with check (
    (select auth.uid()) = user_id
    and exists (
      select 1
      from public.finance_accounts a
      where a.id = account_id
        and a.user_id = (select auth.uid())
    )
  );
