create table public.supplier_verifications (
 supplier_id uuid primary key references public.profiles(id) on delete cascade,
 legal_company_name text not null, trading_name text, business_type text not null, supplier_kind text not null,
 registered_address text not null, operating_address text, city text not null, state text not null,
 postal_code text, country_code text not null default 'IN', website text, gstin text, pan text, cin text, llpin text,
 udyam_number text, iec_code text, quality_certifications text[] not null default '{}',
 product_categories text[] not null default '{}', additional_licences text, document_paths jsonb not null default '[]',
 status text not null default 'pending' check(status in ('pending','needs_info','verified','rejected')),
 reviewer_notes text, submitted_at timestamptz not null default now(), reviewed_at timestamptz, updated_at timestamptz not null default now(),
 check(business_type in ('sole_proprietorship','partnership','llp','private_limited','public_limited','other')),
 check(supplier_kind in ('manufacturer','distributor','trader','manufacturer_distributor','importer','other'))
);
alter table public.supplier_verifications enable row level security;
revoke all on public.supplier_verifications from anon, authenticated;
grant select, insert on public.supplier_verifications to authenticated;
grant update (legal_company_name,trading_name,business_type,supplier_kind,registered_address,operating_address,city,state,postal_code,country_code,website,gstin,pan,cin,llpin,udyam_number,iec_code,quality_certifications,product_categories,additional_licences,document_paths,submitted_at,updated_at) on public.supplier_verifications to authenticated;
create policy "Suppliers can read own verification submission" on public.supplier_verifications for select to authenticated using(auth.uid()=supplier_id);
create policy "Suppliers can create own verification submission" on public.supplier_verifications for insert to authenticated with check(auth.uid()=supplier_id and status='pending' and reviewed_at is null and reviewer_notes is null);
create policy "Suppliers can update own unreviewed submission" on public.supplier_verifications for update to authenticated using(auth.uid()=supplier_id and status in ('pending','needs_info','rejected')) with check(auth.uid()=supplier_id and status in ('pending','needs_info','rejected') and reviewed_at is null and reviewer_notes is null);
create table public.supplier_trust_profiles (
 supplier_id uuid primary key references public.profiles(id) on delete cascade,
 legal_company_name text not null, trading_name text, business_type text not null, supplier_kind text not null,
 city text not null, state text not null, country_code text not null default 'IN', website text, gstin_last4 text,
 quality_certifications text[] not null default '{}', product_categories text[] not null default '{}',
 verified_at timestamptz not null default now(), verification_scope text[] not null default '{}'
);
alter table public.supplier_trust_profiles enable row level security;
revoke all on public.supplier_trust_profiles from anon, authenticated;
grant select on public.supplier_trust_profiles to anon, authenticated;
create policy "Public can view approved supplier trust profiles" on public.supplier_trust_profiles for select to anon,authenticated using(true);
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('supplier-verification-docs','supplier-verification-docs',false,10485760,array['application/pdf','image/jpeg','image/png','image/webp'])
on conflict(id) do update set public=false,file_size_limit=10485760,allowed_mime_types=excluded.allowed_mime_types;
create policy "Suppliers upload own verification documents" on storage.objects for insert to authenticated with check(bucket_id='supplier-verification-docs' and (storage.foldername(name))[1]=auth.uid()::text);
create policy "Suppliers read own verification documents" on storage.objects for select to authenticated using(bucket_id='supplier-verification-docs' and (storage.foldername(name))[1]=auth.uid()::text);
create policy "Suppliers update own verification documents" on storage.objects for update to authenticated using(bucket_id='supplier-verification-docs' and (storage.foldername(name))[1]=auth.uid()::text) with check(bucket_id='supplier-verification-docs' and (storage.foldername(name))[1]=auth.uid()::text);
create policy "Suppliers delete own verification documents" on storage.objects for delete to authenticated using(bucket_id='supplier-verification-docs' and (storage.foldername(name))[1]=auth.uid()::text);
create index supplier_verifications_status_idx on public.supplier_verifications(status);
create index supplier_trust_profiles_verified_at_idx on public.supplier_trust_profiles(verified_at desc);