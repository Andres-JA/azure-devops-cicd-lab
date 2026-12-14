import React, { useCallback, useEffect, useRef, useState } from 'react';
import { createRoot } from 'react-dom/client';
import './styles.css';

const endpoint = 'https://examen-nfcorpu.onrender.com/health';
const refreshMs = 30_000;
const staleSeconds = 900;
const number = new Intl.NumberFormat('es', { maximumFractionDigits: 2 });
const date = new Intl.DateTimeFormat('es', { dateStyle: 'medium', timeStyle: 'medium' });
const states = {
  UP: ['Operativo', 'good'],
  SLOW: ['Respuesta lenta', 'slow'],
  HTTP_ERROR: ['Error HTTP', 'bad'],
  TIMEOUT: ['Tiempo agotado', 'bad'],
  UNREACHABLE: ['Sin conexión', 'bad'],
};

function statusFor(state) {
  return states[state] ?? ['Sin mediciones', 'neutral'];
}

function Badge({ state }) {
  const [label, tone] = statusFor(state);
  return <span className={`badge ${tone}`}><i />{label}</span>;
}

function formatLatency(value) {
  return value == null ? '—' : `${number.format(value)} ms`;
}

function Measurement({ title, children, detail }) {
  return (
    <article className="card measurement">
      <h2>{title}</h2>
      <div className="measurement-value">{children}</div>
      <p>{detail}</p>
    </article>
  );
}

function LatencyChart({ history }) {
  const checks = [...history].reverse();
  const measured = checks.filter(check => check.latency_ms != null);
  const max = Math.max(100, ...measured.map(check => check.latency_ms));

  return (
    <section className="card section" aria-labelledby="latency-title">
      <div className="section-title">
        <div>
          <h2 id="latency-title">Latencia reciente</h2>
          <p>Tiempo hasta recibir las cabeceras HTTP.</p>
        </div>
        {history.length > 0 && (
          <span className="section-meta">
            {history.length === 1 ? 'Última comprobación' : `Últimas ${history.length} comprobaciones`}
          </span>
        )}
      </div>
      {measured.length ? (
        <div className="chart-wrap">
          <div className="chart-labels" aria-hidden="true">
            <span>{formatLatency(max)}</span>
            <span>0 ms</span>
          </div>
          <div className="chart" aria-hidden="true">
            {checks.map(check => (
              <div className="chart-slot" key={check.id}>
                <span
                  className={`bar ${statusFor(check.state)[1]}`}
                  title={`${date.format(new Date(check.checked_at))} · ${formatLatency(check.latency_ms)}`}
                  style={{ height: check.latency_ms == null ? '0' : `max(3px, ${100 * check.latency_ms / max}%)` }}
                />
              </div>
            ))}
          </div>
        </div>
      ) : <p className="empty">Las comprobaciones con respuesta aparecerán aquí.</p>}
    </section>
  );
}

function History({ history }) {
  return (
    <section className="card section history" aria-labelledby="history-title">
      <div className="section-title">
        <div>
          <h2 id="history-title">Historial de comprobaciones</h2>
          <p>Las más recientes aparecen primero. Horas de tu dispositivo.</p>
        </div>
      </div>
      {history.length ? (
        <div className="table-wrap" role="region" aria-label="Historial de comprobaciones" tabIndex={0}>
          <table aria-labelledby="history-title">
            <thead>
              <tr><th scope="col">Fecha y hora</th><th scope="col">Estado</th><th scope="col">Código HTTP</th><th scope="col">Latencia</th></tr>
            </thead>
            <tbody>
              {history.map(check => (
                <tr key={check.id}>
                  <td><time dateTime={check.checked_at}>{date.format(new Date(check.checked_at))}</time></td>
                  <td><Badge state={check.state} /></td>
                  <td>{check.http_code ?? '—'}</td>
                  <td>{formatLatency(check.latency_ms)}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      ) : <p className="empty">Todavía no hay registros. Ejecuta el worker para guardar la primera medición.</p>}
    </section>
  );
}

function App() {
  const [data, setData] = useState(null);
  const [error, setError] = useState('');
  const [loading, setLoading] = useState(true);
  const [checkedAt, setCheckedAt] = useState(null);
  const request = useRef(null);

  const refresh = useCallback(async () => {
    if (request.current) return;
    const controller = new AbortController();
    request.current = controller;
    setLoading(true);
    const timeout = setTimeout(() => controller.abort('timeout'), 12000);
    try {
      const response = await fetch('/api/summary', { cache: 'no-store', signal: controller.signal });
      if (!response.ok) throw new Error(`HTTP ${response.status}`);
      const summary = await response.json();
      if (request.current !== controller) return;
      setData(summary);
      setCheckedAt(new Date());
      setError('');
    } catch {
      if (request.current === controller) setError('No se pudo consultar la API de CloudPulse.');
    } finally {
      clearTimeout(timeout);
      if (request.current === controller) {
        request.current = null;
        setLoading(false);
      }
    }
  }, []);

  useEffect(() => {
    refresh();
    const interval = setInterval(refresh, refreshMs);
    return () => {
      clearInterval(interval);
      const controller = request.current;
      request.current = null;
      controller?.abort();
    };
  }, [refresh]);

  const latest = data?.latest;
  const history = data?.history ?? [];
  const ageFromDatabase = Number(latest?.age_seconds ?? 0);
  const stale = latest && ageFromDatabase + (Date.now() - checkedAt.getTime()) / 1000 > staleSeconds;
  const samples = data?.samples_24h;
  const availability = data?.availability_pct;

  return (
    <>
      <header className="topbar">
        <div className="top-content">
          <div className="brand"><span className="brand-mark" aria-hidden="true">ϟ</span>CloudPulse</div>
          <span className="environment">Entorno local</span>
        </div>
      </header>
      <main>
        <div className="page-head">
          <div>
            <h1>Monitoreo de API en Azure</h1>
            <a className="endpoint" href={endpoint} target="_blank" rel="noreferrer">
              <span>GET</span> {endpoint.replace('https://', '')} <span aria-hidden="true">↗</span>
            </a>
          </div>
          <button type="button" onClick={refresh} disabled={loading}>
            <span aria-hidden="true">↻</span> {loading ? 'Actualizando…' : 'Actualizar datos'}
          </button>
        </div>
        {error && <p className="notice" role="alert">{error}{data && ' Se muestran los últimos datos recibidos.'}</p>}
        {stale && <p className="notice" role="status">La última medición tiene más de 15 minutos. Ejecuta el worker para obtener una nueva.</p>}
        <div className="measurements">
          <Measurement title="Estado observado" detail={latest ? date.format(new Date(latest.checked_at)) : 'Sin comprobaciones registradas'}>
            <Badge state={latest?.state} />
          </Measurement>
          <Measurement title="Latencia" detail="Última comprobación">
            {formatLatency(latest?.latency_ms)}
          </Measurement>
          <Measurement title="Código HTTP" detail="Última comprobación">
            {latest?.http_code ?? '—'}
          </Measurement>
          <Measurement title="Disponibilidad · 24 h" detail={samples == null ? 'Por muestras registradas' : `${samples} ${samples === 1 ? 'muestra' : 'muestras'} en 24 h`}>
            {availability == null ? '—' : `${number.format(availability)} %`}
          </Measurement>
        </div>
        <LatencyChart history={history} />
        <History history={history} />
        <p className="footer">{checkedAt ? `Datos actualizados a las ${checkedAt.toLocaleTimeString('es')}. ` : ''}El panel consulta los registros cada 30 segundos.</p>
      </main>
    </>
  );
}

createRoot(document.getElementById('root')).render(<App />);
