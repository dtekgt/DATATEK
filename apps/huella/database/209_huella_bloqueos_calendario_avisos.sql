-- =====================================================================
-- DATATEK Huella · 209 · Bloqueos de agenda, calendario del mes y qué familias ya tienen aviso — 24 nov 2026
--
-- Qué problema resuelve:
--   Tres cosas que una clínica nota en la primera semana (machote 2-huella, «Agenda: calendario, horario, bloqueos»;
--   auditoría de usabilidad, «Huella · atrasadas» y «Huella · calendario»):
--   · Bloqueos: hasta hoy no había cómo cerrar la agenda una tarde (cirugía, capacitación, feriado, vacaciones). La familia
--     podía agendar en ese hueco desde su teléfono. huella_bloqueos guarda el rango (un carril o todos) y dt_huella_cabe
--     (misma firma que en 202) ya no ofrece ni acepta horas que lo pisen: así lo respetan agendar, mover y horas libres.
--   · Calendario del mes: por día, citas, cuántas no vinieron, vacunas puestas y vacunas que vencen
--     (dt_huella_calendario). Vencen se calcula igual que en 203 (fecha real de la última dosis + intervalo).
--   · Avisos: la lista de vencimientos no decía a quién ya se le avisó. dt_huella_avisos devuelve, por mascota, el último
--     aviso de vacuna de los últimos 60 días y su estado (pendiente, enviado, leído, falló u omitido), para los filtros
--     «Sin aviso» y «No lo han leído».
--
-- Requiere: núcleo 01 a 08, Huella 200 a 203.
--
-- Qué NO hace a propósito:
--   · Un bloqueo no cancela ni mueve citas que ya existían en ese rango: devuelve cuántas quedan adentro para que la
--     clínica decida (moverlas avisando o atenderlas).
--   · No bloquea por profesional (las citas casi nunca lo traen): bloquea un carril o la clínica entera.
--   · No borra bloqueos: quitarlo lo marca (quitado_en) y queda en la bitácora.
--   · «Leído» depende de que WhatsApp lo reporte; mientras no haya cuenta de Meta, los avisos quedan «pendiente».
--   · No edita 202 ni 203: reemplaza dt_huella_cabe con la misma firma.
-- =====================================================================

create table if not exists public.huella_bloqueos (
  id uuid primary key default gen_random_uuid(),
  negocio_id uuid not null references public.negocios(id) on delete cascade,
  carril text check (carril is null or carril in ('clinica', 'domicilio', 'bano')),   -- null = toda la clínica
  desde timestamptz not null,
  hasta timestamptz not null,
  motivo text not null check (length(trim(motivo)) between 3 and 120),
  creado_por uuid references public.personas(id),
  creado_en timestamptz not null default now(),
  quitado_en timestamptz,
  check (hasta > desde and hasta - desde <= interval '60 days')
);
create index if not exists huella_bloqueos_negocio on public.huella_bloqueos (negocio_id, desde) where quitado_en is null;

-- Igual que en 202, más: no pisa un bloqueo vigente del carril (o de toda la clínica).
create or replace function public.dt_huella_cabe(p_negocio uuid, p_carril text, p_inicio timestamptz, p_duracion integer, p_profesional uuid, p_sin_cita uuid default null)
returns boolean language sql stable security definer set search_path = public as $$
  select p_inicio > now()
    and exists (select 1 from public.dt_huella_horario_de(p_negocio, p_carril, (p_inicio at time zone 'America/Guatemala')::date) h
                where (p_inicio at time zone 'America/Guatemala')::time >= h.abre
                  and ((p_inicio + make_interval(mins => p_duracion)) at time zone 'America/Guatemala')::time <= h.cierra
                  and ((p_inicio + make_interval(mins => p_duracion)) at time zone 'America/Guatemala')::date = (p_inicio at time zone 'America/Guatemala')::date)
    and not exists (select 1 from public.citas c where c.negocio_id = p_negocio and c.estado in ('agendada', 'confirmada') and c.id is distinct from p_sin_cita
                    and (c.carril = p_carril or (p_profesional is not null and c.profesional_id = p_profesional))
                    and tstzrange(c.inicio, c.inicio + make_interval(mins => c.duracion_min)) && tstzrange(p_inicio, p_inicio + make_interval(mins => p_duracion)))
    and not exists (select 1 from public.huella_bloqueos b where b.negocio_id = p_negocio and b.quitado_en is null
                    and (b.carril is null or b.carril = p_carril)
                    and tstzrange(b.desde, b.hasta) && tstzrange(p_inicio, p_inicio + make_interval(mins => p_duracion)))
$$;

