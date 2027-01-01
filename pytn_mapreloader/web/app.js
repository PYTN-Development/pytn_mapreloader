'use strict'

const $ = selector => document.querySelector(selector)
const panel = $('main')
const rows = $('#rows')
const viewport = $('section')
const headings = document.querySelectorAll('[data-sort]')
const search = $('#search')
const creatorToggle = $('#creatorToggle')
const creatorMenu = $('#creatorMenu')
const creatorOptions = $('#creatorOptions')
const allCreators = $('#allCreators')
const creators = new Set()
let maps = []
let strings = {}
let sortKey = null
let direction = 1
let collator
const favorites = new Set()
const keyToggle = $('#keyToggle')
let capturingKey = false
const progress = $('aside')
const errorOverlay = $('#error')
let closeOnly = false
let errorsEnabled = true
let profile, menuId, view, info, infoTimer, saveTimer, clock
let recent = []
const phases = ['stage', 'unload', 'players', 'refresh', 'restart', 'load', 'return', 'floor']

function showProgress(data) {
  clearInterval(clock)
  if (data.type === 'finish') {
    progress.hidden = true
    return
  }
  progress.hidden = false
  progress.querySelector('strong').textContent = data.map
  progress.querySelector('span').textContent = data.text
  progress.querySelector('small').textContent = data.limited || ''
  const step = phases.indexOf(data.phase) + 1
  progress.querySelector('.track div').style.width = (step || phases.length) / phases.length * 100 + '%'
  const start = performance.now() - data.elapsed
  const tick = () => {
    const seconds = Math.floor((performance.now() - start) / 1000)
    progress.querySelector('time').textContent = [Math.floor(seconds / 60), seconds % 60].map(n => String(n).padStart(2, '0')).join(':')
  }
  tick()
  clock = setInterval(tick, 250)
}

function preferences() {
  return { id: menuId, view, quick: profile.quick, quickLabel: profile.quickLabel, favorites: [...favorites], creators: [...creators], query: search.value, sort: sortKey, direction }
}

function save() {
  clearTimeout(saveTimer)
  saveTimer = setTimeout(() => post('preferences', preferences()), 180)
}

function fitDropdown(menu) {
  menu.style.maxHeight = ''
  menu.scrollTop = 0
  const room = window.innerHeight - menu.getBoundingClientRect().top - 12
  if (menu.offsetHeight > room) menu.style.maxHeight = Math.max(70, room) + 'px'
}

function setKeyCapture(enabled) {
  capturingKey = enabled
  if (enabled) search.blur()
  keyToggle.setAttribute('aria-pressed', String(enabled))
  $('#keyPrompt').textContent = enabled ? strings.ui_press_key : strings.ui_quick
  $('#unbind').hidden = !enabled || !profile.quick
}

// CEF exposes Windows virtual-key codes, the same values FiveM reads in gameplay.
function keyLabel(code, label) {
  if (!code) return strings.ui_off
  if (code >= 112 && code <= 135 && code !== 119) return 'F' + (code - 111)
  if (code >= 96 && code <= 105) return 'Num ' + (code - 96)
  if ((code >= 48 && code <= 57) || (code >= 65 && code <= 90)) return String.fromCharCode(code)
  if ((code >= 186 && code <= 192) || (code >= 219 && code <= 223) || code === 226) return label
  return {
    8: 'Backspace', 9: 'Tab', 13: 'Enter', 19: 'Pause', 20: 'Caps Lock', 32: 'Space',
    33: 'Page Up', 34: 'Page Down', 35: 'End', 36: 'Home', 37: '←', 38: '↑', 39: '→', 40: '↓',
    45: 'Insert', 46: 'Delete', 106: 'Num *', 107: 'Num +', 109: 'Num -', 110: 'Num .',
    111: 'Num /', 144: 'Num Lock', 145: 'Scroll Lock'
  }[code]
}

function setKey(code, label) {
  profile.quick = code
  profile.quickLabel = label
  $('#keyToggle b').textContent = keyLabel(code, label) || strings.ui_off
  setKeyCapture(false)
}

