-- Perfil Agua: traslado, devolución y evidencias EPF.
alter table public.ddh_profiles drop constraint ddh_profiles_role_check;
alter table public.ddh_profiles add constraint ddh_profiles_role_check check (role in ('user','admin','agua'));
revoke all on public.ddh_profiles from anon;
revoke insert,update,delete,truncate,references,trigger on public.ddh_profiles from authenticated;

create function public.ddh_is_agua() returns boolean language sql stable security invoker set search_path='' as $$
 select exists(select 1 from public.ddh_profiles p where p.id=(select auth.uid()) and p.role='agua');
$$;
revoke all on function public.ddh_is_agua() from public,anon;
grant execute on function public.ddh_is_agua() to authenticated;

-- Restrictivas: se combinan con las políticas existentes de aprobación y administrador.
create policy ddh_agua_historial_limit on public.historial_operaciones as restrictive for all to authenticated
 using (not (select public.ddh_is_agua()) or tipo in ('TRASLADO','DEVOLUCIÓN'))
 with check (not (select public.ddh_is_agua()) or tipo in ('TRASLADO','DEVOLUCIÓN'));
create policy ddh_agua_no_coronas on public.rebajas_coronas as restrictive for all to authenticated
 using (not (select public.ddh_is_agua())) with check (not (select public.ddh_is_agua()));
create policy ddh_agua_no_alertas on public.ddh_primeras_alertas as restrictive for all to authenticated
 using (not (select public.ddh_is_agua())) with check (not (select public.ddh_is_agua()));

-- Los perfiles no se pueden editar directamente desde el cliente.
-- La elevación necesaria queda en un esquema no expuesto y verifica al administrador.
create schema ddh_private;
revoke all on schema ddh_private from public,anon;
grant usage on schema ddh_private to authenticated;
create function ddh_private.set_user_role(target_user uuid,new_role text) returns void
 language plpgsql security definer set search_path='' as $$
declare perfil public.ddh_profiles%rowtype;
begin
 if not public.ddh_is_admin() then raise exception 'Acceso exclusivo para administradores' using errcode='42501'; end if;
 if new_role is null or new_role not in ('user','agua') then raise exception 'Perfil inválido' using errcode='22023'; end if;
 if target_user is null or target_user=auth.uid() then raise exception 'No puedes cambiar tu propio perfil' using errcode='42501'; end if;
 select * into perfil from public.ddh_profiles where id=target_user for update;
 if not found then raise exception 'Usuario no encontrado' using errcode='P0002'; end if;
 if perfil.role='admin' then raise exception 'El perfil de los administradores está protegido' using errcode='42501'; end if;
 update public.ddh_profiles set role=new_role where id=target_user;
end $$;
revoke all on function ddh_private.set_user_role(uuid,text) from public,anon;
grant execute on function ddh_private.set_user_role(uuid,text) to authenticated;
create function public.ddh_admin_set_role(target_user uuid,new_role text) returns void
 language sql security invoker set search_path='' as $$
 select ddh_private.set_user_role(target_user,new_role);
$$;
revoke all on function public.ddh_admin_set_role(uuid,text) from public,anon;
grant execute on function public.ddh_admin_set_role(uuid,text) to authenticated;
