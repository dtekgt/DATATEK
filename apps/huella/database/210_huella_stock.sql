-- =====================================================================
-- DATATEK Huella · 210 · Stock de vacunas, medicamentos y alimento — 24 nov 2026
--
-- Qué problema resuelve:
--   Machote 2-huella, panel del negocio, «Stock: vacunas, medicamentos, alimento» (H-23). La clínica se entera de que se
--   acabó la antirrábica cuando la familia ya está en el mostrador. Aquí:
--   · huella_stock: cada producto con su existencia, su mínimo y, si es una vacuna o desparasitante del plan, su nombre.
--   · huella_stock_movimientos: entradas, salidas, ajustes y lo que se gastó al aplicar una dosis. Solo se agrega
--     (no hay update ni delete): la existencia siempre se explica.
--   · Al registrar una dosis del día (dt_huella_registrar_dosis), si hay un producto con el mismo nombre de vacuna, se
--     descuenta uno solo; al corregir esa dosis, vuelve. Así el conteo no depende de que alguien se acuerde.
--   · «Hoy» y «Más» muestran lo que está en su mínimo o abajo.
--
-- Requiere: núcleo 01 a 08, Huella 200 a 207.
--
-- Qué NO hace a propósito:
--   · No descuenta dosis importadas ni dosis viejas (aplicada_por vacío o con más de 7 días): son historia, no frascos
--     que salieron hoy del refrigerador.
--   · No controla lotes ni fechas de caducidad del frasco (el lote ya queda en la dosis) ni compras a proveedores.
--   · No vende: cobrar un producto sigue siendo un cobro del núcleo.
--   · La existencia no baja de cero: si una dosis se aplica sin existencia anotada, el movimiento queda con la nota
--     «sin existencia anotada» para que la clínica ajuste.
--   · No edita 200–207: el descuento es un trigger sobre dosis, no cambia dt_huella_registrar_dosis.
-- =====================================================================

create table if not exists public.huella_stock (
  id uuid primary key default gen_random_uuid(),
  negocio_id uuid not null references public.negocios(id) on delete cascade,
  nombre text not null check (length(trim(nombre)) between 2 and 80),
  tipo text not null check (tipo in ('vacuna', 'medicamento', 'alimento', 'otro')),
  unidad text not null default 'unidades' check (length(trim(unidad)) between 1 and 20),
  cantidad numeric(10,2) not null default 0 check (cantidad >= 0),
  minimo numeric(10,2) not null default 0 check (minimo >= 0),
  vacuna text,                                   -- nombre de la vacuna del plan que descuenta (por nombre, como las dosis)
  activo boolean not null default true,
  creado_en timestamptz not null default now()
);
create unique index if not exists huella_stock_nombre on public.huella_stock (negocio_id, lower(nombre));

create table if not exists public.huella_stock_movimientos (
  id uuid primary key default gen_random_uuid(),
  negocio_id uuid not null references public.negocios(id) on delete cascade,
  producto_id uuid not null references public.huella_stock(id) on delete cascade,
  tipo text not null check (tipo in ('entrada', 'salida', 'ajuste', 'dosis', 'dosis_corregida')),
  cantidad numeric(10,2) not null,               -- con signo: lo que cambió la existencia
  queda numeric(10,2) not null,
  motivo text,
  dosis_id uuid references public.dosis(id),
  creado_por uuid references public.personas(id),
  creado_en timestamptz not null default now()
);
create index if not exists huella_stock_mov_producto on public.huella_stock_movimientos (producto_id, creado_en desc);

