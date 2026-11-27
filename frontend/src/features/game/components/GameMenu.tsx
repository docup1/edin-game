import { useEffect, useRef, useState } from 'react';
import { Link } from 'react-router';
import { Dialog } from '../../../core/ui/Dialog';
export function GameMenu({ onLeave }: { onLeave: () => void }) {
  const [open, setOpen] = useState(false);
  const [confirm, setConfirm] = useState(false);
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
        ☰
      </button>
      {open && (
        <nav id="game-menu-actions" className="game-menu-panel neo-panel" aria-label="Меню игры">
          <Link to="/information" onClick={() => setOpen(false)}>
            Правила игры
          </Link>
          <Link to="/settings" onClick={() => setOpen(false)}>
            Настройки
          </Link>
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
