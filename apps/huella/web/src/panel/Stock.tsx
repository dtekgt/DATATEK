// Stock (/panel/stock): vacunas, medicamentos y alimento con su existencia y su mínimo (210). Lo que llega es «Entrada»,
// lo que sale (venta, vencido, roto) es «Salida» con motivo, y «Contar» deja la existencia en lo que se contó. Una vacuna
// ligada a su nombre del plan se descuenta sola al aplicar la dosis del día, y vuelve si la dosis se corrige.
import { useState } from 'react'
import { Link } from 'react-router-dom'
import { useSesion } from '@nucleo/acceso/Sesion'
import { BotonesSel, Contador, Filtros, useAvisoDeshacer } from '@nucleo/controles'
import { useAccion, useCarga } from '@nucleo/datos/useCarga'
import { Huella, type Producto, type TipoProducto } from '../datos'
import { Error, dia } from '../comun'

const TIPO: Record<TipoProducto, string> = { vacuna: 'Vacuna o desparasitante', medicamento: 'Medicamento', alimento: 'Alimento', otro: 'Otro' }
const UNIDADES = ['dosis', 'unidades', 'frascos', 'bolsas', 'cajas']
const MOV: Record<string, string> = { entrada: 'Entrada', salida: 'Salida', ajuste: 'Conteo', dosis: 'Dosis aplicada', dosis_corregida: 'Dosis corregida' }
const cant = (n: number) => Number(n).toLocaleString('es-GT', { maximumFractionDigits: 2 })

type F = 'todos' | 'bajos' | TipoProducto
export function Stock() {
  const { negocio, puede } = useSesion()
  const neg = negocio!.negocio_id
  const stock = useCarga(() => Huella.stock(neg), [neg])
  const [f, setF] = useState<F>('todos')
  const [alta, setAlta] = useState(false)
  const aviso = useAvisoDeshacer()
  const todos = stock.datos || []
  const EN = (x: F) => (p: Producto) => (x === 'todos' ? true : x === 'bajos' ? p.bajo : p.tipo === x)
  const lista = todos.filter(EN(f))
  const n = (x: F) => todos.filter(EN(x)).length
  const listo = (t: string) => { aviso.mostrar(t); stock.recargar() }
  return (
    <>
      <Link to="/panel/mas" className="chico">‹ Más</Link>
      <div className="titulo-pagina" style={{ marginTop: 8 }}>
        <div><h1>Stock</h1><span className="suave chico">Lo que se acaba sale primero. Las vacunas ligadas al plan se descuentan solas al aplicarlas.</span></div>
        {puede('configurar_negocio') && <button className="btn" onClick={() => setAlta((v) => !v)}>{alta ? 'Cerrar' : '+ Producto'}</button>}
      </div>
      {alta && <EditarProducto alTerminar={(t) => { setAlta(false); if (t) listo(t) }} />}
      <section className="tarjeta">
        <Filtros valor={f} alCambiar={setF} opciones={[{ valor: 'todos', texto: 'Todos', n: n('todos') }, { valor: 'bajos', texto: 'Por acabarse', n: n('bajos') },
          { valor: 'vacuna', texto: 'Vacunas', n: n('vacuna') }, { valor: 'medicamento', texto: 'Medicamentos', n: n('medicamento') }, { valor: 'alimento', texto: 'Alimento', n: n('alimento') }]} />
        <Error texto={stock.error} />
        {stock.cargando && !stock.datos ? <p className="cargando">Cargando…</p> : lista.length === 0 ? (
          <p className="vacio">{todos.length ? 'Nada aquí.' : puede('configurar_negocio') ? 'Todavía no hay productos. Agregá el primero (la antirrábica, por ejemplo).' : 'Todavía no hay productos.'}</p>
        ) : <div className="lista-filas">{lista.map((p) => <FilaProducto key={p.id} p={p} alCambiar={listo} />)}</div>}
      </section>
      {aviso.nodo}
    </>
  )
}

