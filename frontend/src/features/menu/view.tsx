import './title.css';
import { Icon } from '../../core/ui/Icon';
import { AccountButton } from '../../app/Account';
import { Link } from 'react-router';
import { Button } from '../../core/ui/Button';
import { menuTitle } from './model';
import type { useMenuController } from './controller';
export function MenuView({ panel, setPanel }: ReturnType<typeof useMenuController>) {
  return (
    <div className="menu-page">
      <header className="topbar">
        <Link className="brand" to="/" aria-label="На главную">
          <img src="/art/edin.webp" alt="" />
        </Link>
        <AccountButton />
      </header>
      <main className="menu-content">
        <div className="menu-mark" aria-hidden="true">
          <img src="/art/15.webp" alt="" />
          <img src="/art/edin.webp" alt="" />
          <img src="/art/11.webp" alt="" />
        </div>
        <h1>
          Единорожий <em>переполох</em>
        </h1>
        <p>{menuTitle}</p>
        <div className="menu-actions">
          <Link className="neo-button primary" to="/games">
            <Icon name="play" /> Играть
          </Link>
          <Link className="neo-button" to="/information">
            <Icon name="book" /> Информация
          </Link>
          <Link className="neo-button" to="/settings">
            <Icon name="settings" /> Настройки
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
