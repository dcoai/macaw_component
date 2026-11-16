// macaw_component's shared client module (spec/02 §8): the announcer and the client bus,
// each found, not created per component, so every adopter's hooks share one of each on a
// page. One ES module from 'self', no build step, no dependencies. A host serves it with
//
//     plug Plug.Static, at: "/", from: {:macaw_component, "priv/static"}, only: ~w(macaw_component)
//
// and a hook imports it as
//
//     import { announce, bus, emit, request, onAnswer, reportSize } from "/macaw_component/client.js";
//
// The names below are Macaw.Component.Client's; the module holds no source of a
// component's names: what a component declares reaches it as the data attributes
// Macaw.Component.Client.attributes/1 renders on the component's element.

const ANNOUNCER_IDS = Object.freeze({
  polite: 'mw-announcer-polite',
  assertive: 'mw-announcer-assertive'
});
const ANNOUNCE_EVENT = 'macaw:announce';
const BUS_NAME = 'MacawBus';
const ANNOUNCES_ATTRIBUTE = 'data-mw-announces';
const LOCAL_ATTRIBUTE = 'data-mw-local';
const INSTANCE_ATTRIBUTE = 'data-mw-instance';
const EVENTS_ATTRIBUTE = 'data-mw-events';
const EVENT_NAME = 'mw-event';
const EVENT_PARAM = 'mw';
const REQUESTS_ATTRIBUTE = 'data-mw-requests';
const REQUEST_EVENT = 'mw-request';
const ANSWER_EVENT = 'mw:answer';
const SIZE_EVENT = 'macaw:size';

// At most one announcement per region in this many milliseconds; requests arriving
// meanwhile wait in the region's queue.
const INTERVAL_MS = 500;

export const names = Object.freeze({
  announcerIds: ANNOUNCER_IDS,
  announceEvent: ANNOUNCE_EVENT,
  busName: BUS_NAME,
  announcesAttribute: ANNOUNCES_ATTRIBUTE,
  localAttribute: LOCAL_ATTRIBUTE,
  instanceAttribute: INSTANCE_ATTRIBUTE,
  eventsAttribute: EVENTS_ATTRIBUTE,
  eventName: EVENT_NAME,
  requestsAttribute: REQUESTS_ATTRIBUTE,
  requestEvent: REQUEST_EVENT,
  answerEvent: ANSWER_EVENT,
  sizeEvent: SIZE_EVENT,
  intervalMs: INTERVAL_MS
});

// The names a component declares under an attribute: the JSON list on the nearest element,
// the given one or an ancestor, that carries the attribute; [] when none does. A malformed
// list throws: Client.attributes/1 renders it, so a bad one is a bug to surface.
function declared(el, attribute) {
  const holder = el instanceof Element ? el.closest('[' + attribute + ']') : null;
  if (holder === null) return [];
  const list = JSON.parse(holder.getAttribute(attribute));
  if (!Array.isArray(list)) throw new TypeError(attribute + ' is not a JSON list: ' + holder.getAttribute(attribute));
  return list;
}

// ---------------------------------------------------------------------------------------
// The announcer (core spec/10 §4): one polite and one assertive live region per page.

const queues = { polite: [], assertive: [] };
const timers = { polite: null, assertive: null };
const written = { polite: null, assertive: null };

function regions() {
  const polite = document.getElementById(ANNOUNCER_IDS.polite);
  const assertive = document.getElementById(ANNOUNCER_IDS.assertive);
  return polite && assertive ? { polite, assertive } : null;
}

function region(politeness) {
  const el = document.createElement('div');
  el.id = ANNOUNCER_IDS[politeness];
  el.setAttribute('aria-live', politeness);
  el.setAttribute('aria-atomic', 'true');
  el.className = 'mw-announcer';
  // Visually hidden, through the CSSOM: no style attribute in markup (spec/02 §5).
  Object.assign(el.style, {
    position: 'absolute', width: '1px', height: '1px', margin: '-1px', padding: '0',
    border: '0', overflow: 'hidden', clip: 'rect(0 0 0 0)', clipPath: 'inset(50%)',
    whiteSpace: 'nowrap'
  });
  return el;
}

// The page's announcer, found by its fixed ids. On a page without it (no macaw_live, no
// earlier hook), the first call creates the two regions at the end of the body and becomes
// their announcer: it alone listens for the announce event, so a page has one queue however
// many hooks or copies of this module it holds. Where the regions were found, their
// creator (macaw_live, or the hook that made them) announces.
export function findAnnouncer() {
  const found = regions();
  if (found !== null) return found;
  document.body.append(region('polite'), region('assertive'));
  document.addEventListener(ANNOUNCE_EVENT, onAnnounce);
  return regions();
}