-- Quién mueve el stock: quien aplica vacunas o quien configura la clínica.
create or replace function public.dt_huella_puedo_mover_stock(p_negocio uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select public.dt_tengo_capacidad(p_negocio, 'registrar_dosis') or public.dt_tengo_capacidad(p_negocio, 'configurar_negocio')
$$;

create or replace function public.dt_huella_stock(p_negocio uuid)
returns table (id uuid, nombre text, tipo text, unidad text, cantidad numeric, minimo numeric, vacuna text, bajo boolean, ultimo_movimiento timestamptz)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
begin
  perform public.dt_exigir(p_negocio, 'ver_agenda');
  return query
  select s.id, s.nombre, s.tipo, s.unidad, s.cantidad, s.minimo, s.vacuna, s.cantidad <= s.minimo,
         (select max(mv.creado_en) from public.huella_stock_movimientos mv where mv.producto_id = s.id)
  from public.huella_stock s where s.negocio_id = p_negocio and s.activo
  order by (s.cantidad <= s.minimo) desc, s.tipo, s.nombre;
end $$;

-- Alta o cambio de un producto (no su existencia: eso es un movimiento). p_producto null = nuevo.
create or replace function public.dt_huella_guardar_producto(p_negocio uuid, p_producto uuid, p_nombre text, p_tipo text, p_unidad text,
  p_minimo numeric, p_vacuna text default null, p_activo boolean default true)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  perform public.dt_exigir(p_negocio, 'configurar_negocio');
  if length(trim(coalesce(p_nombre, ''))) < 2 then raise exception 'falta_nombre'; end if;
  if coalesce(p_minimo, 0) < 0 then raise exception 'cantidad_invalida'; end if;
  if p_producto is null then
    insert into public.huella_stock (negocio_id, nombre, tipo, unidad, minimo, vacuna)
    values (p_negocio, trim(p_nombre), p_tipo, coalesce(nullif(trim(p_unidad), ''), 'unidades'), coalesce(p_minimo, 0), nullif(trim(coalesce(p_vacuna, '')), ''))
    returning id into v_id;
  else
    update public.huella_stock set nombre = trim(p_nombre), tipo = p_tipo, unidad = coalesce(nullif(trim(p_unidad), ''), 'unidades'), minimo = coalesce(p_minimo, 0),
      vacuna = nullif(trim(coalesce(p_vacuna, '')), ''), activo = coalesce(p_activo, true)
    where id = p_producto and negocio_id = p_negocio returning id into v_id;
    if v_id is null then raise exception 'no_existe'; end if;
  end if;
  perform public.dt_bitacora_anotar(p_negocio, 'producto', v_id, case when p_producto is null then 'producto_creado' else 'producto_cambiado' end,
    jsonb_build_object('nombre', trim(p_nombre), 'activo', coalesce(p_activo, true)));
  return v_id;
end $$;

-- Entrada (llegó), salida (se usó, se venció, se rompió) o ajuste (se contó: p_cantidad es lo que hay). Devuelve lo que queda.
create or replace function public.dt_huella_mover_stock(p_producto uuid, p_tipo text, p_cantidad numeric, p_motivo text default null)
returns numeric language plpgsql security definer set search_path = public as $$
declare s public.huella_stock; v_cambio numeric; v_queda numeric;
begin
  select * into s from public.huella_stock where id = p_producto for update;
  if s.id is null or not s.activo then raise exception 'no_existe'; end if;
  if not public.dt_huella_puedo_mover_stock(s.negocio_id) then raise exception 'sin_permiso' using errcode = '42501'; end if;
  if p_tipo not in ('entrada', 'salida', 'ajuste') then raise exception 'tipo_invalido'; end if;
  if p_cantidad is null or p_cantidad < 0 or p_cantidad > 100000 or (p_tipo <> 'ajuste' and p_cantidad = 0) then raise exception 'cantidad_invalida'; end if;
  if p_tipo = 'salida' and p_cantidad > s.cantidad then raise exception 'no_alcanza'; end if;
  if p_tipo in ('salida', 'ajuste') and length(trim(coalesce(p_motivo, ''))) < 3 then raise exception 'falta_motivo'; end if;
  v_cambio := case p_tipo when 'entrada' then p_cantidad when 'salida' then -p_cantidad else p_cantidad - s.cantidad end;
  v_queda := s.cantidad + v_cambio;
  update public.huella_stock set cantidad = v_queda where id = p_producto;
  insert into public.huella_stock_movimientos (negocio_id, producto_id, tipo, cantidad, queda, motivo, creado_por)
  values (s.negocio_id, p_producto, p_tipo, v_cambio, v_queda, nullif(left(trim(coalesce(p_motivo, '')), 200), ''), auth.uid());
  return v_queda;
end $$;

create or replace function public.dt_huella_movimientos_stock(p_producto uuid)
returns table (en timestamptz, tipo text, cantidad numeric, queda numeric, motivo text, quien text)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare v_neg uuid;
begin
  select negocio_id into v_neg from public.huella_stock where id = p_producto;
  if v_neg is null then raise exception 'no_existe'; end if;
  perform public.dt_exigir(v_neg, 'ver_agenda');
  return query
  select mv.creado_en, mv.tipo, mv.cantidad, mv.queda, mv.motivo, (select p.nombre from public.personas p where p.id = mv.creado_por)
  from public.huella_stock_movimientos mv where mv.producto_id = p_producto order by mv.creado_en desc limit 30;
end $$;

-- Al aplicar una dosis del día se descuenta uno del producto con ese nombre de vacuna; al corregirla, vuelve.
create or replace function public.dt_huella_stock_por_dosis()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_neg uuid; s public.huella_stock; v_cambio numeric; v_hoy date := (now() at time zone 'America/Guatemala')::date;
begin
  if new.aplicada_por is null or new.realizada_en < v_hoy - 7 then return new; end if;
  if tg_op = 'UPDATE' and not (old.anulada_en is null and new.anulada_en is not null) then return new; end if;
  -- Al corregir, solo devuelve si esa dosis sí descontó.
  if tg_op = 'UPDATE' and not exists (select 1 from public.huella_stock_movimientos where dosis_id = new.id and tipo = 'dosis' and cantidad < 0) then return new; end if;
  select negocio_id into v_neg from public.mascotas where id = new.mascota_id;
  select * into s from public.huella_stock where negocio_id = v_neg and activo and lower(vacuna) = lower(new.nombre) order by creado_en limit 1 for update;
  if s.id is null then return new; end if;
  v_cambio := case when tg_op = 'INSERT' then -least(1, s.cantidad) else 1 end;
  update public.huella_stock set cantidad = cantidad + v_cambio where id = s.id;
  insert into public.huella_stock_movimientos (negocio_id, producto_id, tipo, cantidad, queda, motivo, dosis_id, creado_por)
  values (v_neg, s.id, case when tg_op = 'INSERT' then 'dosis' else 'dosis_corregida' end, v_cambio, s.cantidad + v_cambio,
          case when tg_op = 'INSERT' and s.cantidad < 1 then 'sin existencia anotada' end, new.id, auth.uid());
  return new;
end $$;
drop trigger if exists dosis_descuenta_stock on public.dosis;
create trigger dosis_descuenta_stock after insert or update of anulada_en on public.dosis for each row execute function public.dt_huella_stock_por_dosis();

alter table public.huella_stock enable row level security;
alter table public.huella_stock_movimientos enable row level security;
revoke all on public.huella_stock, public.huella_stock_movimientos from anon;
revoke insert, update, delete, truncate on public.huella_stock, public.huella_stock_movimientos from authenticated;
drop policy if exists huella_stock_ver on public.huella_stock;
create policy huella_stock_ver on public.huella_stock for select to authenticated using (public.dt_tengo_capacidad(negocio_id, 'ver_agenda'));
drop policy if exists huella_stock_mov_ver on public.huella_stock_movimientos;
create policy huella_stock_mov_ver on public.huella_stock_movimientos for select to authenticated using (public.dt_tengo_capacidad(negocio_id, 'ver_agenda'));

drop trigger if exists huella_stock_solo_lectura on public.huella_stock;
create trigger huella_stock_solo_lectura before insert on public.huella_stock for each row execute function public.dt_bloquear_si_solo_lectura();

revoke execute on function public.dt_huella_puedo_mover_stock(uuid), public.dt_huella_stock(uuid),
  public.dt_huella_guardar_producto(uuid, uuid, text, text, text, numeric, text, boolean), public.dt_huella_mover_stock(uuid, text, numeric, text),
  public.dt_huella_movimientos_stock(uuid), public.dt_huella_stock_por_dosis() from public, anon;
revoke execute on function public.dt_huella_puedo_mover_stock(uuid), public.dt_huella_stock_por_dosis() from authenticated;
grant execute on function public.dt_huella_stock(uuid), public.dt_huella_guardar_producto(uuid, uuid, text, text, text, numeric, text, boolean),
  public.dt_huella_mover_stock(uuid, text, numeric, text), public.dt_huella_movimientos_stock(uuid) to authenticated;

-- Verificación (correr después de aplicar en Supabase; todo debe dar true)
-- select
--   (select count(*) from pg_tables where schemaname = 'public' and tablename in ('huella_stock','huella_stock_movimientos')) = 2 as tablas,
--   (select bool_and(relrowsecurity) from pg_class where relnamespace = 'public'::regnamespace and relname in ('huella_stock','huella_stock_movimientos')) as rls,
--   not has_table_privilege('authenticated', 'public.huella_stock', 'update') and not has_table_privilege('authenticated', 'public.huella_stock_movimientos', 'insert') as solo_lectura,
--   exists (select 1 from pg_trigger where tgname = 'dosis_descuenta_stock' and tgrelid = 'public.dosis'::regclass) as descuenta_al_aplicar,
--   not has_function_privilege('anon', 'public.dt_huella_mover_stock(uuid,text,numeric,text)', 'execute')
--     and not has_function_privilege('authenticated', 'public.dt_huella_puedo_mover_stock(uuid)', 'execute') as cerradas;