function FilaProducto({ p, alCambiar }: { p: Producto; alCambiar: (t: string) => void }) {
  const { puede } = useSesion()
  const [modo, setModo] = useState<'nada' | 'entrada' | 'salida' | 'ajuste' | 'cambiar' | 'historia'>('nada')
  const mover = puede('registrar_dosis') || puede('configurar_negocio')
  return (
    <div style={{ padding: '10px 0' }}>
      <div className="fila-entre envolver" style={{ gap: 12 }}>
        <div style={{ minWidth: 0, flex: '1 1 200px' }}>
          <div className="titulo" style={{ fontWeight: 600 }}>{p.nombre}</div>
          <div className="sub suave chico">{TIPO[p.tipo]} · mínimo {cant(p.minimo)} {p.unidad}{p.vacuna ? ` · se descuenta al aplicar ${p.vacuna}` : ''}{p.ultimo_movimiento ? ` · último movimiento el ${dia(p.ultimo_movimiento)}` : ''}</div>
        </div>
        <div className="columna" style={{ alignItems: 'flex-end', gap: 2 }}>
          <span className={`existencia num${p.bajo ? ' baja' : ''}`}>{cant(p.cantidad)} <span className="chico" style={{ fontWeight: 500 }}>{p.unidad}</span></span>
          {p.bajo && <span className="chico" style={{ color: 'var(--mal-texto)', fontWeight: 600 }}>Por acabarse</span>}
        </div>
      </div>
      {modo === 'nada' && (
        <div className="fila envolver" style={{ marginTop: 6 }}>
          {mover && <button className="btn btn-chico" onClick={() => setModo('entrada')}>Entrada</button>}
          {mover && <button className="btn btn-chico btn-sec" disabled={p.cantidad <= 0} onClick={() => setModo('salida')}>Salida</button>}
          {mover && <button className="btn btn-chico btn-sec" onClick={() => setModo('ajuste')}>Contar</button>}
          <button className="btn-texto chico" onClick={() => setModo('historia')}>Movimientos</button>
          {puede('configurar_negocio') && <button className="btn-texto chico" onClick={() => setModo('cambiar')} aria-label={`Cambiar ${p.nombre}`}>Cambiar</button>}
        </div>
      )}
      {(modo === 'entrada' || modo === 'salida' || modo === 'ajuste') && <Mover p={p} tipo={modo} alTerminar={(t) => { setModo('nada'); if (t) alCambiar(t) }} />}
      {modo === 'cambiar' && <EditarProducto p={p} alTerminar={(t) => { setModo('nada'); if (t) alCambiar(t) }} />}
      {modo === 'historia' && <Historia p={p} alCerrar={() => setModo('nada')} />}
    </div>
  )
}

const MOTIVOS: Record<'salida' | 'ajuste', string[]> = { salida: ['Venta en mostrador', 'Uso en consulta', 'Se venció', 'Se rompió'], ajuste: ['Conteo de fin de mes', 'Conteo al recibir'] }

function Mover({ p, tipo, alTerminar }: { p: Producto; tipo: 'entrada' | 'salida' | 'ajuste'; alTerminar: (t?: string) => void }) {
  const [n, setN] = useState(tipo === 'ajuste' ? Number(p.cantidad) : 1)
  const [motivo, setMotivo] = useState('')
  const acc = useAccion()
  const pideMotivo = tipo !== 'entrada'
  const valido = (tipo === 'ajuste' ? n >= 0 : n > 0) && (tipo !== 'salida' || n <= Number(p.cantidad)) && (!pideMotivo || motivo.trim().length >= 3)
  const guardar = () => acc.correr(async () => {
    const queda = await Huella.moverStock(p.id, tipo, n, motivo.trim() || null)
    alTerminar(`${p.nombre}: quedan ${cant(queda)} ${p.unidad}.`)
  })
  return (
    <div className="columna sub-caja">
      <strong>{tipo === 'entrada' ? `Llegó ${p.nombre}` : tipo === 'salida' ? `Sale ${p.nombre}` : `Contaste ${p.nombre}`}</strong>
      <Contador rotulo={tipo === 'ajuste' ? 'Hay en existencia' : tipo === 'entrada' ? 'Cuántas llegaron' : 'Cuántas salen'} valor={n} min={tipo === 'ajuste' ? 0 : 1} max={tipo === 'salida' ? Math.max(1, Number(p.cantidad)) : 100000} unidad={p.unidad} alCambiar={setN}
        sub={`Ahora: ${cant(p.cantidad)} ${p.unidad}`} />
      {pideMotivo && <>
        <div className="filtros">{MOTIVOS[tipo].map((m) => <button key={m} type="button" className="filtro" aria-pressed={motivo === m} onClick={() => setMotivo(m)}>{m}</button>)}</div>
        <div className="campo"><label htmlFor={`motivo-${p.id}`}>Motivo</label><input id={`motivo-${p.id}`} className="entrada" maxLength={200} value={motivo} onChange={(e) => setMotivo(e.target.value)} /></div>
      </>}
      <Error texto={acc.error} />
      <div className="fila envolver"><button className="btn btn-chico" disabled={!valido || acc.ocupado} onClick={guardar}>Guardar</button><button className="btn btn-chico btn-sec" onClick={() => alTerminar()}>Cancelar</button></div>
    </div>
  )
}