function captureKey(event) {
  event.preventDefault()
  if (event.repeat || event.isComposing) return
  // With Num Lock off, Chromium reports the navigation key instead of the digit.
  const pad = /^Numpad([0-9])$/.exec(event.code)
  const code = pad ? 96 + Number(pad[1]) : event.code === 'NumpadDecimal' ? 110 : event.keyCode
  const label = event.key.length === 1 ? event.key : event.code
  if (!code || event.ctrlKey || event.altKey || event.shiftKey || event.metaKey ||
      !keyLabel(code, label)) {
    $('#keyPrompt').textContent = strings.ui_invalid_key
    return
  }
  setKey(code, label)
  save()
}

$('#unbind').onclick = () => { setKey(0); save() }
keyToggle.onclick = () => setKeyCapture(!capturingKey)
window.addEventListener('blur', () => setKeyCapture(false))

function details(map) {
  const row = $('#mapDetails').content.firstElementChild.cloneNode(true)
  row.querySelector('.files h2').textContent = strings.ui_files
  row.querySelector('.stats h2').textContent = strings.ui_stats
  const metrics = (list, entries) => {
    for (const [label, value] of entries) {
      const field = document.createElement('div')
      const term = document.createElement('dt')
      const result = document.createElement('dd')
      const number = document.createElement('b')
      term.textContent = label
      number.textContent = value ?? '–'
      if (value == null) result.className = 'unmeasured'
      result.append(number)
      field.append(term, result)
      list.append(field)
    }
  }
  const files = row.querySelector('.files dl')
  if (info.counts) {
    metrics(files, ['ymap', 'ytyp', 'ydr', 'ytd', 'ybn'].map(ext => [ext.toUpperCase(), info.counts[ext]]))
  } else {
    const message = document.createElement('p')
    message.textContent = strings[info.reason || 'ui_loading']
    files.replaceWith(message)
  }
  const stats = profile.stats?.[map.name]
  const duration = ms => (ms / 1000).toLocaleString(collator.resolvedOptions().locale, {
    minimumFractionDigits: 1, maximumFractionDigits: 1
  }) + ' s'
  metrics(row.querySelector('.stats dl'), [[strings.ui_count, stats?.count || 0], [strings.ui_last, stats ? duration(stats.last) : null],
    [strings.ui_average, stats ? duration(stats.total / stats.count) : null]])
  if (info.counts?.limited) row.querySelector('small').textContent = strings.partial
  return row
}

function revealDetails() {
  const row = rows.querySelector('.details')
  if (!row) return
  const bottom = row.getBoundingClientRect().bottom - viewport.getBoundingClientRect().bottom
  if (bottom > 0) viewport.scrollTop += Math.ceil(bottom) + 1
}

function toggleInfo(name) {
  clearTimeout(infoTimer)
  info = info?.name === name ? null : { name }
  render(true)
  if (!info) return
  infoTimer = setTimeout(() => {
    info = { name, reason: 'info_failed' }
    render(true)
  }, 8000)
  post('info', { name })
  revealDetails()
}

let busy = false
let session = 0
let countdownTimer
const countdowns = new Map()

function setBusy(value) {
  busy = value
  for (const button of rows.querySelectorAll('.running .reload')) {
    button.disabled = busy || countdowns.has(button)
  }
}

function clearCountdowns() {
  clearTimeout(countdownTimer)
  countdowns.clear()
}

// Schedule the next visible second change from the server's remaining time.
function tickCountdowns() {
  const now = performance.now()
  let delay = 1000
  for (const [button, map] of countdowns) {
    const remaining = map.readyAt - now
    const label = button.querySelector('span')
    if (remaining <= 0) {
      countdowns.delete(button)
      button.classList.remove('countdown')
      button.disabled = busy
      label.textContent = strings.ui_reload
      button.setAttribute('aria-label', strings.ui_reload + ' ' + map.name)
      continue
    }
    const seconds = Math.ceil(remaining / 1000)
    const minutes = String(Math.floor(seconds / 60)).padStart(2, '0')
    const time = minutes + ':' + String(seconds % 60).padStart(2, '0')
    if (label.textContent !== time) {
      label.textContent = time
      button.setAttribute('aria-label', map.name + ' · ' + strings.map_cooldown.replace('{seconds}', seconds))
    }
    delay = Math.min(delay, remaining - (seconds - 1) * 1000)
  }
  if (countdowns.size) countdownTimer = setTimeout(tickCountdowns, Math.ceil(delay))
}

