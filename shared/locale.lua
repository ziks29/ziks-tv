-- ziks-tv Lua locale (notifications). English strings are the keys; no translation = shown as written.
-- Config.Locale = 'en' | 'ru'. The screen page has its own dictionary in html/locale.js (language passed in its URL).
TVLocale = {}
local M = TVLocale

local RU = {
    ['No TV in range'] = 'Рядом нет телевизора',
    ['the TV did not respond'] = 'Телевизор не отвечает',
    ['the TV screen is not ready'] = 'Экран телевизора ещё не готов',
    ['admin only'] = 'Только для администраторов',
    ['Admin only.'] = 'Только для администраторов.',
    ['Unknown player.'] = 'Неизвестный игрок.',
    ['Too fast.'] = 'Слишком быстро.',
    ['Invalid request.'] = 'Некорректный запрос.',
    ['Not a TV.'] = 'Это не телевизор.',
    ['Not a video link.'] = 'Это не ссылка на видео.',
    ['Too far from the TV.'] = 'Слишком далеко от телевизора.',
    ['Unknown command.'] = 'Неизвестная команда.',
    ['The TV is off.'] = 'Телевизор выключен.',
    ['Invalid volume.'] = 'Некорректная громкость.',
    ['That app is not running.'] = 'Это приложение не запущено.',
    ['Nothing is playing.'] = 'Ничего не воспроизводится.',
    ['Invalid time.'] = 'Некорректное время.',
    ['Unknown app.'] = 'Неизвестное приложение.',
    ['The app failed to check the request.'] = 'Приложение не смогло проверить запрос.',
    ['The app returned data that cannot be used.'] = 'Приложение вернуло непригодные данные.',
    ['Invalid model name.'] = 'Некорректное имя модели.',
    ['Invalid KP id.'] = 'Неверный ID КП.',   -- from the Movies addon's validator
    ['The TV is in another room'] = 'Телевизор в другом помещении',
    ['This TV is not set up'] = 'Этот телевизор не настроен',
    ['TV'] = 'Телевизор',
    ['This TV is locked.'] = 'Этот телевизор заблокирован.',
    ['Invalid access policy.'] = 'Некорректные настройки доступа.',
    ['Unknown job.'] = 'Неизвестная работа.',
    ['Select at least one job.'] = 'Выберите хотя бы одну работу.',
    ['Could not save TV access settings.'] = 'Не удалось сохранить настройки доступа.',
    ['Invalid PIN.'] = 'Некорректный PIN.',
    ['Wrong PIN.'] = 'Неверный PIN.',
    ['Too many attempts. Wait a moment.'] = 'Слишком много попыток. Подождите немного.',
    ['Only employees can do that.'] = 'Это могут только сотрудники.',
    ['A guest is using this PIN.'] = 'Этим PIN сейчас пользуется гость.',
    ['Saved.'] = 'Сохранено.',
    ['New PIN created.'] = 'Создан новый PIN.',
    ['Guest access ended.'] = 'Гостевой доступ завершён.',
    ['Invalid draw distance.'] = 'Некорректная дальность отрисовки.',
    ['Invalid volume radius.'] = 'Некорректный радиус громкости.',
    ['The playlist is full.'] = 'Плейлист заполнен.',
    ['Nothing to play.'] = 'Нечего воспроизводить.',
    ['Not in a playlist.'] = 'Сейчас играет не плейлист.',
    ['Invalid link (https only).'] = 'Некорректная ссылка (только https).',
    ['Access granted.'] = 'Доступ открыт.',
}
local DICT = { ru = RU }

---Translate a string for Config.Locale (or the given language). Unknown strings come back unchanged.
function M.t(s, lang)
    lang = lang or (Config and Config.Locale) or 'en'
    local d = DICT[lang]
    return d and d[s] or s
end
function M.lang() local l = (Config and Config.Locale) or 'en'; return DICT[l] and l or 'en' end
function M.add(lang, words) DICT[lang] = DICT[lang] or {}; for k, v in pairs(words) do DICT[lang][k] = v end end
return M
