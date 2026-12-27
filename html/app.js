// The job panel, and the police tablet: charges, records and staff.
const panel = document.getElementById('panel')
const tablet = document.getElementById('tablet')
const S = { labels: {}, tab: 'charge', data: null, person: null, info: null, picked: new Set(), people: null, car: undefined, record: null, wanted: null, wantedFor: new Set(), staff: null, busy: false }

function h(tag, props, ...kids) {
  const el = document.createElement(tag)
  for (const [k, v] of Object.entries(props || {})) {
    if (v === undefined || v === null || v === false) continue
    if (k === 'class') el.className = v
    else if (k.startsWith('on')) el.addEventListener(k.slice(2), v)
    else if (k.includes('-')) el.setAttribute(k, v)
    else el[k] = v
  }
  for (const kid of kids.flat(Infinity)) if (kid !== null && kid !== undefined && kid !== false) el.append(kid)
  return el
}

const NS = 'http://www.w3.org/2000/svg'
const PATHS = { shield: 'M12 3l8 3v6c0 5-3.5 8-8 9-4.5-1-8-4-8-9V6z', close: 'M6 6l12 12M18 6L6 18', check: 'M4 12l6 6L20 6' }
function icon(name) {
  const svg = document.createElementNS(NS, 'svg')
  svg.setAttribute('viewBox', '0 0 24 24')
  svg.setAttribute('aria-hidden', 'true')
  const path = document.createElementNS(NS, 'path')
  path.setAttribute('d', PATHS[name])
  svg.append(path)
  return svg
}

const list = (x) => (Array.isArray(x) ? x : []) // an empty Lua table can arrive as an object
const money = (n) => '$' + Number(n || 0).toLocaleString('en-US')
const t = (key, ...args) => args.reduce((text, a) => text.replace('%s', () => a), S.labels[key] ?? key)
const row = (label, value) => h('div', { class: 'mrow' }, h('span', {}, label), h('b', {}, value))
const chargeName = (id) => t('charge_' + id)

/* job panel */
function drawPanel(d) {
  const parts = [h('h1', {}, d.title), h('div', { class: 'status' }, d.status), ...list(d.rows).map(([a, b]) => row(a, b))]
  if (d.hint) parts.push(h('div', { class: 'hint' }, d.hint))
  if (list(d.foot).length) parts.push(h('div', { class: 'foot' }, ...d.foot.map(([a, b]) => row(a, b))))
  panel.className = ['right', 'left', 'top-left', 'top'].includes(d.position) ? d.position : 'right'
  panel.replaceChildren(...parts)
}

/* tablet */
async function post(name, data = {}) {
  try {
    const res = await fetch(`https://${GetParentResourceName()}/${name}`, { method: 'POST', body: JSON.stringify(data) })
    return (await res.json()) || { ok: false, err: 'err_generic' }
  } catch {
    return { ok: false, err: 'err_generic' }
  }
}

function toast(key, good) {
  tablet.querySelector('.toast')?.remove()
  const el = h('div', { class: good ? 'toast good' : 'toast', role: 'alert' }, t(key))
  tablet.append(el)
  setTimeout(() => el.remove(), 3500)
}

// One request at a time. Returns the answer, or null after showing what went wrong.
async function ask(name, data) {
  if (S.busy) return null
  S.busy = true
  draw()
  const res = await post(name, data)
  S.busy = false
  if (!res.ok) { draw(); toast(res.err || 'err_generic'); return null }
  return res
}

const typing = { onfocus: () => post('typing', { on: true }), onblur: () => post('typing', { on: false }) }
const button = (cls, text, onclick, disabled) => h('button', { class: ('btn ' + cls).trim(), onclick, disabled: disabled || S.busy }, text)
const date = (s) => new Date(s * 1000).toLocaleString([], { dateStyle: 'medium', timeStyle: 'short' })