function showError(message) {
  const visible = Boolean(message)
  setBusy(false)
  if (visible) {
    setKeyCapture(false)
    showCreators(false)
    search.blur()
  }
  panel.classList.toggle('has-error', visible)
  for (const child of panel.children) {
    if (child !== errorOverlay) child.inert = visible
  }
  $('#errorTitle').textContent = closeOnly ? strings.ui_title : strings.ui_failure
  $('#errorText').textContent = message || ''
  errorOverlay.hidden = !visible
}

function dismissError() {
  if (closeOnly) return post('close')
  showError('')
  search.focus()
}

$('#dismissError').onclick = dismissError

async function post(action, data = {}) {
  if (panel.hidden || ((busy || !errorOverlay.hidden) && action !== 'close')) return
  const current = session
  if (action === 'reload' || action === 'close') {
    clearTimeout(saveTimer)
    data.profile = preferences()
  }
  if (action === 'reload') {
    setBusy(true)
  }
  try {
    const response = await fetch('https://' + GetParentResourceName() + '/' + action, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(data)
    })
    const result = await response.json()
    if (current !== session || panel.hidden) return
    if (!response.ok || !result) throw new Error(action)
  } catch {
    if (current === session && !panel.hidden) {
      if (errorsEnabled) showError(strings.ui_error)
      else setBusy(false)
    }
  }
}

function creatorOf(name) {
  // Skip the platform prefix, including repeated or mixed-case variants.
  return name.toLowerCase().split(/[-_]+/).find(part => part && part !== 'cfx') || ''
}

function showCreators(open) {
  creatorMenu.hidden = !open
  if (open) fitDropdown(creatorMenu)
  creatorToggle.setAttribute('aria-expanded', String(open))
}

function markCreators() {
  creatorToggle.classList.toggle('filtered', creators.size > 0)
  $('#creatorCount').hidden = !creators.size
  $('#creatorCount').textContent = creators.size
  allCreators.setAttribute('aria-pressed', String(!creators.size))
  for (const button of creatorOptions.children) {
    button.setAttribute('aria-checked', String(creators.has(button.dataset.creator)))
  }
}

function updateCreators() {
  const counts = new Map()
  for (const map of maps) counts.set(map.creator, (counts.get(map.creator) || 0) + 1)
  for (const creator of creators) {
    if (!counts.has(creator)) creators.delete(creator)
  }
  const scroll = creatorOptions.scrollTop
  const options = document.createDocumentFragment()
  for (const creator of [...counts.keys()].sort(collator.compare)) {
    const option = $('#creatorOption').content.firstElementChild.cloneNode(true)
    option.dataset.creator = creator
    option.querySelector('span').textContent = creator || strings.ui_unknown_creator
    option.querySelector('small').textContent = counts.get(creator)
    options.append(option)
  }
  creatorOptions.replaceChildren(options)
  creatorOptions.scrollTop = scroll
  creatorToggle.disabled = !counts.size
  if (!counts.size) showCreators(false)
  markCreators()
}

creatorToggle.onclick = () => showCreators(creatorMenu.hidden)
creatorMenu.onclick = event => {
  const button = event.target.closest('button')
  if (!button) return
  if (button === allCreators) creators.clear()
  else {
    const creator = button.dataset.creator
    if (!creators.delete(creator)) creators.add(creator)
  }
  markCreators()
  save()
  render()
}

document.addEventListener('pointerdown', event => {
  if (capturingKey && !event.target.closest('#keys')) setKeyCapture(false)
  if (!event.target.closest('#creatorPicker')) showCreators(false)
})

