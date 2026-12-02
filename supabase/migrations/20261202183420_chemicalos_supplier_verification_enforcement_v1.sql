drop policy if exists "Suppliers can update own unreviewed submission" on public.supplier_verifications;
create policy "Suppliers can update own submitted details" on public.supplier_verifications for update to authenticated using ((select auth.uid())=supplier_id and status in ('pending','needs_info','rejected')) with check ((select auth.uid())=supplier_id and status in ('pending','needs_info','rejected'));
create or replace function private.chemicalos_supplier_is_approved(p_user_id uuid)
returns boolean language sql stable security definer set search_path to ''
as $function$
 select exists (
  select 1 from public.profiles p
  join public.supplier_verifications v on v.supplier_id=p.id
  where p.id=p_user_id and p.supplier_approved=true and v.status='verified'
 );
$function$;