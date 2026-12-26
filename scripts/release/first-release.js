// First public submission of Remote Mic. Run next to asc-lib.js (from the
// submit-ios-appstore-release skill) with App Store Connect API creds.
// Usage: node first-release.js metadata | screenshots <dir> | attach-build | review | china-off | price | submit | status
const fs = require('fs'); const path = require('path'); const crypto = require('crypto');
const { api, sleep } = require('./asc-lib.js');
const BUNDLE = 'com.johncorser.remotemic', REPO = 'https://github.com/johnpc/remote-microphone';
const SUBTITLE = 'Your iPhone as a PC microphone';
const DESCRIPTION = `Remote Mic turns your iPhone into a wireless microphone for your Windows PC.

It speaks the same Wi-Fi protocol as the free WO Mic client and virtual-microphone driver for Windows, so if you already use that on your PC, nothing changes there: open Remote Mic, press Start, type the address it shows into the PC client, and your phone is the PC's microphone. Voice chat, streaming, recording, dictation: anything that can pick a microphone can use it.

• Low latency 48 kHz Opus audio over your local Wi-Fi.
• Every setting is yours: control and media ports, bit rate, input gain, noise suppression and echo cancellation, keep the screen awake, start on launch.
• Mute button and a live input meter.
• Keeps streaming with the screen locked.
• No account, no ads, no analytics, no servers. Audio goes straight from your phone to your PC and never leaves your network.

Requires the WO Mic client and driver on the PC (free download from the WO Mic website), or any other receiver that speaks the WO Mic Wi-Fi protocol.`;
const KEYWORDS = 'microphone,wireless mic,wo mic,pc mic,wifi microphone,remote mic,voice chat,streaming,windows,audio';
const PROMO = 'Use your iPhone as a wireless microphone for your Windows PC. Works with the free WO Mic PC client; every setting unlocked.';
const NOTES = `Remote Mic turns the iPhone into a Wi-Fi microphone for a Windows PC. First release. No account, no purchases, no server of ours; the app only talks to a computer on the same local network.

HOW TO REVIEW: press Start. The app asks for Microphone and Local Network access, then shows the phone's Wi-Fi address and a live input meter (speak and the bar moves). That is the complete phone-side experience. The PC side is the third-party, free "WO Mic" client + virtual microphone driver for Windows (https://wolicheng.com/womic/): in its Connect dialog choose Wi-Fi, enter the address the app shows, and the PC's "Microphone (WO Mic Device)" carries the phone's audio. The app status changes to "Streaming to <PC address>". The Settings sheet (gear icon) holds ports, bit rate, gain, voice processing and screen-awake toggles.

ALSO IN THIS BUILD: push-to-talk, noise gate / auto gain, Voice and Music modes, headphone monitoring (headphones only), optional local WAV backup recording (Files app), Live Activity on the lock screen, Siri Shortcuts (Start/Stop/Mute), a home-screen Start widget, and an Apple Watch companion (status, level, mute / hold-to-talk, start/stop). Our own open-source PC/Mac receiver (encrypted, in the GitHub repo) is an alternative to the WO Mic client; the app needs no account for any of this.

1. PURPOSE / AUDIENCE: people who want a better microphone for voice chat, streaming or dictation on a PC without buying hardware; also an unlocked, open-source alternative to the paid phone app of the same ecosystem (source: ${REPO}).
2. EXTERNAL SERVICES: none. No analytics, advertising or payment SDKs; no network connections other than to the user's own PC on the LAN.
3. REGIONAL DIFFERENCES: none.
4. REGULATED INDUSTRY / THIRD-PARTY MATERIAL: not applicable.`;
const log = (...a) => console.log(...a);
const patch = (type, id, attributes, relationships) => api('PATCH', `/v1/${type}/${id}`, { data: { type, id, attributes, ...(relationships ? { relationships } : {}) } });
let APP;
async function app() {
  if (APP) return APP;
  const r = await api('GET', `/v1/apps?filter[bundleId]=${BUNDLE}`);
  if (!r.data.length) throw new Error(`no App Store Connect app record for ${BUNDLE}; create it on the website first`);
  APP = r.data[0].id; log('app', APP, r.data[0].attributes.name); return APP;
}
async function version() {
  const vs = await api('GET', `/v1/apps/${await app()}/appStoreVersions?filter[platform]=IOS&limit=5`);
  const v = vs.data.find(x => ['PREPARE_FOR_SUBMISSION', 'DEVELOPER_REJECTED', 'REJECTED', 'READY_FOR_REVIEW', 'WAITING_FOR_REVIEW'].includes(x.attributes.appStoreState)) || vs.data[0];
  if (!v) throw new Error('no appStoreVersion');
  return v.id;
}
async function metadata() {
  const infos = await api('GET', `/v1/apps/${await app()}/appInfos?include=appInfoLocalizations`);
  const info = infos.data.find(i => i.attributes.appStoreState !== 'READY_FOR_SALE') || infos.data[0];
  const loc = infos.included.find(i => i.type === 'appInfoLocalizations');
  await patch('appInfoLocalizations', loc.id, { privacyPolicyUrl: `${REPO}/blob/main/PRIVACY.md`, subtitle: SUBTITLE });
  log('appInfoLocalization ok');
  await patch('appInfos', info.id, undefined, { primaryCategory: { data: { type: 'appCategories', id: 'UTILITIES' } } });
  log('category ok');
  await patch('apps', APP, { contentRightsDeclaration: 'DOES_NOT_USE_THIRD_PARTY_CONTENT' });
  log('content rights ok');
  await patch('ageRatingDeclarations', info.id, {
    alcoholTobaccoOrDrugUseOrReferences: 'NONE', contests: 'NONE', gamblingSimulated: 'NONE', horrorOrFearThemes: 'NONE',
    matureOrSuggestiveThemes: 'NONE', medicalOrTreatmentInformation: 'NONE', profanityOrCrudeHumor: 'NONE',
    sexualContentGraphicAndNudity: 'NONE', sexualContentOrNudity: 'NONE', violenceCartoonOrFantasy: 'NONE',
    violenceRealistic: 'NONE', violenceRealisticProlongedGraphicOrSadistic: 'NONE',
    gunsOrOtherWeapons: 'NONE', gambling: false, unrestrictedWebAccess: false, lootBox: false, advertising: false,
    healthOrWellnessTopics: false, messagingAndChat: false, parentalControls: false, ageAssurance: false,
    userGeneratedContent: false, socialMedia: false, datingAndRelationships: false, sharedLocation: false });
  log('age rating ok');
  const vid = await version();
  await patch('appStoreVersions', vid, { versionString: '1.0', copyright: '2026 John Corser', releaseType: 'AFTER_APPROVAL' });
  const locs = await api('GET', `/v1/appStoreVersions/${vid}/appStoreVersionLocalizations`);
  const vl = locs.data.find(l => l.attributes.locale === 'en-US') || locs.data[0];
  await patch('appStoreVersionLocalizations', vl.id, { description: DESCRIPTION, keywords: KEYWORDS, supportUrl: `${REPO}/issues`, marketingUrl: REPO, promotionalText: PROMO });
  log('version + localization ok', vid);
  const avail = await api('GET', `/v2/appAvailabilities/${APP}`).catch(() => null);
  if (!avail) {
    const terr = []; let url = '/v1/territories?limit=200';
    while (url) { const r = await api('GET', url); terr.push(...r.data.map(t => t.id)); url = r.links?.next ? r.links.next.replace('https://api.appstoreconnect.apple.com', '') : null; }
    for (let i = 0; i < 4; i++) { try {
      await api('POST', '/v2/appAvailabilities', { data: { type: 'appAvailabilities', attributes: { availableInNewTerritories: true },
        relationships: { app: { data: { type: 'apps', id: APP } }, territoryAvailabilities: { data: terr.map((_, i) => ({ type: 'territoryAvailabilities', id: `\${t${i}}` })) } } },
        included: terr.map((t, i) => ({ type: 'territoryAvailabilities', id: `\${t${i}}`, attributes: { available: true }, relationships: { territory: { data: { type: 'territories', id: t } } } })) });
      break; } catch (e) { if (i === 3) throw e; log('availability retry', String(e).slice(0, 80)); await sleep(4000); } }
    log('availability set for', terr.length, 'territories');
  } else log('availability exists');
}
// Free price. GET can return an empty schedule on a new app, so always check manualPrices.
async function price() {
  const cur = await api('GET', `/v1/appPriceSchedules/${await app()}?include=manualPrices`).catch(() => null);
  if (cur && (cur.included || []).length) { log('price schedule exists'); return; }
  const points = await api('GET', `/v1/apps/${APP}/appPricePoints?filter[territory]=USA&limit=5`);
  const free = points.data.find(p => Number(p.attributes.customerPrice) === 0) || points.data[0];
  for (let i = 0; i < 4; i++) { try {
    await api('POST', '/v1/appPriceSchedules', { data: { type: 'appPriceSchedules',
      relationships: { app: { data: { type: 'apps', id: APP } }, baseTerritory: { data: { type: 'territories', id: 'USA' } },
        manualPrices: { data: [{ type: 'appPrices', id: '${price0}' }] } } },
      included: [{ type: 'appPrices', id: '${price0}', attributes: { startDate: null }, relationships: { appPricePoint: { data: { type: 'appPricePoints', id: free.id } } } }] });
    log('price schedule created (free)'); return; } catch (e) { log('price attempt', i, String(e).slice(0, 160)); await sleep(5000); } }
  throw new Error('price schedule failed');
}
// China mainland needs compliance filings for never-published apps; opt out instead.
async function chinaOff() {
  let url = `/v2/appAvailabilities/${await app()}/territoryAvailabilities?include=territory&limit=50`;
  while (url) {
    const r = await api('GET', url);
    const chn = r.data.find(t => t.relationships?.territory?.data?.id === 'CHN');
    if (chn) { if (chn.attributes.available) { await patch('territoryAvailabilities', chn.id, { available: false }); log('CHN set unavailable'); } else log('CHN already unavailable'); return; }
    url = r.links?.next ? r.links.next.replace('https://api.appstoreconnect.apple.com', '') : null;
  }
  log('CHN not found');
}
async function uploadShot(setId, file) {
  const data = fs.readFileSync(file); const md5 = crypto.createHash('md5').update(data).digest('hex');
  const r = (await api('POST', '/v1/appScreenshots', { data: { type: 'appScreenshots', attributes: { fileName: path.basename(file), fileSize: data.length },
    relationships: { appScreenshotSet: { data: { type: 'appScreenshotSets', id: setId } } } } })).data;
  for (const op of r.attributes.uploadOperations) {
    const headers = {}; for (const h of op.requestHeaders || []) headers[h.name] = h.value;
    const up = await fetch(op.url, { method: op.method, headers, body: data.subarray(op.offset, op.offset + op.length) });
    if (!up.ok) throw new Error(`chunk ${up.status}`);
  }
  await patch('appScreenshots', r.id, { uploaded: true, sourceFileChecksum: md5 });
  for (let i = 0; i < 30; i++) { await sleep(3000);
    const st = (await api('GET', `/v1/appScreenshots/${r.id}?fields[appScreenshots]=assetDeliveryState`)).data.attributes.assetDeliveryState.state;
    if (st === 'COMPLETE') return; if (st === 'FAILED') throw new Error(`screenshot ${file} FAILED`); }
}
async function screenshots(dir) {
  const vid = await version();
  const vl = (await api('GET', `/v1/appStoreVersions/${vid}/appStoreVersionLocalizations`)).data[0];
  const sets = [['iphone', 'APP_IPHONE_67'], ['ipad', 'APP_IPAD_PRO_3GEN_129'], ['watch', 'APP_WATCH_SERIES_10']]
    .filter(([sub]) => fs.existsSync(path.join(dir, sub)));
  for (const [sub, display] of sets) {
    const sets = await api('GET', `/v1/appStoreVersionLocalizations/${vl.id}/appScreenshotSets?limit=20`);
    let set = sets.data.find(s => s.attributes.screenshotDisplayType === display);
    if (!set) set = (await api('POST', '/v1/appScreenshotSets', { data: { type: 'appScreenshotSets', attributes: { screenshotDisplayType: display },
      relationships: { appStoreVersionLocalization: { data: { type: 'appStoreVersionLocalizations', id: vl.id } } } } })).data;
    const existing = (await api('GET', `/v1/appScreenshotSets/${set.id}/appScreenshots?limit=20`)).data;
    for (const e of existing) await api('DELETE', `/v1/appScreenshots/${e.id}`);
    const files = fs.readdirSync(path.join(dir, sub)).filter(f => f.endsWith('.png')).sort();
    for (const f of files) { await uploadShot(set.id, path.join(dir, sub, f)); log(display, 'uploaded', f); }
  }
}
async function attachBuild() {
  const vid = await version();
  const builds = await api('GET', `/v1/builds?filter[app]=${APP}&include=preReleaseVersion&sort=-uploadedDate&limit=10`);
  for (const b of builds.data) log('build', b.attributes.version, b.attributes.processingState, b.attributes.expired);
  const b = builds.data.find(b => b.attributes.processingState === 'VALID' && !b.attributes.expired);
  if (!b) throw new Error('no VALID build yet');
  if (b.attributes.usesNonExemptEncryption === null) await patch('builds', b.id, { usesNonExemptEncryption: false });
  await api('PATCH', `/v1/appStoreVersions/${vid}/relationships/build`, { data: { type: 'builds', id: b.id } });
  log('attached build', b.attributes.version, 'to version', vid);
}
async function review() {
  const ref = (await api('GET', `/v1/apps?filter[bundleId]=com.johncorser.pipe`)).data[0];
  const rv = (await api('GET', `/v1/apps/${ref.id}/appStoreVersions?limit=1`)).data[0];
  const c = (await api('GET', `/v1/appStoreVersions/${rv.id}/appStoreReviewDetail`)).data.attributes;
  const vid = await version();
  const attrs = { contactFirstName: c.contactFirstName, contactLastName: c.contactLastName, contactPhone: c.contactPhone, contactEmail: c.contactEmail,
    demoAccountRequired: false, notes: NOTES };
  const existing = await api('GET', `/v1/appStoreVersions/${vid}/appStoreReviewDetail`).catch(() => null);
  if (existing?.data) await patch('appStoreReviewDetails', existing.data.id, attrs);
  else await api('POST', '/v1/appStoreReviewDetails', { data: { type: 'appStoreReviewDetails', attributes: attrs, relationships: { appStoreVersion: { data: { type: 'appStoreVersions', id: vid } } } } });
  log('review detail ok');
}
async function submit() {
  const vid = await version();
  const drafts = (await api('GET', `/v1/reviewSubmissions?filter[app]=${APP}&limit=20`)).data.filter(r => r.attributes.state === 'READY_FOR_REVIEW');
  let rs = drafts.find(r => r.attributes.platform === 'IOS'); const fresh = !rs;
  if (fresh) rs = (await api('POST', '/v1/reviewSubmissions', { data: { type: 'reviewSubmissions', attributes: { platform: 'IOS' }, relationships: { app: { data: { type: 'apps', id: APP } } } } })).data;
  try {
    const items = fresh ? [] : (await api('GET', `/v1/reviewSubmissions/${rs.id}/items`)).data;
    if (items.length === 0) await api('POST', '/v1/reviewSubmissionItems', { data: { type: 'reviewSubmissionItems', relationships: { reviewSubmission: { data: { type: 'reviewSubmissions', id: rs.id } }, appStoreVersion: { data: { type: 'appStoreVersions', id: vid } } } } });
    await patch('reviewSubmissions', rs.id, { submitted: true });
    log('SUBMITTED', rs.id);
  } catch (e) {
    log('submit failed:', JSON.stringify(e.json?.errors?.[0]?.meta?.associatedErrors || e.json?.errors || String(e)).slice(0, 3000));
    throw e;
  }
}
async function status() {
  const vid = await version();
  const v = await api('GET', `/v1/appStoreVersions/${vid}`);
  log('version', v.data.attributes.versionString, v.data.attributes.appStoreState);
  const builds = await api('GET', `/v1/builds?filter[app]=${APP}&sort=-uploadedDate&limit=5`);
  for (const b of builds.data) log('build', b.attributes.version, b.attributes.processingState, 'expired=' + b.attributes.expired);
  const subs = await api('GET', `/v1/reviewSubmissions?filter[app]=${APP}&limit=5`);
  for (const s of subs.data) log('submission', s.id, s.attributes.state);
}
// Swap the build under review for the newest VALID one (or `wantBuild`): cancel the
// open submission, wait for the version to become editable, attach, resubmit. China is
// already opted out, so the re-triggered compliance checks do not block.
async function swapBuild(wantBuild) {
  const vid = await version();
  const builds = await api('GET', `/v1/builds?filter[app]=${APP}&sort=-uploadedDate&limit=10`);
  for (const b of builds.data) log('build', b.attributes.version, b.attributes.processingState, 'expired=' + b.attributes.expired);
  const b = builds.data.find(b => b.attributes.processingState === 'VALID' && !b.attributes.expired && (!wantBuild || b.attributes.version === wantBuild));
  if (!b) throw new Error('no VALID build ' + (wantBuild || ''));
  const current = (await api('GET', `/v1/appStoreVersions/${vid}/build`)).data;
  if (current && current.id === b.id) { log('newest build already attached', b.attributes.version); return; }
  const subs = (await api('GET', `/v1/reviewSubmissions?filter[app]=${APP}&limit=20`)).data
    .filter(r => ['WAITING_FOR_REVIEW', 'IN_REVIEW', 'READY_FOR_REVIEW', 'UNRESOLVED_ISSUES'].includes(r.attributes.state));
  for (const s of subs) { await patch('reviewSubmissions', s.id, { canceled: true }).catch(e => log('cancel', s.id, String(e).slice(0, 80))); log('canceled submission', s.id, s.attributes.state); }
  for (let i = 0; i < 40; i++) {
    const st = (await api('GET', `/v1/appStoreVersions/${vid}`)).data.attributes.appStoreState;
    if (['DEVELOPER_REJECTED', 'PREPARE_FOR_SUBMISSION', 'REJECTED'].includes(st)) { log('version now', st); break; }
    if (i === 39) throw new Error('version never became editable: ' + st);
    await sleep(5000);
  }
  if (b.attributes.usesNonExemptEncryption === null) await patch('builds', b.id, { usesNonExemptEncryption: false });
  await api('PATCH', `/v1/appStoreVersions/${vid}/relationships/build`, { data: { type: 'builds', id: b.id } });
  log('attached build', b.attributes.version);
  await submit();
}

(async () => {
  const [cmd, a] = process.argv.slice(2);
  const phases = { metadata, 'attach-build': attachBuild, review, 'china-off': chinaOff, price, submit, status };
  if (cmd === 'screenshots') await screenshots(a);
  else if (cmd === 'swap-build') await swapBuild(a);
  else if (phases[cmd]) await phases[cmd]();
  else throw new Error('usage: metadata | screenshots <dir> | attach-build | review | china-off | price | submit | status | swap-build [buildNumber]');
})().catch(e => { console.error('FATAL', String(e).slice(0, 3000), JSON.stringify(e.json || {}).slice(0, 2000)); process.exit(1); });
