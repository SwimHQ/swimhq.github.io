/**
 * SwimHQ meets -> Google Sheets.
 *
 * Copies every meet of the year from SwimHQ into ONE Google Sheet file
 * per year ("SwimHQ Meets 2026 - <club>"), ONE TAB PER MEET. On 1 January
 * a new file is made for the new year automatically. Each tab lists the
 * club's swimmers at that meet: event, heat, lane, seed time and splits.
 * Each file is shared with the club's coaches (their SwimHQ emails) as
 * editors. Whoever sets this script up owns the files: the head coach,
 * in the Google account of the email they registered in SwimHQ.
 *
 * The app is the master: tabs are rewritten on every run, so fix things
 * in SwimHQ, not in the sheet.
 *
 * Setup (once): see README.md next to this file.
 */

const TAB_HEADER = ['Session', 'Swimmer', 'Event', 'Heat', 'Lane', 'Seed time'];

/** Runs every 30 minutes (see installAutoCopy). Also fine to run by hand. */
function syncMeets() {
  const now = new Date();
  const year = Number(Utilities.formatDate(now, 'Asia/Manila', 'yyyy'));
  const month = Number(Utilities.formatDate(now, 'Asia/Manila', 'M'));
  const coaches = fetchCoaches_();
  shareWithCoaches_(syncYear(year), coaches);
  // In January, finish last year's file too (late splits).
  if (month === 1) shareWithCoaches_(syncYear(year - 1), coaches);
}

/**
 * Makes syncMeets run every 30 minutes, so splits typed in the app show
 * in the sheet soon after. Only meets that changed are rewritten. Run
 * this once.
 */
function installAutoCopy() {
  ScriptApp.getProjectTriggers()
    .filter(function (t) { return t.getHandlerFunction() === 'syncMeets'; })
    .forEach(function (t) { ScriptApp.deleteTrigger(t); });
  ScriptApp.newTrigger('syncMeets').timeBased().everyMinutes(30).create();
  syncMeets();
}

function setting_(name) {
  const v = PropertiesService.getScriptProperties().getProperty(name);
  if (!v) throw new Error('Add the script property ' + name + ' (Project Settings > Script properties).');
  return v.trim();
}

/** Calls a SwimHQ function with the service key. */
function callSwimHQ_(fn, params) {
  // Only https://xxxx.supabase.co counts, whatever was pasted after it.
  const base = /^https?:\/\/[^\/\s]+/.exec(setting_('SUPABASE_URL'));
  if (!base) throw new Error('SUPABASE_URL should look like https://xxxx.supabase.co');
  const url = base[0] + '/rest/v1/rpc/' + fn;
  const key = setting_('SUPABASE_SERVICE_KEY');
  const res = UrlFetchApp.fetch(url, {
    method: 'post',
    contentType: 'application/json',
    headers: { apikey: key, Authorization: 'Bearer ' + key },
    payload: JSON.stringify(params),
    muteHttpExceptions: true,
  });
  if (res.getResponseCode() !== 200) {
    throw new Error('SwimHQ said ' + res.getResponseCode() + ': ' + res.getContentText().slice(0, 300));
  }
  return JSON.parse(res.getContentText());
}

/** The rows for one year, from SwimHQ. */
function fetchRows_(year) {
  return callSwimHQ_('meet_sheet_rows', { p_club_id: setting_('CLUB_ID'), p_year: year });
}

/** The club's head coach and assistant coaches: their registered emails. */
function fetchCoaches_() {
  return callSwimHQ_('meet_sheet_coaches', { p_club_id: setting_('CLUB_ID') })
    .map(function (c) { return String(c.email || '').trim().toLowerCase(); })
    .filter(function (e) { return e.indexOf('@') > 0; });
}

/**
 * Makes every coach an editor of the year's file. Coaches who left the
 * club lose access, but only if this script added them: people you
 * share the file with yourself are never removed.
 */
