-- Huella 209: un bloqueo cierra la agenda (horas libres, agendar de la familia, mover), el calendario cuenta por día y
-- los avisos dicen a quién ya se le avisó.
select prueba.crear_usuario('+50255550001') as plat \gset
select prueba.crear_usuario('+50255550002') as dueno \gset
select prueba.crear_usuario('+50255550003') as vet \gset
select prueba.crear_usuario('+50255550004') as recepcion \gset
select prueba.crear_usuario('+50255550005') as dueno_b \gset
select prueba.crear_usuario('+50255550099') as familia \gset
insert into public.plataforma_admins values (:'plat');
select prueba.como(:'plat'); set role authenticated;
select public.dt_crear_negocio('Clínica Patitas', 'huella', '55550002') as neg \gset
select public.dt_crear_negocio('Clínica B', 'huella', '55550005') as neg_b \gset
reset role;
insert into public.miembros (negocio_id, persona_id, rol) values (:'neg', :'vet', 'tecnico'), (:'neg', :'recepcion', 'caja');
select ((now() at time zone 'America/Guatemala')::date) as hoy \gset
select ((now() at time zone 'America/Guatemala')::date + ((9 - extract(dow from (now() at time zone 'America/Guatemala')::date)::int) % 7) + 7) as martes \gset
select ((:'martes'::date + time '08:00') at time zone 'America/Guatemala') as a_las_8 \gset
select ((:'martes'::date + time '09:00') at time zone 'America/Guatemala') as a_las_9 \gset
select ((:'martes'::date + time '13:00') at time zone 'America/Guatemala') as a_la_1 \gset
select ((:'martes'::date + time '14:00') at time zone 'America/Guatemala') as a_las_2 \gset
select ((:'martes'::date + time '15:00') at time zone 'America/Guatemala') as a_las_3 \gset

select prueba.como(:'dueno'); set role authenticated;
select public.dt_crear_cliente(:'neg', 'Ana López', '55550099', null, 'persona') as cli \gset
select public.dt_huella_crear_mascota(:'neg', :'cli', 'Canela', 'perro') as canela \gset
select public.dt_huella_crear_mascota(:'neg', :'cli', 'Luna', 'perro') as luna \gset
select public.dt_huella_guardar_servicio(:'neg', 'Consulta general', 'clinica', 30, 250) as consulta \gset
select public.dt_huella_guardar_servicio(:'neg', 'Baño y corte', 'bano', 60, 200) as bano \gset
select public.dt_huella_agendar(:'canela', :'consulta', :'a_las_9') as c9 \gset
select public.dt_invitar(:'neg', 'cliente', :'cli', 'titular', '55550099') as cod \gset