function statusLabel(map) {
  return map.running ? strings.ui_running : strings.ui_stopped
}

function render(keepPosition = false) {
  clearCountdowns()
  const scroll = keepPosition ? viewport.scrollTop : 0
  const query = search.value.trim().toLowerCase()
  $('#clear').hidden = !search.value
  for (const button of headings) {
    const column = button.closest('th')
    if (button.dataset.sort === sortKey) column.setAttribute('aria-sort', direction === 1 ? 'ascending' : 'descending')
    else column.removeAttribute('aria-sort')
  }
  // Keep the original snapshot intact for the third click and stable ties.
  for (const tab of document.querySelectorAll('[data-view]')) {
    tab.setAttribute('aria-pressed', String(tab.dataset.view === view))
  }
  const visible = maps.filter(map => {
    if (view === 'recent' && !recent.includes(map.name)) return false
    if (view === 'favorites' && !favorites.has(map.name)) return false
    if (creators.size && !creators.has(map.creator)) return false
    return (map.name + ' ' + (map.description || '')).toLowerCase().includes(query)
  })
  const expanded = visible.some(map => map.name === info?.name)
  panel.style.setProperty('--rows', Math.min(8, Math.max(3, maps.length + (expanded ? 1.65 : 0))))
  if (sortKey) {
    const value = sortKey === 'status' ? statusLabel : map => map.name
    visible.sort((a, b) => direction * collator.compare(value(a), value(b)))
  }
  if (view === 'recent' && !sortKey) visible.sort((a, b) => recent.indexOf(a.name) - recent.indexOf(b.name))
  if (view === 'all') visible.sort((a, b) => Number(favorites.has(b.name)) - Number(favorites.has(a.name)))
  const fragment = document.createDocumentFragment()
  for (const map of visible) {
    const row = $('#row').content.firstElementChild.cloneNode(true)
    row.dataset.name = map.name
    row.classList.toggle('running', map.running)
    const star = row.querySelector('.favorite')
    star.setAttribute('aria-pressed', String(favorites.has(map.name)))
    star.setAttribute('aria-label', strings.ui_favorites + ' · ' + map.name)
    star.onclick = () => {
      if (!favorites.delete(map.name)) favorites.add(map.name)
      save()
      render(true)
    }
    const detail = row.querySelector('.info')
    detail.setAttribute('aria-label', strings.ui_info + ' · ' + map.name)
    detail.setAttribute('aria-expanded', String(info?.name === map.name))
    detail.onclick = () => toggleInfo(map.name)
    row.querySelector('strong').textContent = map.name
    row.querySelector('small').textContent = map.description || ''
    row.querySelector('.status').textContent = statusLabel(map)
    const button = row.querySelector('.reload')
    button.disabled = busy || !map.running
    button.querySelector('span').textContent = strings.ui_reload
    button.setAttribute('aria-label', strings.ui_reload + ' ' + map.name)
    if (map.running && map.readyAt > performance.now()) {
      button.disabled = true
      button.classList.add('countdown')
      countdowns.set(button, map)
    }
    button.onclick = () => post('reload', { name: map.name })
    fragment.append(row)
    if (map.name === info?.name) fragment.append(details(map))
  }
  rows.replaceChildren(fragment)
  tickCountdowns()
  viewport.scrollTop = scroll
  $('#empty').hidden = rows.childElementCount > 0
  $('#empty').textContent = maps.length ? strings.ui_no_match : strings.ui_empty
}