function records(rows) {
  if (!list(rows).length) return h('p', { class: 'empty' }, t('tab_no_records'))
  return rows.map((r) => h('div', { class: 'rec' },
    h('div', { class: 'top' }, h('span', {}, date(r.created)), h('span', {}, r.officer)),
    h('div', {}, list(r.charges).map(chargeName).join(', ')),
    h('div', { class: 'bottom' }, t('tab_paid', money(r.paid), money(r.fine)), r.minutes > 0 ? ' · ' + t('tab_minutes', r.minutes) : '')))
}

async function choosePerson(id) {
  const res = await ask('person', { id })
  if (!res) return
  Object.assign(S, { person: id, info: res, picked: new Set() })
  draw()
}

async function charge(jail) {
  const res = await ask('charge', { id: S.person, charges: [...S.picked], jail })
  if (!res) return
  Object.assign(S, { person: null, info: null, picked: new Set() })
  const data = await ask('tablet')
  if (data) S.data = data
  draw()
  toast('tab_done', true)
}

function chargePage() {
  const near = list(S.data.near)
  const person = near.find((p) => p.id === S.person)
  const side = [h('h3', {}, t('tab_near')), ...near.map((p) => h('button', { class: p.id === S.person ? 'item on' : 'item', onclick: () => choosePerson(p.id) },
    h('span', {}, p.name), p.wanted ? h('span', { class: 'chip cuffed' }, '! ' + t('tab_is_wanted')) : null, p.cuffed ? h('span', { class: 'chip cuffed' }, t('tab_cuffed')) : null))]
  if (!near.length) side.push(h('p', { class: 'empty' }, t('tab_nobody')))
  side.push(button('', t('tab_refresh'), async () => { const d = await ask('tablet'); if (d) { S.data = d; if (!list(d.near).some((p) => p.id === S.person)) S.person = null } draw() }))
  if (!person || !S.info) return [side, [h('p', { class: 'empty' }, t('tab_choose'))]]

  const picked = list(S.data.charges).filter((c) => S.picked.has(c.id))
  const fine = picked.reduce((n, c) => n + c.fine, 0)
  const minutes = Math.min(S.data.maxMinutes, picked.reduce((n, c) => n + c.minutes, 0))
  const why = minutes < 1 ? 'err_no_time' : !person.cuffed ? 'err_not_cuffed' : !S.data.booking ? 'err_booking' : null
  return [side, [
    h('h3', {}, t('tab_charges', S.info.name)),
    h('div', { class: 'charges' }, S.data.charges.map((c) => h('button', { class: 'charge', 'aria-pressed': String(S.picked.has(c.id)), onclick: () => {
      S.picked.has(c.id) ? S.picked.delete(c.id) : S.picked.add(c.id)
      draw()
    } }, h('span', { class: 'box', style: 'flex:none' }, icon('check')), h('span', {}, chargeName(c.id)), h('small', {}, money(c.fine) + (c.minutes ? ` · ${t('tab_min', c.minutes)}` : ''))))),
    h('h3', {}, t('tab_record')), records(S.info.records),
    h('div', { class: 'sum' }, h('div', { class: 'total' }, `${money(fine)} · ${t('tab_min', minutes)}`, picked.length && why ? h('small', {}, t(why)) : null),
      button('go', t('tab_fine'), () => charge(false), !picked.length), button('stop', t('tab_jail'), () => charge(true), !picked.length || why !== null)),
  ]]
}

function searchBox(label, key, maxLength, run) {
  const input = h('input', { type: 'text', maxLength, placeholder: label, 'aria-label': label, value: S[key] || '', oninput: () => { S[key] = input.value }, ...typing,
    onkeydown: (e) => { if (e.key === 'Enter') run(input.value) } })
  return h('div', { class: 'search' }, input, button('', t('tab_search'), () => run(input.value)))
}