function shareWithCoaches_(ss, coaches) {
  if (!ss) return;
  const file = DriveApp.getFileById(ss.getId());
  const props = PropertiesService.getScriptProperties();
  const key = 'SHARED_' + ss.getId();
  const added = JSON.parse(props.getProperty(key) || '[]');
  const has = {};
  file.getEditors().concat([file.getOwner()]).forEach(function (u) {
    if (u && u.getEmail()) has[u.getEmail().toLowerCase()] = true;
  });
  const want = {};
  coaches.forEach(function (email) {
    want[email] = true;
    if (has[email]) return;
    try {
      file.addEditor(email);
      if (added.indexOf(email) < 0) added.push(email);
    } catch (e) {
      // Usually an email with no Google account behind it.
      console.warn('Could not share with ' + email + ': ' + e.message);
    }
  });
  const kept = added.filter(function (email) {
    if (want[email]) return true;
    try { file.removeEditor(email); } catch (e) { /* already gone */ }
    return false;
  });
  props.setProperty(key, JSON.stringify(kept));
}

/** The year's file: found by its saved id, else made (in FOLDER_ID if set). */
function yearFile_(year) {
  const props = PropertiesService.getScriptProperties();
  const idKey = 'FILE_' + year;
  const id = props.getProperty(idKey);
  if (id) {
    try {
      const file = DriveApp.getFileById(id);
      if (!file.isTrashed()) return SpreadsheetApp.openById(id);
    } catch (e) { /* deleted: make a new one */ }
  }
  const club = props.getProperty('CLUB_NAME') || 'Club';
  const ss = SpreadsheetApp.create('SwimHQ Meets ' + year + ' - ' + club);
  const folderId = props.getProperty('FOLDER_ID');
  if (folderId) DriveApp.getFileById(ss.getId()).moveTo(DriveApp.getFolderById(folderId.trim()));
  props.setProperty(idKey, ss.getId());
  return ss;
}

function syncYear(year) {
  const rows = fetchRows_(year);
  if (!rows.length) return null; // No meets yet: don't make an empty file.
  const ss = yearFile_(year);

  // Group by meet, keeping SwimHQ's order (by start date).
  const meets = [];
  const byId = {};
  rows.forEach(function (r) {
    if (!byId[r.event_id]) {
      byId[r.event_id] = { info: r, swims: [] };
      meets.push(byId[r.event_id]);
    }
    byId[r.event_id].swims.push(r);
  });

  const used = {};
  meets.forEach(function (m, i) {
    const name = uniqueTabName_(tabName_(m.info), used);
    let sheet = ss.getSheetByName(name);
    // A meet that was renamed in the app: find its old tab by the note in A1.
    if (!sheet) {
      sheet = ss.getSheets().filter(function (s) {
        return s.getRange('A1').getNote() === m.info.event_id;
      })[0] || null;
      if (sheet) sheet.setName(name);
    }
    const isNew = !sheet;
    if (!sheet) sheet = ss.insertSheet(name, i);
    // Skip meets that haven't changed since the last copy.
    const hashKey = 'HASH_' + ss.getId() + '_' + m.info.event_id;
    const hash = hash_(name + JSON.stringify(m.swims));
    const props = PropertiesService.getScriptProperties();
    if (!isNew && props.getProperty(hashKey) === hash) return;
    writeMeet_(sheet, m);
    props.setProperty(hashKey, hash);
  });

  // The empty "Sheet1" a new file comes with.
  const blank = ss.getSheetByName('Sheet1');
  if (blank && ss.getSheets().length > 1 && blank.getLastRow() === 0) ss.deleteSheet(blank);
  return ss;
}

function hash_(text) {
  return Utilities.base64Encode(
    Utilities.computeDigest(Utilities.DigestAlgorithm.MD5, text, Utilities.Charset.UTF_8));
}

/** "Dec 11 Batang Pinoy 2026" (tab names max 100 characters). */
function tabName_(m) {
  const d = new Date(m.start_date + 'T00:00:00');
  const day = Utilities.formatDate(d, 'Asia/Manila', 'MMM d');
  return (day + ' ' + m.meet_title).replace(/[\[\]\*\?\/\\:]/g, ' ').slice(0, 95).trim();
}

function uniqueTabName_(name, used) {
  let n = name, k = 2;
  while (used[n]) n = name + ' (' + (k++) + ')';
  used[n] = true;
  return n;
}

