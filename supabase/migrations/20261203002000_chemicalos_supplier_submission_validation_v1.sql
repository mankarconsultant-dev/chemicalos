create or replace function private.validate_supplier_verification_submission()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  doc jsonb;
begin
  new.pan := upper(btrim(new.pan));
  new.gstin := nullif(upper(btrim(coalesce(new.gstin,''))), '');
  new.cin := nullif(upper(btrim(coalesce(new.cin,''))), '');
  new.llpin := nullif(upper(btrim(coalesce(new.llpin,''))), '');
  new.udyam_number := nullif(upper(btrim(coalesce(new.udyam_number,''))), '');
  new.iec_code := nullif(upper(btrim(coalesce(new.iec_code,''))), '');

  if new.pan !~ '^[A-Z]{5}[0-9]{4}[A-Z]$' then
    raise exception 'PAN format is invalid';
  end if;

  if new.business_type in ('private_limited','public_limited') then
    if new.cin is null or new.cin !~ '^[UL][0-9]{5}[A-Z]{2}[0-9]{4}[A-Z]{3}[0-9]{6}$' then
      raise exception 'A valid CIN is required for this company type';
    end if;
    if new.llpin is not null then raise exception 'LLPIN is only for LLPs'; end if;
  elsif new.business_type = 'llp' then
    if new.llpin is null or new.llpin !~ '^[A-Z]{3}-?[0-9]{4}$' then
      raise exception 'A valid LLPIN is required for an LLP';
    end if;
    if new.cin is not null then raise exception 'CIN is not applicable to an LLP'; end if;
  elsif new.cin is not null or new.llpin is not null then
    raise exception 'CIN or LLPIN does not match the selected business constitution';
  end if;

  if new.gstin is not null then
    if new.gstin !~ '^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z][1-9A-Z]Z[0-9A-Z]$' then
      raise exception 'GSTIN format is invalid';
    end if;
    if substring(new.gstin from 3 for 10) <> new.pan then
      raise exception 'GSTIN PAN component does not match the PAN provided';
    end if;
  end if;

  if new.udyam_number is not null and new.udyam_number !~ '^UDYAM-[A-Z]{2}-[0-9]{2}-[0-9]{7}$' then
    raise exception 'Udyam number format is invalid';
  end if;

  if new.iec_code is not null and new.iec_code !~ '^[A-Z0-9]{10}$' then
    raise exception 'IEC format is invalid';
  end if;

  if pg_catalog.jsonb_typeof(new.document_paths) <> 'array' then
    raise exception 'Verification documents must be supplied as a list';
  end if;

  foreach doc in array array[]::jsonb[] loop
    null;
  end loop;

  if not exists (select 1 from pg_catalog.jsonb_array_elements(new.document_paths) d where d->>'doc_type' = 'PAN proof')
     or not exists (select 1 from pg_catalog.jsonb_array_elements(new.document_paths) d where d->>'doc_type' = 'Business registration proof')
     or not exists (select 1 from pg_catalog.jsonb_array_elements(new.document_paths) d where d->>'doc_type' = 'Business address proof') then
    raise exception 'PAN, business registration and business address documents are required';
  end if;

  if new.gstin is not null and not exists (
    select 1 from pg_catalog.jsonb_array_elements(new.document_paths) d
    where d->>'doc_type' = 'GST registration proof'
  ) then
    raise exception 'GST registration proof is required when GSTIN is provided';
  end if;

  if exists (
    select 1 from pg_catalog.jsonb_array_elements(new.document_paths) d
    where coalesce(d->>'path','') not like new.supplier_id::text || '/%'
       or not exists (
         select 1 from storage.objects so
         where so.bucket_id = 'supplier-verification-docs' and so.name = d->>'path'
       )
  ) then
    raise exception 'One or more verification files are missing or do not belong to this supplier';
  end if;

  if pg_catalog.char_length(btrim(new.legal_company_name)) < 2
     or pg_catalog.char_length(btrim(new.registered_address)) < 5
     or pg_catalog.char_length(btrim(new.city)) < 2
     or pg_catalog.char_length(btrim(new.state)) < 2 then
    raise exception 'Complete the required company identity and address details';
  end if;

  new.updated_at := pg_catalog.now();
  return new;
end;
$function$;

revoke all on function private.validate_supplier_verification_submission() from public, anon, authenticated;

drop trigger if exists validate_supplier_verification_submission on public.supplier_verifications;
create trigger validate_supplier_verification_submission
before insert or update on public.supplier_verifications
for each row execute function private.validate_supplier_verification_submission();
