// Agenda por carril (clínica, a domicilio, baño), de un día o del mes. + Cita busca la mascota y ofrece solo horas libres.
// Mover pide confirmación y avisa solo si se marca la casilla. A domicilio se puede cobrar antes de salir y abrir la dirección
// en el mapa. «Bloquear horas» cierra un rango (cirugía, feriado): la base deja de ofrecerlo, también a la familia (209).
// El mes muestra por día citas, no vinieron, vacunas puestas y por vencer; tocar un día abre ese día.
import { useMemo, useState } from 'react'
import { Link, useSearchParams } from 'react-router-dom'
import { useSesion } from '@nucleo/acceso/Sesion'
import { BotonesSel, Chip, Fecha, textoFecha, useAvisoDeshacer } from '@nucleo/controles'
import { useAccion, useCarga } from '@nucleo/datos/useCarga'
import { dinero, hora, hoyGT } from '@nucleo/formato'
import { Huella, type Bloqueo, type Carril, type CitaAgenda, type DiaCalendario, type MascotaFila, type Servicio } from '../datos'
import { AgendarCita, Avatar, CARRIL, ESTADO_CITA, Error, sumarDias, dia as fechaDe } from '../comun'

const CARRILES: Carril[] = ['clinica', 'domicilio', 'bano']
const abierta = (c: CitaAgenda) => c.estado === 'agendada' || c.estado === 'confirmada'
// Guatemala no cambia de horario: -06:00 todo el año.
const enGT = (dia: string, hhmm: string) => `${dia}T${hhmm}:00-06:00`
const diaGT = (iso: string) => new Intl.DateTimeFormat('en-CA', { timeZone: 'America/Guatemala' }).format(new Date(iso))
const mapa = (direccion: string) => `https://www.google.com/maps/search/?api=1&query=${encodeURIComponent(direccion + ', Guatemala')}`

export function Agenda() {
  const { negocio, puede } = useSesion()
  const neg = negocio!.negocio_id
  const [params, setParams] = useSearchParams()
  const vista = params.get('vista') === 'mes' ? 'mes' : 'dia'
  const [dia, setDia] = useState(params.get('dia') || hoyGT())
  const [nueva, setNueva] = useState(false)
  const [bloqueando, setBloqueando] = useState(false)
  const [vuelta, setVuelta] = useState(0)
  const aviso = useAvisoDeshacer()
  const verVista = (v: 'dia' | 'mes', d?: string) => { if (d) setDia(d); setParams(v === 'mes' ? { vista: 'mes' } : {}, { replace: true }) }
  const listo = (t?: string) => { setNueva(false); setBloqueando(false); setVuelta((n) => n + 1); if (t) aviso.mostrar(t) }
  return (
    <>
      <div className="titulo-pagina">
        <div><h1>Agenda</h1><span className="suave">{vista === 'mes' ? 'Citas y vacunas del mes' : dia === hoyGT() ? `Hoy, ${textoFecha(dia)}` : textoFecha(dia).replace(/^./, (x) => x.toUpperCase())}</span></div>
        <div className="fila envolver" style={{ alignItems: 'flex-end' }}>
          <BotonesSel valor={vista} alCambiar={(v) => verVista(v)} opciones={[{ valor: 'dia', texto: 'Por día' }, { valor: 'mes', texto: 'Por mes' }]} />
          {vista === 'dia' && <>
            <button className="btn btn-sec" aria-label="Día anterior" onClick={() => setDia(sumarDias(dia, -1))}>‹</button>
            <div style={{ width: 240, maxWidth: '100%' }}><Fecha rotulo="Día" valor={dia} alCambiar={setDia} /></div>
            <button className="btn btn-sec" aria-label="Día siguiente" onClick={() => setDia(sumarDias(dia, 1))}>›</button>
          </>}
          {puede('mover_calendario') && <button className="btn btn-sec" onClick={() => { setBloqueando((v) => !v); setNueva(false) }}>{bloqueando ? 'Cerrar' : 'Bloquear horas'}</button>}
          <button className="btn" onClick={() => { setNueva((v) => !v); setBloqueando(false) }}>{nueva ? 'Cerrar' : '+ Cita'}</button>
        </div>
      </div>
      {nueva && <NuevaCita alAgendar={listo} />}
      {bloqueando && <BloquearHoras dia={dia} alTerminar={listo} />}
      {vista === 'mes' ? <Mes key={vuelta} negocio={neg} dia={dia} alElegir={(d) => verVista('dia', d)} />
        : <DiaAgenda key={`${dia}-${vuelta}`} negocio={neg} dia={dia} aviso={aviso.mostrar} />}
      {aviso.nodo}
    </>
  )
}

