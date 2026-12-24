import { readFile } from 'node:fs/promises';

const messages = {
  verifyemail: {
    title: 'Единорожий переполох — подтверждение почты',
    preHeader: 'Подтвердите почту для первой партии',
    subject: 'Подтвердите почту — Единорожий переполох',
    greeting: 'Добро пожаловать в переполох!',
    text: 'Остался один шаг до вашей первой партии. Подтвердите почту, чтобы выбрать имя и установить пароль. Если вы не отправляли запрос, оставьте письмо без ответа.',
    buttonText: 'Подтвердить почту',
    footerText: 'Команда Единорожьего переполоха',
  },
  passwordreset: {
    title: 'Единорожий переполох — новый пароль',
    preHeader: 'Установите новый пароль',
    subject: 'Новый пароль — Единорожий переполох',
    greeting: 'Вернёмся в игру!',
    text: 'Вы запросили новый пароль. Нажмите кнопку, чтобы установить его. Если вы не отправляли запрос, оставьте письмо без ответа.',
    buttonText: 'Установить новый пароль',
    footerText: 'Команда Единорожьего переполоха',
  },
};

// ZITADEL selects the user's preferred language or the instance fallback.
// Keep both common locales consistent for this Russian-language game.
export async function setupZitadelMail({ request, endpoint, token, publicHost }) {
  for (const [type, message] of Object.entries(messages)) {
    for (const language of ['en', 'ru']) {
      const path = '/admin/v1/text/message/' + type + '/' + language;
      const { customText } = await request('GET', path);
      if (!customText || Object.entries(message).some(([key, value]) => customText[key] !== value)) {
        await request('PUT', path, { language, ...message });
      }
    }
  }

  // Setting the first password also emits a password-change event in ZITADEL.
  // This game sends only the verification and reset messages.
  const { policy: notification } = await request('GET', '/admin/v1/policies/notification');
  if (notification?.passwordChange) {
    await request('PUT', '/admin/v1/policies/notification', { passwordChange: false });
  }

  const colors = {
    primaryColor: '#7251a8', backgroundColor: '#eee8fa', fontColor: '#191629', warnColor: '#b93251',
    primaryColorDark: '#7251a8', backgroundColorDark: '#211b32', fontColorDark: '#ffffff', warnColorDark: '#ff7891',
  };
  const { policy: active } = await request('GET', '/admin/v1/policies/label');
  const { policy: preview } = await request('GET', '/admin/v1/policies/label/_preview');
  const headers = {
    authorization: 'Bearer ' + token, host: publicHost,
    'x-forwarded-host': publicHost, 'x-forwarded-proto': 'https',
  };
  const assetPath = endpoint + '/assets/v1/instance/policy/label/logo';
  const logo = await readFile(new URL('./branding/edin-mail-logo.png', import.meta.url));
  const existing = await fetch(assetPath + '/_preview', { headers });
  const sameLogo = existing.ok && logo.equals(Buffer.from(await existing.arrayBuffer()));
  if (!sameLogo) {
    const form = new FormData();
    form.set('file', new Blob([logo], { type: 'image/png' }), 'edin-mail-logo.png');
    const uploaded = await fetch(assetPath, { method: 'POST', headers, body: form });
    if (!uploaded.ok) throw new Error('Zitadel logo upload failed: ' + uploaded.status);
  }
  const different = (policy) => !policy || Object.entries(colors).some(([key, value]) => policy[key] !== value);
  if (different(preview)) {
    const { hideLoginNameSuffix = false, disableWatermark = false, themeMode = 'THEME_MODE_AUTO' } = preview ?? {};
    await request('PUT', '/admin/v1/policies/label', { ...colors, hideLoginNameSuffix, disableWatermark, themeMode });
  }
  if (!sameLogo || different(active) || different(preview)) {
    await request('POST', '/admin/v1/policies/label/_activate', {});
  }
}
