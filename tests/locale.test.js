const test = require('node:test');
const assert = require('node:assert');
const TVLocale = require('../html/locale.js');

test('English by default: strings come back as written', () => {
  assert.equal(TVLocale.lang(), 'en');
  assert.equal(TVLocale.t('Enter a link'), 'Enter a link');
});

test('Russian: known strings translate, unknown pass through, dynamic rules work', () => {
  TVLocale._set('ru');
  assert.equal(TVLocale.t('Enter a link'), 'Введите ссылку');
  assert.equal(TVLocale.t('Power'), 'Выключить');
  assert.equal(TVLocale.t('Season 1'), 'Season 1');
  assert.match(TVLocale.t('Video error 150 \u2014 video unavailable, embedding blocked, or player identification failed.'), /Ошибка видео 150/);
  assert.equal(TVLocale.t(5), 5);
  TVLocale.add('ru', { Season: 'Сезон' });
  assert.equal(TVLocale.t('Season'), 'Сезон');
  TVLocale._set('xx'); assert.equal(TVLocale.lang(), 'en');
});

test('every string tvapp.js / render.js show has a Russian translation', () => {
  const fs = require('fs');
  TVLocale._set('ru');
  const src = fs.readFileSync(__dirname + '/../html/tvapp.js', 'utf8');
  const strings = ['Link', 'Power off', 'Home', 'Up next', 'Play a link', 'Enter a link', 'Links must start with https://', 'Not a link I can play',
    'Last played', 'Video', 'Play anything with a link', 'Paste a video link', 'Your playlist is empty. Add links in Link.', 'Play any video link, or add it to the playlist.', 'Playlist', 'History', 'Settings', 'Back', 'Play'];
  for (const s of strings) { assert.ok(src.includes("'" + s + "'") || ['Back', 'Play'].includes(s), 'tvapp has ' + s); assert.notEqual(TVLocale.t(s), s, 'translated: ' + s); }
  assert.notEqual(TVLocale.t('Type or paste (Ctrl+V) \u00b7 Enter to play \u00b7 Esc to go back'), 'Type or paste (Ctrl+V) \u00b7 Enter to play \u00b7 Esc to go back');
});

test('every tr(\'...\') / label string literal in tvapp.js, render.js and access.js has a Russian translation', () => {
  const fs = require('fs');
  TVLocale._set('ru');
  const miss = new Set();
  for (const f of ['tvapp.js', 'render.js', 'access.js']) {
    const src = fs.readFileSync(__dirname + '/../html/' + f, 'utf8');
    for (const m of src.matchAll(/\btr\('((?:[^'\\\n]|\\.)+)'\)/g)) {
      const s = m[1].replace(/\\u00b7/g, '\u00b7').replace(/\\u2014/g, '\u2014').replace(/\\u2013/g, '\u2013').replace(/\\u2191/g, '\u2191').replace(/\\u2193/g, '\u2193').replace(/\\'/g, "'");
      if (TVLocale.t(s) === s) miss.add(f + ': ' + s);
    }
  }
  assert.deepEqual([...miss], [], 'untranslated');
});

test('Russian writes the abbreviation KP as КП, English keeps it', () => {
  TVLocale._set('ru'); assert.equal(TVLocale.t('KP films'), 'КП films'); assert.equal(TVLocale.t('Enter a link'), 'Введите ссылку');
  TVLocale._set('en'); assert.equal(TVLocale.t('KP films'), 'KP films');
});
