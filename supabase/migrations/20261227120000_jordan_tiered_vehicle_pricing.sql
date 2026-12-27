begin;

-- Activate version 2 Jordan tiered JOD cash pricing configurations per vehicle
-- type while preserving the immutable version 1 history required by
-- private.enforce_pricing_configuration_immutability().
--
-- Note: currency is enforced as 'JOD' on public.fare_quotes (default 'JOD');
-- public.pricing_configurations stores integer fils and rounding increment.
do $$
declare
  tier record;
  next_version integer;
begin
  for tier in
    select *
    from (
      values
        ('economy'::public.vehicle_type_code, 500, 300, 50, 200, 1000, 50),
        ('comfort'::public.vehicle_type_code, 750, 400, 70, 250, 1500, 50),
        ('xl'::public.vehicle_type_code,     1200, 550, 100, 350, 2500, 50)
    ) as t(
      vehicle_type_code,
      base_fare_fils,
      per_kilometer_fils,
      per_minute_fils,
      per_stop_fils,
      minimum_fare_fils,
      rounding_increment_fils
    )
  loop
    perform pg_advisory_xact_lock(
      hashtext('ridex.pricing.' || tier.vehicle_type_code::text)
    );

    if not exists (
      select 1
      from public.pricing_configurations
      where vehicle_type_code = tier.vehicle_type_code
        and pricing_version >= 2
    ) then
      update public.pricing_configurations
      set is_active = false
      where vehicle_type_code = tier.vehicle_type_code
        and is_active;

      select greatest(coalesce(max(pricing_version), 0) + 1, 2)
      into next_version
      from public.pricing_configurations
      where vehicle_type_code = tier.vehicle_type_code;

      insert into public.pricing_configurations (
        vehicle_type_code,
        pricing_version,
        base_fare_fils,
        per_kilometer_fils,
        per_minute_fils,
        per_stop_fils,
        minimum_fare_fils,
        rounding_increment_fils,
        is_active
      ) values (
        tier.vehicle_type_code,
        next_version,
        tier.base_fare_fils,
        tier.per_kilometer_fils,
        tier.per_minute_fils,
        tier.per_stop_fils,
        tier.minimum_fare_fils,
        tier.rounding_increment_fils,
        true
      );
    end if;
  end loop;
end;
$$;

commit;
