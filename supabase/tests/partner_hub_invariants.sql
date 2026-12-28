-- Run after the Partner Hub migration in an isolated PostgreSQL database.
insert into auth.users(id) values
  ('10000000-0000-4000-8000-000000000001'),
  ('10000000-0000-4000-8000-000000000002'),
  ('10000000-0000-4000-8000-000000000003');

insert into public.profiles(id,email,phone,is_admin) values
  ('10000000-0000-4000-8000-000000000001','buyer@example.com','08030000001',false),
  ('10000000-0000-4000-8000-000000000002','partner@example.com','08030000002',false),
  ('10000000-0000-4000-8000-000000000003','buyer2@example.com','08030000003',false);

insert into public.partner_profiles(id,partner_code,status)
values ('10000000-0000-4000-8000-000000000002','ORP-TEST000001','active');

insert into public.opportunities(id,name,location,type,price_per_unit,total_units,units_sold,status)
values ('20000000-0000-4000-8000-000000000001','Test Estate','Ibadan','Land',99000,10,0,'Active');

insert into public.commission_rules(id,name,version,opportunity_id,calculation_type,calculation_value,
  effective_from,is_active)
values ('30000000-0000-4000-8000-000000000001','Test commission',1,
  '20000000-0000-4000-8000-000000000001','percentage',5,now() - interval '1 day',true);

insert into public.events(id,title,slug,event_type,visibility,status)
values ('40000000-0000-4000-8000-000000000001','Test sales event','test-sales-event',
  'property_sales','public','registration_open');

insert into public.event_property_offers(id,event_id,opportunity_id,option_name,purchase_percentage,
  price,inventory_total,commission_rule_id,is_active)
values
  ('50000000-0000-4000-8000-000000000001','40000000-0000-4000-8000-000000000001',
   '20000000-0000-4000-8000-000000000001','10 percent share',10,99000,10,
   '30000000-0000-4000-8000-000000000001',true),
  ('50000000-0000-4000-8000-000000000002','40000000-0000-4000-8000-000000000001',
   '20000000-0000-4000-8000-000000000001','Alternate 10 percent share',10,99000,10,
   '30000000-0000-4000-8000-000000000001',true);

insert into public.event_registrations(id,event_id,user_id,partner_id,buyer_name,buyer_email,buyer_phone,terms_accepted_at)
values
  ('60000000-0000-4000-8000-000000000001','40000000-0000-4000-8000-000000000001',
   '10000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000002',
   'Buyer One','buyer@example.com','08030000001',now()),
  ('60000000-0000-4000-8000-000000000002','40000000-0000-4000-8000-000000000001',
   '10000000-0000-4000-8000-000000000003',null,
   'Buyer Two','buyer2@example.com','08030000003',now());

do $$
declare
  reservation_id uuid;
  retry_id uuid;
  order_id uuid;
  result text;
  property_count integer;
  payment_count integer;
  commission_count integer;
  sold integer;
begin
  reservation_id := public.reserve_event_inventory(
    '50000000-0000-4000-8000-000000000001',
    '60000000-0000-4000-8000-000000000001',
    6,'test-reservation-key-0001',600
  );
  retry_id := public.reserve_event_inventory(
    '50000000-0000-4000-8000-000000000001',
    '60000000-0000-4000-8000-000000000001',
    6,'test-reservation-key-0001',600
  );
  if reservation_id <> retry_id then
    raise exception 'Idempotent retry did not return the same reservation';
  end if;

  begin
    perform public.reserve_event_inventory(
      '50000000-0000-4000-8000-000000000001',
      '60000000-0000-4000-8000-000000000001',
      1,'test-reservation-key-0002',600
    );
    raise exception 'Expected duplicate active registration hold to fail';
  exception when unique_violation then
    null;
  end;

  begin
    perform public.reserve_event_inventory(
      '50000000-0000-4000-8000-000000000002',
      '60000000-0000-4000-8000-000000000002',
      5,'test-reservation-key-0003',600
    );
    raise exception 'Expected cross-offer opportunity inventory check to fail';
  exception when raise_exception then
    if sqlerrm not like 'Not enough inventory remains%' then raise; end if;
  end;

  insert into public.event_orders(event_id,offer_id,registration_id,reservation_id,user_id,
    buyer_name,buyer_email,buyer_phone,amount,currency,payment_status,paystack_reference)
  values ('40000000-0000-4000-8000-000000000001',
    '50000000-0000-4000-8000-000000000001',
    '60000000-0000-4000-8000-000000000001',reservation_id,
    '10000000-0000-4000-8000-000000000001',
    'Buyer One','buyer@example.com','08030000001',594000,'NGN','pending','TEST-PAYSTACK-REF')
  returning id into order_id;

  result := public.confirm_event_order_payment(order_id,'TEST-PAYSTACK-REF');
  if result <> 'verified' then raise exception 'Expected verified order, got %', result; end if;
  result := public.confirm_event_order_payment(order_id,'TEST-PAYSTACK-REF');
  if result <> 'already_verified' then raise exception 'Webhook retry was not idempotent'; end if;

  select count(*) into property_count from public.properties
  where user_id='10000000-0000-4000-8000-000000000001' and name='Test Estate';
  select count(*) into payment_count from public.payments
  where user_id='10000000-0000-4000-8000-000000000001' and reference='TEST-PAYSTACK-REF';
  select count(*) into commission_count from public.commission_entries
  where event_order_id=order_id and status='pending_review';
  select units_sold into sold from public.opportunities
  where id='20000000-0000-4000-8000-000000000001';

  if property_count <> 1 or payment_count <> 1 or commission_count <> 1 or sold <> 6 then
    raise exception 'Canonical holding/payment, commission or inventory update failed';
  end if;
end;
$$;
