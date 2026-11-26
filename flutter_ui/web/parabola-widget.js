// PARABOLA Standalone Embeddable Web Component (<parabola-widget>)
// Zero dependencies. Renders `parabola-widget-v1` JSON snapshots or timelines in Shadow DOM.

class ParabolaWidgetElement extends HTMLElement {
  static get observedAttributes() {
    return ['src', 'preset', 'size', 'theme'];
  }

  constructor() {
    super();
    this.attachShadow({ mode: 'open' });
    this._snapshot = null;
  }

  connectedCallback() {
    this._loadAndRender();
  }

  attributeChangedCallback() {
    this._loadAndRender();
  }

  async _loadAndRender() {
    const src = this.getAttribute('src');
    const preset = this.getAttribute('preset') || 'daily_panchanga';
    const size = (this.getAttribute('size') || 'medium').toLowerCase();
    let snap = {
      title: 'PARABOLA Observatory',
      subtitle: 'Offline Astronomical & Vedic Telemetry',
      headline: preset === 'daily_panchanga'
        ? 'Daily Panchanga Ready'
        : 'Cosmic Sky Telemetry',
      secondaryLine: 'Export widget_timeline.json from PARABOLA Widget Studio',
      statusBadge: 'Offline',
      tradition: preset.includes('panchanga') || preset.includes('kaal') ? 'vedic' : 'hybrid',
      rows: [],
      deepLinkUri: `parabola://v1/widget/${encodeURIComponent(preset)}`,
    };

    if (src) {
      try {
        const res = await fetch(src, { cache: 'no-store' });
        if (res.ok) {
          const data = await res.json();
          if (Array.isArray(data.widgets) && data.widgets.length > 0) {
            const matched = data.widgets.find((w) => w.widgetId === preset) || data.widgets[0];
            if (Array.isArray(matched.entries) && matched.entries.length > 0) {
              snap = matched.entries[0];
            }
          } else if (Array.isArray(data.entries) && data.entries.length > 0) {
            snap = data.entries[0];
          } else if (data.schemaVersion === 'parabola-widget-v1') {
            snap = data;
          }
        }
      } catch (_) {
        // Retain fallback display cleanly when offline without src bundle
      }
    }
    this._snapshot = snap;
    this._render(snap, size);
  }

  _render(snap, size) {
    const accent = snap.accentHex || (snap.tradition === 'vedic' ? '#F3C66C' : '#0A84FF');
    const bg = snap.surfaceHex || '#171C2A';
    const text = snap.textHex || '#F5F2E8';
    const muted = snap.mutedHex || '#9CA6BA';
    const rows = Array.isArray(snap.rows)
      ? snap.rows.slice(0, size === 'small' ? 2 : size === 'large' ? 6 : 3)
      : [];

    const rowHtml = rows
      .map(
        (r) => `
        <div class="row">
          <span class="rlbl">${this._esc(r.glyph || '★')} ${this._esc(r.label || '')}</span>
          <span class="rval">${this._esc(r.value || '')}</span>
        </div>`
      )
      .join('');

    this.shadowRoot.innerHTML = `
      <style>
        :host { display: block; font-family: system-ui, -apple-system, Segoe UI, sans-serif; max-width: ${size === 'small' ? '260px' : '460px'}; }
        .card { background: ${this._esc(bg)}; color: ${this._esc(text)}; border: 1px solid ${this._esc(accent)}55; border-radius: 16px; padding: 14px 16px; box-sizing: border-box; }
        .hdr { display: flex; justify-content: space-between; align-items: center; gap: 8px; font-size: 11px; font-weight: 700; color: ${this._esc(accent)}; text-transform: uppercase; letter-spacing: .04em; }
        .badge { background: ${this._esc(accent)}24; padding: 2px 8px; border-radius: 999px; font-size: 10px; }
        .sub { color: ${this._esc(muted)}; font-size: 11px; margin-top: 2px; }
        .head { font-size: 16px; font-weight: 700; margin-top: 8px; }
        .sec { color: ${this._esc(accent)}; font-size: 12.5px; margin-top: 3px; }
        .rows { display: grid; gap: 6px; margin-top: 10px; }
        .row { display: flex; justify-content: space-between; gap: 8px; font-size: 12px; padding-top: 4px; border-top: 1px solid #ffffff12; }
        .rlbl { color: ${this._esc(muted)}; }
        .rval { font-weight: 600; text-align: right; }
        .foot { margin-top: 10px; font-size: 10px; color: ${this._esc(muted)}; display: flex; justify-content: space-between; }
        a { color: ${this._esc(accent)}; text-decoration: none; font-weight: 600; }
      </style>
      <div class="card">
        <div class="hdr">
          <span>${this._esc(snap.title || 'PARABOLA')}</span>
          <span class="badge">${this._esc(snap.statusBadge || 'Live')}</span>
        </div>
        <div class="sub">${this._esc(snap.subtitle || '')}</div>
        <div class="head">${this._esc(snap.headline || '')}</div>
        <div class="sec">${this._esc(snap.secondaryLine || '')}</div>
        <div class="rows">${rowHtml}</div>
        <div class="foot">
          <span>PARABOLA FOSS</span>
          <a href="${this._esc(snap.deepLinkUri || 'parabola://v1/widget')}">Open in App</a>
        </div>
      </div>
    `;
  }

  _esc(v) {
    return String(v ?? '')
      .replace(/&/g, '&amp;')
      .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;');
  }
}

if (!customElements.get('parabola-widget')) {
  customElements.define('parabola-widget', ParabolaWidgetElement);
}
export { ParabolaWidgetElement };