function recordsPage() {
  const side = [h('h3', {}, t('tab_person')),
    searchBox(t('tab_name'), 'nameText', 60, async (text) => { const r = await ask('search', { text }); if (r) { Object.assign(S, { people: list(r.people), record: null }); draw() } })]
  if (S.people) side.push(...(S.people.length ? S.people.map((p) => h('button', { class: S.record?.cid === p.citizenid ? 'item on' : 'item', onclick: async () => {
    const r = await ask('record', { cid: p.citizenid })
    if (r) { S.record = { cid: p.citizenid, name: p.name, records: r.records }; draw() }
  } }, h('span', {}, p.name), h('small', {}, String(p.entries)))) : [h('p', { class: 'empty' }, t('tab_not_found'))]))
  side.push(h('h3', {}, t('tab_vehicle')),
    searchBox(t('tab_plate'), 'plateText', 8, async (plate) => { const r = await ask('plate', { plate }); if (r) { S.car = r; draw() } }))
  if (S.car) side.push(S.car.car
    ? h('div', { class: 'rec' }, h('div', {}, S.car.plate), h('div', { class: 'bottom' }, S.car.car.model), h('div', { class: 'bottom' }, t('tab_owner', S.car.car.owner)), S.car.was ? h('div', { class: 'bottom' }, t('tab_was', S.car.was)) : null)
    : h('p', { class: 'empty' }, t('tab_no_owner', S.car.plate)))
  return [side, S.record ? [h('h3', {}, S.record.name), records(S.record.records)] : [h('p', { class: 'empty' }, t('tab_records_help'))]]
}

async function wantedDo(name, data) {
  const res = await ask(name, data)
  if (!res) return
  if (name === 'wantedAdd') Object.assign(S, { wantedFor: new Set(), wantedText: '' })
  S.wanted = list(res.wanted)
  draw()
  if (data) toast('tab_done', true)
}

function wantedPage() {
  const name = h('input', { type: 'text', maxLength: 60, placeholder: t('tab_full_name'), 'aria-label': t('tab_full_name'), value: S.wantedText || '', oninput: () => { S.wantedText = name.value }, ...typing })
  const side = [h('h3', {}, t('tab_wanted_new')), h('div', { class: 'search' }, name),
    ...list(S.data.charges).map((c) => h('button', { class: 'charge', style: 'width:100%;margin-bottom:6px', 'aria-pressed': String(S.wantedFor.has(c.id)), onclick: () => {
      S.wantedFor.has(c.id) ? S.wantedFor.delete(c.id) : S.wantedFor.add(c.id)
      draw()
    } }, h('span', { class: 'box', style: 'flex:none' }, icon('check')), h('span', {}, chargeName(c.id)))),
    button('go', t('tab_wanted_add'), () => wantedDo('wantedAdd', { name: S.wantedText || '', charges: [...S.wantedFor] }), !S.wantedFor.size)]
  const rows = list(S.wanted).map((w) => h('div', { class: 'row' },
    h('div', { class: 'name' }, h('div', {}, w.name), h('small', { class: 'muted' }, list(w.charges).map(chargeName).join(', ')), h('br'), h('small', { class: 'muted' }, `${date(w.created)} · ${w.officer}`)),
    button('', t('tab_wanted_remove'), () => wantedDo('wantedRemove', { cid: w.cid }))))
  return [side, [h('h3', {}, t('tab_wanted')), ...(rows.length ? rows : [h('p', { class: 'empty' }, t('tab_wanted_none'))])]]
}

async function staffDo(name, data) {
  if (!await ask(name, data)) return
  await loadStaff()
  toast('tab_done', true)
}
async function loadStaff() {
  const res = await ask('staff')
  if (res) S.staff = res
  draw()
}