function DiaAgenda({ negocio: neg, dia, aviso }: { negocio: string; dia: string; aviso: (t: string) => void }) {
  const { puede } = useSesion()
  const agenda = useCarga(() => Huella.agenda(neg, dia, dia), [neg, dia])
  const servicios = useCarga(() => Huella.servicios(neg), [neg])
  const bloqueos = useCarga(() => Huella.bloqueos(neg, dia, dia), [neg, dia])
  const acc = useAccion()
  const porCarril = useMemo(() => Object.fromEntries(CARRILES.map((k) => [k, (agenda.datos || []).filter((c) => c.carril === k)])) as Record<Carril, CitaAgenda[]>, [agenda.datos])
  const quitar = (b: Bloqueo) => acc.correr(async () => { await Huella.quitarBloqueo(b.id); aviso(`Se quitó el bloqueo «${b.motivo}». Esas horas vuelven a ofrecerse.`); bloqueos.recargar() })
  const tapado = (k: Carril) => (bloqueos.datos || []).some((b) => !b.carril || b.carril === k)
  return (
    <>
      <Error texto={agenda.error || bloqueos.error || acc.error} />
      {(bloqueos.datos || []).map((b) => (
        <div key={b.id} className="aviso-caja fila-entre envolver" style={{ flexDirection: 'row', marginBottom: 12 }}>
          <span className="chico"><b>Bloqueado · {b.carril ? CARRIL[b.carril] : 'Toda la clínica'}</b> · {textoBloqueo(b)} · {b.motivo}</span>
          {puede('mover_calendario') && <button className="btn btn-chico btn-sec" disabled={acc.ocupado} onClick={() => quitar(b)}>Quitar bloqueo</button>}
        </div>
      ))}
      <div className="carriles">
        {CARRILES.map((k) => (
          <section key={k} className="tarjeta" aria-label={`Carril ${CARRIL[k]}`}>
            <div className="fila-entre"><h2>{CARRIL[k]}</h2><span className="suave chico">{porCarril[k].length ? `${porCarril[k].length} ${porCarril[k].length === 1 ? 'cita' : 'citas'}` : ''}</span></div>
            {agenda.cargando ? <p className="cargando">Cargando…</p> : porCarril[k].length === 0 ? <p className="vacio chico">{tapado(k) ? 'Sin citas.' : 'Libre todo el día.'}</p>
              : porCarril[k].map((c) => <CitaTarjeta key={c.id} cita={c} servicios={servicios.datos || []} alCambiar={(t) => { if (t) aviso(t); agenda.recargar() }} />)}
          </section>
        ))}
      </div>
    </>
  )
}

// «de 13:00 a 17:00», «todo el día» o «del 3 al 7 de dic.».
function textoBloqueo(b: Bloqueo) {
  const d1 = diaGT(b.desde), d2 = diaGT(new Date(Date.parse(b.hasta) - 1).toISOString())
  const medianoche = (iso: string) => Date.parse(iso) === Date.parse(enGT(diaGT(iso), '00:00'))
  const todoElDia = medianoche(b.desde) && medianoche(b.hasta)
  if (d1 === d2) return todoElDia ? 'todo el día' : `de ${hora(b.desde)} a ${hora(b.hasta)}`
  return todoElDia ? `del ${fechaDe(d1)} al ${fechaDe(d2)}` : `del ${fechaDe(d1)} ${hora(b.desde)} al ${fechaDe(diaGT(b.hasta))} ${hora(b.hasta)}`
}

const HORAS = Array.from({ length: 33 }, (_, i) => `${String(6 + Math.floor(i / 2)).padStart(2, '0')}:${i % 2 ? '30' : '00'}`)
const MOTIVOS = ['Cirugía', 'Capacitación', 'Feriado', 'Vacaciones']

