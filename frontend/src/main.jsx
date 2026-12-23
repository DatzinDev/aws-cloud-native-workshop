import React, { useEffect, useState } from 'react'
import { createRoot } from 'react-dom/client'
import { finishSignIn, signIn, signOut } from './cognito.js'
import './styles.css'

const statusNames = { open: 'Abierto', in_progress: 'En progreso', resolved: 'Resuelto' }
const priorities = { low: 'Baja', normal: 'Normal', high: 'Alta' }

async function request(path, token, options = {}) {
  const headers = { ...options.headers }
  if (token) headers.Authorization = 'Bearer ' + token
  if (options.body && !(options.body instanceof FormData)) headers['Content-Type'] = 'application/json'
  const response = await fetch('/api' + path, { ...options, headers })
  if (!response.ok) {
    const error = await response.json().catch(() => ({}))
    throw new Error(typeof error.detail === 'string' ? error.detail : 'No se pudo completar la operación')
  }
  return response
}

function App() {
  const [session, setSession] = useState(null)
  const [tickets, setTickets] = useState([])
  const [selected, setSelected] = useState(null)
  const [error, setError] = useState('')
  const [creating, setCreating] = useState(false)
  const [cognito, setCognito] = useState(undefined) // undefined: loading, null: local login
  const token = session?.token

  const reload = async () => setTickets(await (await request('/tickets', token)).json())
  const openTicket = async id => {
    setSelected(await (await request('/tickets/' + id, token)).json())
    setCreating(false)
  }
  const perform = async fn => {
    setError('')
    try { await fn() } catch (err) { setError(err.message) }
  }

  useEffect(() => {
    perform(async () => {
      const config = (await (await request('/config')).json()).cognito
      setCognito(config)
      const accessToken = config && await finishSignIn(config)
      if (accessToken) setSession({ token: accessToken, user: await (await request('/me', accessToken)).json() })
    })
  }, [])

  useEffect(() => {
    if (token) perform(reload)
  }, [token])

  function logout() {
    setSession(null); setSelected(null); setTickets([]); setCreating(false); setError('')
    if (cognito) signOut(cognito)
  }

  async function login(e) {
    e.preventDefault()
    const data = Object.fromEntries(new FormData(e.currentTarget))
    await perform(async () => setSession(await (await request('/login', null, { method: 'POST', body: JSON.stringify(data) })).json()))
  }

  async function create(e) {
    e.preventDefault()
    const data = Object.fromEntries(new FormData(e.currentTarget))
    await perform(async () => {
      const item = await (await request('/tickets', token, { method: 'POST', body: JSON.stringify(data) })).json()
      await reload()
      await openTicket(item.id)
    })
  }

  async function update(e) {
    e.preventDefault()
    const data = Object.fromEntries(new FormData(e.currentTarget))
    await perform(async () => {
      await request('/tickets/' + selected.id, token, { method: 'PATCH', body: JSON.stringify(data) })
      await reload()
      await openTicket(selected.id)
    })
  }

  async function comment(e) {
    e.preventDefault()
    const form = e.currentTarget
    const data = Object.fromEntries(new FormData(form))
    await perform(async () => {
      await request('/tickets/' + selected.id + '/comments', token, { method: 'POST', body: JSON.stringify(data) })
      form.reset()
      await openTicket(selected.id)
    })
  }

  async function upload(e) {
    e.preventDefault()
    const form = e.currentTarget
    await perform(async () => {
      await request('/tickets/' + selected.id + '/attachments', token, { method: 'POST', body: new FormData(form) })
      form.reset()
      await openTicket(selected.id)
    })
  }

  async function download(file) {
    await perform(async () => {
      const response = await request('/tickets/' + selected.id + '/attachments/' + file.id, token)
      const link = document.createElement('a')
      // With S3 the API answers with a short-lived signed URL instead of the file.
      if (response.headers.get('Content-Type') === 'application/json') {
        link.href = (await response.json()).url
        link.click()
        return
      }
      const url = URL.createObjectURL(await response.blob())
      link.href = url
      link.download = file.filename
      link.click()
      setTimeout(() => URL.revokeObjectURL(url), 1000)
    })
  }

  if (!session) return <div className="login">
    <div className="login-card"><p className="brand">datzin.</p><h1>IT Tickets</h1><p className="muted">Soporte técnico</p>
      {cognito === undefined ? <p className={error ? 'error' : 'muted'} role="status">{error || 'Cargando…'}</p> : cognito ? <>
        {error && <p role="alert" className="error">{error}</p>}<button onClick={() => perform(() => signIn(cognito))}>Iniciar sesión con Cognito</button>
      </> : <form onSubmit={login}>
        <label>Correo<input type="email" name="email" required autoComplete="username" /></label>
        <label>Contraseña<input name="password" type="password" required autoComplete="current-password" /></label>
        {error && <p role="alert" className="error">{error}</p>}<button>Iniciar sesión</button>
      </form>}
    </div>
  </div>

  return <>
    <header><div className="brand">datzin. <span>IT Tickets</span></div><div className="account"><span>{session.user.email} · {session.user.role}</span><button className="secondary" onClick={logout}>Salir</button></div></header>
    <main>
      <div className="heading"><div><h1>{session.user.role === 'IT' ? 'Todos los tickets' : 'Mis tickets'}</h1><p className="muted">{tickets.length} solicitudes</p></div>{session.user.role === 'User' && <button onClick={() => { setSelected(null); setCreating(true); setError('') }}>+ Nuevo ticket</button>}</div>
      {error && <p role="alert" className="error">{error}</p>}
      <div className="layout">
        <section className="tickets" aria-label="Tickets">
          {tickets.length === 0 ? <p className="empty">No hay tickets todavía.</p> : tickets.map(t => <button key={t.id} className={'ticket ' + (selected?.id === t.id ? 'active' : '')} onClick={() => perform(() => openTicket(t.id))}><span className={'pill ' + t.status}>{statusNames[t.status]}</span><strong>#{t.id} {t.subject}</strong><small>Prioridad: {priorities[t.priority]}</small></button>)}
        </section>
        <section className="panel">
          {creating ? <><h2>Nuevo ticket</h2><form onSubmit={create}><label>Asunto<input name="subject" maxLength="120" required /></label><label>Descripción<textarea name="description" rows="5" maxLength="4000" required /></label><button>Crear ticket</button></form></>
            : selected ? <><div className="heading"><h2>#{selected.id} {selected.subject}</h2><span className={'pill ' + selected.status}>{statusNames[selected.status]}</span></div><p className="description">{selected.description}</p><p className="muted">Vence: {new Date(selected.due_at).toLocaleString('es-MX')}</p>
              {session.user.role === 'IT' && <form className="inline" onSubmit={update} key={selected.id + selected.status + selected.priority}><label>Estado<select name="status" defaultValue={selected.status}>{Object.entries(statusNames).map(([value, label]) => <option value={value} key={value}>{label}</option>)}</select></label><label>Prioridad<select name="priority" defaultValue={selected.priority}>{Object.entries(priorities).map(([value, label]) => <option value={value} key={value}>{label}</option>)}</select></label><button>Guardar</button></form>}
              <h3>Adjuntos</h3>{selected.attachments.length === 0 && <p className="muted">Sin archivos.</p>}{selected.attachments.map(f => <button key={f.id} className="attachment" onClick={() => download(f)}>↓ {f.filename}</button>)}
              <form className="inline" onSubmit={upload}><input aria-label="Archivo adjunto" type="file" name="file" required /><button>Adjuntar</button></form>
              <h3>Comentarios</h3>{selected.comments.length === 0 && <p className="muted">Sin comentarios.</p>}{selected.comments.map(c => <div className="comment" key={c.id}><strong>{c.author}</strong><p>{c.body}</p></div>)}
              <form onSubmit={comment}><label>Respuesta<textarea name="body" rows="3" maxLength="2000" required /></label><button>Enviar</button></form></>
              : <div className="empty"><h2>Selecciona un ticket</h2><p>{session.user.role === 'User' ? 'Consulta el detalle o crea una solicitud.' : 'Consulta el detalle para responder o resolver la solicitud.'}</p></div>}
        </section>
      </div>
    </main>
  </>
}

createRoot(document.getElementById('root')).render(<App />)