function staffPage() {
  const s = S.staff
  if (!s) return [[], []]
  const mine = list(s.officers).find((o) => o.me)?.grade ?? 0
  const side = [h('h3', {}, t('tab_hire')), ...list(s.near).map((p) => h('div', { class: 'row' }, h('span', { class: 'name' }, p.name), button('go', t('tab_hire_do'), () => staffDo('recruit', { id: p.id }))))]
  if (!list(s.near).length) side.push(h('p', { class: 'empty' }, t('tab_nobody')))
  side.push(button('', t('tab_refresh'), loadStaff))
  const officers = list(s.officers).map((o) => {
    const parts = [h('span', { class: 'name' }, o.name), h('span', { class: o.duty ? 'chip on' : 'chip' }, t(o.duty ? 'tab_on' : 'tab_off'))]
    if (o.grade < mine) {
      parts.push(h('select', { 'aria-label': t('tab_grade'), disabled: S.busy, onchange: (e) => staffDo('grade', { id: o.id, grade: Number(e.target.value) }) },
        list(s.grades).filter((g) => g.grade <= mine).map((g) => h('option', { value: String(g.grade), selected: g.grade === o.grade }, g.label))),
      button('stop', t('tab_dismiss'), () => staffDo('dismiss', { id: o.id })))
    } else parts.push(h('span', { class: 'muted' }, o.label))
    return h('div', { class: 'row' }, ...parts)
  })
  const prisoners = list(s.prisoners).map((p) => h('div', { class: 'row' }, h('span', { class: 'name' }, p.name), h('span', { class: 'muted' }, t('tab_min', Math.ceil(p.left / 60))),
    button('', t('tab_release'), () => staffDo('unjail', { id: p.id }))))
  return [side, [h('h3', {}, t('tab_officers')), ...officers, h('h3', {}, t('tab_prisoners')), ...(prisoners.length ? prisoners : [h('p', { class: 'empty' }, t('tab_no_prisoners'))])]]
}

function draw() {
  if (!S.data) return
  const scroll = [...tablet.querySelectorAll('.side, .view')].map((el) => el.scrollTop)
  const tabs = [['charge', 'tab_charge'], ['records', 'tab_records'], ['wanted', 'tab_wanted']]
  if (S.data.boss) tabs.push(['staff', 'tab_staff'])
  if (S.cameras) tabs.push(['cameras', 'tab_cameras'])
  if (S.anpr) tabs.push(['anpr', 'tab_anpr'])
  const [side, view] = { charge: chargePage, records: recordsPage, wanted: wantedPage, staff: staffPage }[S.tab]()
  tablet.replaceChildren(
    h('div', { class: 'head' }, h('div', { class: 'logo' }, icon('shield')), h('h2', {}, t('tab_title')),
      h('div', { class: 'tabs' }, tabs.map(([id, key]) => h('button', { class: S.tab === id ? 'tab on' : 'tab', 'aria-current': S.tab === id ? 'page' : null, onclick: () => {
        if (id === 'cameras' || id === 'anpr') return post(id) // a page of rsg-cctv or rsg-anpr, the tablet closes
        S.tab = id
        S.staff = null
        draw()
        if (id === 'staff') loadStaff()
        if (id === 'wanted') wantedDo('wanted')
      } }, t(key)))),
      h('button', { class: 'x', title: t('tab_close'), 'aria-label': t('tab_close'), onclick: () => post('close') }, icon('close'))),
    h('div', { class: 'body' }, h('div', { class: 'side' }, side), h('div', { class: 'view' }, view)))
  tablet.querySelectorAll('.side, .view').forEach((el, i) => { el.scrollTop = scroll[i] || 0 })
}

window.addEventListener('message', ({ data }) => {
  if (data.action === 'hide') panel.hidden = true
  if (data.action === 'panel') { drawPanel(data); panel.hidden = false }
  if (data.action === 'closeTablet') tablet.hidden = true
  if (data.action === 'openTablet') {
    Object.assign(S, { labels: data.labels, data: data.data, cameras: data.cameras === true, anpr: data.anpr === true, tab: 'charge', person: null, info: null, picked: new Set(), people: null, car: undefined, record: null, wanted: null, wantedFor: new Set(), wantedText: '', staff: null, busy: false, nameText: '', plateText: '' })
    draw()
    tablet.hidden = false
    if (data.person && list(data.data.near).some((p) => p.id === data.person)) choosePerson(data.person)
  }
})
window.addEventListener('keydown', (e) => { if (e.key === 'Escape' && !tablet.hidden) post('close') })
