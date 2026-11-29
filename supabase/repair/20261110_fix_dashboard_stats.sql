-- Allow service-role (auth.uid() is null) to call admin_dashboard_stats.
create or replace function public.admin_dashboard_stats()
returns jsonb
language plpgsql
security definer
set search_path = public, auth, pg_temp
as $$
begin
  if auth.uid() is not null and not public.is_admin() then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  return public.admin_metrics();
end;
$$;

revoke all on function public.admin_dashboard_stats() from public;
grant execute on function public.admin_dashboard_stats()
  to authenticated, service_role;

notify pgrst, 'reload schema';