-- Bloquear la tarde del martes en la clínica: devuelve cuántas citas ya había adentro (ninguna) y no toca la de las 9.
select public.dt_huella_bloquear(:'neg', 'clinica', :'a_la_1', (:'martes'::date + time '17:00') at time zone 'America/Guatemala', 'Cirugía programada') as bloqueo \gset
select prueba.afirmar((:'bloqueo'::jsonb ->> 'citas_adentro')::int = 0, 'la tarde no tenía citas');
select prueba.afirmar((select count(*) from public.dt_huella_horas_libres(:'consulta', :'martes')) = 18 - 1 - 8, 'la consulta ofrece solo la mañana libre (18 medias horas, menos la de las 9, menos la tarde)');
select prueba.afirmar(not exists (select 1 from public.dt_huella_horas_libres(:'consulta', :'martes') h where h.inicio >= :'a_la_1'::timestamptz), 'ninguna hora después de la 1');
select prueba.afirmar((select count(*) from public.dt_huella_horas_libres(:'bano', :'martes')) = 17, 'el baño (otro carril) sigue con su tarde');
select prueba.debe_fallar($$ select public.dt_huella_mover_cita('$$ || :'c9' || $$', '$$ || :'a_las_2' || $$') $$, 'no se mueve una cita adentro del bloqueo');
-- Un bloqueo de toda la clínica tapa todos los carriles, y devuelve las citas que ya estaban adentro.
select public.dt_huella_bloquear(:'neg', null, :'a_las_8', (:'martes'::date + time '10:00') at time zone 'America/Guatemala', 'Capacitación') as todo \gset
select prueba.afirmar((:'todo'::jsonb ->> 'citas_adentro')::int = 1, 'avisa que la cita de las 9 quedó adentro');
select prueba.afirmar((select estado from public.citas where id = :'c9') = 'agendada', 'y no la cancela');
select prueba.afirmar(not exists (select 1 from public.dt_huella_horas_libres(:'bano', :'martes') h where h.inicio < ((:'martes'::date + time '10:00') at time zone 'America/Guatemala')), 'el baño tampoco ofrece la mañana bloqueada');
select prueba.afirmar((select count(*) from public.dt_huella_bloqueos(:'neg', :'martes', :'martes')) = 2, 'los dos bloqueos salen en el rango');
select prueba.debe_fallar($$ select public.dt_huella_bloquear('$$ || :'neg' || $$', 'clinica', '$$ || :'a_las_3' || $$', '$$ || :'a_las_2' || $$', 'Al revés') $$, 'un rango al revés no se guarda');
select prueba.debe_fallar($$ select public.dt_huella_bloquear('$$ || :'neg' || $$', 'clinica', now() - interval '3 hours', now() - interval '1 hour', 'Ya pasó') $$, 'un rango que ya pasó no se guarda');
select prueba.debe_fallar($$ select public.dt_huella_bloquear('$$ || :'neg' || $$', 'clinica', '$$ || :'a_las_2' || $$', '$$ || :'a_las_3' || $$', '') $$, 'sin motivo no se guarda');
select prueba.debe_fallar($$ select public.dt_huella_bloquear('$$ || :'neg' || $$', 'sala', '$$ || :'a_las_2' || $$', '$$ || :'a_las_3' || $$', 'Carril raro') $$, 'un carril que no existe no se guarda');
reset role;
select prueba.afirmar((select count(*) from public.bitacora where objeto = 'bloqueo' and accion = 'agenda_bloqueada') = 2, 'cada bloqueo queda en la bitácora');

-- La familia tampoco agenda en el hueco bloqueado.
select prueba.como(:'familia'); set role authenticated;
select public.dt_aceptar_invitacion(:'cod');
select prueba.debe_fallar($$ select public.dt_huella_agendar('$$ || :'luna' || $$', '$$ || :'consulta' || $$', '$$ || :'a_las_2' || $$') $$, 'la familia no agenda dentro del bloqueo');
select prueba.debe_fallar($$ select * from public.dt_huella_bloqueos('$$ || :'neg' || $$', '$$ || :'martes' || $$', '$$ || :'martes' || $$') $$, 'la familia no lee los bloqueos (el motivo es interno)');
select prueba.afirmar((select count(*) from public.huella_bloqueos) = 0, 'ni la tabla');
reset role;

-- Recepción ve la agenda pero no bloquea (no tiene mover_calendario); otra clínica no toca nada.
select prueba.como(:'recepcion'); set role authenticated;
select prueba.afirmar((select count(*) from public.dt_huella_bloqueos(:'neg', :'martes', :'martes')) = 2, 'recepción ve los bloqueos');
select prueba.debe_fallar($$ select public.dt_huella_bloquear('$$ || :'neg' || $$', null, '$$ || :'a_las_2' || $$', '$$ || :'a_las_3' || $$', 'Mío') $$, 'recepción no bloquea');
select prueba.debe_fallar($$ select public.dt_huella_quitar_bloqueo('$$ || (:'bloqueo'::jsonb ->> 'id') || $$') $$, 'recepción no quita bloqueos');
select prueba.debe_fallar($$ insert into public.huella_bloqueos (negocio_id, desde, hasta, motivo) values ('$$ || :'neg' || $$', now(), now() + interval '1 hour', 'directo') $$, 'nadie escribe la tabla directo');
reset role;
select prueba.como(:'dueno_b'); set role authenticated;
select prueba.debe_fallar($$ select public.dt_huella_quitar_bloqueo('$$ || (:'bloqueo'::jsonb ->> 'id') || $$') $$, 'otra clínica no quita el bloqueo');
select prueba.debe_fallar($$ select * from public.dt_huella_calendario('$$ || :'neg' || $$', '$$ || :'martes' || $$', '$$ || :'martes' || $$') $$, 'otra clínica no ve el calendario');
select prueba.debe_fallar($$ select * from public.dt_huella_avisos('$$ || :'neg' || $$') $$, 'otra clínica no ve los avisos');
reset role;