// A hook's request: the announce event, dispatched on its element, bubbling to the document.
export function announce(el, request) {
  findAnnouncer();
  el.dispatchEvent(new CustomEvent(ANNOUNCE_EVENT, { detail: request, bubbles: true }));
}

function onAnnounce(event) {
  const request = accepted(event.target, event.detail);
  if (request !== null) enqueue(request);
}

// The request, or null to drop it: a name the component didn't declare in announces, empty
// text, or a politeness other than the two (polite when absent), as
// Macaw.Component.Announcement.new/2 refuses on the server.
function accepted(el, detail) {
  if (detail === null || typeof detail !== 'object') return null;
  const politeness = detail.politeness === undefined ? 'polite' : detail.politeness;
  if (!Object.hasOwn(ANNOUNCER_IDS, politeness)) return null;
  if (typeof detail.text !== 'string' || detail.text.trim() === '') return null;
  if (typeof detail.name !== 'string' || !declared(el, ANNOUNCES_ATTRIBUTE).includes(detail.name)) return null;
  return { name: detail.name, text: detail.text, politeness };
}

// A request whose name is already waiting in its region's queue merges into it: the newer
// text replaces the older, in the older's place. Otherwise it joins the end of the queue.
function enqueue(request) {
  const queue = queues[request.politeness];
  const waiting = queue.find((r) => r.name === request.name);
  if (waiting) waiting.text = request.text;
  else queue.push({ name: request.name, text: request.text });
  pump(request.politeness);
}

// Writes the next request at once when the region is idle, then holds it for INTERVAL_MS.
function pump(politeness) {
  if (timers[politeness] !== null) return;
  const next = queues[politeness].shift();
  if (next === undefined) return;
  write(politeness, next.text);
  timers[politeness] = setTimeout(() => {
    timers[politeness] = null;
    pump(politeness);
  }, INTERVAL_MS);
}

// The same words twice in a row differ by a trailing no-break space, so a screen reader
// reads the repeat as a change.
function write(politeness, text) {
  const last = written[politeness];
  const content = last !== null && last.text === text && !last.padded ? text + '\u00a0' : text;
  written[politeness] = { text, padded: content !== text };
  findAnnouncer()[politeness].textContent = content;
}

// ---------------------------------------------------------------------------------------
// The client bus (core spec/10 §6): the :local scope between components of one page.

// The page's bus, window.MacawBus: found when macaw_live or an earlier hook made it,
// created by the first call otherwise.
export function bus() {
  if (window[BUS_NAME] === undefined) window[BUS_NAME] = createBus();
  return window[BUS_NAME];
}

// publish(el, key, value) hands value, as given, to every subscriber of key, the
// publisher's own included, as callback(value, el): the source lets a hook skip its own
// echo. subscribe(el, key, callback) answers the function that unsubscribes. Each refuses a
// key that el's component doesn't declare in local, by throwing; nothing is delivered then.
// Values are never inspected: a local type's client encoding is its component's adapter.
function createBus() {
  const subscribers = new Map();

  return Object.freeze({
    publish(el, key, value) {
      refuseUndeclared(el, key);
      for (const entry of [...(subscribers.get(key) ?? [])]) entry.callback(value, el);
    },

    subscribe(el, key, callback) {
      refuseUndeclared(el, key);
      if (typeof callback !== 'function') throw new TypeError(BUS_NAME + ': a subscriber is a function');
      if (!subscribers.has(key)) subscribers.set(key, new Set());
      const entry = { el, callback };
      subscribers.get(key).add(entry);
      return () => subscribers.get(key).delete(entry);
    }
  });
}

function refuseUndeclared(el, key) {
  if (typeof key !== 'string' || !declared(el, LOCAL_ATTRIBUTE).includes(key)) {
    throw new Error(BUS_NAME + ': the key ' + JSON.stringify(key) + ' is not declared in local by this component');
  }
}

// ---------------------------------------------------------------------------------------
// The event wire (spec/02 §8.3), from a hook: an event whose value the hook works out in
// the browser, a brush's range among them. It travels as the one LiveView event a
// rendered Client.event/3 sends, so the host reads both the same way.

