-- Huella 210: stock con entradas, salidas y ajustes; la dosis del día descuenta sola y corregirla devuelve.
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

select prueba.como(:'dueno'); set role authenticated;
select public.dt_crear_cliente(:'neg', 'Ana López', '55550099', null, 'persona') as cli \gset
select public.dt_huella_crear_mascota(:'neg', :'cli', 'Canela', 'perro') as canela \gset
select public.dt_invitar(:'neg', 'cliente', :'cli', 'titular', '55550099') as cod \gset
select (select id from public.huella_vacunas where negocio_id is null and especie = 'perro' and nombre = 'Antirrábica') as rabia \gset
select (select id from public.huella_vacunas where negocio_id is null and especie = 'perro' and nombre = 'Polivalente') as poli \gset
select public.dt_huella_guardar_producto(:'neg', null, 'Antirrábica Nobivac', 'vacuna', 'dosis', 5, 'Antirrábica') as rab \gset
select public.dt_huella_guardar_producto(:'neg', null, 'Croquetas cachorro 2 kg', 'alimento', 'bolsas', 2) as croq \gset
select prueba.afirmar(public.dt_huella_mover_stock(:'rab', 'entrada', 10, 'Llegó del proveedor') = 10, 'entran 10 dosis');
select prueba.afirmar(public.dt_huella_mover_stock(:'croq', 'entrada', 3) = 3, 'una entrada no pide motivo');
select prueba.debe_fallar($$ select public.dt_huella_mover_stock('$$ || :'croq' || $$', 'salida', 5, 'Venta') $$, 'no sale más de lo que hay');
select prueba.debe_fallar($$ select public.dt_huella_mover_stock('$$ || :'croq' || $$', 'salida', 1) $$, 'una salida pide motivo');
select prueba.debe_fallar($$ select public.dt_huella_mover_stock('$$ || :'croq' || $$', 'entrada', -4) $$, 'no entra una cantidad negativa');
select prueba.afirmar(public.dt_huella_mover_stock(:'croq', 'salida', 2, 'Venta en mostrador') = 1, 'salen 2 bolsas');
select prueba.afirmar((select bajo from public.dt_huella_stock(:'neg') where id = :'croq'), 'con 1 bolsa y mínimo 2, sale como por acabarse');
select prueba.afirmar((select id from public.dt_huella_stock(:'neg') limit 1) = :'croq'::uuid, 'lo que se acaba sale primero');
select prueba.debe_fallar($$ select public.dt_huella_guardar_producto('$$ || :'neg' || $$', null, 'croquetas CACHORRO 2 kg', 'alimento', 'bolsas', 1) $$, 'no se repite el nombre');

-- Aplicar la antirrábica hoy descuenta una; una dosis vieja (del carné de papel) no.
select public.dt_huella_registrar_dosis(:'canela', :'rabia', :'hoy') as d1 \gset
select prueba.afirmar((select cantidad from public.huella_stock where id = :'rab') = 9, 'aplicar la antirrábica descuenta una dosis');
select public.dt_huella_registrar_dosis(:'canela', :'poli', :'hoy');
select prueba.afirmar((select cantidad from public.huella_stock where id = :'rab') = 9, 'otra vacuna no toca ese producto');
select public.dt_huella_registrar_dosis(:'canela', :'rabia', (:'hoy'::date - 200));
select prueba.afirmar((select cantidad from public.huella_stock where id = :'rab') = 9, 'una dosis de hace meses no descuenta');
select public.dt_huella_corregir_dosis(:'d1', 'Se anotó en la mascota equivocada');
select prueba.afirmar((select cantidad from public.huella_stock where id = :'rab') = 10, 'corregir la dosis devuelve la que se había descontado');
select prueba.afirmar((select string_agg(tipo, ',' order by en) from public.dt_huella_movimientos_stock(:'rab')) is not null
  and (select count(*) from public.dt_huella_movimientos_stock(:'rab')) = 3, 'los movimientos explican la existencia: entrada, dosis, dosis corregida');
-- Un ajuste deja la existencia en lo que se contó.
select prueba.afirmar(public.dt_huella_mover_stock(:'rab', 'ajuste', 4, 'Conteo del viernes') = 4, 'el ajuste deja lo contado');
select prueba.afirmar((select cantidad from public.huella_stock_movimientos where producto_id = :'rab' and tipo = 'ajuste') = -6, 'y el movimiento guarda la diferencia');
-- Sin existencia: aplica igual (no se le niega la vacuna a nadie) y lo anota.
select public.dt_huella_mover_stock(:'rab', 'ajuste', 0, 'Se acabó');
select public.dt_huella_registrar_dosis(:'canela', :'rabia', :'hoy');
select prueba.afirmar((select cantidad from public.huella_stock where id = :'rab') = 0, 'la existencia no baja de cero');
select prueba.afirmar(exists (select 1 from public.huella_stock_movimientos where producto_id = :'rab' and motivo = 'sin existencia anotada'), 'y queda anotado para ajustar');
reset role;

-- El veterinario mueve stock (aplica vacunas) pero no da de alta productos; recepción solo mira.
select prueba.como(:'vet'); set role authenticated;
select prueba.afirmar(public.dt_huella_mover_stock(:'croq', 'entrada', 1) = 2, 'el veterinario anota una entrada');
select prueba.debe_fallar($$ select public.dt_huella_guardar_producto('$$ || :'neg' || $$', null, 'Ketamina', 'medicamento', 'frascos', 1) $$, 'el veterinario no da de alta productos');
reset role;
select prueba.como(:'recepcion'); set role authenticated;
select prueba.afirmar((select count(*) from public.dt_huella_stock(:'neg')) = 2, 'recepción ve el stock');
select prueba.debe_fallar($$ select public.dt_huella_mover_stock('$$ || :'croq' || $$', 'entrada', 1) $$, 'recepción no mueve stock');
select prueba.debe_fallar($$ update public.huella_stock set cantidad = 999 $$, 'nadie escribe la tabla directo');
select prueba.debe_fallar($$ insert into public.huella_stock_movimientos (negocio_id, producto_id, tipo, cantidad, queda) values ('$$ || :'neg' || $$', '$$ || :'croq' || $$', 'entrada', 5, 5) $$, 'ni los movimientos');
reset role;
select prueba.como(:'dueno_b'); set role authenticated;
select prueba.debe_fallar($$ select * from public.dt_huella_stock('$$ || :'neg' || $$') $$, 'otra clínica no ve el stock');
select prueba.debe_fallar($$ select public.dt_huella_mover_stock('$$ || :'croq' || $$', 'entrada', 1) $$, 'ni lo mueve');
select prueba.debe_fallar($$ select public.dt_huella_guardar_producto('$$ || :'neg_b' || $$', '$$ || :'croq' || $$', 'Robado', 'alimento', 'bolsas', 1) $$, 'ni se lo lleva cambiándole el negocio');
select prueba.afirmar((select count(*) from public.huella_stock) = 0, 'leyendo la tabla directo no ve nada');
reset role;
select prueba.como(:'familia'); set role authenticated;
select public.dt_aceptar_invitacion(:'cod');
select prueba.debe_fallar($$ select * from public.dt_huella_stock('$$ || :'neg' || $$') $$, 'la familia no ve el stock');
reset role;
