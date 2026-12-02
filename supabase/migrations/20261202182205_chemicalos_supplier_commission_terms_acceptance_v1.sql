-- ChemicalOS: require supplier acceptance of the 3% commission terms.

alter table public.profiles
  add column if not exists commission_terms_accepted_at timestamptz,
  add column if not exists commission_terms_version text;

create or replace function public.supplier_accept_commission_terms()
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    raise exception 'Authentication required' using errcode = '42501';
  end if;
  if not exists (
    select 1 from public.profiles p
    where p.id = v_uid
      and p.role in ('supplier'::public.marketplace_role, 'both'::public.marketplace_role)
  ) then
    raise exception 'Supplier account required' using errcode = '42501';
  end if;

  update public.profiles
  set commission_terms_accepted_at = now(),
      commission_terms_version = '2026-12-02-v1',
      updated_at = now()
  where id = v_uid;
end;
$function$;

create or replace function public.supplier_confirm_buyer_payment(p_order_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_uid uuid := auth.uid();
  v_order public.orders%rowtype;
  v_commission_id uuid;
begin
  if v_uid is null then
    raise exception 'Authentication required' using errcode = '42501';
  end if;

  select * into v_order
  from public.orders
  where id = p_order_id
  for update;

  if not found then
    raise exception 'Order not found';
  end if;
  if v_order.supplier_id <> v_uid then
    raise exception 'Only the supplier can confirm buyer payment' using errcode = '42501';
  end if;
  if v_order.status <> 'delivered'::public.order_status
     or v_order.delivery_confirmed_at is null then
    raise exception 'Buyer must confirm delivery before payment can be confirmed';
  end if;
  if not exists (
    select 1 from public.profiles p
    where p.id = v_uid
      and p.commission_terms_accepted_at is not null
      and p.commission_terms_version = '2026-12-02-v1'
  ) then
    raise exception 'Accept the current supplier commission terms before confirming payment';
  end if;

  if v_order.buyer_payment_received_at is null then
    update public.orders
    set buyer_payment_received_at = now(),
        buyer_payment_received_confirmed_by = v_uid,
        updated_at = now()
    where id = p_order_id;
  end if;

  insert into public.commission_records (
    order_id, rate_percent, transaction_value, commission_amount, currency, status,
    agreement_reference
  )
  values (
    v_order.id,
    3.00,
    round(v_order.quantity * v_order.unit_price, 2),
    round((v_order.quantity * v_order.unit_price) * 0.03, 2),
    v_order.currency,
    'earned',
    'Supplier accepted ChemicalOS supplier commission terms 2026-12-02-v1'
  )
  on conflict (order_id) do nothing
  returning id into v_commission_id;

  if v_commission_id is null then
    select id into v_commission_id
    from public.commission_records
    where order_id = v_order.id;
  end if;

  return v_commission_id;
end;
$function$;

revoke all on function public.supplier_accept_commission_terms() from public, anon;
grant execute on function public.supplier_accept_commission_terms() to authenticated;
revoke all on function public.supplier_confirm_buyer_payment(uuid) from public, anon;
grant execute on function public.supplier_confirm_buyer_payment(uuid) to authenticated;