function BloquearHoras({ dia: dia0, alTerminar }: { dia: string; alTerminar: (t?: string) => void }) {
  const { negocio } = useSesion()
  const [carril, setCarril] = useState<'todo' | Carril>('todo')
  const [desdeDia, setDesdeDia] = useState(dia0 < hoyGT() ? hoyGT() : dia0)
  const [hastaDia, setHastaDia] = useState(desdeDia)
  const [todoElDia, setTodoElDia] = useState(true)
  const [desde, setDesde] = useState('13:00')
  const [hasta, setHasta] = useState('17:00')
  const [motivo, setMotivo] = useState('')
  const acc = useAccion()
  const fin = hastaDia < desdeDia ? desdeDia : hastaDia
  const ini = todoElDia ? enGT(desdeDia, '00:00') : enGT(desdeDia, desde)
  const term = todoElDia ? enGT(sumarDias(fin, 1), '00:00') : enGT(fin, hasta)
  const valido = Date.parse(term) > Date.parse(ini) && motivo.trim().length >= 3
  const guardar = () => acc.correr(async () => {
    const r = await Huella.bloquear(negocio!.negocio_id, carril === 'todo' ? null : carril, ini, term, motivo.trim())
    alTerminar(`Agenda bloqueada.${r.citas_adentro ? ` Quedaron ${r.citas_adentro} ${r.citas_adentro === 1 ? 'cita' : 'citas'} adentro: movelas o atendelas.` : ''}`)
  })
  return (
    <section className="tarjeta" style={{ marginBottom: 16 }}>
      <h2>Bloquear horas</h2>
      <span className="suave chico">Esas horas ya no se ofrecen al agendar, tampoco a las familias desde su teléfono. Las citas que ya estaban no se tocan.</span>
      <BotonesSel rotulo="Qué se bloquea" valor={carril} alCambiar={setCarril} opciones={[{ valor: 'todo', texto: 'Toda la clínica' }, ...CARRILES.map((k) => ({ valor: k, texto: CARRIL[k] }))]} />
      <div className="grilla-campos">
        <Fecha rotulo="Desde el día" valor={desdeDia} alCambiar={(d) => { setDesdeDia(d); if (hastaDia < d) setHastaDia(d) }} min={hoyGT()} max={sumarDias(hoyGT(), 365)} />
        <Fecha rotulo="Hasta el día" valor={fin} alCambiar={setHastaDia} min={desdeDia} max={sumarDias(desdeDia, 59)} />
      </div>
      <label className="fila chico casilla"><input type="checkbox" checked={todoElDia} onChange={(e) => setTodoElDia(e.target.checked)} /> Todo el día</label>
      {!todoElDia && (
        <div className="fila envolver">
          <label className="fila chico">De <select className="entrada" aria-label="Desde la hora" value={desde} onChange={(e) => setDesde(e.target.value)} style={{ width: 96 }}>{HORAS.map((h) => <option key={h}>{h}</option>)}</select></label>
          <label className="fila chico">a <select className="entrada" aria-label="Hasta la hora" value={hasta} onChange={(e) => setHasta(e.target.value)} style={{ width: 96 }}>{HORAS.map((h) => <option key={h}>{h}</option>)}</select></label>
        </div>
      )}
      <div className="filtros">{MOTIVOS.map((m) => <button key={m} type="button" className="filtro" aria-pressed={motivo === m} onClick={() => setMotivo(m)}>{m}</button>)}</div>
      <div className="campo"><label htmlFor="motivo-bloqueo">Motivo (lo ve solo el equipo)</label><input id="motivo-bloqueo" className="entrada" maxLength={120} value={motivo} onChange={(e) => setMotivo(e.target.value)} placeholder="Cirugía programada" /></div>
      <Error texto={acc.error} />
      <div className="fila envolver"><button className="btn" disabled={!valido || acc.ocupado} onClick={guardar}>Bloquear</button><button className="btn btn-sec" onClick={() => alTerminar()}>Cancelar</button></div>
    </section>
  )
}