-- Bloquear un rango. Devuelve el id y cuántas citas abiertas ya estaban adentro (no se tocan).
create or replace function public.dt_huella_bloquear(p_negocio uuid, p_carril text, p_desde timestamptz, p_hasta timestamptz, p_motivo text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_id uuid; v_citas integer;
begin
  perform public.dt_exigir(p_negocio, 'mover_calendario');
  if p_carril is not null and p_carril not in ('clinica', 'domicilio', 'bano') then raise exception 'carril_invalido'; end if;
  if p_desde is null or p_hasta is null or p_hasta <= p_desde or p_hasta - p_desde > interval '60 days' then raise exception 'rango_invalido'; end if;
  if p_hasta <= now() then raise exception 'rango_pasado'; end if;
  if length(trim(coalesce(p_motivo, ''))) < 3 then raise exception 'falta_motivo'; end if;
  insert into public.huella_bloqueos (negocio_id, carril, desde, hasta, motivo, creado_por)
  values (p_negocio, p_carril, p_desde, p_hasta, left(trim(p_motivo), 120), auth.uid()) returning id into v_id;
  select count(*) into v_citas from public.citas c where c.negocio_id = p_negocio and c.estado in ('agendada', 'confirmada')
    and (p_carril is null or c.carril = p_carril) and tstzrange(c.inicio, c.inicio + make_interval(mins => c.duracion_min)) && tstzrange(p_desde, p_hasta);
  perform public.dt_bitacora_anotar(p_negocio, 'bloqueo', v_id, 'agenda_bloqueada', jsonb_build_object('carril', p_carril, 'desde', p_desde, 'hasta', p_hasta,
    'motivo', trim(p_motivo), 'citas_adentro', v_citas));
  return jsonb_build_object('id', v_id, 'citas_adentro', v_citas);
end $$;

create or replace function public.dt_huella_quitar_bloqueo(p_bloqueo uuid)
returns void language plpgsql security definer set search_path = public as $$
declare b public.huella_bloqueos;
begin
  select * into b from public.huella_bloqueos where id = p_bloqueo for update;
  if b.id is null then raise exception 'no_existe'; end if;
  perform public.dt_exigir(b.negocio_id, 'mover_calendario');
  if b.quitado_en is not null then return; end if;
  update public.huella_bloqueos set quitado_en = now() where id = p_bloqueo;
  perform public.dt_bitacora_anotar(b.negocio_id, 'bloqueo', p_bloqueo, 'bloqueo_quitado', jsonb_build_object('motivo', b.motivo));
end $$;

-- Bloqueos vigentes que tocan un rango de días (máximo 62, lo que pide un mes en pantalla).
create or replace function public.dt_huella_bloqueos(p_negocio uuid, p_desde date, p_hasta date)
returns table (id uuid, carril text, desde timestamptz, hasta timestamptz, motivo text)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
begin
  perform public.dt_exigir(p_negocio, 'ver_agenda');
  if p_hasta < p_desde or p_hasta - p_desde > 62 then raise exception 'rango_invalido'; end if;
  return query
  select b.id, b.carril, b.desde, b.hasta, b.motivo from public.huella_bloqueos b
  where b.negocio_id = p_negocio and b.quitado_en is null
    and tstzrange(b.desde, b.hasta) && tstzrange(p_desde::timestamp at time zone 'America/Guatemala', (p_hasta + 1)::timestamp at time zone 'America/Guatemala')
  order by b.desde;
end $$;

-- Calendario: una fila por día del rango (máximo 42, una cuadrícula de mes). Vencen solo cuenta mascotas vivas.
create or replace function public.dt_huella_calendario(p_negocio uuid, p_desde date, p_hasta date)
returns table (dia date, citas integer, no_vinieron integer, puestas integer, vencen integer, bloqueado boolean)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare v_vencen boolean;
begin
  perform public.dt_exigir(p_negocio, 'ver_agenda');
  if p_hasta < p_desde or p_hasta - p_desde > 42 then raise exception 'rango_invalido'; end if;
  -- Las vacunas (puestas y por vencer) son del expediente: solo para quien ve clientes.
  v_vencen := public.dt_tengo_capacidad(p_negocio, 'ver_clientes');
  return query
  with dias as (select d::date as dia from generate_series(p_desde, p_hasta, interval '1 day') d),
  ci as (select (c.inicio at time zone 'America/Guatemala')::date as dia, count(*) filter (where c.estado <> 'cancelada') as n,
                count(*) filter (where c.estado = 'no_vino') as nv
         from public.citas c where c.negocio_id = p_negocio
           and c.inicio >= (p_desde::timestamp at time zone 'America/Guatemala') and c.inicio < ((p_hasta + 1)::timestamp at time zone 'America/Guatemala')
         group by 1),
  pu as (select d.realizada_en as dia, count(*) as n from public.dosis d join public.mascotas m on m.id = d.mascota_id
         where v_vencen and m.negocio_id = p_negocio and d.anulada_en is null and d.realizada_en between p_desde and p_hasta group by 1),
  ve as (select v.proxima as dia, count(distinct m.id) as n from public.mascotas m cross join lateral public.dt_huella_vacunas_de(m.id) v
         where v_vencen and m.negocio_id = p_negocio and m.fallecida_en is null and v.proxima between p_desde and p_hasta group by 1)
  select dias.dia, coalesce(ci.n, 0)::int, coalesce(ci.nv, 0)::int, coalesce(pu.n, 0)::int, coalesce(ve.n, 0)::int,
         exists (select 1 from public.huella_bloqueos b where b.negocio_id = p_negocio and b.quitado_en is null
                 and tstzrange(b.desde, b.hasta) && tstzrange(dias.dia::timestamp at time zone 'America/Guatemala', (dias.dia + 1)::timestamp at time zone 'America/Guatemala'))
  from dias left join ci on ci.dia = dias.dia left join pu on pu.dia = dias.dia left join ve on ve.dia = dias.dia
  order by dias.dia;
end $$;

-- El último aviso de vacuna de cada mascota en los últimos 60 días (los que encola 203: antes de vencer y atrasada). Manda el
-- último que SÍ salió (pendiente, enviado o leído): apretar «avisar» dos veces deja un «omitido» por repetido que no debe
-- tapar al que salió. Si ninguno salió, el último omitido o fallido (la pantalla lo cuenta como «sin aviso»).
create or replace function public.dt_huella_avisos(p_negocio uuid)
returns table (mascota_id uuid, en timestamptz, estado text)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
begin
  perform public.dt_exigir(p_negocio, 'ver_clientes');
  return query
  select distinct on (r.objeto_id) r.objeto_id, r.creado_en, r.estado from public.recordatorios r
  where r.negocio_id = p_negocio and r.objeto = 'mascota' and r.plantilla in ('huella_vacuna_antes', 'huella_vacuna_atrasada')
    and r.creado_en > now() - interval '60 days'
  order by r.objeto_id, (r.estado in ('pendiente', 'enviado', 'leido')) desc, r.creado_en desc;
end $$;

alter table public.huella_bloqueos enable row level security;
revoke all on public.huella_bloqueos from anon;
revoke insert, update, delete, truncate on public.huella_bloqueos from authenticated;
drop policy if exists huella_bloqueos_ver on public.huella_bloqueos;
create policy huella_bloqueos_ver on public.huella_bloqueos for select to authenticated using (public.dt_tengo_capacidad(negocio_id, 'ver_agenda'));

revoke execute on function public.dt_huella_cabe(uuid, text, timestamptz, integer, uuid, uuid), public.dt_huella_bloquear(uuid, text, timestamptz, timestamptz, text),
  public.dt_huella_quitar_bloqueo(uuid), public.dt_huella_bloqueos(uuid, date, date), public.dt_huella_calendario(uuid, date, date),
  public.dt_huella_avisos(uuid) from public, anon;
revoke execute on function public.dt_huella_cabe(uuid, text, timestamptz, integer, uuid, uuid) from authenticated;
grant execute on function public.dt_huella_bloquear(uuid, text, timestamptz, timestamptz, text), public.dt_huella_quitar_bloqueo(uuid),
  public.dt_huella_bloqueos(uuid, date, date), public.dt_huella_calendario(uuid, date, date), public.dt_huella_avisos(uuid) to authenticated;

-- Verificación (correr después de aplicar en Supabase; todo debe dar true)
-- select
--   (select relrowsecurity from pg_class where oid = 'public.huella_bloqueos'::regclass) as rls,
--   not has_table_privilege('authenticated', 'public.huella_bloqueos', 'insert') as solo_lectura,
--   position('huella_bloqueos' in pg_get_functiondef('public.dt_huella_cabe(uuid,text,timestamptz,integer,uuid,uuid)'::regprocedure)) > 0 as cabe_mira_bloqueos,
--   not has_function_privilege('authenticated', 'public.dt_huella_cabe(uuid,text,timestamptz,integer,uuid,uuid)', 'execute') as cabe_interna,
--   not has_function_privilege('anon', 'public.dt_huella_bloquear(uuid,text,timestamptz,timestamptz,text)', 'execute')
--     and not has_function_privilege('anon', 'public.dt_huella_calendario(uuid,date,date)', 'execute')
--     and not has_function_privilege('anon', 'public.dt_huella_avisos(uuid)', 'execute') as anon_cerrado,
--   has_function_privilege('authenticated', 'public.dt_huella_calendario(uuid,date,date)', 'execute') as personal_abre;
