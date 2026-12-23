import { Icon } from '../../../core/ui/Icon';
import { useEffect, useRef, useState } from 'react';
import { Link } from 'react-router';
import { Dialog } from '../../../core/ui/Dialog';
import { formatPlayerReferences, PlayerAvatar, type PlayerProfiles } from '../../../core/api/playerProfiles';
export function GameMenu({ onLeave, effectLog, profiles }: {
  onLeave: () => void; effectLog: string[]; profiles: PlayerProfiles;
}) {
  const [open, setOpen] = useState(false);
  const [confirm, setConfirm] = useState(false);
  const [logOpen, setLogOpen] = useState(false);
  const menu = useRef<HTMLDivElement>(null);
  const button = useRef<HTMLButtonElement>(null);
  useEffect(() => {
    if (!open) return;
    const outside = (event: PointerEvent) => {
      if (event.target instanceof Node && !menu.current?.contains(event.target)) setOpen(false);
    };
    const key = (event: KeyboardEvent) => {
      if (event.key === 'Escape') {
        setOpen(false);
        button.current?.focus();
      }
    };
    document.addEventListener('pointerdown', outside);
    document.addEventListener('keydown', key);
    return () => {
      document.removeEventListener('pointerdown', outside);
      document.removeEventListener('keydown', key);
    };
  }, [open]);
  return (
    <div className="game-menu" ref={menu}>
      <button
        ref={button}
        className="neo-button game-menu-toggle"
        aria-label="Меню игры"
        aria-expanded={open}
        aria-controls="game-menu-actions"
        onClick={() => setOpen(!open)}
      >
        <Icon name="menu" />
      </button>
      {open && (
        <nav id="game-menu-actions" className="game-menu-panel neo-panel" aria-label="Меню игры">
          <Link to="/information" onClick={() => setOpen(false)}>
            <Icon name="book" /> Правила игры
          </Link>
          <Link to="/settings" onClick={() => setOpen(false)}>
            <Icon name="settings" /> Настройки
          </Link>
          <button onClick={() => { setOpen(false); setLogOpen(true); }}>
            <Icon name="book" /> Журнал эффектов
          </button>
          <button
            className="game-leave"
            onClick={() => {
              setOpen(false);
              setConfirm(true);
            }}
          >
            Покинуть игру
          </button>
        </nav>
      )}
      <Dialog open={logOpen} title="Журнал эффектов" onClose={() => setLogOpen(false)}>
        {effectLog.length ? (
          <ol className="game-effect-log">{effectLog.map((entry, index) => {
            const player = entry.match(/Игрок #\s*(\d+)/);
            return <li key={index} className="game-effect-entry">
              {player && <PlayerAvatar id={Number(player[1])} profiles={profiles} />}
              <span>{formatPlayerReferences(entry, profiles)}</span>
            </li>;
          })}</ol>
        ) : <p>Эффектов пока нет.</p>}
      </Dialog>
      <Dialog open={confirm} title="Покинуть игру?" onClose={() => setConfirm(false)}>
        <p>Карты из руки попадут в сброс. Ваше место и стойло сохранятся.</p>
        <div className="card-details-actions">
          <button className="neo-button" onClick={() => setConfirm(false)}>
            Остаться
          </button>
          <button className="neo-button game-leave-confirm" onClick={onLeave}>
            Покинуть игру
          </button>
        </div>
      </Dialog>
    </div>
  );
}