// emit(hook, name, {value, identity}) sends the event through hook.pushEvent. The
// instance and the declared events are read from the nearest element carrying them,
// Client.attributes/2's. A name the component doesn't declare in events throws an Error
// naming it, and nothing is sent: the hook's bug, surfaced where it is made. A Date is
// written as its ISO 8601 spelling in UTC, as Client.event/3 writes a DateTime; every
// other value as JSON has it.
export function emit(hook, name, { value, identity } = {}) {
  const el = hook.el;
  if (typeof name !== 'string' || !declared(el, EVENTS_ATTRIBUTE).includes(name)) {
    throw new Error('emit: the event ' + JSON.stringify(name) + ' is not declared in events by this component');
  }
  const holder = el.closest('[' + INSTANCE_ATTRIBUTE + ']');
  if (holder === null) throw new Error('emit: no ' + INSTANCE_ATTRIBUTE + ' on the element or an ancestor');
  const payload = { instance: holder.getAttribute(INSTANCE_ATTRIBUTE), name };
  if (value !== undefined) payload.value = value;
  if (identity !== undefined) payload.identity = identity;
  // JSON.stringify writes a Date through its toJSON, toISOString: UTC, with a Z.
  hook.pushEvent(EVENT_NAME, { [EVENT_PARAM]: JSON.stringify(payload) });
}

// ---------------------------------------------------------------------------------------
// Requests and size reports (spec/02 §8.5): what a hook asks its contained value, the
// answer the host pushes back, and the size a hook measures for its instance.

// The instance of the nearest element carrying Client.attributes/2's instance, or a
// thrown Error naming the caller: a hook outside its component is its bug.
function instanceOf(el, caller) {
  const holder = el instanceof Element ? el.closest('[' + INSTANCE_ATTRIBUTE + ']') : null;
  if (holder === null) throw new Error(caller + ': no ' + INSTANCE_ATTRIBUTE + ' on the element or an ancestor');
  return holder.getAttribute(INSTANCE_ATTRIBUTE);
}

function refuseUndeclaredRequest(el, name, caller) {
  if (typeof name !== 'string' || !declared(el, REQUESTS_ATTRIBUTE).includes(name)) {
    throw new Error(caller + ': the request ' + JSON.stringify(name) + ' is not declared in requests by this component');
  }
}

// request(hook, name, payload) asks the hook's contained value through hook.pushEvent:
// "mw-request" with {instance, name, payload}, the payload as given (null when absent),
// which the host passes to the value's request/2 under a declared name only. A name the
// component doesn't declare in requests throws an Error naming it, and nothing is sent.
export function request(hook, name, payload = null) {
  const el = hook.el;
  refuseUndeclaredRequest(el, name, 'request');
  hook.pushEvent(REQUEST_EVENT, { instance: instanceOf(el, 'request'), name, payload });
}

// onAnswer(hook, name, callback) calls callback(answer) for each "mw:answer" the host
// pushes, {instance, name, answer}, whose instance is the hook's and whose name is name:
// LiveView hands a pushed event to every hook handling it, so the instance tells this
// one's apart. It answers the function that stops listening. An undeclared name throws,
// as request does, and a callback that is no function throws a TypeError.
export function onAnswer(hook, name, callback) {
  const el = hook.el;
  refuseUndeclaredRequest(el, name, 'onAnswer');
  if (typeof callback !== 'function') throw new TypeError('onAnswer: a callback is a function');
  const instance = instanceOf(el, 'onAnswer');
  const ref = hook.handleEvent(ANSWER_EVENT, (pushed) => {
    if (pushed !== null && typeof pushed === 'object' && pushed.instance === instance && pushed.name === name) {
      callback(pushed.answer);
    }
  });
  return () => hook.removeHandleEvent(ref);
}

// The display's pixel ratio: window.devicePixelRatio where it is a positive finite number,
// else 1.
export function pixelRatio() {
  const ratio = window.devicePixelRatio;
  return typeof ratio === 'number' && Number.isFinite(ratio) && ratio > 0 ? ratio : 1;
}

function positive(value) {
  return typeof value === 'number' && Number.isFinite(value) && value > 0;
}

// reportSize(el, {width, height, ratio}) dispatches "macaw:size" on el, bubbling, with
// detail {width, height, ratio}: the size, in CSS pixels, the hook measured for its
// instance, and the ratio, pixelRatio() when not given. The host takes it for the
// instance of the nearest data-mw-instance and stops measuring that instance itself. A
// width, height or ratio that is no positive finite number throws a TypeError, and
// nothing is dispatched.
export function reportSize(el, { width, height, ratio = pixelRatio() } = {}) {
  if (!positive(width) || !positive(height)) {
    throw new TypeError('reportSize: width and height are positive numbers, got ' + JSON.stringify([width, height]));
  }
  if (!positive(ratio)) throw new TypeError('reportSize: a ratio is a positive number, got ' + JSON.stringify(ratio));
  el.dispatchEvent(new CustomEvent(SIZE_EVENT, { detail: { width, height, ratio }, bubbles: true }));
}
