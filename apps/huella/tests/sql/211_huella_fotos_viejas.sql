-- Huella 211: el personal borra solo fotos de perfil viejas que ya no usa la mascota; nunca la actual, ni las de consulta
-- o etiqueta, ni una recién subida, ni las de otra clínica.
select prueba.crear_usuario('+50255550001') as plat \gset
select prueba.crear_usuario('+50255550002') as dueno \gset
select prueba.crear_usuario('+50255550003') as vet \gset
select prueba.crear_usuario('+50255550005') as dueno_b \gset
select prueba.crear_usuario('+50255550099') as familia \gset
insert into public.plataforma_admins values (:'plat');
select prueba.como(:'plat'); set role authenticated;
select public.dt_crear_negocio('Clínica Patitas', 'huella', '55550002') as neg \gset
select public.dt_crear_negocio('Clínica B', 'huella', '55550005') as neg_b \gset
reset role;
insert into public.miembros (negocio_id, persona_id, rol) values (:'neg', :'vet', 'tecnico');
select prueba.como(:'dueno'); set role authenticated;
select public.dt_crear_cliente(:'neg', 'Ana López', '55550099', null, 'persona') as cli \gset
select public.dt_huella_crear_mascota(:'neg', :'cli', 'Canela', 'perro') as canela \gset
select public.dt_invitar(:'neg', 'cliente', :'cli', 'titular', '55550099') as cod \gset
reset role;
select :'neg' || '/' || :'canela' || '/perfil/vieja.jpg' as vieja, :'neg' || '/' || :'canela' || '/perfil/actual.jpg' as actual,
       :'neg' || '/' || :'canela' || '/perfil/recien.jpg' as recien, :'neg' || '/' || :'canela' || '/consulta/oido.jpg' as consulta,
       :'neg' || '/' || :'canela' || '/etiqueta/lote.jpg' as etiqueta \gset
insert into storage.objects (bucket_id, name, created_at) values
  ('huella-fotos', :'vieja', now() - interval '3 days'), ('huella-fotos', :'actual', now() - interval '2 days'),
  ('huella-fotos', :'recien', now() - interval '5 minutes'), ('huella-fotos', :'consulta', now() - interval '3 days'),
  ('huella-fotos', :'etiqueta', now() - interval '3 days');
select prueba.como(:'dueno'); set role authenticated;
select public.dt_huella_poner_foto(:'canela', :'actual');
reset role;

-- La familia no borra nada (ni la vieja: solo el personal).
select prueba.como(:'familia'); set role authenticated;
select public.dt_aceptar_invitacion(:'cod');
delete from storage.objects where bucket_id = 'huella-fotos';
reset role;
select prueba.afirmar((select count(*) from storage.objects where bucket_id = 'huella-fotos') = 5, 'la familia no borra fotos');
select prueba.como(:'familia'); set role authenticated;
select prueba.debe_fallar($$ select * from public.dt_huella_fotos_viejas('$$ || :'neg' || $$') $$, 'ni lista las viejas');
reset role;

-- Otra clínica tampoco.
select prueba.como(:'dueno_b'); set role authenticated;
delete from storage.objects where bucket_id = 'huella-fotos';
select prueba.debe_fallar($$ select * from public.dt_huella_fotos_viejas('$$ || :'neg' || $$') $$, 'otra clínica no lista las viejas');
reset role;
select prueba.afirmar((select count(*) from storage.objects where bucket_id = 'huella-fotos') = 5, 'otra clínica no borra');

-- El veterinario ve una sola vieja y, aunque intente borrar todo, solo se va esa.
select prueba.como(:'vet'); set role authenticated;
select prueba.afirmar((select array_agg(archivo) from public.dt_huella_fotos_viejas(:'neg')) = array[:'vieja'], 'la lista trae solo la foto de perfil vieja (no la actual ni la recién subida)');
delete from storage.objects where bucket_id = 'huella-fotos';
reset role;
select prueba.afirmar(not exists (select 1 from storage.objects where name = :'vieja'), 'la vieja se borró');
select prueba.afirmar(exists (select 1 from storage.objects where name = :'actual'), 'la actual sigue');
select prueba.afirmar(exists (select 1 from storage.objects where name = :'recien'), 'la recién subida (menos de una hora) sigue');
select prueba.afirmar(exists (select 1 from storage.objects where name = :'consulta') and exists (select 1 from storage.objects where name = :'etiqueta'), 'las de consulta y etiqueta siguen');

-- Al cambiar la foto, la anterior ya se puede borrar.
select prueba.como(:'vet'); set role authenticated;
select public.dt_huella_poner_foto(:'canela', :'recien');
reset role;
update storage.objects set created_at = now() - interval '2 hours' where name = :'recien';
select prueba.como(:'vet'); set role authenticated;
delete from storage.objects where name = :'actual';
delete from storage.objects where name = :'recien';
reset role;
select prueba.afirmar(not exists (select 1 from storage.objects where name = :'actual'), 'la que era actual se borró al cambiarla');
select prueba.afirmar(exists (select 1 from storage.objects where name = :'recien'), 'la nueva actual no');
select prueba.afirmar(not public.dt_huella_puedo_borrar_foto(null, now() - interval '2 days'), 'una ruta vacía no se borra');