function Historia({ p, alCerrar }: { p: Producto; alCerrar: () => void }) {
  const movs = useCarga(() => Huella.movimientosStock(p.id), [p.id])
  return (
    <div className="columna sub-caja">
      <div className="fila-entre"><strong>Movimientos de {p.nombre}</strong><button className="btn-texto chico" onClick={alCerrar}>Cerrar</button></div>
      <Error texto={movs.error} />
      {(movs.datos || []).length === 0 ? <span className="suave chico">{movs.cargando ? 'Cargando…' : 'Todavía no hay movimientos.'}</span> : (
        <div className="lista-filas">
          {(movs.datos || []).map((m, i) => (
            <div key={i} className="fila-dato envolver">
              <div style={{ minWidth: 0 }}><div className="titulo">{MOV[m.tipo] || m.tipo} <span className="num">{Number(m.cantidad) > 0 ? '+' : ''}{cant(m.cantidad)}</span></div>
                <div className="sub">{dia(m.en)}{m.quien ? ` · ${m.quien}` : ''}{m.motivo ? ` · ${m.motivo}` : ''}</div></div>
              <span className="chico suave">quedan {cant(m.queda)}</span>
            </div>
          ))}
        </div>
      )}
    </div>
  )
}

function EditarProducto({ p, alTerminar }: { p?: Producto; alTerminar: (t?: string) => void }) {
  const { negocio } = useSesion()
  const neg = negocio!.negocio_id
  const [nombre, setNombre] = useState(p?.nombre || '')
  const [tipo, setTipo] = useState<TipoProducto>(p?.tipo || 'vacuna')
  const [unidad, setUnidad] = useState(p?.unidad || 'dosis')
  const [minimo, setMinimo] = useState(Number(p?.minimo ?? 5))
  const [vacuna, setVacuna] = useState<string>(p?.vacuna || '')
  const planes = useCarga(async () => (tipo === 'vacuna' ? [...(await Huella.plan(neg, 'perro')), ...(await Huella.plan(neg, 'gato'))] : []), [neg, tipo])
  const nombresPlan = [...new Set((planes.datos || []).map((v) => v.nombre))]
  const acc = useAccion()
  const guardar = (activo: boolean) => acc.correr(async () => {
    await Huella.guardarProducto(neg, p?.id ?? null, { nombre: nombre.trim(), tipo, unidad, minimo, vacuna: tipo === 'vacuna' && vacuna ? vacuna : null, activo })
    alTerminar(activo ? `${nombre.trim()} guardado.` : `${nombre.trim()} ya no sale en el stock.`)
  })
  return (
    <section className={p ? 'columna sub-caja' : 'tarjeta'} style={p ? undefined : { marginBottom: 16 }}>
      <h2 style={p ? { fontSize: 15 } : undefined}>{p ? `Cambiar ${p.nombre}` : 'Nuevo producto'}</h2>
      <div className="grilla-campos">
        <div className="campo"><label htmlFor={`nombre-prod-${p?.id || 'nuevo'}`}>Nombre</label><input id={`nombre-prod-${p?.id || 'nuevo'}`} className="entrada" maxLength={80} value={nombre} onChange={(e) => setNombre(e.target.value)} placeholder="Antirrábica Nobivac" /></div>
        <BotonesSel rotulo="Tipo" valor={tipo} alCambiar={(t) => { setTipo(t); if (t !== 'vacuna') setVacuna('') }} opciones={(Object.keys(TIPO) as TipoProducto[]).map((t) => ({ valor: t, texto: TIPO[t] }))} />
        <BotonesSel rotulo="Se cuenta en" valor={unidad} alCambiar={setUnidad} opciones={UNIDADES.map((u) => ({ valor: u, texto: u }))} />
        <Contador rotulo="Avisar cuando queden" valor={minimo} min={0} max={10000} unidad={unidad} alCambiar={setMinimo} sub="Con esa cantidad o menos sale como «por acabarse»" />
      </div>
      {tipo === 'vacuna' && nombresPlan.length > 0 && (
        <BotonesSel rotulo="Se descuenta al aplicar" valor={vacuna || 'ninguna'} alCambiar={(v) => setVacuna(v === 'ninguna' ? '' : v)}
          opciones={[{ valor: 'ninguna', texto: 'No descontar' }, ...nombresPlan.map((x) => ({ valor: x, texto: x }))]}
          ayuda="Al registrar esa vacuna con fecha de hoy se descuenta una; si la dosis se corrige, vuelve." />
      )}
      <Error texto={acc.error || planes.error} />
      <div className="fila envolver">
        <button className="btn btn-chico" disabled={acc.ocupado || nombre.trim().length < 2} onClick={() => guardar(true)}>Guardar</button>
        {p && <button className="btn btn-chico btn-sec" disabled={acc.ocupado} onClick={() => guardar(false)}>Ya no lo manejamos</button>}
        <button className="btn btn-chico btn-sec" onClick={() => alTerminar()}>Cancelar</button>
      </div>
    </section>
  )
}
