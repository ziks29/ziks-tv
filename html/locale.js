// ziks-tv page locale. The language comes from the page URL (?lang=ru, set by Config.Locale in the resource).
// English strings are the keys; anything without a translation is shown as written (so addon text passes through).
// Addons can add their own words: TVLocale.add('ru', { 'Open': 'Открыть' }, [[/^Season (\d+)$/, 'Сезон $1']]).
// Russian also writes the abbreviation KP as КП in every string.
(function (root, factory) {
  if (typeof module === 'object' && module.exports) module.exports = factory(root);
  else root.TVLocale = factory(root);
})(typeof window === 'undefined' ? globalThis : window, function (root) {
  'use strict';

  const DICT = {
    ru: {
      'Link': 'Ссылка',
      'Power': 'Выключить',
      'Play a video link': 'Включить видео по ссылке',
      'Turn the TV off': 'Выключить телевизор',
      'Switch the screen off for everyone': 'Экран выключится для всех',
      'Enter a link': 'Введите ссылку',
      'Links must start with https://': 'Ссылка должна начинаться с https://',
      'Not a link I can play': 'Эту ссылку воспроизвести нельзя',
      'Last played': 'Последнее видео',
      'Video': 'Видео',
      'Press Enter to play it again': 'Нажмите Enter, чтобы включить снова',
      'Play anything with a link': 'Включите что угодно по ссылке',
      'Paste a video link': 'Вставьте ссылку на видео',
      'App': 'Приложение',
      'Back': 'Назад',
      'Play': 'Включить',
      'Type or paste (Ctrl+V) \u00b7 Enter to play \u00b7 Esc to go back': 'Введите или вставьте (Ctrl+V) \u00b7 Enter \u2014 включить \u00b7 Esc \u2014 назад',
      'Type or paste (Ctrl+V) \u00b7 Enter to play \u00b7 Tab to add to the playlist \u00b7 Esc to go back': 'Введите или вставьте (Ctrl+V) \u00b7 Enter \u2014 включить \u00b7 Tab \u2014 в плейлист \u00b7 Esc \u2014 назад',
      'Playlist': 'Плейлист',
      'Home': 'Главная',
      'Power off': 'Выключить',
      'Up next': 'Далее',
      'Play a link': 'Включить по ссылке',
      'Add': 'Добавить',
      'Close': 'Закрыть',
      'Access': 'Доступ',
      'Range & sound': 'Дальность и звук',
      'Choose who can control this TV, and how far its picture and sound reach.': 'Кто может управлять телевизором и как далеко видны картинка и слышен звук.',
      'This TV': 'Этот телевизор',
      'Choose who may control this TV': 'Кто может управлять телевизором',
      'Enter to end guest access': 'Enter — завершить гостевой доступ',
      'Enter for a new PIN': 'Enter — новый PIN',
      'Sound only plays inside the draw distance.': 'Звук есть только в пределах дальности отрисовки.',
      'Your playlist is empty. Add links in Link.': 'Плейлист пуст. Добавьте ссылки в разделе «Ссылка».',
      'Play any video link, or add it to the playlist.': 'Включите любую ссылку на видео или добавьте её в плейлист.',
      'Press Enter to play it again': 'Enter — включить снова',
      'Move up': 'Выше',
      'Move down': 'Ниже',
      'Remove': 'Убрать',
      'Repeat': 'Повтор',
      'The playlist is empty': 'Плейлист пуст',
      'No history yet': 'История пуста',
      'Enter \u2014 play now \u00b7 Tab \u2014 add \u00b7 \u2191\u2193 rows \u00b7 PgUp/PgDn \u2014 move \u00b7 Del \u2014 remove \u00b7 Esc \u2014 close': 'Enter \u2014 включить \u00b7 Tab \u2014 в плейлист \u00b7 \u2191\u2193 строки \u00b7 PgUp/PgDn \u2014 переместить \u00b7 Del \u2014 убрать \u00b7 Esc \u2014 закрыть',
      'History': 'История',
      'Clear': 'Очистить',
      'Add to playlist': 'Добавить в плейлист',
      'Draw distance': 'Дальность отрисовки',
      'Volume radius': 'Радиус громкости',
      'Sound fades out over this distance': 'Звук затихает на этом расстоянии',
      'Default': 'По умолчанию',
      'm': 'м',
      'Left/Right to change, Enter for default': 'Влево/вправо — изменить, Enter — по умолчанию',
      'Only admins can change this': 'Менять это могут только админы',
      'Only chosen players can control this TV': 'Управлять могут только выбранные игроки',
      'Settings': 'Настройки',
      'Who can control this TV': 'Кто может управлять телевизором',
      'TV access': 'Доступ к ТВ',
      'Give control to one player': 'Дать управление одному игроку',
      'This TV is locked': 'Телевизор заблокирован',
      'Enter the 4-digit guest PIN \u00b7 Enter to unlock \u00b7 Esc to leave': 'Введите 4-значный гостевой PIN \u00b7 Enter \u2014 разблокировать \u00b7 Esc \u2014 выйти',
      'Unlock': 'Разблокировать',
      'Enter four digits': 'Введите четыре цифры',
      'Everyone': 'Все',
      'Selected jobs': 'Выбранные работы',
      'Admins only': 'Только админы',
      'Anyone near the TV can control it': 'Любой рядом с телевизором может им управлять',
      'Only the chosen jobs (and admins) can control it': 'Управлять могут только выбранные работы (и админы)',
      'Only admins can control it': 'Управлять могут только админы',
      'from grade': 'с ранга',
      'Allowed': 'Разрешено',
      'Not allowed': 'Не разрешено',
      'Guest PIN': 'Гостевой PIN',
      'In use': 'Используется',
      'Give this PIN to one player': 'Передайте этот PIN одному игроку',
      'End guest access': 'Завершить гостевой доступ',
      'The guest loses control now': 'Гость сразу потеряет управление',
      'New PIN': 'Новый PIN',
      'Replace the PIN with a new one': 'Заменить PIN новым',
      'Guest access': 'Гостевой доступ',
      'left': 'осталось',
      'Leave guest access': 'Выйти из гостевого доступа',
      'Hand the control back': 'Вернуть управление',
      'Who can control': 'Кто управляет',
      'Allowed jobs': 'Разрешённые работы',
      'selected': 'выбрано',
      'None selected': 'Ничего не выбрано',
      'On duty only': 'Только на смене',
      'On': 'Вкл',
      'Off': 'Выкл',
      'Employees must be on duty': 'Сотрудники должны быть на смене',
      'Save': 'Сохранить',
      'Apply the changes to this TV': 'Применить изменения к этому телевизору',
      'No changes': 'Нет изменений',
      'Reset to public': 'Сбросить: управлять могут все',
      'Everyone can control this TV': 'Все могут управлять этим телевизором',
      'Select at least one job.': 'Выберите хотя бы одну работу.',
      'Nothing to show': 'Нечего показать',
      'Autoplay blocked. Use another video or check the FiveM browser settings.': 'Автозапуск заблокирован. Выберите другое видео или проверьте настройки браузера FiveM.',
    },
  };
  // dynamic strings: [pattern, replacement]
  const RULES = {
    ru: [
      [/^Video error (\S+) \u2014 video unavailable, embedding blocked, or player identification failed\.$/, 'Ошибка видео $1: видео недоступно, встраивание запрещено или плеер не опознан.'],
      [/^Playlist (\d+)\/(\d+)$/, 'Плейлист $1/$2'],
      [/^Playlist (\d+) of (\d+)$/, 'Плейлист $1 из $2'],
      [/^(\d+) more$/, 'ещё $1'],
      [/^Could not load app script (.+)$/, 'Не удалось загрузить скрипт приложения $1'],
    ],
  };

  let lang = 'en';
  try {
    const m = /[?&]lang=([a-z]{2})\b/.exec(String((root.location && root.location.search) || ''));
    if (m && DICT[m[1]]) lang = m[1];
  } catch (e) { /* default */ }

  const ABBR = { ru: [[/\bKP\b/g, '\u041a\u041f']] };   // KP -> КП
  function t(s) {
    if (typeof s !== 'string' || lang === 'en') return s;
    const d = DICT[lang];
    let out = s, hit = false;
    if (d && Object.prototype.hasOwnProperty.call(d, s)) { out = d[s]; hit = true; }
    else for (const [re, to] of RULES[lang] || []) if (re.test(s)) { out = s.replace(re, to); hit = true; break; }
    for (const [re, to] of ABBR[lang] || []) out = out.replace(re, to);
    return hit || out !== s ? out : s;
  }
  function add(l, words, rules) {
    if (!DICT[l]) return;
    if (words && typeof words === 'object') for (const k of Object.keys(words)) if (typeof words[k] === 'string') DICT[l][k] = words[k];
    if (Array.isArray(rules)) for (const r of rules) if (Array.isArray(r) && r[0] instanceof RegExp && typeof r[1] === 'string') (RULES[l] = RULES[l] || []).push(r);
  }
  return { t, add, lang: () => lang, _set(l) { lang = DICT[l] ? l : 'en'; } };
});