-- Quitar el bloqueo devuelve las horas.
select prueba.como(:'dueno'); set role authenticated;
select public.dt_huella_quitar_bloqueo((:'bloqueo'::jsonb ->> 'id')::uuid);
select prueba.afirmar(exists (select 1 from public.dt_huella_horas_libres(:'consulta', :'martes') h where h.inicio = :'a_las_2'::timestamptz), 'sin el bloqueo, las 2 vuelven a estar libres');
select prueba.afirmar((select count(*) from public.dt_huella_bloqueos(:'neg', :'martes', :'martes')) = 1, 'el quitado ya no sale');
reset role;
select prueba.afirmar((select quitado_en is not null from public.huella_bloqueos where id = (:'bloqueo'::jsonb ->> 'id')::uuid), 'quitar no borra: queda marcado');

-- Calendario: citas, no vinieron, puestas y vencen por día.
select prueba.como(:'dueno'); set role authenticated;
select (select id from public.huella_vacunas where negocio_id is null and especie = 'perro' and nombre = 'Antirrábica') as rabia \gset
select public.dt_huella_registrar_dosis(:'canela', :'rabia', (:'hoy'::date - 355));
select public.dt_huella_registrar_dosis(:'luna', :'rabia', (:'hoy'::date - 2));
select prueba.afirmar((select citas from public.dt_huella_calendario(:'neg', :'martes', :'martes')) = 1, 'el martes tiene una cita');
select prueba.afirmar((select bloqueado from public.dt_huella_calendario(:'neg', :'martes', :'martes')), 'y sale marcado con bloqueo');
select prueba.afirmar((select puestas from public.dt_huella_calendario(:'neg', (:'hoy'::date - 2), (:'hoy'::date - 2))) = 1, 'la dosis de Luna cuenta como puesta ese día');
select prueba.afirmar((select vencen from public.dt_huella_calendario(:'neg', (:'hoy'::date + 10), (:'hoy'::date + 10))) = 1, 'la antirrábica de Canela vence en 10 días');
select prueba.afirmar((select count(*) from public.dt_huella_calendario(:'neg', :'hoy', (:'hoy'::date + 41))) = 42, 'una fila por día de la cuadrícula');
select prueba.debe_fallar($$ select * from public.dt_huella_calendario('$$ || :'neg' || $$', '$$ || :'hoy' || $$', '$$ || (:'hoy'::date + 60) || $$') $$, 'más de 6 semanas no');
reset role;
select prueba.como(:'recepcion'); set role authenticated;
select prueba.afirmar((select sum(vencen) + sum(puestas) from public.dt_huella_calendario(:'neg', (:'hoy'::date - 5), (:'hoy'::date + 20))) > 0, 'recepción (ver_clientes) ve las vacunas del calendario');
reset role;

-- Avisos: sin aviso, después de «avisar» queda pendiente, y si WhatsApp reporta leído, leído.
select prueba.como(:'dueno'); set role authenticated;
select prueba.afirmar((select count(*) from public.dt_huella_avisos(:'neg')) = 0, 'al principio nadie tiene aviso');
select public.dt_huella_avisar(array[:'canela']::uuid[]);
select prueba.afirmar((select estado from public.dt_huella_avisos(:'neg') where mascota_id = :'canela') = 'pendiente', 'Canela queda con aviso pendiente');
select prueba.afirmar(not exists (select 1 from public.dt_huella_avisos(:'neg') where mascota_id = :'luna'), 'Luna sigue sin aviso');
select public.dt_huella_avisar(array[:'canela']::uuid[]);
select prueba.afirmar((select estado from public.dt_huella_avisos(:'neg') where mascota_id = :'canela') = 'pendiente', 'avisar otra vez (omitido por repetido) no tapa el aviso que sí salió');
reset role;
update public.recordatorios set estado = 'leido' where objeto_id = :'canela';
select prueba.como(:'dueno'); set role authenticated;
select prueba.afirmar((select estado from public.dt_huella_avisos(:'neg') where mascota_id = :'canela') = 'leido', 'cuando WhatsApp lo reporta, sale leído');
reset role;
select prueba.como(:'familia'); set role authenticated;
select prueba.debe_fallar($$ select * from public.dt_huella_avisos('$$ || :'neg' || $$') $$, 'la familia no ve los avisos de la clínica');
reset role;