window.addEventListener('message', ({ data }) => {
  if (data?.type === 'progress' || data?.type === 'finish') return showProgress(data)
  if (!data || (panel.hidden && data.type !== 'open')) return
  if (data.type === 'error') return showError(data.error)
  if (data.type === 'info' && info && data.name === info.name) {
    clearTimeout(infoTimer)
    info = data
    render(true)
    revealDetails()
    return
  }
  if (data.type === 'close') {
    clearTimeout(saveTimer)
    clearTimeout(infoTimer)
    info = null
    setKeyCapture(false)
    clearCountdowns()
    showCreators(false)
    creators.clear()
    creatorOptions.replaceChildren()
    session++
    panel.hidden = true
    showError('')
    search.blur()
    rows.replaceChildren()
    maps = []
    return
  }
  if (data.type !== 'open' && data.type !== 'update') return
  if (data.type === 'open') {
    session++
    clearTimeout(saveTimer)
    clearTimeout(infoTimer)
    info = null
    closeOnly = Boolean(data.closeOnly)
    errorsEnabled = data.errorsEnabled !== false
    panel.classList.toggle('dialog-only', Boolean(data.dialogOnly))
    document.documentElement.lang = data.locale
    strings = data.strings
    const options = { numeric: true, sensitivity: 'base' }
    try {
      collator = new Intl.Collator(data.locale, options)
    } catch {
      collator = new Intl.Collator('en', options)
    }
    for (const el of document.querySelectorAll('[data-label]')) {
      el.textContent = strings[el.dataset.label]
    }
    search.placeholder = strings.ui_search
    search.setAttribute('aria-label', strings.ui_search)
    $('#clear').setAttribute('aria-label', strings.ui_clear)
    $('#close').setAttribute('aria-label', strings.ui_close)
    $('#reload-column').setAttribute('aria-label', strings.ui_reload)
    menuId = data.id
    profile = data.profile || {}
    recent = Array.isArray(profile.recent) ? profile.recent : []
    favorites.clear()
    if (Array.isArray(profile.favorites)) profile.favorites.forEach(name => favorites.add(name))
    search.value = profile.query || ''
    showCreators(false)
    creators.clear()
    if (Array.isArray(profile.creators)) profile.creators.forEach(name => creators.add(name))
    sortKey = profile.sort || null
    direction = profile.direction || 1
    view = profile.view || 'all'
    setKey(profile.quick || 0, profile.quickLabel)
    keyToggle.title = recent[0] || ''
    panel.hidden = false
    showError(data.error)
  }
  // An empty Lua table may arrive as a JSON object.
  const next = Array.isArray(data.maps) ? data.maps : []
  if (data.type === 'update' && next.length === maps.length && next.every((map, i) =>
    map.name === maps[i].name && map.running === maps[i].running && map.description === maps[i].description &&
    !map.cooldownMs && !maps[i].cooldownMs
  )) return
  const now = performance.now()
  maps = next.map(map => ({
    ...map, creator: creatorOf(map.name), readyAt: now + (map.cooldownMs || 0)
  }))
  updateCreators()
  render(data.type === 'update')
  if (data.type === 'open' && errorOverlay.hidden) search.focus()
})

$('#close').onclick = () => post('close')
$('#clear').onclick = () => {
  search.value = ''
  save()
  render()
  search.focus()
}
search.oninput = () => {
  showCreators(false)
  save()
  render()
}
for (const button of headings) {
  button.onclick = () => {
    const key = button.dataset.sort
    if (sortKey !== key) {
      sortKey = key
      direction = 1
    } else if (direction === 1) {
      direction = -1
    } else {
      sortKey = null
    }
    save()
    render()
  }
}
for (const tab of document.querySelectorAll('[data-view]')) {
  tab.onclick = () => {
    view = tab.dataset.view
    save()
    render()
  }
}

// Keep text editing native. Escape dismisses one layer per press.
panel.addEventListener('mousedown', event => {
  if (event.target.closest('button')) event.preventDefault()
})
document.addEventListener('keydown', event => {
  if (panel.hidden) return
  if (event.key === 'Escape' && !event.isComposing) {
    event.preventDefault()
    if (event.repeat) return
    if (!errorOverlay.hidden) return dismissError()
    if (capturingKey) return setKeyCapture(false)
    if (!creatorMenu.hidden) return showCreators(false)
    return post('close')
  }
  if (!errorOverlay.hidden) return event.preventDefault()
  if (capturingKey) return captureKey(event)
  if (event.target !== search || ['Tab', 'Enter'].includes(event.key)) event.preventDefault()
})
