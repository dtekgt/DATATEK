// Placas para imprimir y grabar (/panel/placas): el QR de cada placa con su enlace público (<origen>/p/<código>), para
// mandárselo al grabador o imprimir stickers, el enlace para copiarlo en la etiqueta NFC (la placa es QR + NFC con el mismo
// enlace: machote, sección 11) y la lista en CSV. El QR se arma aquí como SVG (qrcode-generator, igual que Fuego): nada
// sale a un servicio externo y el CSP no abre nada.
import { useMemo, useState } from 'react'
import { Link } from 'react-router-dom'
import qrcode from 'qrcode-generator'
import { useSesion } from '@nucleo/acceso/Sesion'
import { Filtros, useAvisoDeshacer } from '@nucleo/controles'
import { useCarga } from '@nucleo/datos/useCarga'
import { Huella, type Placa } from '../datos'
import { Error } from '../comun'

export const enlacePlaca = (codigo: string) => `${window.location.origin}/p/${codigo}`

// Un cuadrito por módulo oscuro. Corrección M: aguanta una placa algo rayada.
function caminoQR(texto: string) {
  const q = qrcode(0, 'M')
  q.addData(texto)
  q.make()
  const n = q.getModuleCount()
  let d = ''
  for (let f = 0; f < n; f++) for (let c = 0; c < n; c++) if (q.isDark(f, c)) d += `M${c} ${f}h1v1h-1z`
  return { n, d }
}

function CodigoQR({ texto }: { texto: string }) {
  const { n, d } = useMemo(() => caminoQR(texto), [texto])
  return (
    <svg className="qr-svg" viewBox={`-4 -4 ${n + 8} ${n + 8}`} shapeRendering="crispEdges" role="img" aria-label={`Código QR: ${texto}`} data-enlace={texto}>
      <rect x="-4" y="-4" width={n + 8} height={n + 8} fill="#fff" />
      <path d={d} fill="#000" />
    </svg>
  )
}

type F = 'stock' | 'asignadas' | 'todas'
const EN: Record<F, (p: Placa) => boolean> = { stock: (p) => !p.mascota_id, asignadas: (p) => !!p.mascota_id, todas: () => true }

export function Placas() {
  const { negocio } = useSesion()
  const neg = negocio!.negocio_id
  const placas = useCarga(() => Huella.placas(neg), [neg])
  const [f, setF] = useState<F>('stock')
  const [fuera, setFuera] = useState<Set<string>>(new Set())
  const aviso = useAvisoDeshacer()
  const todas = (placas.datos || []).filter((p) => !p.baja)
  const lista = todas.filter(EN[f])
  const elegidas = lista.filter((p) => !fuera.has(p.id))
  const n = (x: F) => todas.filter(EN[x]).length
  const alternar = (id: string) => setFuera((s) => { const x = new Set(s); if (x.has(id)) x.delete(id); else x.add(id); return x })
  const copiar = async (p: Placa) => {
    try { await navigator.clipboard.writeText(enlacePlaca(p.codigo)); aviso.mostrar('Enlace copiado. Pegalo en la app que graba la etiqueta NFC.') }
    catch { aviso.mostrar(enlacePlaca(p.codigo)) }
  }
  const csv = () => {
    const filas = [['codigo', 'enlace', 'mascota', 'dueno'], ...elegidas.map((p) => [p.codigo, enlacePlaca(p.codigo), p.mascota || '', p.dueno || ''])]
    const texto = filas.map((r) => r.map((c) => `"${String(c).replace(/"/g, '""')}"`).join(',')).join('\r\n')
    const a = document.createElement('a')
    a.href = URL.createObjectURL(new Blob(['﻿' + texto], { type: 'text/csv;charset=utf-8' }))
    a.download = `placas-${new Date().toISOString().slice(0, 10)}.csv`
    a.click()
    setTimeout(() => URL.revokeObjectURL(a.href), 1000)
  }
  return (
    <>
      <div className="no-imprimir">
        <Link to="/panel/mas" className="chico">‹ Más</Link>
        <div className="titulo-pagina" style={{ marginTop: 8 }}>
          <div><h1>Placas QR</h1><span className="suave chico">El QR y la etiqueta NFC de cada placa llevan el mismo enlace a su perfil público.</span></div>
          <div className="fila envolver">
            <button className="btn btn-sec" disabled={!elegidas.length} onClick={csv}>Descargar lista (CSV)</button>
            <button className="btn" disabled={!elegidas.length} onClick={() => window.print()}>Imprimir {elegidas.length}</button>
          </div>
        </div>
        <section className="tarjeta" style={{ marginBottom: 16 }}>
          <Filtros valor={f} alCambiar={(v) => { setF(v); setFuera(new Set()) }} opciones={[{ valor: 'stock', texto: 'En stock', n: n('stock') }, { valor: 'asignadas', texto: 'Asignadas', n: n('asignadas') }, { valor: 'todas', texto: 'Todas', n: n('todas') }]} />
          <span className="suave chico">Para grabar el NFC: tocá «Copiar enlace» y pegalo en una app de etiquetas NFC (registro de enlace o URL). Quitá la marca de las que no querés imprimir.</span>
          <Error texto={placas.error} />
          {!placas.cargando && lista.length === 0 && <p className="vacio">{f === 'stock' ? 'No hay placas en stock. Crealas en «Más».' : 'No hay placas aquí.'}</p>}
        </section>
      </div>
      <div className="hoja-placas" aria-label="Hoja de placas">
        {lista.map((p) => (
          <article key={p.id} className={`placa-qr${fuera.has(p.id) ? ' fuera' : ''}`} aria-label={`Placa …${p.codigo.slice(-6)}`}>
            <label className="placa-qr-elegir no-imprimir"><input type="checkbox" checked={!fuera.has(p.id)} onChange={() => alternar(p.id)} aria-label={`Imprimir la placa …${p.codigo.slice(-6)}`} /></label>
            <span className="placa-qr-marca">{negocio?.nombre}</span>
            <CodigoQR texto={enlacePlaca(p.codigo)} />
            <span className="placa-qr-codigo">…{p.codigo.slice(-6)}{p.mascota ? ` · ${p.mascota}` : ''}</span>
            <button type="button" className="btn-texto chico no-imprimir" onClick={() => copiar(p)}>Copiar enlace</button>
          </article>
        ))}
      </div>
      {aviso.nodo}
    </>
  )
}