const SEMANA = ['Lun', 'Mar', 'Mié', 'Jue', 'Vie', 'Sáb', 'Dom']
const isoUTC = (d: Date) => d.toISOString().slice(0, 10)
// Las semanas (lunes a domingo) que cubren el mes: a lo sumo 42 días, lo que acepta la base.
function semanasDe(anio: number, mes: number) {
  const primero = new Date(Date.UTC(anio, mes, 1))
  const inicio = new Date(primero); inicio.setUTCDate(1 - ((primero.getUTCDay() + 6) % 7))
  const ultimo = new Date(Date.UTC(anio, mes + 1, 0))
  const fin = new Date(ultimo); fin.setUTCDate(ultimo.getUTCDate() + (6 - ((ultimo.getUTCDay() + 6) % 7)))
  const dias: string[] = []
  for (const d = new Date(inicio); d <= fin; d.setUTCDate(d.getUTCDate() + 1)) dias.push(isoUTC(d))
  return { dias, desde: dias[0], hasta: dias[dias.length - 1] }
}

function Mes({ negocio: neg, dia, alElegir }: { negocio: string; dia: string; alElegir: (d: string) => void }) {
  const { puede } = useSesion()
  const hoy = hoyGT()
  const [mes, setMes] = useState(() => ({ anio: Number(dia.slice(0, 4)), mes: Number(dia.slice(5, 7)) - 1 }))
  const { dias, desde, hasta } = semanasDe(mes.anio, mes.mes)
  const cal = useCarga(() => Huella.calendario(neg, desde, hasta), [neg, desde, hasta])
  const porDia = new Map<string, DiaCalendario>((cal.datos || []).map((d) => [d.dia.slice(0, 10), d]))
  const delMes = (cal.datos || []).filter((d) => Number(d.dia.slice(5, 7)) - 1 === mes.mes)
  const suma = (k: 'citas' | 'no_vinieron' | 'puestas' | 'vencen') => delMes.reduce((s, d) => s + Number(d[k]), 0)
  const mover = (n: number) => setMes((m) => { const d = new Date(Date.UTC(m.anio, m.mes + n, 1)); return { anio: d.getUTCFullYear(), mes: d.getUTCMonth() } })
  const titulo = new Date(Date.UTC(mes.anio, mes.mes, 15)).toLocaleDateString('es-GT', { month: 'long', year: 'numeric', timeZone: 'UTC' })
  const vacunas = puede('ver_clientes')
  return (
    <section className="tarjeta">
      <div className="fila-entre">
        <button className="btn btn-chico btn-sec" onClick={() => mover(-1)} aria-label="Mes anterior">‹</button>
        <h2 style={{ margin: 0 }} aria-live="polite">{titulo.replace(/^./, (x) => x.toUpperCase())}</h2>
        <button className="btn btn-chico btn-sec" onClick={() => mover(1)} aria-label="Mes siguiente">›</button>
      </div>
      <div className="fila envolver chico" style={{ gap: 16 }}>
        <span><b className="num">{suma('citas')}</b> citas</span>
        <span><b className="num">{suma('no_vinieron')}</b> no vinieron</span>
        {vacunas && <span><span className="punto-cal puestas" aria-hidden="true" /> <b className="num">{suma('puestas')}</b> vacunas puestas</span>}
        {vacunas && <span><span className="punto-cal vencen" aria-hidden="true" /> <b className="num">{suma('vencen')}</b> por vencer</span>}
      </div>
      <Error texto={cal.error} />
      <div className="mes" role="grid" aria-label={`Agenda de ${titulo}`}>
        {SEMANA.map((d) => <span key={d} className="mes-cab" role="columnheader">{d}</span>)}
        {dias.map((d) => {
          const x = porDia.get(d)
          const otro = Number(d.slice(5, 7)) - 1 !== mes.mes
          const clases = ['mes-dia', otro && 'otro-mes', d === hoy && 'hoy', x?.bloqueado && 'bloqueado'].filter(Boolean).join(' ')
          const partes = [x?.citas && `${x.citas} ${x.citas === 1 ? 'cita' : 'citas'}`, x?.no_vinieron && `${x.no_vinieron} no vino`, vacunas && x?.puestas && `${x.puestas} puestas`, vacunas && x?.vencen && `${x.vencen} vencen`, x?.bloqueado && 'con bloqueo'].filter(Boolean)
          return (
            <button key={d} type="button" className={clases} onClick={() => alElegir(d)} aria-label={`${textoFecha(d)}: ${partes.join(', ') || 'nada'}`}>
              <span className="mes-num">{Number(d.slice(8))}</span>
              {!!x?.citas && <span className="mes-visita">{x.citas} {x.citas === 1 ? 'cita' : 'citas'}{x.no_vinieron ? ` · ${x.no_vinieron} no vino` : ''}</span>}
              {vacunas && !!x?.puestas && <span className="mes-visita puestas">{x.puestas} puestas</span>}
              {vacunas && !!x?.vencen && <span className="mes-visita vencen">{x.vencen} vencen</span>}
              {x?.bloqueado && <span className="mes-visita bloqueo">Bloqueado</span>}
              <span className="mes-cuenta">{x?.citas ? x.citas : ''}{vacunas && (x?.puestas || x?.vencen) ? <span className="mes-puntos">{!!x?.puestas && <span className="punto-cal puestas" />}{!!x?.vencen && <span className="punto-cal vencen" />}</span> : null}</span>
            </button>
          )
        })}
      </div>
      <span className="suave chico">Tocá un día para ver sus citas.{vacunas ? ' «Vencen» cuenta mascotas a las que les toca una vacuna ese día: avisales desde «Vacunas».' : ''}</span>
      {vacunas && <div><Link to="/panel/vacunas" className="chico">Ir a lo que vence</Link></div>}
    </section>
  )
}

