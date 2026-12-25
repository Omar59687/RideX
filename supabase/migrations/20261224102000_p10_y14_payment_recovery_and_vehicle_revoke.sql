begin;

-- Y08's cross-phase security review exposed a regression: the P8 payment
-- reconciler rejects pending authorizations even inside earlier guarded R06
-- operations. Permit the exact legacy retirement transaction or R06-X2
-- recovery transaction only while each operation's durable evidence and its
-- transaction-scoped authorization row are both present.
create or replace function private.reconcile_cancelled_trip_payment(target_trip_id uuid)
returns public.payments
language plpgsql
security definer
set search_path = ''
as $$
declare
  current_trip public.trips%rowtype;
  current_payment public.payments%rowtype;
  current_authorization public.payment_attempts%rowtype;
  trusted_fixture_reconciliation boolean := false;
begin
  select * into current_trip from public.trips where id = target_trip_id for update;
  if not found or current_trip.status not in (
    'cancelledByRider', 'cancelledByDriver', 'cancelledByAdmin', 'failed'
  ) then
    raise exception using errcode = '55000',
      message = 'Payment cancellation requires a terminal cancelled Trip.';
  end if;

  if to_regclass('private.r06_x2_recoveries') is not null
      and to_regclass('private.r06_x2_authorizations') is not null then
    execute 'select exists (
      select 1 from private.r06_x2_recoveries recovery
      join private.r06_x2_authorizations authz
        on authz.transaction_id=recovery.transaction_id
       and authz.trip_id=recovery.trip_id
       and authz.actor_id=recovery.actor_id
      where recovery.transaction_id=txid_current()
        and recovery.trip_id=$1 and recovery.actor_id=auth.uid()
    )' into trusted_fixture_reconciliation using target_trip_id;
  end if;
  if not trusted_fixture_reconciliation
      and to_regclass('private.r06_retirement_authorizations') is not null then
    execute 'select exists (
      select 1 from private.r06_retirement_authorizations authz
      where authz.transaction_id=txid_current() and authz.trip_id=$1
        and authz.actor_id=auth.uid()
    )' into trusted_fixture_reconciliation using target_trip_id;
  end if;

  current_payment := private.ensure_trip_payment(current_trip.id);
  if current_payment.method = 'cash' then
    if current_payment.cash_status = 'cashSelected' then
      update public.payments
      set cash_status = 'cancelled', cancelled_at = now()
      where id = current_payment.id
      returning * into current_payment;
    elsif current_payment.cash_status <> 'cancelled' then
      raise exception using errcode = '55000', message = 'Settled Cash Payment cannot be cancelled.';
    end if;
    return current_payment;
  end if;

  if current_payment.card_status = 'paymentCancelled' then return current_payment; end if;
  if current_payment.card_status not in (
    'cardPaymentPending', 'cardPaymentAuthorized', 'cardPaymentFailed'
  ) then
    raise exception using errcode = '55000',
      message = 'Card Payment is not eligible for cancellation.';
  end if;
  select * into current_authorization
  from public.payment_attempts
  where payment_id = current_payment.id
    and type in ('initialAuthorization', 'replacementAuthorization')
  order by authorization_cycle desc, attempt_sequence desc
  limit 1;
  if exists (
    select 1 from public.payment_attempts a
    left join private.stripe_test_dispatch_reservations r on r.attempt_id = a.id
    where a.payment_id = current_payment.id
      and a.type in ('initialAuthorization', 'replacementAuthorization')
      and (a.status = 'pending' or r.state in ('reserved', 'unknown', 'prepared'))
  ) and not trusted_fixture_reconciliation then
    raise exception using errcode = '55000',
      message = 'Unresolved authorization requires trusted reconciliation before cancellation.';
  end if;
  if found and current_authorization.status = 'succeeded'
    and not private.has_verified_card_void(
      current_payment.id, current_authorization.authorization_cycle
    ) then
    raise exception using errcode = '55000',
      message = 'Card Payment requires a verified current-cycle void before cancellation.';
  end if;
  update public.payments
  set card_status = 'paymentCancelled', cancelled_at = now()
  where id = current_payment.id
  returning * into current_payment;
  return current_payment;
end;
$$;

revoke all on function private.reconcile_cancelled_trip_payment(uuid)
  from public, anon, authenticated, service_role;

-- Trigger entrypoints are only invoked by their owning table trigger; clients
-- must not receive the default PUBLIC execute grant on this SECURITY DEFINER.
revoke all on function private.activate_vehicle_on_driver_approval()
  from public, anon, authenticated;

commit;
