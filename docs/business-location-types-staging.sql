-- Isolated commercial staging only. Older clients remain compatible.
alter table public.pc360_business_properties
 drop constraint pc360_business_properties_property_type_check,
 add constraint pc360_business_properties_property_type_check
 check (property_type in ('rental','holiday_let','commercial','caravan','shared_facility'));