function NuevaCita({ alAgendar }: { alAgendar: (t: string) => void }) {
  const { negocio } = useSesion()
  const [q, setQ] = useState('')
  const [elegida, setElegida] = useState<MascotaFila | null>(null)
  const resultados = useCarga(() => (q.trim().length >= 2 ? Huella.mascotas(negocio!.negocio_id, q.trim()) : Promise.resolve([] as MascotaFila[])), [q])
  return (
    <section className="tarjeta" style={{ marginBottom: 16 }}>
      <h2>Nueva cita</h2>
      {!elegida ? (
        <>
          <div className="campo"><label htmlFor="buscar-cita">Mascota (nombre, dueño, teléfono o microchip)</label><input id="buscar-cita" className="entrada" value={q} onChange={(e) => setQ(e.target.value)} placeholder="Canela" autoFocus /></div>
          <Error texto={resultados.error} />
          {(resultados.datos || []).filter((m) => !m.fallecida).slice(0, 8).map((m) => (
            <button key={m.id} type="button" className="mascota-opcion" onClick={() => setElegida(m)}>
              <Avatar nombre={m.nombre} foto={m.foto} tam={36} /><span><b>{m.nombre}</b> <span className="suave">· {m.raza || m.especie} · {m.dueno}</span></span>
            </button>
          ))}
          {q.trim().length >= 2 && !resultados.cargando && (resultados.datos || []).length === 0 && <p className="vacio chico">No encontramos esa mascota. Registrala en Mascotas.</p>}
        </>
      ) : (
        <>
          <div className="fila-entre envolver"><span>Para <b>{elegida.nombre}</b> <span className="suave">· {elegida.dueno}</span></span><button className="btn-texto" onClick={() => setElegida(null)}>Cambiar mascota</button></div>
          <AgendarCita mascota={elegida.id} alAgendar={(t) => alAgendar(`${elegida.nombre}: ${t} · le llega «Confirmá aquí» por WhatsApp`)} />
        </>
      )}
    </section>
  )
}

