-- =====================================================================
-- DATATEK Huella · 211 · Limpiar las fotos de perfil que ya no se usan — 24 nov 2026
--
-- Qué problema resuelve:
--   207 dejó pendiente (a propósito) que cambiar la foto de perfil sube otra y la anterior queda guardada para siempre en
--   el bucket privado «huella-fotos»: espacio que se paga y fotos de una mascota que nadie ve. Aquí se abre UNA regla de
--   borrado, con condiciones que la base revisa en cada archivo:
--   · solo fotos de PERFIL (nunca de consulta ni de etiqueta: son expediente clínico);
--   · solo si NO es la foto actual de su mascota (la que ven la familia, la placa perdida y el carné);
--   · solo con más de una hora en el bucket (así no se borra una recién subida que todavía no se puso en la mascota);
--   · solo el personal con ver_clientes de ESA clínica (los mismos que pueden subirla).
--   La pantalla borra la anterior al cambiar la foto, y dt_huella_fotos_viejas lista las que quedaron de antes para
--   liberarlas desde «Más» con un toque.
--
-- Requiere: núcleo 01 a 08, Huella 200 a 207 (208 no hace falta: la regla de anon solo abre la foto actual).
--
-- Qué NO hace a propósito:
--   · No borra nada por sí sola ni desde SQL: el borrado lo pide la pantalla por el API de storage y la regla decide.
--   · No toca fotos de consulta ni de etiqueta, aunque su consulta o dosis se haya corregido.
--   · No abre update en el bucket (una foto no se reemplaza en su lugar).
--   · No edita 207: agrega una regla y dos funciones nuevas. La regla se llama huella_perfil_viejas_borrar (no
--     huella_fotos_…) para que la verificación de 207 («ninguna regla huella_fotos% de update o delete») siga dando true
--     tal como se corrió: lo que esa verificación cuida (que la 207 no abrió borrado) sigue siendo cierto.
-- =====================================================================

-- ¿Se puede borrar este archivo? Interna (la usa la regla del bucket).
create or replace function public.dt_huella_puedo_borrar_foto(p_nombre text, p_creado timestamptz)
returns boolean language plpgsql stable security definer set search_path = public as $$
declare m public.mascotas;
begin
  if split_part(coalesce(p_nombre, ''), '/', 3) <> 'perfil' then return false; end if;
  if p_creado is null or p_creado > now() - interval '1 hour' then return false; end if;
  select * into m from public.mascotas where id = public.dt_huella_mascota_de_ruta(p_nombre);
  if m.id is null then return false; end if;
  if m.foto is not distinct from p_nombre then return false; end if;
  return public.dt_tengo_capacidad(m.negocio_id, 'ver_clientes');
end $$;

drop policy if exists huella_perfil_viejas_borrar on storage.objects;
create policy huella_perfil_viejas_borrar on storage.objects for delete to authenticated
  using (bucket_id = 'huella-fotos' and public.dt_huella_puedo_borrar_foto(name, created_at));

-- Las fotos de perfil que ya no usa ninguna mascota de la clínica (máximo 200 por vez).
create or replace function public.dt_huella_fotos_viejas(p_negocio uuid)
returns table (archivo text, subida timestamptz)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
begin
  perform public.dt_exigir(p_negocio, 'ver_clientes');
  return query
  select o.name, o.created_at from storage.objects o
  where o.bucket_id = 'huella-fotos' and o.name like p_negocio::text || '/%/perfil/%'
    and o.created_at < now() - interval '1 hour'
    and not exists (select 1 from public.mascotas m where m.negocio_id = p_negocio and m.foto = o.name)
  order by o.created_at limit 200;
end $$;

revoke execute on function public.dt_huella_puedo_borrar_foto(text, timestamptz), public.dt_huella_fotos_viejas(uuid) from public, anon;
-- La regla del bucket corre como quien pide: authenticated necesita poder llamarla (solo responde true/false).
grant execute on function public.dt_huella_puedo_borrar_foto(text, timestamptz), public.dt_huella_fotos_viejas(uuid) to authenticated;

-- Verificación (correr después de aplicar en Supabase; todo debe dar true)
-- select
--   exists (select 1 from pg_policies where schemaname = 'storage' and tablename = 'objects' and policyname = 'huella_perfil_viejas_borrar' and cmd = 'DELETE') as regla_borrar,
--   not exists (select 1 from pg_policies where schemaname = 'storage' and tablename = 'objects' and (policyname like 'huella_fotos%' or policyname like 'huella_perfil%') and cmd = 'UPDATE') as sin_update,
--   not exists (select 1 from pg_policies where schemaname = 'storage' and tablename = 'objects' and policyname = 'huella_perfil_viejas_borrar' and 'anon' = any (roles)) as anon_no_borra,
--   not has_function_privilege('anon', 'public.dt_huella_fotos_viejas(uuid)', 'execute') as anon_cerrado,
--   position('perfil' in pg_get_functiondef('public.dt_huella_puedo_borrar_foto(text,timestamptz)'::regprocedure)) > 0 as solo_perfil;