const STROKES_ = {
  Free: 'Freestyle', Back: 'Backstroke', Breast: 'Breaststroke', Fly: 'Butterfly',
  IM: 'IM', 'Med Relay': 'Medley Relay', 'Free Relay': 'Freestyle Relay',
};

/** "Event 301 Boys 50m Freestyle 8-9", like the app's Events Summary. */
function eventLabel_(r) {
  const g = /^(Boys|Girls|Men|Women|Mixed|Male|Female|Open)\b\s*(.*)$/i.exec((r.age_group || '').trim());
  const gender = g ? g[1] : '';
  const ages = g ? g[2] : (r.age_group || '');
  let race = r.race || '';
  const m = /^(\d+)\s+(.*)$/.exec(race);
  if (m) race = m[1] + 'm ' + (STROKES_[m[2]] || m[2]);
  return ['Event ' + r.event_number, gender, race, ages]
    .filter(function (p) { return String(p).trim() !== ''; }).join(' ');
}

/** 65.3 -> "1:05.30". */
function timeText_(sec) {
  if (sec === null || sec === undefined || sec === '') return '';
  const cs = Math.round(Number(sec) * 100);
  const min = Math.floor(cs / 6000), s = Math.floor((cs % 6000) / 100), h = cs % 100;
  const hh = (h < 10 ? '0' : '') + h;
  return min > 0 ? min + ':' + (s < 10 ? '0' : '') + s + '.' + hh : s + '.' + hh;
}

/** "1:10.00" -> 70. */
function seedSeconds_(t) {
  const m = /^(?:(\d{1,2}):)?(\d{1,2})\.(\d{2})/.exec(String(t || '').trim());
  return m ? Number(m[1] || 0) * 60 + Number(m[2]) + Number(m[3]) / 100 : null;
}

function writeMeet_(sheet, m) {
  const info = m.info;
  // How many split columns: the most any swim has.
  let most = 0;
  m.swims.forEach(function (r) { most = Math.max(most, (r.splits || []).length); });

  const header = TAB_HEADER.slice();
  for (let i = 1; i < most; i++) header.push('Split ' + i);
  header.push('Final', '+/- seed', 'Split every');

  const out = [header];
  m.swims.forEach(function (r) {
    const splits = r.splits || [];
    const row = [
      r.session || '',
      (r.first_name + ' ' + r.last_name).trim() + (r.relay_team ? ' (' + r.relay_team + ')' : ''),
      eventLabel_(r),
      r.heat === null ? '' : r.heat,
      r.lane === null ? '' : r.lane,
      r.seed || '',
    ];
    for (let i = 0; i < most - 1; i++) {
      const t = i < splits.length - 1 ? splits[i] : null;
      row.push(timeText_(t));
    }
    const fin = splits.length ? splits[splits.length - 1] : null;
    const seed = seedSeconds_(r.seed);
    row.push(timeText_(fin));
    row.push(fin !== null && seed !== null && !r.relay_team
      ? ((fin - seed) <= 0 ? '-' : '+') + Math.abs(fin - seed).toFixed(2) : '');
    row.push(r.split_length ? r.split_length + ' m' : '');
    out.push(row);
  });

  const title = [
    info.meet_title,
    info.start_date === info.end_date ? info.start_date : info.start_date + ' to ' + info.end_date,
    info.venue || '',
    (info.course || '').toUpperCase(),
  ].filter(function (p) { return p; }).join(' · ');

  sheet.clear();
  sheet.getRange(1, 1).setValue(title).setFontWeight('bold').setFontSize(13)
    .setNote(info.event_id); // So a renamed meet keeps its tab.
  const range = sheet.getRange(3, 1, out.length, header.length);
  // Plain text, so "1:05.30" and "8-9" aren't turned into dates or sums.
  range.setNumberFormat('@').setValues(out.map(function (r) {
    return r.map(function (c) { return String(c); });
  }));
  range.setHorizontalAlignment('center');
  sheet.getRange(3, 1, 1, header.length).setFontWeight('bold').setBackground('#eef4ff');
  sheet.getRange(4, 2, Math.max(out.length - 1, 1), 1).setFontWeight('bold');
  sheet.setFrozenRows(3);
  sheet.autoResizeColumns(1, header.length);
}