function CitaTarjeta({ cita: c, servicios, alCambiar }: { cita: CitaAgenda; servicios: Servicio[]; alCambiar: (texto?: string) => void }) {
  const { puede } = useSesion()
  const [modo, setModo] = useState<'nada' | 'mover' | 'cancelar' | 'cobrar'>('nada')
  const acc = useAccion()
  const conCobro = c.carril === 'domicilio' || c.estado === 'atendida'
  const cobro = useCarga(() => (conCobro ? Huella.cobroDeCita(c.id) : Promise.resolve(null)), [c.id, c.estado])
  const fin = new Date(Date.parse(c.inicio) + c.duracion_min * 60000).toISOString()
  const yaLlega = Date.parse(c.inicio) <= Date.now() + 3600000
  const cerrar = (estado: 'atendida' | 'no_vino') => acc.correr(async () => { await Huella.cerrarCita(c.id, estado); alCambiar(`${c.mascota}: ${estado === 'atendida' ? 'atendida' : 'no vino'}.`) })
  return (
    <article className={`cita cita-${c.estado}`}>
      <div className="fila-entre"><span className="num" style={{ fontSize: 15 }}>{hora(c.inicio)} – {hora(fin)}</span><Chip tono={ESTADO_CITA[c.estado].tono}>{ESTADO_CITA[c.estado].t}</Chip></div>
      <div><Link to={`/panel/mascotas/${c.mascota_id}`} className="titulo-cita">{c.mascota}</Link> <span className="suave">· {c.servicio}</span></div>
      <div className="suave chico">{c.dueno}{c.telefono ? ` · ${c.telefono.replace(/^\+502/, '')}` : ''}{c.pedida_por === 'familia' ? ' · la agendó la familia' : ''}</div>
      {c.direccion && <div className="chico"><b>Dirección:</b> {c.direccion} · <a href={mapa(c.direccion)} target="_blank" rel="noreferrer">Abrir en el mapa</a></div>}
      {c.notas && <div className="chico">{c.notas}</div>}
      {cobro.datos && <div className="chico">{Number(cobro.datos.saldo) <= 0 ? <Chip tono="bien">Cobrado {dinero(cobro.datos.monto)}</Chip> : <Chip tono="aviso">Por cobrar {dinero(cobro.datos.saldo)}</Chip>}</div>}
      {abierta(c) && modo === 'nada' && (
        <div className="fila envolver">
          {yaLlega && <button className="btn btn-chico" disabled={acc.ocupado} onClick={() => cerrar('atendida')}>Atendida</button>}
          {yaLlega && <button className="btn btn-chico btn-sec" disabled={acc.ocupado} onClick={() => cerrar('no_vino')}>No vino</button>}
          {puede('mover_calendario') && <button className="btn btn-chico btn-sec" onClick={() => setModo('mover')}>Mover</button>}
          {c.carril === 'domicilio' && puede('cobrar') && !cobro.cargando && !cobro.datos && <button className="btn btn-chico btn-sec" onClick={() => setModo('cobrar')}>Cobrar antes</button>}
          <button className="btn-texto chico" onClick={() => setModo('cancelar')}>Cancelar cita</button>
        </div>
      )}
      {modo === 'mover' && <MoverCita cita={c} servicio={servicios.find((s) => s.nombre === c.servicio)} alTerminar={(t) => { setModo('nada'); if (t) alCambiar(t) }} />}
      {modo === 'cancelar' && <CancelarCita cita={c} alTerminar={(t) => { setModo('nada'); if (t) alCambiar(t) }} />}
      {modo === 'cobrar' && <CobrarAntes cita={c} precio={servicios.find((s) => s.nombre === c.servicio)?.precio ?? null} alTerminar={(t) => { setModo('nada'); if (t) { cobro.recargar(); alCambiar(t) } }} />}
      <Error texto={acc.error || cobro.error} />
    </article>
  )
}

