-- ChemicalOS: supplier-paid 3% commission after buyer-confirmed delivery
-- and supplier-confirmed receipt of buyer payment.

alter table public.orders
  add column if not exists delivery_confirmed_at timestamptz,
  add column if not exists delivery_confirmed_by uuid references auth.users(id),
  add column if not exists buyer_payment_received_at timestamptz,
  add column if not exists buyer_payment_received_confirmed_by uuid references auth.users(id);

alter table public.commission_records
  add column if not exists collected_at timestamptz,
  add column if not exists payment_reference text;

drop policy if exists "Suppliers can view their own commission records" on public.commission_records;
create policy "Suppliers can view their own commission records"
on public.commission_records
for select
to authenticated
using (
  exists (
    select 1 from public.orders o
    where o.id = commission_records.order_id
      and o.supplier_id = (select auth.uid())
  )
);

grant select on public.commission_records to authenticated;
revoke insert, update, delete on public.commission_records from anon, authenticated;

create or replace function public.buyer_confirm_order_delivery(p_order_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_uid uuid := auth.uid();
  v_order public.orders%rowtype;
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
  if v_order.buyer_id <> v_uid then
    raise exception 'Only the buyer can confirm delivery' using errcode = '42501';
  end if;
  if v_order.status <> 'delivered'::public.order_status then
    raise exception 'Supplier must mark the order delivered first';
  end if;

  if v_order.delivery_confirmed_at is null then
    update public.orders
    set delivery_confirmed_at = now(),
        delivery_confirmed_by = v_uid,
        updated_at = now()
    where id = p_order_id;
  end if;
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
    'Earned after buyer-confirmed delivery and supplier-confirmed receipt of buyer payment'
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

revoke all on function public.buyer_confirm_order_delivery(uuid) from public, anon;
revoke all on function public.supplier_confirm_buyer_payment(uuid) from public, anon;
grant execute on function public.buyer_confirm_order_delivery(uuid) to authenticated;
grant execute on function public.supplier_confirm_buyer_payment(uuid) to authenticated;
