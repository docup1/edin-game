import { AuthPage, AuthLink } from '@/components/edin/auth-page';
export const meta = () => [{ title: 'Ошибка входа — Единорожий переполох' }];
export default function ErrorScreen() {
  return <AuthPage title="Не удалось продолжить" description="Вернитесь ко входу и попробуйте ещё раз. Если проблема повторяется, восстановите пароль по email.">
    <div className="edin-links"><AuthLink to="/login">Войти</AuthLink><AuthLink to="/password/reset">Восстановить пароль</AuthLink></div>
  </AuthPage>;
}