function MoverCita({ cita, servicio, alTerminar }: { cita: CitaAgenda; servicio?: Servicio; alTerminar: (t?: string) => void }) {
  const dia0 = new Intl.DateTimeFormat('en-CA', { timeZone: 'America/Guatemala' }).format(new Date(cita.inicio))
  const [dia, setDia] = useState(dia0 < hoyGT() ? hoyGT() : dia0)
  const [inicio, setInicio] = useState<string | null>(null)
  const [avisar, setAvisar] = useState(true)
  const horas = useCarga(() => (servicio ? Huella.horasLibres(servicio.id, dia) : Promise.resolve([] as string[])), [servicio?.id, dia])
  const acc = useAccion()
  const mover = () => inicio && acc.correr(async () => {
    await Huella.moverCita(cita.id, inicio, avisar)
    alTerminar(`${cita.mascota}: movida al ${fechaDe(inicio)} a las ${hora(inicio)} · ${avisar ? 'le avisamos a la familia' : 'sin avisar'}`)
  })
  return (
    <div className="columna sub-caja">
      <strong>Mover la cita de {cita.mascota}</strong>
      <Fecha rotulo="Nuevo día" valor={dia} alCambiar={(d) => { setDia(d); setInicio(null) }} min={hoyGT()} max={sumarDias(hoyGT(), 90)} />
      <div className="campo" role="group" aria-label="Nueva hora"><span className="rotulo">Nueva hora</span>
        {horas.cargando ? <span className="suave chico">Buscando…</span> : (horas.datos || []).length === 0 ? <span className="suave chico">No hay horas libres ese día.</span>
          : <div className="horas">{(horas.datos || []).map((h) => <button key={h} type="button" className="boton-sel hora-sel" aria-pressed={inicio === h} onClick={() => setInicio(h)}>{hora(h)}</button>)}</div>}
      </div>
      {inicio && (
        <div className="aviso-caja" style={{ gap: 6 }}>
          <span className="chico">Pasa de <b>{fechaDe(cita.inicio)} {hora(cita.inicio)}</b> a <b>{fechaDe(inicio)} {hora(inicio)}</b>.</span>
          <label className="fila chico casilla"><input type="checkbox" checked={avisar} onChange={(e) => setAvisar(e.target.checked)} /> Avisar a la familia por WhatsApp (vuelve a confirmar)</label>
        </div>
      )}
      <Error texto={acc.error || horas.error} />
      <div className="fila envolver"><button className="btn btn-chico" disabled={!inicio || acc.ocupado} onClick={mover}>{inicio ? `Sí, mover a las ${hora(inicio)}` : 'Elegí la hora'}</button><button className="btn btn-chico btn-sec" onClick={() => alTerminar()}>Volver</button></div>
    </div>
  )
}

function CancelarCita({ cita, alTerminar }: { cita: CitaAgenda; alTerminar: (t?: string) => void }) {
  const [motivo, setMotivo] = useState('')
  const acc = useAccion()
  const MOTIVOS = ['La familia avisó que no puede', 'Mascota enferma', 'Reprogramada por teléfono']
  return (
    <div className="columna sub-caja">
      <strong>Cancelar la cita de {cita.mascota}</strong>
      <div className="filtros">{MOTIVOS.map((m) => <button key={m} type="button" className="filtro" aria-pressed={motivo === m} onClick={() => setMotivo(m)}>{m}</button>)}</div>
      <div className="campo"><label htmlFor={`motivo-${cita.id}`}>Motivo</label><input id={`motivo-${cita.id}`} className="entrada" value={motivo} onChange={(e) => setMotivo(e.target.value)} /></div>
      <Error texto={acc.error} />
      <div className="fila envolver"><button className="btn btn-chico" disabled={acc.ocupado || motivo.trim().length < 3} onClick={() => acc.correr(async () => { await Huella.cerrarCita(cita.id, 'cancelada', motivo); alTerminar(`Cita de ${cita.mascota} cancelada.`) })}>Cancelar la cita</button><button className="btn btn-chico btn-sec" onClick={() => alTerminar()}>Volver</button></div>
    </div>
  )
}

function CobrarAntes({ cita, precio, alTerminar }: { cita: CitaAgenda; precio: number | null; alTerminar: (t?: string) => void }) {
  const [monto, setMonto] = useState(precio ? String(precio) : '')
  const acc = useAccion()
  const n = Number(monto.replace(/[^0-9.]/g, ''))
  return (
    <div className="columna sub-caja">
      <strong>Cobrar antes de salir</strong>
      <div className="campo"><label htmlFor={`monto-${cita.id}`}>Monto</label><div className="fila"><span className="suave" style={{ fontWeight: 700 }}>Q</span><input id={`monto-${cita.id}`} className="entrada" inputMode="decimal" value={monto} onChange={(e) => setMonto(e.target.value)} /></div></div>
      <span className="suave chico">A la familia le llega el enlace de pago por WhatsApp. Al marcarla atendida ya no se cobra otra vez.</span>
      <Error texto={acc.error} />
      <div className="fila envolver"><button className="btn btn-chico" disabled={acc.ocupado || !n} onClick={() => acc.correr(async () => { await Huella.cobrarCita(cita.id, n); alTerminar(`Cobro de ${dinero(n)} enviado a la familia de ${cita.mascota}.`) })}>Cobrar {n ? dinero(n) : ''}</button><button className="btn btn-chico btn-sec" onClick={() => alTerminar()}>Volver</button></div>
    </div>
  )
}
