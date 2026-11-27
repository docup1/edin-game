import { Link } from 'react-router';
import { Button } from '../../core/ui/Button';
import { menuTitle } from './model';
import type { useMenuController } from './controller';
export function MenuView({ panel, setPanel }: ReturnType<typeof useMenuController>) {
  return (
    <div className="menu-page">
      <header className="topbar">
        <strong>EDIN GAME</strong>
        <Button variant="neutral" onClick={() => setPanel('info')}>
          Войти
        </Button>
      </header>
      <main className="menu-content">
        <div className="menu-mark">✦</div>
        <h1>EDIN GAME</h1>
        <p>{menuTitle}</p>
        <div className="menu-actions">
          <Link className="neo-button primary" to="/games">
            Играть
          </Link>
          <Link className="neo-button" to="/information">
            Информация
          </Link>
          <Link className="neo-button" to="/settings">
            Настройки
          </Link>
        </div>
        {panel && (
          <div className="neo-panel menu-panel">
            <h2>{panel === 'info' ? 'Об игре' : 'Настройки'}</h2>
            <p>
              {panel === 'info'
                ? 'Соберите стадо единорогов и играйте с друзьями.'
                : 'Настройки появятся здесь.'}
            </p>
            <Button variant="neutral" onClick={() => setPanel(null)}>
              Закрыть
            </Button>
          </div>
        )}
      </main>
    </div>
  );
}
